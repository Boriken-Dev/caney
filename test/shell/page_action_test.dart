// PageAction: the page's one action, at the thumb on a phone and in the row of tools of a wide window.
import 'package:caney/shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _label = 'New host';

Future<List<String>> _pump(
  WidgetTester tester, {
  double width = 412,
  bool bar = true,
  ShellNotices? notices,
  TextDirection direction = TextDirection.ltr,
  ShellReach reach = const ShellReach(),
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 800);
  addTearDown(tester.view.reset);
  final done = <String>[];
  final page = PageAction(
    label: _label,
    icon: Icons.add,
    onPressed: () => done.add('new'),
    child: Column(
      children: [
        if (bar)
          TableFilterBar<int>(
            filters: const TableFilters.empty(),
            onChanged: (_) {},
            shown: 30,
            total: 30,
          ),
        Expanded(
          child: ItemTable<int>(
            rows: [for (var i = 0; i < 30; i++) i],
            rowId: (row) => '$row',
            columns: [
              ItemColumn(
                id: 'name',
                label: 'Name',
                cell: (_, row) => Text('host $row'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => ShellReachScope(
        reach: reach,
        child: Directionality(textDirection: direction, child: child!),
      ),
      home: Scaffold(
        body: notices == null
            ? page
            : ShellNoticesScope(
                notices: notices,
                child: Stack(
                  children: [
                    page,
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: NoticeView(notices: notices),
                    ),
                  ],
                ),
              ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return done;
}

Finder get _button => find.widgetWithText(FilledButton, _label);

void main() {
  testWidgets('on a phone it floats at the corner, over no last row', (
    tester,
  ) async {
    final done = await _pump(tester);
    final place = tester.getRect(_button);
    expect(place.right, 412 - 16);
    expect(place.bottom, 800 - 16);
    await tester.tap(_button);
    expect(done, ['new']);
    await tester.drag(find.text('host 3'), const Offset(0, -5000));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.text('host 29')).bottom,
      lessThanOrEqualTo(place.top),
    );
  });

  testWidgets('wide, it is at the end of the row of tools, once', (
    tester,
  ) async {
    final done = await _pump(tester, width: 1200);
    expect(_button, findsOneWidget);
    expect(
      tester.getCenter(_button).dy,
      moreOrLessEquals(
        tester.getCenter(find.text('30 of 30 rows')).dy,
        epsilon: 2,
      ),
    );
    expect(
      tester.getRect(_button).left,
      greaterThan(tester.getRect(find.text('30 of 30 rows')).right),
    );
    await tester.tap(_button);
    expect(done, ['new']);
  });

  testWidgets('a bar that takes another\'s place takes the action too', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1200, 800);
    addTearDown(tester.view.reset);
    Widget page(String tab) => MaterialApp(
      home: Scaffold(
        body: PageAction(
          label: _label,
          icon: Icons.add,
          onPressed: () {},
          child: Column(
            children: [
              TableFilterBar<int>(
                key: ValueKey(tab),
                filters: const TableFilters.empty(),
                onChanged: (_) {},
                shown: 1,
                total: 1,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpWidget(page('one'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(page('two'));
    await tester.pumpAndSettle();
    expect(_button, findsOneWidget);
    expect(tester.getRect(_button).top, lessThan(60));
  });

  testWidgets('wide with no bar, it floats', (tester) async {
    await _pump(tester, width: 1200, bar: false);
    expect(tester.getRect(_button).bottom, 800 - 16);
  });

  testWidgets('by arrows there is no thumb: it is a button of the row', (
    tester,
  ) async {
    final done = await _pump(
      tester,
      reach: const ShellReach(steering: Steering.arrows),
    );
    expect(_button, findsNothing);
    final tool = find.byTooltip(_label);
    expect(tester.getCenter(tool).dy, lessThan(60));
    await tester.tap(tool);
    expect(done, ['new']);
  });

  testWidgets('it is away while the keyboard is up', (tester) async {
    await _pump(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(_button, findsNothing);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(_button, findsOneWidget);
  });

  testWidgets('a notice lifts it', (tester) async {
    final notices = ShellNotices();
    addTearDown(notices.dispose);
    await _pump(tester, notices: notices);
    final rest = tester.getRect(_button);
    notices.show('Saved', duration: ShellNotices.stays);
    await tester.pumpAndSettle();
    final card = tester.getRect(
      find
          .ancestor(of: find.text('Saved'), matching: find.byType(Material))
          .first,
    );
    expect(tester.getRect(_button).bottom, lessThanOrEqualTo(card.top));
    notices.dismiss();
    await tester.pumpAndSettle();
    expect(tester.getRect(_button), rest);
  });

  testWidgets('right to left it is at the other corner', (tester) async {
    await _pump(tester, direction: TextDirection.rtl);
    expect(tester.getRect(_button).left, 16);
  });
}
