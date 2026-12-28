// Steering.automatic where the app draws its home and hears its keys itself: what only a remote or a pad has turns it there
// too, and what it opens from there comes up as for a remote.
import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _ok = LogicalKeyboardKey.select;

/// What the app is told it is steered with.
Steering _steered = Steering.pointer;

/// A home that draws itself: every key it hears is kept, and OK opens a dialog of two buttons.
class _Home extends StatefulWidget {
  const _Home({this.onKey});

  /// Instead of opening the dialog by OK.
  final KeyEventResult Function(KeyEvent event, VoidCallback open)? onKey;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  /// The downs, repeats and ups the home heard.
  final heard = <(Type, LogicalKeyboardKey)>[];

  /// Those of a key's hold that reached a dialog of the home's.
  final rest = <(Type, LogicalKeyboardKey)>[];
  final pressed = <String>[];
  int opened = 0;

  void _open() {
    opened++;
    showShellDialog<void>(
      context,
      builder: (context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) {
            rest.add((event.runtimeType, event.logicalKey));
          }
          return KeyEventResult.ignored;
        },
        child: ShellDialog(
          title: 'Ask',
          body: const Text('?'),
          actions: [
            for (final label in ['No', 'Yes'])
              TextButton(
                autofocus: label == 'No',
                onPressed: () {
                  pressed.add(label);
                  Navigator.pop(context);
                },
                child: Text(label),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: (_, event) {
      heard.add((event.runtimeType, event.logicalKey));
      if (widget.onKey case final onKey?) return onKey(event, _open);
      if (event is! KeyDownEvent || event.logicalKey != _ok) {
        return KeyEventResult.ignored;
      }
      _open();
      return KeyEventResult.handled;
    },
    child: const SizedBox.expand(child: Text('home')),
  );
}

_HomeState _home(WidgetTester tester) =>
    tester.state(find.byType(_Home, skipOffstage: false));

Widget _app(
  Widget home, {
  TextDirection direction = TextDirection.ltr,
  double text = 1,
  Steering steering = Steering.automatic,
}) => MaterialApp(
  builder: (context, child) => Directionality(
    textDirection: direction,
    child: MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(text)),
      child: ShellReachScope(
        reach: ShellReach(steering: steering),
        child: Builder(
          builder: (context) {
            _steered = ShellReach.of(context).steering;
            return child!;
          },
        ),
      ),
    ),
  ),
  home: Material(child: home),
);

/// Keys as a remote's that come from no device: Flutter stays at touch whatever they are.
void _atTouch() {
  final manager = FocusManager.instance;
  final before = manager.highlightStrategy;
  addTearDown(() => manager.highlightStrategy = before);
  manager.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key, platform: 'android');
  await tester.pumpAndSettle();
}

/// The app goes to another program and is back. In a browser the focus is gone meanwhile, and back a frame later.
Future<void> _away(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  await tester.pump();
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}

/// The label of the button that has the focus.
String? _focused(WidgetTester tester) {
  for (final label in ['No', 'Yes']) {
    final text = find.text(label);
    if (text.evaluate().isNotEmpty &&
        Focus.of(tester.element(text)).hasPrimaryFocus) {
      return label;
    }
  }
  return null;
}

/// Whether the button with [label] has a ring around it.
bool _ringed(WidgetTester tester, String label) {
  final material = tester.widget<Material>(
    find.ancestor(of: find.text(label), matching: find.byType(Material)).first,
  );
  final primary = Theme.of(tester.element(find.text(label)))
      .colorScheme
      .primary;
  return switch (material.shape) {
    final OutlinedBorder shape =>
      shape.side.style != BorderStyle.none &&
          shape.side.color == primary &&
          shape.side.width == 2,
    _ => false,
  };
}

/// The dialog the home has just opened: marked, its first arrow moves and its first OK presses.
Future<void> _used(
  WidgetTester tester,
  TextDirection direction, {
  required String reason,
}) async {
  expect(_steered, Steering.arrows, reason: reason);
  expect(_focused(tester), 'No', reason: reason);
  expect(_ringed(tester, 'No'), isTrue, reason: reason);
  await _key(
    tester,
    direction == TextDirection.ltr
        ? LogicalKeyboardKey.arrowRight
        : LogicalKeyboardKey.arrowLeft,
  );
  expect(_focused(tester), 'Yes', reason: reason);
  expect(_ringed(tester, 'Yes'), isTrue, reason: reason);
  final before = _home(tester).pressed.length;
  await _key(tester, _ok);
  expect(_home(tester).pressed.skip(before), ['Yes'], reason: reason);
  expect(find.byType(ShellDialog), findsNothing, reason: reason);
}

void main() {
  for (final (name, direction, scale) in [
    ('left to right', TextDirection.ltr, 1.0),
    ('right to left, large text', TextDirection.rtl, 2.0),
  ]) {
    testWidgets('two dialogs by OK from a home of the app\'s come up marked, '
        'and again after a mouse and a touch ($name)', (tester) async {
      _atTouch();
      await tester.pumpWidget(
        _app(const _Home(), direction: direction, text: scale),
      );
      await tester.pumpAndSettle();
      expect(_steered, Steering.pointer);
      for (final turn in ['first', 'second']) {
        await _key(tester, _ok);
        await _used(tester, direction, reason: turn);
      }
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(10, 10));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(const Offset(40, 40));
      await tester.pumpAndSettle();
      expect(_steered, Steering.pointer);
      await _key(tester, _ok);
      await _used(tester, direction, reason: 'after a mouse');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(_steered, Steering.pointer);
      await _key(tester, _ok);
      await _used(tester, direction, reason: 'after a touch');
      expect(_home(tester).opened, 4);
    });
  }

  for (final steering in [Steering.automatic, Steering.arrows]) {
    testWidgets(
      'the OK that opens a dialog presses nothing in it, however long '
      'it is held, the first time and after (${steering.name})',
      (tester) async {
        _atTouch();
        await tester.pumpWidget(_app(const _Home(), steering: steering));
        await tester.pumpAndSettle();
        for (final turn in ['first', 'second']) {
          final home = _home(tester);
          final before = home.pressed.length;
          await tester.sendKeyDownEvent(_ok, platform: 'android');
          await tester.pumpAndSettle();
          for (var i = 0; i < 3; i++) {
            await tester.sendKeyRepeatEvent(_ok, platform: 'android');
            await tester.pumpAndSettle();
          }
          await tester.sendKeyUpEvent(_ok, platform: 'android');
          await tester.pumpAndSettle();
          expect(home.pressed.length, before, reason: turn);
          expect(home.rest, isEmpty, reason: turn);
          expect(find.byType(ShellDialog), findsOneWidget, reason: turn);
          // The key after it is one of its own.
          await _key(tester, _ok);
          expect(home.pressed.skip(before), ['No'], reason: turn);
        }
      },
    );

    testWidgets(
      'a dialog that opens on the held OK gets none of the rest of it '
      '(${steering.name})',
      (tester) async {
        _atTouch();
        await tester.pumpWidget(
          _app(
            _Home(
              onKey: (event, open) {
                if (event is KeyRepeatEvent) open();
                return KeyEventResult.handled;
              },
            ),
            steering: steering,
          ),
        );
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(_ok, platform: 'android');
        await tester.pumpAndSettle();
        await tester.sendKeyRepeatEvent(_ok, platform: 'android');
        await tester.pumpAndSettle();
        await tester.sendKeyRepeatEvent(_ok, platform: 'android');
        await tester.sendKeyUpEvent(_ok, platform: 'android');
        await tester.pumpAndSettle();
        expect(_home(tester).opened, 1);
        expect(_home(tester).pressed, isEmpty);
        expect(_home(tester).rest, isEmpty);
      },
    );

    testWidgets('a release lost with the app costs no press, after an OK the '
        'app took (${steering.name})', (tester) async {
      _atTouch();
      await tester.pumpWidget(_app(const _Home(), steering: steering));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(_ok, platform: 'android');
      await tester.pumpAndSettle();
      await _away(tester);
      // Let go in the other program: the next press is told as a repeat.
      await tester.sendKeyRepeatEvent(_ok, platform: 'android');
      await tester.sendKeyUpEvent(_ok, platform: 'android');
      await tester.pumpAndSettle();
      expect(_home(tester).pressed, ['No']);
    });
  }

  testWidgets('a key that stays where it was pressed is heard whole', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(_Home(onKey: (_, _) => KeyEventResult.handled)),
    );
    await tester.pumpAndSettle();
    for (final key in [_ok, LogicalKeyboardKey.channelUp]) {
      _home(tester).heard.clear();
      // A place of its own on the keyboard: Flutter's simulation knows none for Channel Up in a browser.
      await tester.sendKeyDownEvent(
        key,
        platform: 'android',
        physicalKey: PhysicalKeyboardKey.f1,
      );
      await tester.sendKeyRepeatEvent(
        key,
        platform: 'android',
        physicalKey: PhysicalKeyboardKey.f1,
      );
      await tester.sendKeyUpEvent(
        key,
        platform: 'android',
        physicalKey: PhysicalKeyboardKey.f1,
      );
      await tester.pumpAndSettle();
      expect(_home(tester).heard, [
        (KeyDownEvent, key),
        (KeyRepeatEvent, key),
        (KeyUpEvent, key),
      ]);
    }
  });

  testWidgets('a release lost with the app costs no press, after the key that '
      'turned it', (tester) async {
    var pressed = 0;
    await tester.pumpWidget(
      _app(
        Center(
          child: TextButton(
            autofocus: true,
            onPressed: () => pressed++,
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(_ok, platform: 'android');
    await tester.pumpAndSettle();
    expect(pressed, 0);
    await _away(tester);
    await tester.sendKeyRepeatEvent(_ok, platform: 'android');
    await tester.sendKeyUpEvent(_ok, platform: 'android');
    await tester.pumpAndSettle();
    expect(pressed, 1);
  });

  testWidgets('keys only a remote or a pad has turn it at keys of the app\'s '
      'own, and are the app\'s', (tester) async {
    for (final key in [
      _ok,
      LogicalKeyboardKey.channelUp,
      LogicalKeyboardKey.channelDown,
      LogicalKeyboardKey.guide,
      LogicalKeyboardKey.settings,
      LogicalKeyboardKey.info,
      LogicalKeyboardKey.tv,
      LogicalKeyboardKey.tvInput,
      LogicalKeyboardKey.colorF0Red,
      LogicalKeyboardKey.colorF3Blue,
      LogicalKeyboardKey.dvr,
      LogicalKeyboardKey.teletext,
      LogicalKeyboardKey.mediaLast,
      // A browser's simulated keyboard has no pad.
      if (!kIsWeb) ...[
        LogicalKeyboardKey.gameButtonA,
        LogicalKeyboardKey.gameButtonB,
        LogicalKeyboardKey.gameButtonStart,
      ],
    ]) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _app(_Home(onKey: (_, _) => KeyEventResult.handled)),
      );
      await tester.pumpAndSettle();
      expect(_steered, Steering.pointer, reason: key.debugName);
      // A simulated key needs a place on a keyboard, which Flutter does not know for all of these.
      await tester.sendKeyEvent(
        key,
        platform: 'android',
        physicalKey: PhysicalKeyboardKey.f1,
      );
      await tester.pumpAndSettle();
      expect(_steered, Steering.arrows, reason: key.debugName);
      expect(_home(tester).heard, [
        (KeyDownEvent, key),
        (KeyUpEvent, key),
      ], reason: key.debugName);
    }
  });

  testWidgets('keys a keyboard has too leave it a pointer there', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(_Home(onKey: (_, _) => KeyEventResult.ignored)),
    );
    await tester.pumpAndSettle();
    for (final key in [
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.keyA,
      LogicalKeyboardKey.pageUp,
      LogicalKeyboardKey.mediaPlayPause,
      LogicalKeyboardKey.audioVolumeUp,
    ]) {
      await _key(tester, key);
      expect(_steered, Steering.pointer, reason: key.debugName);
    }
  });

  testWidgets(
    'a remote\'s OK in a field turns it and leaves the field as it is',
    (tester) async {
      final text = TextEditingController(text: 'ab');
      addTearDown(text.dispose);
      await tester.pumpWidget(
        _app(TextField(autofocus: true, controller: text)),
      );
      await tester.pumpAndSettle();
      final field = FocusManager.instance.primaryFocus;
      await _key(tester, _ok);
      expect(_steered, Steering.arrows);
      expect(FocusManager.instance.primaryFocus, field);
      expect(text.text, 'ab');
    },
  );
}
