// BadgeRow: one line of what fits, "+N" for the rest, which unfolds them.
import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<List<String>> _pump(
  WidgetTester tester, {
  int count = 8,
  double width = 300,
  TextDirection direction = TextDirection.ltr,
}) async {
  final pressed = <String>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: TargetPlatform.linux),
      home: Directionality(
        textDirection: direction,
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: BadgeRow(
                children: [
                  for (var i = 0; i < count; i++)
                    TextButton(
                      onPressed: () => pressed.add('b$i'),
                      style: TextButton.styleFrom(
                        fixedSize: const Size(60, 20),
                        minimumSize: Size.zero,
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.standard,
                      ),
                      child: Text('b$i'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return pressed;
}

int _shown(int count) => [
  for (var i = 0; i < count; i++)
    if (find.text('b$i').hitTestable().evaluate().isNotEmpty) i,
].length;

void main() {
  testWidgets('one line of what fits, and the count of the rest', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);
    final shown = _shown(8);
    expect(shown, inExclusiveRange(1, 8));
    expect(find.text('+${8 - shown}'), findsOneWidget);
    expect(find.byTooltip('Show ${8 - shown} more'), findsOneWidget);
    // What is away is neither seen nor heard.
    expect(find.bySemanticsLabel('b7'), findsNothing);
    expect(tester.getSize(find.byType(BadgeRow)).height, lessThan(48));
    semantics.dispose();
  });

  testWidgets('a press unfolds them all, and folds them again', (tester) async {
    final pressed = await _pump(tester);
    final shown = _shown(8);
    final height = tester.getSize(find.byType(BadgeRow)).height;
    await tester.tap(find.byTooltip('Show ${8 - shown} more'));
    await tester.pumpAndSettle();
    expect(_shown(8), 8);
    expect(tester.getSize(find.byType(BadgeRow)).height, greaterThan(height));
    await tester.tap(find.text('b7'));
    expect(pressed, ['b7']);
    await tester.tap(find.byTooltip('Show fewer'));
    await tester.pumpAndSettle();
    expect(_shown(8), shown);
  });

  testWidgets('where all fit there is no button', (tester) async {
    await _pump(tester, count: 3);
    expect(_shown(3), 3);
    expect(find.textContaining('+').hitTestable(), findsNothing);
  });

  testWidgets('Tab does not go to what is away', (tester) async {
    final pressed = await _pump(tester);
    final shown = _shown(8);
    for (var i = 0; i <= shown + 1; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      if (_shown(8) == 8) break;
    }
    // Each badge shown, then the button for the rest.
    expect(pressed, [for (var i = 0; i < shown; i++) 'b$i']);
    expect(_shown(8), 8);
  });

  testWidgets('it stands on a line with words, by their baseline', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('Tags'),
                Expanded(child: BadgeRow(children: [Text('a'), Text('b')])),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tester.getTopLeft(find.text('a')).dy,
      moreOrLessEquals(tester.getTopLeft(find.text('Tags')).dy, epsilon: 1),
    );
  });

  testWidgets('right to left the first is at the right', (tester) async {
    await _pump(tester, direction: TextDirection.rtl);
    expect(
      tester.getCenter(find.text('b0')).dx,
      greaterThan(tester.getCenter(find.text('b1')).dx),
    );
  });
}
