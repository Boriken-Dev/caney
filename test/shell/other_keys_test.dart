// ShortcutSpec.also, keys pressed alone that do what the chord does, and ShortcutSpec.repeats: the table, its bindings and specOf.
import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _pageDown = LogicalKeyboardKey.pageDown;
const _control = LogicalKeyboardKey.controlLeft;
const _shift = LogicalKeyboardKey.shiftLeft;

// A set of keys cannot be a constant, so a spec with `also` is none either.
final _specs = [
  ShortcutSpec(
    id: 'next',
    what: 'Next page',
    keys: 'Mod+Right',
    also: {_pageDown, LogicalKeyboardKey.keyN},
  ),
  const ShortcutSpec(id: 'find', what: 'Find', keys: 'Ctrl+F'),
  ShortcutSpec(
    id: 'guide',
    what: 'The guide',
    also: {LogicalKeyboardKey.guide, LogicalKeyboardKey.channelUp},
  ),
];

/// What went on past the shortcuts to what is around them.
final _around = <String>[];

KeyEventResult _reached(FocusNode _, KeyEvent event) {
  final what = switch (event) {
    KeyDownEvent() => 'down',
    KeyRepeatEvent() => 'repeat',
    _ => 'up',
  };
  _around.add('$what ${event.logicalKey.keyLabel}');
  return KeyEventResult.ignored;
}

/// A browser's simulated keyboard has no remote's keys, so a browser is told these are Android's.
const String? _platform = kIsWeb ? 'android' : null;

/// The test framework has no physical key of its own for some of a remote's keys.
PhysicalKeyboardKey? _physical(LogicalKeyboardKey key) => switch (key) {
  LogicalKeyboardKey.guide => PhysicalKeyboardKey.f24,
  LogicalKeyboardKey.channelUp => PhysicalKeyboardKey.f23,
  LogicalKeyboardKey.channelDown => PhysicalKeyboardKey.f22,
  LogicalKeyboardKey.info => PhysicalKeyboardKey.f21,
  LogicalKeyboardKey.clear => PhysicalKeyboardKey.f20,
  LogicalKeyboardKey.intlBackslash => PhysicalKeyboardKey.intlBackslash,
  LogicalKeyboardKey.intlRo => PhysicalKeyboardKey.intlRo,
  LogicalKeyboardKey.intlYen => PhysicalKeyboardKey.intlYen,
  _ => null,
};

Widget _app(
  Map<ShortcutActivator, VoidCallback> bindings, {
  FocusNode? focusNode,
}) => MaterialApp(
  home: Material(
    child: Focus(
      onKeyEvent: _reached,
      child: CallbackShortcuts(
        bindings: bindings,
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

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  List<LogicalKeyboardKey> held = const [],
}) async {
  for (final modifier in held) {
    await tester.sendKeyDownEvent(modifier, platform: _platform);
  }
  await tester.sendKeyEvent(
    key,
    physicalKey: _physical(key),
    // Of the simulated keyboards, only Fuchsia's has this one.
    platform: key == LogicalKeyboardKey.intlBackslash ? 'fuchsia' : _platform,
  );
  for (final modifier in held) {
    await tester.sendKeyUpEvent(modifier, platform: _platform);
  }
  await tester.pump();
}

Future<void> _hold(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  int repeats = 3,
}) async {
  await tester.sendKeyDownEvent(
    key,
    platform: _platform,
    physicalKey: _physical(key),
  );
  for (var i = 0; i < repeats; i++) {
    await tester.sendKeyRepeatEvent(
      key,
      platform: _platform,
      physicalKey: _physical(key),
    );
  }
  await tester.sendKeyUpEvent(
    key,
    platform: _platform,
    physicalKey: _physical(key),
  );
  await tester.pump();
}

void main() {
  late List<String> ran;
  Map<String, VoidCallback> actions() => {
    for (final id in ['next', 'find', 'guide', 'once']) id: () => ran.add(id),
  };
  setUp(() {
    ran = [];
    _around.clear();
  });

  group('also', () {
    testWidgets('its keys do the same as the chord, pressed alone', (
      tester,
    ) async {
      await tester.pumpWidget(_app(ShortcutTable(_specs).bindings(actions())));
      await _press(tester, _pageDown);
      await _press(tester, LogicalKeyboardKey.keyN);
      await _press(tester, LogicalKeyboardKey.arrowRight, held: [_control]);
      expect(ran, ['next', 'next', 'next']);
      await _press(tester, _pageDown, held: [_control]);
      await _press(tester, _pageDown, held: [_shift]);
      await _press(tester, LogicalKeyboardKey.keyN, held: [_control]);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(ran, hasLength(3));
    });

    test('the person sees and changes only the chord, and also stays', () {
      for (final own in ['Ctrl+N', ShortcutTable.none]) {
        final table = ShortcutTable(_specs, overrides: {'next': own});
        expect(table.rejected, isEmpty);
        expect(table.keys('next'), own == 'Ctrl+N' ? 'Ctrl+N' : '');
        expect(
          table.bindings(actions()).keys,
          anyElement(
            isA<ShortcutActivator>().having(
              (a) => a.triggers,
              'triggers',
              contains(_pageDown),
            ),
          ),
        );
      }
      final table = ShortcutTable(_specs);
      expect(table.keys('next'), 'Ctrl+Right');
      expect(table.activator('next')!.trigger, LogicalKeyboardKey.arrowRight);
    });

    testWidgets('one with also alone is bound, and is in no help', (
      tester,
    ) async {
      final table = ShortcutTable(_specs);
      expect(table.activator('guide'), isNull);
      expect(table.keys('guide'), isEmpty);
      expect(table.help.map((line) => line.what), ['Next page', 'Find']);
      await tester.pumpWidget(_app(table.bindings(actions())));
      await _press(tester, LogicalKeyboardKey.guide);
      await _press(tester, LogicalKeyboardKey.channelUp);
      expect(ran, ['guide', 'guide']);
    });

    test('a set that is empty on this system leaves a shortcut with none', () {
      final table = ShortcutTable(const [
        ShortcutSpec(id: 'guide', what: 'The guide'),
      ]);
      expect(table.keys('guide'), isEmpty);
      expect(table.help, isEmpty);
      expect(table.bindings({'guide': () {}}), isEmpty);
    });

    test('an override of one with also alone names nothing to change', () {
      final table = ShortcutTable(_specs, overrides: const {'guide': 'Ctrl+G'});
      expect(table.rejected, ['guide']);
      expect(table.activator('guide'), isNull);
    });

    test('two shortcuts that claim one key are an assertion', () {
      ShortcutSpec also(String id, LogicalKeyboardKey key) =>
          ShortcutSpec(id: id, what: id, also: {key});
      const plain = ShortcutSpec(id: 'plain', what: 'plain', keys: 'PageDown');
      for (final specs in [
        [also('a', _pageDown), also('b', _pageDown)],
        [plain, also('b', _pageDown)],
        [also('a', _pageDown), plain],
      ]) {
        expect(() => ShortcutTable(specs), throwsAssertionError);
      }
      // A chord with a modifier is other keys, and one's own chord may be in its also.
      expect(
        ShortcutTable([
          const ShortcutSpec(id: 'a', what: 'A', keys: 'Ctrl+PageDown'),
          also('b', _pageDown),
          ShortcutSpec(
            id: 'c',
            what: 'C',
            keys: 'J',
            also: {LogicalKeyboardKey.keyJ},
          ),
        ]).rejected,
        isEmpty,
      );
    });

    test('an override that takes a key of another\'s also is rejected', () {
      final table = ShortcutTable(
        _specs,
        overrides: const {'find': 'PageDown'},
      );
      expect(table.rejected, ['find']);
      expect(table.keys('find'), 'Ctrl+F');
      expect(table.overrides, isEmpty);
      for (final (id, keys) in const [
        ('find', 'Ctrl+PageDown'),
        ('find', 'Shift+N'),
        ('next', 'PageDown'),
      ]) {
        final fine = ShortcutTable(_specs, overrides: {id: keys});
        expect(fine.rejected, isEmpty, reason: '$id: $keys');
      }
    });

    test('takenBy says who has a key of also', () {
      final table = ShortcutTable(_specs);
      expect(table.takenBy('PageDown')?.id, 'next');
      expect(table.takenBy('n')?.id, 'next');
      expect(table.takenBy('PageDown', except: 'next'), isNull);
      expect(table.takenBy('Ctrl+N'), isNull);
    });

    testWidgets(
      'a field keeps the keys it types and edits with, and no others',
      (tester) async {
        final table = ShortcutTable([
          ShortcutSpec(
            id: 'next',
            what: 'Next',
            also: {
              LogicalKeyboardKey.keyN,
              LogicalKeyboardKey.slash,
              LogicalKeyboardKey.space,
              LogicalKeyboardKey.numpad5,
              LogicalKeyboardKey.numpadEnter,
              LogicalKeyboardKey.select,
              LogicalKeyboardKey.contextMenu,
              LogicalKeyboardKey.paste,
              LogicalKeyboardKey.convert,
              LogicalKeyboardKey.clear,
              // They type a character, and are named by their place.
              LogicalKeyboardKey.intlBackslash,
              LogicalKeyboardKey.intlRo,
              LogicalKeyboardKey.intlYen,
              _pageDown,
              LogicalKeyboardKey.end,
            },
          ),
          ShortcutSpec(
            id: 'guide',
            what: 'The guide',
            also: {
              LogicalKeyboardKey.channelUp,
              LogicalKeyboardKey.guide,
              LogicalKeyboardKey.mediaPlayPause,
              LogicalKeyboardKey.f5,
            },
          ),
        ]);
        await tester.pumpWidget(_app(table.bindings(actions())));
        await tester.tap(find.byKey(const Key('field')));
        await tester.pump();
        // A browser's simulated keyboard has no key named by its place.
        for (final key in table.specs.first.also) {
          if (kIsWeb && key.keyLabel.startsWith('Intl ')) continue;
          await _press(tester, key);
        }
        expect(ran, isEmpty);
        for (final key in table.specs.last.also) {
          await _press(tester, key);
        }
        expect(ran, ['guide', 'guide', 'guide', 'guide']);
      },
    );

    testWidgets(
      'leaveTo keeps them for the focused widget, but a reserved one',
      (tester) async {
        final table = ShortcutTable([
          ..._specs,
          ShortcutSpec(
            id: 'once',
            what: 'Out',
            also: {LogicalKeyboardKey.info},
            reserved: true,
          ),
        ]);
        await tester.pumpWidget(
          _app(table.bindings(actions(), leaveTo: (focused) => true)),
        );
        await _press(tester, _pageDown);
        await _press(tester, LogicalKeyboardKey.channelUp);
        await _press(tester, LogicalKeyboardKey.info);
        expect(ran, ['once']);
      },
    );

    testWidgets('specOf knows them', (tester) async {
      final bound = ShortcutTable(_specs).bind(actions());
      final asked = <String?>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Focus(
            autofocus: true,
            onKeyEvent: (_, event) {
              asked.add(bound.specOf(event)?.id);
              return KeyEventResult.handled;
            },
            child: const SizedBox(),
          ),
        ),
      );
      await _press(tester, _pageDown);
      await _press(tester, LogicalKeyboardKey.guide);
      await _press(tester, LogicalKeyboardKey.keyQ);
      expect(asked, ['next', 'next', 'guide', 'guide', null, null]);
    });

    testWidgets('right to left and by a remote they are the same keys', (
      tester,
    ) async {
      final table = ShortcutTable([
        ShortcutSpec(
          id: 'next',
          what: 'Next',
          also: {LogicalKeyboardKey.arrowRight, _pageDown},
        ),
      ]);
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
            child: CallbackShortcuts(
              bindings: table.bindings(actions()),
              child: Column(
                children: [
                  TextButton(
                    autofocus: true,
                    onPressed: () => ran.add('button'),
                    child: const Text('One'),
                  ),
                  TextButton(onPressed: () {}, child: const Text('Two')),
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
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.arrowRight);
      await _press(tester, _pageDown);
      expect(ran, ['next', 'next']);
      // An arrow that no shortcut has still moves the focus.
      final first = FocusManager.instance.primaryFocus;
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(FocusManager.instance.primaryFocus, isNot(first));
    });
  });

  group('repeats', () {
    final specs = [
      ShortcutSpec(
        id: 'once',
        what: 'Once',
        keys: 'J',
        also: {LogicalKeyboardKey.channelDown},
        repeats: false,
      ),
      const ShortcutSpec(id: 'next', what: 'Next', keys: 'K'),
    ];

    testWidgets('by default a held key acts each time', (tester) async {
      await tester.pumpWidget(_app(ShortcutTable(specs).bindings(actions())));
      await _hold(tester, LogicalKeyboardKey.keyK);
      expect(ran, ['next', 'next', 'next', 'next']);
      expect(_around, ['up K']);
    });

    testWidgets('without, it acts once and its repeats go no further', (
      tester,
    ) async {
      await tester.pumpWidget(_app(ShortcutTable(specs).bindings(actions())));
      for (final key in [
        LogicalKeyboardKey.keyJ,
        LogicalKeyboardKey.channelDown,
      ]) {
        ran.clear();
        _around.clear();
        await _hold(tester, key);
        expect(ran, ['once']);
        expect(_around, ['up ${key.keyLabel}']);
        await _hold(tester, key);
        expect(ran, ['once', 'once']);
      }
    });

    testWidgets('so too where the action has the bindings made anew', (
      tester,
    ) async {
      var made = 0;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => _app(
            ShortcutTable(specs).bindings({
              'once': () {
                ran.add('once');
                setState(() => made++);
              },
            }),
          ),
        ),
      );
      await tester.pump();
      await tester.sendKeyDownEvent(
        LogicalKeyboardKey.keyJ,
        platform: _platform,
      );
      await tester.pump();
      await tester.sendKeyRepeatEvent(
        LogicalKeyboardKey.keyJ,
        platform: _platform,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ, platform: _platform);
      expect(ran, ['once']);
      expect(made, 1);
      expect(_around, ['up J']);
    });

    testWidgets('a modifier pressed while it is held changes nothing', (
      tester,
    ) async {
      await tester.pumpWidget(_app(ShortcutTable(specs).bindings(actions())));
      await tester.sendKeyDownEvent(
        LogicalKeyboardKey.keyJ,
        platform: _platform,
      );
      await tester.sendKeyDownEvent(_shift, platform: _platform);
      _around.clear();
      await tester.sendKeyRepeatEvent(
        LogicalKeyboardKey.keyJ,
        platform: _platform,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ, platform: _platform);
      await tester.sendKeyUpEvent(_shift, platform: _platform);
      expect(ran, ['once']);
      expect(_around, ['up J', 'up Shift Left']);
    });

    testWidgets('a press that was a field\'s leaves its repeats alone', (
      tester,
    ) async {
      final outside = FocusNode();
      addTearDown(outside.dispose);
      await tester.pumpWidget(
        _app(ShortcutTable(specs).bindings(actions()), focusNode: outside),
      );
      await tester.tap(find.byKey(const Key('field')));
      await tester.pump();
      await tester.sendKeyDownEvent(
        LogicalKeyboardKey.keyJ,
        platform: _platform,
      );
      outside.requestFocus();
      await tester.pump();
      _around.clear();
      await tester.sendKeyRepeatEvent(
        LogicalKeyboardKey.keyJ,
        platform: _platform,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ, platform: _platform);
      expect(ran, isEmpty);
      expect(_around, ['repeat J', 'up J']);
    });

    testWidgets('a held shortcut cannot switch to another chord on repeat', (
      tester,
    ) async {
      final table = ShortcutTable(const [
        ShortcutSpec(id: 'next', what: 'Next', keys: 'J'),
        ShortcutSpec(id: 'once', what: 'Once', keys: 'Ctrl+J', repeats: false),
      ]);
      await tester.pumpWidget(_app(table.bindings(actions())));
      await tester.sendKeyDownEvent(_control, platform: _platform);
      await tester.sendKeyDownEvent(
        LogicalKeyboardKey.keyJ,
        platform: _platform,
      );
      await tester.sendKeyUpEvent(_control, platform: _platform);
      _around.clear();
      await tester.sendKeyRepeatEvent(
        LogicalKeyboardKey.keyJ,
        platform: _platform,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ, platform: _platform);
      expect(ran, ['once']);
      expect(_around, ['up J']);
    });

    testWidgets('a held key does not press what its action opened', (
      tester,
    ) async {
      late BuildContext at;
      var confirmed = 0;
      final table = ShortcutTable(const [
        ShortcutSpec(id: 'ask', what: 'Ask', keys: 'Enter', repeats: false),
      ]);
      void ask() => showDialog<void>(
        context: at,
        builder: (context) => TextButton(
          autofocus: true,
          onPressed: () => confirmed++,
          child: const Text('Yes'),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              at = context;
              return CallbackShortcuts(
                bindings: table.bindings({'ask': ask}),
                child: const Focus(autofocus: true, child: SizedBox()),
              );
            },
          ),
        ),
      );
      await tester.sendKeyDownEvent(
        LogicalKeyboardKey.enter,
        platform: _platform,
      );
      await tester.pumpAndSettle();
      await tester.sendKeyRepeatEvent(
        LogicalKeyboardKey.enter,
        platform: _platform,
      );
      await tester.sendKeyUpEvent(
        LogicalKeyboardKey.enter,
        platform: _platform,
      );
      expect(find.text('Yes'), findsOneWidget);
      expect(confirmed, 0);
      // The next press is a press like any other.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter, platform: _platform);
      expect(confirmed, 1);
    });

    testWidgets(
      'specOf says it for the press and the key-up, no repeat comes',
      (tester) async {
        final bound = ShortcutTable(specs).bind(actions());
        final asked = <String?>[];
        await tester.pumpWidget(
          MaterialApp(
            home: CallbackShortcuts(
              bindings: bound.bindings,
              child: Focus(
                autofocus: true,
                onKeyEvent: (_, event) {
                  asked.add(bound.specOf(event)?.id);
                  return KeyEventResult.ignored;
                },
                child: const SizedBox(),
              ),
            ),
          ),
        );
        await _hold(tester, LogicalKeyboardKey.keyJ, repeats: 2);
        expect(asked, ['once', 'once']);
        expect(ran, ['once']);
      },
    );
  });
}
