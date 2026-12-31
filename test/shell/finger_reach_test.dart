// A brief head's arrow ends a row that has the room: a finger presses it in 48, and nothing is drawn elsewhere for it.
import 'package:caney/shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Finder get _button => find.ancestor(
  of: find.byWidgetPredicate(
    (it) =>
        it is Icon &&
        (it.icon == Icons.expand_more || it.icon == Icons.expand_less),
  ),
  matching: find.byType(IconButton),
);

Rect _drawn(WidgetTester tester) => tester.getRect(
  find.descendant(of: _button, matching: find.byType(Material)),
);

void main() {
  Future<void> pump(
    WidgetTester tester, {
    TextDirection direction = TextDirection.ltr,
    Widget? menu,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(412, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            Directionality(textDirection: direction, child: child!),
        home: Scaffold(
          body: ListView(
            children: [
              BriefCard(
                id: 'a',
                brief: const ItemBrief(name: 'Borealis', end: '2 h'),
                menu: menu,
                child: const Text('All of it'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Rect ground(WidgetTester tester) => tester.getRect(
    find
        .descendant(of: find.byType(BriefCard), matching: find.byType(Material))
        .first,
  );

  for (final direction in TextDirection.values) {
    testWidgets('by a finger, ${direction.name}', (tester) async {
      await pump(tester, direction: direction);
      final arrow = _drawn(tester);
      final whole = ground(tester);
      final end = tester.getRect(find.text('2 h'));
      final ltr = direction == TextDirection.ltr;
      expect(arrow.size, const Size.square(40));
      expect(ltr ? whole.right - arrow.right : arrow.left - whole.left, 4);
      expect(ltr ? arrow.left - end.right : end.left - arrow.right, 0);
      expect(whole.height, 52);
      expect(tester.getSize(_button), const Size.square(48));
      var open = false;
      for (final away in const [
        Offset(0, -23),
        Offset(0, 23),
        Offset(-23, 0),
        Offset(23, 0),
      ]) {
        await tester.tapAt(arrow.center + away);
        await tester.pump();
        open = !open;
        expect(find.text('All of it'), open ? findsOneWidget : findsNothing);
      }
    });
  }

  testWidgets('as before for a pointer', (tester) async {
    await pump(tester);
    final arrow = _drawn(tester);
    expect(arrow.size, const Size.square(28));
    expect(tester.getSize(_button), const Size.square(28));
    expect(ground(tester).right - arrow.right, 4);
    expect(arrow.left, tester.getRect(find.text('2 h')).right);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('beside a menu they are kept apart', (tester) async {
    await pump(
      tester,
      menu: ToolMenu(
        icon: Icons.more_vert,
        tooltip: 'Actions',
        items: () => const [],
      ),
    );
    expect(tester.getSize(_button), const Size.square(40));
  });
}
