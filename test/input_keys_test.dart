// The system's keys over stand-ins: no hook is set and no key of the machine's is touched.
@TestOn('vm')
library;

import 'package:caney/input.dart';
import 'package:caney/src/input/system_keys.dart' show KeyHold, keyHold;
import 'package:caney/src/input/win32_keys.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Windows' keyboard as the hook sees it.
final class _Keyboard implements KeyboardCalls {
  final log = <String>[];
  final down = <int>{};
  bool Function(int key, {required bool down})? onKey;
  bool refuses = false;
  int front = 7;
  int time = 0;

  @override
  int windowOf(int viewId) => 7;

  @override
  bool hook(bool Function(int key, {required bool down}) onKey) {
    log.add('hook');
    if (refuses) return false;
    this.onKey = onKey;
    return true;
  }

  @override
  void unhook() {
    log.add('unhook');
    onKey = null;
  }

  @override
  int foreground() => front;

  @override
  bool isDown(int key) => down.contains(key);

  @override
  int now() => time;

  /// A key of the person's: true when the app took it from the system.
  bool press(int key) {
    final taken = onKey?.call(key, down: true) ?? false;
    down.add(key);
    return taken;
  }

  bool lift(int key) {
    final taken = onKey?.call(key, down: false) ?? false;
    down.remove(key);
    return taken;
  }
}

final class _Hold extends KeyHold {
  _Hold() : super(SystemKeys.free);

  final log = <String>[];

  @override
  void hold(int viewId) {
    log.add('hold');
    value = SystemKeys.held;
  }

  @override
  void letGo() {
    log.add('let go');
    value = SystemKeys.free;
  }
}

void main() {
  final heard = <String>[];
  late FocusNode inside;
  late FocusNode outside;

  setUp(() {
    heard.clear();
    inside = FocusNode();
    outside = FocusNode();
    final before = keyHold;
    addTearDown(() {
      keyHold = before;
      inside.dispose();
      outside.dispose();
    });
  });

  Widget app({bool enabled = true, bool there = true}) => Directionality(
    textDirection: TextDirection.ltr,
    child: Column(
      children: [
        if (there)
          SystemKeysArea(
            enabled: enabled,
            child: Focus(
              focusNode: inside,
              onKeyEvent: (_, event) {
                heard.add(
                  '${event.runtimeType.toString().substring(3, 5)} ${event.logicalKey.keyLabel}',
                );
                return KeyEventResult.handled;
              },
              child: const SizedBox(width: 100, height: 100),
            ),
          ),
        Focus(focusNode: outside, child: const SizedBox(width: 9, height: 9)),
      ],
    ),
  );

  Future<void> chord(WidgetTester tester) async {
    for (final key in [
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.escape,
    ]) {
      await tester.sendKeyDownEvent(key);
    }
    for (final key in [
      LogicalKeyboardKey.escape,
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.controlLeft,
    ]) {
      await tester.sendKeyUpEvent(key);
    }
    await tester.pump(Duration.zero);
  }

  group('an area', () {
    late _Hold hold;
    setUp(() => keyHold = hold = _Hold());

    testWidgets('holds while the focus is inside, and says so', (tester) async {
      await tester.pumpWidget(app());
      expect(systemKeys.value, SystemKeys.free);
      inside.requestFocus();
      await tester.pump();
      expect(systemKeys.value, SystemKeys.held);
      outside.requestFocus();
      await tester.pump();
      expect(systemKeys.value, SystemKeys.free);
      expect(hold.log, ['hold', 'let go']);
    });

    testWidgets('lets go as the window is left, and holds as it comes back', (
      tester,
    ) async {
      await tester.pumpWidget(app());
      inside.requestFocus();
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(systemKeys.value, SystemKeys.free);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(systemKeys.value, SystemKeys.held);
    });

    testWidgets('lets go when it is turned off and when it goes', (
      tester,
    ) async {
      await tester.pumpWidget(app());
      inside.requestFocus();
      await tester.pump();
      await tester.pumpWidget(app(enabled: false));
      expect(systemKeys.value, SystemKeys.free);
      await tester.pumpWidget(app());
      expect(systemKeys.value, SystemKeys.held);
      await tester.pumpWidget(app(there: false));
      expect(systemKeys.value, SystemKeys.free);
      expect(hold.log, ['hold', 'let go', 'hold', 'let go']);
    });

    testWidgets(
      'gives the keys back at Ctrl+Alt+Shift+Escape, whatever the app does with the keys',
      (tester) async {
        bool all(KeyEvent event) => true;
        HardwareKeyboard.instance.addHandler(all);
        addTearDown(() => HardwareKeyboard.instance.removeHandler(all));
        await tester.pumpWidget(app());
        inside.requestFocus();
        await tester.pump();
        await chord(tester);
        expect(systemKeys.value, SystemKeys.free);
        expect(inside.hasFocus, isTrue);
        expect(heard, isNot(contains('Do Escape')));

        // They stay with the system until the person comes back.
        await tester.pumpWidget(app());
        expect(systemKeys.value, SystemKeys.free);
        await tester.tapAt(const Offset(400, 50));
        await tester.pump();
        expect(systemKeys.value, SystemKeys.held);
      },
    );

    testWidgets('Escape without the rest of the chord is the app\'s', (
      tester,
    ) async {
      await tester.pumpWidget(app());
      inside.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(heard, ['Do Escape', 'Up Escape']);
      expect(systemKeys.value, SystemKeys.held);
    });
  });

  group('Windows', () {
    late _Keyboard keyboard;
    setUp(() {
      keyboard = _Keyboard();
      keyHold = Win32Keys(keyboard);
    });

    Future<void> focus(WidgetTester tester) async {
      await tester.pumpWidget(app());
      inside.requestFocus();
      await tester.pump();
    }

    testWidgets('no hook before the focus is inside, and none after', (
      tester,
    ) async {
      await tester.pumpWidget(app());
      expect(keyboard.log, isEmpty);
      inside.requestFocus();
      await tester.pump();
      expect(keyboard.log, ['hook']);
      outside.requestFocus();
      await tester.pump();
      expect(keyboard.log, ['hook', 'unhook']);
    });

    testWidgets('the keys Windows takes go to the app', (tester) async {
      await focus(tester);
      expect(keyboard.press(vkLeftWindows), isTrue);
      expect(keyboard.press(vkLeftWindows), isTrue);
      expect(keyboard.lift(vkLeftWindows), isTrue);
      expect(keyboard.press(vkAlt), isFalse);
      for (final key in [vkTab, vkF4, vkSpace, vkEscape]) {
        expect(keyboard.press(key), isTrue);
        expect(keyboard.lift(key), isTrue);
      }
      expect(keyboard.lift(vkAlt), isFalse);
      expect(keyboard.press(vkControl), isFalse);
      expect(keyboard.press(vkEscape), isTrue);
      expect(keyboard.lift(vkEscape), isTrue);
      expect(keyboard.lift(vkControl), isFalse);
      await tester.pump(Duration.zero);
      expect(heard, [
        'Do Meta Left',
        'Re Meta Left',
        'Up Meta Left',
        for (final key in ['Tab', 'F4', ' ', 'Escape', 'Escape']) ...[
          'Do $key',
          'Up $key',
        ],
      ]);
      expect(HardwareKeyboard.instance.physicalKeysPressed, isEmpty);
    });

    testWidgets('no other key is taken', (tester) async {
      await focus(tester);
      for (final key in [vkTab, vkF4, vkSpace, vkEscape, 0x41, 0x7A, vkAlt]) {
        expect(keyboard.press(key), isFalse, reason: '$key');
        expect(keyboard.lift(key), isFalse, reason: '$key');
      }
    });

    testWidgets('a key that went down for the system comes up for it', (
      tester,
    ) async {
      keyboard.press(vkLeftWindows);
      await focus(tester);
      expect(keyboard.lift(vkLeftWindows), isFalse);
    });

    testWidgets('a key taken stays taken when Alt is up first', (tester) async {
      await focus(tester);
      keyboard.press(vkAlt);
      keyboard.press(vkTab);
      keyboard.lift(vkAlt);
      expect(keyboard.press(vkTab), isTrue);
      expect(keyboard.lift(vkTab), isTrue);
      await tester.pump(Duration.zero);
      expect(heard, ['Do Tab', 'Re Tab', 'Up Tab']);
    });

    testWidgets('nothing is taken while another window has the keyboard', (
      tester,
    ) async {
      await focus(tester);
      keyboard.press(vkLeftWindows);
      keyboard.front = 8;
      expect(keyboard.press(vkRightWindows), isFalse);
      expect(keyboard.lift(vkRightWindows), isFalse);
      expect(keyboard.lift(vkLeftWindows), isTrue);
      await tester.pump(Duration.zero);
    });

    testWidgets('a key taken and down gets its key-up as the keys are let go', (
      tester,
    ) async {
      await focus(tester);
      keyboard.press(vkLeftWindows);
      await tester.pump(Duration.zero);
      expect(HardwareKeyboard.instance.isMetaPressed, isTrue);
      await tester.pumpWidget(app(enabled: false));
      await tester.pump(Duration.zero);
      expect(heard, ['Do Meta Left', 'Up Meta Left']);
      expect(HardwareKeyboard.instance.isMetaPressed, isFalse);
    });

    testWidgets('the way out is heard in the hook', (tester) async {
      await focus(tester);
      keyboard
        ..press(vkControl)
        ..press(vkAlt)
        ..press(vkShift);
      expect(keyboard.press(vkEscape), isTrue);
      await tester.pump(Duration.zero);
      expect(systemKeys.value, SystemKeys.free);
      expect(keyboard.log, ['hook', 'unhook']);
      expect(heard, isEmpty);
    });

    testWidgets('a refused hook leaves the keys with the system', (
      tester,
    ) async {
      keyboard.refuses = true;
      await focus(tester);
      expect(systemKeys.value, SystemKeys.free);
    });

    testWidgets(
      'a hook Windows took away is set again at the next key, and only then',
      (tester) async {
        await focus(tester);
        keyboard.time += 5000;
        keyboard.press(0x41);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        expect(keyboard.log, ['hook']);
        keyboard.time += 5000;
        await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
        expect(keyboard.log, ['hook', 'unhook', 'hook']);
        keyboard.refuses = true;
        keyboard.time += 5000;
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        expect(systemKeys.value, SystemKeys.free);
      },
    );
  });
}
