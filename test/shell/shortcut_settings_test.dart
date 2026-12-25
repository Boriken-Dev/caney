// ShortcutSettings: a shortcut's keys are changed by pressing others, put back, and refused when another shortcut has them.
import 'package:caney/shell.dart';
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
