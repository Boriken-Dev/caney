// ShortcutTable.handler: actions that answer whether a key was theirs, for a `Focus.onKeyEvent`, by the rules of bindings.
import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _control = LogicalKeyboardKey.controlLeft;
const _j = LogicalKeyboardKey.keyJ;

/// A browser's simulated keyboard has no remote's keys, so a browser is told these are Android's.
const String? _platform = kIsWeb ? 'android' : null;

/// The test framework has no physical key of its own for some of a remote's keys.
PhysicalKeyboardKey? _physical(LogicalKeyboardKey key) => switch (key) {
  LogicalKeyboardKey.guide => PhysicalKeyboardKey.f24,
  LogicalKeyboardKey.channelUp => PhysicalKeyboardKey.f23,
  LogicalKeyboardKey.channelDown => PhysicalKeyboardKey.f22,
  LogicalKeyboardKey.info => PhysicalKeyboardKey.f21,
  _ => null,
};

final _specs = [
  ShortcutSpec(
    id: 'next',
    what: 'Next',
    keys: 'J',
    also: {LogicalKeyboardKey.channelUp, LogicalKeyboardKey.convert},
  ),
  const ShortcutSpec(id: 'once', what: 'Once', keys: 'K', repeats: false),
  const ShortcutSpec(id: 'at', what: 'At', keys: 'Ctrl+Alt+Q'),
  const ShortcutSpec(id: 'kept', what: 'Kept', keys: 'F5', reserved: true),
];

void main() {
  late List<String> ran;
  late List<String> around;
  late Set<String> refused;
  setUp(() {
    ran = [];
    around = [];
    refused = {};
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  Map<String, bool Function()> actions() => {
    for (final spec in _specs)
      spec.id: () {
        ran.add(spec.id);
        return !refused.contains(spec.id);
      },
  };

  KeyEventResult reached(FocusNode _, KeyEvent event) {
    final what = switch (event) {
      KeyDownEvent() => 'down',
      KeyRepeatEvent() => 'repeat',
      _ => 'up',
    };
    around.add('$what ${event.logicalKey.keyLabel}');
    return KeyEventResult.ignored;
  }

  Widget app(FocusOnKeyEventCallback handler, {FocusNode? focusNode}) =>
      MaterialApp(
        home: Material(
          child: Focus(
            onKeyEvent: reached,
            child: Focus(
              onKeyEvent: handler,
              child: Column(
                children: [
                  Focus(
                    autofocus: true,
                    focusNode: focusNode,
                    child: const SizedBox(height: 40),
                  ),
                  const TextField(key: Key('field')),
                ],
              ),
            ),
          ),
        ),
      );

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(
      key,
      platform: _platform,
      physicalKey: _physical(key),
    );
    await tester.pump();
  }

  Future<void> intoField(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    around.clear();
  }

  testWidgets('an action that answers true has the key, and no key-up', (
    tester,
  ) async {
    await tester.pumpWidget(app(ShortcutTable(_specs).handler(actions())));
    await press(tester, _j);
    await press(tester, LogicalKeyboardKey.channelUp);
    expect(ran, ['next', 'next']);
    expect(around, ['up J', 'up Channel Up']);
  });

  testWidgets('one that answers false leaves it, and nothing else happens', (
    tester,
  ) async {
    refused = {'next'};
    await tester.pumpWidget(app(ShortcutTable(_specs).handler(actions())));
    await press(tester, _j);
    expect(ran, ['next']);
    expect(around, ['down J', 'up J']);
  });

  testWidgets('a key no action has goes on', (tester) async {
    await tester.pumpWidget(
      app(ShortcutTable(_specs).handler({'once': () => true})),
    );
    await press(tester, _j);
    await press(tester, LogicalKeyboardKey.keyZ);
    expect(around, ['down J', 'up J', 'down Z', 'up Z']);
  });

  testWidgets('a held key acts each time, and without repeats once', (
    tester,
  ) async {
    await tester.pumpWidget(app(ShortcutTable(_specs).handler(actions())));
    for (final (key, acts) in const [
      (_j, ['next', 'next', 'next']),
      (LogicalKeyboardKey.keyK, ['once']),
    ]) {
      ran.clear();
      around.clear();
      await tester.sendKeyDownEvent(key, platform: _platform);
      await tester.sendKeyRepeatEvent(key, platform: _platform);
      await tester.sendKeyRepeatEvent(key, platform: _platform);
      await tester.sendKeyUpEvent(key, platform: _platform);
      expect(ran, acts);
      expect(around, ['up ${key.keyLabel}']);
    }
  });

  testWidgets('the repeats of a press that was refused go on as it did', (
    tester,
  ) async {
    refused = {'next', 'once'};
    await tester.pumpWidget(app(ShortcutTable(_specs).handler(actions())));
    for (final (key, acts) in const [
      (_j, ['next', 'next']),
      (LogicalKeyboardKey.keyK, ['once']),
    ]) {
      ran.clear();
      around.clear();
      await tester.sendKeyDownEvent(key, platform: _platform);
      await tester.sendKeyRepeatEvent(key, platform: _platform);
      await tester.sendKeyUpEvent(key, platform: _platform);
      expect(ran, acts);
      expect(around, [
        'down ${key.keyLabel}',
        'repeat ${key.keyLabel}',
        'up ${key.keyLabel}',
      ]);
    }
  });

  testWidgets('a handler made anew while the key is held still takes them', (
    tester,
  ) async {
    var made = 0;
    final outside = FocusNode();
    addTearDown(outside.dispose);
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => app(
          ShortcutTable(_specs).handler({
            'once': () {
              ran.add('once');
              setState(() => made++);
              return true;
            },
          }),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK, platform: _platform);
    await tester.pump();
    await tester.sendKeyRepeatEvent(
      LogicalKeyboardKey.keyK,
      platform: _platform,
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK, platform: _platform);
    expect(ran, ['once']);
    expect(made, 1);
    expect(around, ['up K']);
  });

  testWidgets('a field keeps what it types, and a chord and Channel Up fire', (
    tester,
  ) async {
    await tester.pumpWidget(app(ShortcutTable(_specs).handler(actions())));
    await intoField(tester);
    await press(tester, _j);
    await press(tester, LogicalKeyboardKey.convert);
    await press(tester, LogicalKeyboardKey.keyK);
    expect(ran, isEmpty);
    await press(tester, LogicalKeyboardKey.channelUp);
    await press(tester, LogicalKeyboardKey.f5);
    expect(ran, ['next', 'kept']);
  });

  testWidgets('a character typed with AltGr is no chord', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await tester.pumpWidget(app(ShortcutTable(_specs).handler(actions())));
    await tester.sendKeyDownEvent(_control, platform: 'windows');
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.altRight,
      platform: 'windows',
    );
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.keyQ,
      platform: 'windows',
      character: '@',
    );
    expect(ran, isEmpty);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyQ, platform: 'windows');
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.altRight,
      platform: 'windows',
    );
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.altLeft,
      platform: 'windows',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ, platform: 'windows');
    expect(ran, ['at']);
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.altLeft,
      platform: 'windows',
    );
    await tester.sendKeyUpEvent(_control, platform: 'windows');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('leaveTo keeps the keys for the focused widget, but a reserved', (
    tester,
  ) async {
    final told = <BuildContext>[];
    await tester.pumpWidget(
      app(
        ShortcutTable(_specs).handler(
          actions(),
          leaveTo: (focused) {
            told.add(focused);
            return true;
          },
        ),
      ),
    );
    await press(tester, _j);
    await press(tester, LogicalKeyboardKey.channelUp);
    await press(tester, LogicalKeyboardKey.f5);
    expect(ran, ['kept']);
    expect(told, isNotEmpty);
  });

  testWidgets(
    'by a remote, right to left and at large text: the first key acts, and a refused arrow moves the focus',
    (tester) async {
      final table = ShortcutTable([
        ShortcutSpec(id: 'up', what: 'Up', also: {LogicalKeyboardKey.arrowUp}),
        ShortcutSpec(
          id: 'down',
          what: 'Down',
          also: {LogicalKeyboardKey.arrowDown},
        ),
      ]);
      final nodes = [FocusNode(), FocusNode()];
      for (final node in nodes) {
        addTearDown(node.dispose);
      }
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: ShellReachScope(
              reach: const ShellReach.television().copyWith(text: 2),
              child: child!,
            ),
          ),
          home: Material(
            child: Focus(
              onKeyEvent: table.handler({
                'up': () {
                  ran.add('up');
                  return false;
                },
                'down': () {
                  ran.add('down');
                  return true;
                },
              }),
              child: Column(
                children: [
                  for (final node in nodes)
                    TextButton(
                      focusNode: node,
                      autofocus: node == nodes.last,
                      onPressed: () {},
                      child: const Text('A button'),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(nodes.last.hasFocus, isTrue);
      await press(tester, LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(ran, ['down', 'up']);
      expect(nodes.first.hasFocus, isTrue);
    },
  );

  // Android, with predictive back off, runs its own Back where the release of the key is nobody's, whoever took the
  // press: a shortcut on the key takes all of it.
  group("Android's Back key", () {
    const back = LogicalKeyboardKey.goBack;
    const physical = PhysicalKeyboardKey.f20;
    ShortcutTable table() => ShortcutTable([
      ShortcutSpec(id: 'back', what: 'Back', also: {back}),
    ]);

    /// What of a held press was handled: its key-down, a repeat and its release.
    Future<List<bool>> held(WidgetTester tester) async {
      final handled = [
        await tester.sendKeyDownEvent(
          back,
          platform: 'android',
          physicalKey: physical,
        ),
        await tester.sendKeyRepeatEvent(
          back,
          platform: 'android',
          physicalKey: physical,
        ),
        await tester.sendKeyUpEvent(
          back,
          platform: 'android',
          physicalKey: physical,
        ),
      ];
      await tester.pump();
      return handled;
    }

    testWidgets(
      'of a handler that takes it is taken whole, and acts once',
      (tester) async {
        var times = 0;
        await tester.pumpWidget(
          app(table().handler({'back': () => ++times > 0})),
        );
        expect(await held(tester), [true, true, true]);
        expect(times, 1);
        expect(await held(tester), [true, true, true]);
        expect(times, 2);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      skip: kIsWeb,
    );

    testWidgets(
      'that an action refuses is left whole to the system',
      (tester) async {
        var times = 0;
        await tester.pumpWidget(
          app(table().handler({'back': () => ++times < 0})),
        );
        expect(await held(tester), [false, false, false]);
        expect(times, 1);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      skip: kIsWeb,
    );

    testWidgets(
      'of a binding is taken whole, and acts once',
      (tester) async {
        var times = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: CallbackShortcuts(
              bindings: table().bindings({'back': () => times++}),
              child: const Focus(autofocus: true, child: SizedBox()),
            ),
          ),
        );
        await tester.pump();
        expect(await held(tester), [true, true, true]);
        expect(times, 1);
        expect(await held(tester), [true, true, true]);
        expect(times, 2);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      skip: kIsWeb,
    );
  });
}
