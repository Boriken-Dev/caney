// ShortcutSettings: a shortcut's keys are changed by pressing others, put back, and refused when another shortcut has them.
import 'package:caney/anywhere_keys.dart';
import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const specs = [
    ShortcutSpec(id: 'palette', what: 'Open the palette', keys: 'Mod+K'),
    ShortcutSpec(id: 'side', what: 'Show the side pane', keys: 'Ctrl+B'),
    ShortcutSpec.note(id: 'note', what: 'A note', shown: 'Mod+V'),
  ];
  late ShortcutTable table;
  late List<String> ran;
  setUp(() {
    table = ShortcutTable(specs);
    ran = [];
  });

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: StatefulBuilder(
          builder: (context, setState) => CallbackShortcuts(
            bindings: table.bindings({
              for (final id in ['palette', 'side']) id: () => ran.add(id),
            }),
            child: ShortcutSettings(
              title: 'Shortcuts',
              table: table,
              onChanged: (overrides) => setState(
                () => table = ShortcutTable(specs, overrides: overrides),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> press(WidgetTester tester, List<LogicalKeyboardKey> keys) async {
    for (final key in keys) {
      await tester.sendKeyDownEvent(key);
    }
    for (final key in keys.reversed) {
      await tester.sendKeyUpEvent(key);
    }
    await tester.pump();
  }

  const control = LogicalKeyboardKey.controlLeft;
  const shift = LogicalKeyboardKey.shiftLeft;

  testWidgets('keys pressed replace the old, and go back by their button', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('A note'), findsNothing);
    await tester.tap(find.text('Ctrl+K'));
    await tester.pump();
    expect(find.text('Press the keys'), findsOneWidget);
    await press(tester, [control, shift, LogicalKeyboardKey.keyP]);
    expect(table.overrides, {'palette': 'Ctrl+Shift+P'});
    expect(find.text('Ctrl+Shift+P'), findsOneWidget);
    expect(ran, isEmpty);
    await press(tester, [control, shift, LogicalKeyboardKey.keyP]);
    expect(ran, ['palette']);

    await tester.tap(find.byTooltip('Back to Ctrl+K'));
    await tester.pump();
    expect(table.overrides, isEmpty);
    expect(find.text('Ctrl+K'), findsOneWidget);
  });

  testWidgets('keys of another shortcut are refused, and it is not run', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Ctrl+K'));
    await tester.pump();
    await press(tester, [control, LogicalKeyboardKey.keyB]);
    expect(ran, isEmpty);
    expect(table.overrides, isEmpty);
    expect(
      find.text('Ctrl+B is “Show the side pane”. Change that one first.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Ctrl+K'));
    await tester.pump();
    await press(tester, [LogicalKeyboardKey.semicolon]);
    expect(find.text('These keys cannot be used.'), findsOneWidget);
    await tester.tap(find.text('Ctrl+K'));
    await tester.pump();
    await press(tester, [control, LogicalKeyboardKey.keyK]);
    expect(table.overrides, isEmpty, reason: 'they are the standard ones');
    expect(find.textContaining('Change that'), findsNothing);
  });

  testWidgets(
    'a key that another has in its also is refused, and it is said whose',
    (tester) async {
      final specs = [
        const ShortcutSpec(
          id: 'palette',
          what: 'Open the palette',
          keys: 'Mod+K',
        ),
        ShortcutSpec(
          id: 'side',
          what: 'Show the side pane',
          keys: 'Ctrl+B',
          also: {LogicalKeyboardKey.pageDown},
        ),
        ShortcutSpec(
          id: 'guide',
          what: 'The guide',
          also: {LogicalKeyboardKey.f9},
        ),
      ];
      var table = ShortcutTable(specs);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(3)),
              child: child!,
            ),
          ),
          home: Material(
            child: StatefulBuilder(
              builder: (context, setState) => SingleChildScrollView(
                child: ShortcutSettings(
                  table: table,
                  onChanged: (overrides) => setState(
                    () => table = ShortcutTable(specs, overrides: overrides),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('The guide'), findsNothing);
      for (final (key, said) in const [
        (
          LogicalKeyboardKey.pageDown,
          'PageDown is always “Show the side pane”.',
        ),
        (LogicalKeyboardKey.f9, 'F9 is always “The guide”.'),
      ]) {
        await tester.tap(find.text('Ctrl+K'));
        await tester.pump();
        await press(tester, [key]);
        expect(table.overrides, isEmpty);
        expect(find.text('$said Choose other keys.'), findsOneWidget);
      }
      // The chord of the same one is another matter: it can be changed there.
      await tester.tap(find.text('Ctrl+K'));
      await tester.pump();
      await press(tester, [control, LogicalKeyboardKey.keyB]);
      expect(
        find.text('Ctrl+B is “Show the side pane”. Change that one first.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    "Android's Back ends the wait, and none of it is left to the system",
    (tester) async {
      await pump(tester);
      await tester.tap(find.text('Ctrl+K'));
      await tester.pump();
      Future<List<bool>> back() async {
        final handled = [
          await tester.sendKeyDownEvent(
            LogicalKeyboardKey.goBack,
            physicalKey: PhysicalKeyboardKey.f20,
          ),
          await tester.sendKeyUpEvent(
            LogicalKeyboardKey.goBack,
            physicalKey: PhysicalKeyboardKey.f20,
          ),
        ];
        await tester.pump();
        return handled;
      }

      expect(await back(), [true, true]);
      expect(find.text('Press the keys'), findsNothing);
      expect(table.overrides, isEmpty);
      expect(await back(), [false, false]);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    skip: kIsWeb,
  );

  testWidgets('Escape and going away change nothing', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Ctrl+K'));
    await tester.pump();
    await press(tester, [LogicalKeyboardKey.escape]);
    expect(find.text('Press the keys'), findsNothing);
    await tester.tap(find.text('Ctrl+K'));
    await tester.pump();
    await press(tester, [LogicalKeyboardKey.tab]);
    await tester.pump();
    expect(find.text('Press the keys'), findsNothing);
    expect(table.overrides, isEmpty);
  });

  testWidgets(
    'one that works in every program has none until it is given some, and says how it stands',
    (tester) async {
      const specs = [
        ShortcutSpec.anywhere(id: 'note', what: 'Take a note'),
        ShortcutSpec.anywhere(id: 'find', what: 'Find', keys: 'Ctrl+Alt+F'),
      ];
      final system = TestAnywhereKeys();
      addTearDown(system.dispose);
      system.answers['Ctrl+Alt+N'] = const AnywhereKey(AnywhereKeyState.taken);
      var table = ShortcutTable(specs);
      final actions = {
        for (final spec in specs) spec.id: () => ran.add(spec.id),
      };
      await AnywhereKeys.follow(table, actions);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: StatefulBuilder(
              builder: (context, setState) => ShortcutSettings(
                table: table,
                onChanged: (overrides) {
                  setState(
                    () => table = ShortcutTable(specs, overrides: overrides),
                  );
                  AnywhereKeys.follow(table, actions);
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('None'));
      await tester.pump();
      await press(tester, [
        control,
        LogicalKeyboardKey.altLeft,
        LogicalKeyboardKey.keyN,
      ]);
      expect(find.text('Ctrl+Alt+N'), findsOneWidget);
      expect(find.text('Another program has these keys.'), findsOneWidget);
      system.change('note', const AnywhereKey(AnywhereKeyState.on));
      await tester.pump();
      expect(find.text('Another program has these keys.'), findsNothing);

      // No window hears keys that the system gives to the app.
      await tester.tap(find.text('Ctrl+Alt+N'));
      await tester.pump();
      system.press('Ctrl+Alt+F');
      await tester.pump();
      expect(ran, isEmpty);
      expect(
        find.text('Ctrl+Alt+F is “Find”. Change that one first.'),
        findsOneWidget,
      );
      system.press('Ctrl+Alt+F');
      expect(ran, ['find']);

      await tester.tap(find.byTooltip('Back to None'));
      await tester.pump();
      expect(table.overrides, isEmpty);
      expect(find.text('None'), findsOneWidget);
      expect(system.asked, ['find']);
    },
  );

  testWidgets(
    'the standard keys of one that works in every program can be taken away',
    (tester) async {
      table = ShortcutTable([
        ...specs,
        const ShortcutSpec.anywhere(
          id: 'find',
          what: 'Find',
          keys: 'Ctrl+Alt+F',
        ),
      ]);
      final system = TestAnywhereKeys();
      addTearDown(system.dispose);
      final kept = <Map<String, String>>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: StatefulBuilder(
              builder: (context, setState) {
                AnywhereKeys.follow(table, {'find': () => ran.add('find')});
                return ShortcutSettings(
                  table: table,
                  onChanged: (overrides) => setState(() {
                    kept.add(overrides);
                    table = ShortcutTable(table.specs, overrides: overrides);
                  }),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(system.asked, ['find']);
      // The app's own shortcuts take nothing from another program.
      expect(find.byTooltip(RegExp('^Take ')), findsOneWidget);
      await tester.tap(find.byTooltip('Take Ctrl+Alt+F away'));
      await tester.pump();
      expect(kept.last, {'find': ShortcutTable.none});
      expect(table.rejected, isEmpty);
      expect(system.asked, isEmpty);
      expect(find.text('None'), findsOneWidget);
      expect(find.byTooltip(RegExp('^Take ')), findsNothing);

      await tester.tap(find.byTooltip('Back to Ctrl+Alt+F'));
      await tester.pump();
      expect(kept.last, isEmpty);
      expect(system.asked, ['find']);
    },
  );

  test('a key is written as chord text reads it', () {
    for (final keys in ['A', '7', 'F12', 'Esc', 'PageUp', 'Left', ',', '`']) {
      final key = ShortcutTable.parse(keys)!.trigger;
      expect(
        ShortcutTable.chordOf(
          KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.keyA,
            logicalKey: key,
            timeStamp: Duration.zero,
          ),
        ),
        keys,
      );
    }
  });
}
