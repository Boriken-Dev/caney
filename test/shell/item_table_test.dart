// ItemTable: columns that fit, cards where it is narrow, the keyboard's place that goes with its row, selection, sort headers, unfolded rows
// and what a screen reader hears.
import 'package:caney/shell.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

typedef Run = ({String id, String name, String note, int cost});

List<Run> runs(int count) => [
  for (var i = 0; i < count; i++)
    (id: 'r$i', name: 'Run $i', note: i.isEven ? 'note $i' : '', cost: i * 7),
];

void _nothing() {}

class _Page extends StatefulWidget {
  const _Page({
    super.key,
    this.count = 100,
    this.selects = false,
    this.opens = true,
    this.cardsBelow = 600,
    this.scrolls = true,
    this.below = const {},
    this.columns,
  });

  final int count;
  final bool selects, opens, scrolls;
  final double cardsBelow;
  final Set<String> below;
  final List<ItemColumn<Run>>? columns;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  late List<Run> rows = runs(widget.count);
  Set<String> selected = {};
  String? current;
  ItemSort? sort;
  final opened = <String>[], aside = <String>[], asked = <String>[];
  final pressed = <String>[];

  void change(VoidCallback set) => setState(set);

  @override
  Widget build(BuildContext context) {
    final table = ItemTable<Run>(
      rows: rows,
      rowId: (row) => row.id,
      rowName: (row) => row.name,
      cardsBelow: widget.cardsBelow,
      scrolls: widget.scrolls,
      sort: sort,
      onSort: asked.add,
      onOpen: widget.opens ? (row) => opened.add(row.id) : null,
      onOpenAside: widget.opens ? (row) => aside.add(row.id) : null,
      current: current,
      selected: widget.selects ? selected : null,
      onSelected: widget.selects
          ? (now) => setState(() => selected = now)
          : null,
      below: (_, row) => widget.below.contains(row.id)
          ? SizedBox(height: 90, child: Text('more of ${row.name}'))
          : null,
      empty: const Text('No runs'),
      columns:
          widget.columns ??
          [
            ItemColumn(
              id: 'name',
              label: 'Name',
              sortable: true,
              flex: 2,
              cell: (_, row) => Text(row.name),
            ),
            ItemColumn(
              id: 'note',
              label: 'Note',
              minWidth: 120,
              leaves: 1,
              cell: (_, row) => row.note.isEmpty ? null : Text(row.note),
            ),
            ItemColumn(
              id: 'cost',
              label: 'Cost',
              width: 90,
              atEnd: true,
              leaves: 2,
              cell: (_, row) => Text('${row.cost}'),
            ),
            ItemColumn(
              id: 'do',
              label: 'Actions',
              width: 90,
              actions: true,
              cell: (_, row) => TextButton(
                onPressed: () => pressed.add(row.id),
                child: Text('Stop ${row.id}'),
              ),
            ),
          ],
    );
    return Material(
      child: widget.scrolls ? table : SingleChildScrollView(child: table),
    );
  }
}

/// A cell that keeps its row alive when it scrolls away, as a field with the focus does.
class _Kept extends StatefulWidget {
  const _Kept();

  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return const Text('kept');
  }
}

_PageState _page(WidgetTester tester) => tester.state(find.byType(_Page));

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Whether [text] is drawn whole inside the table's rows.
bool _inView(WidgetTester tester, String text) {
  final found = find.text(text);
  if (found.evaluate().isEmpty) return false;
  final at = tester.getRect(found);
  final list = tester.getRect(find.byType(CustomScrollView));
  return at.top >= list.top && at.bottom <= list.bottom;
}

void main() {
  testWidgets('a row is drawn under its columns and pressed; a button in a '
      'cell is its own', (tester) async {
    setSize(tester, 900);
    await tester.pumpWidget(host(const _Page()));
    expect(tester.takeException(), isNull);
    expect(
      tester.getTopLeft(find.text('Note')).dx,
      moreOrLessEquals(tester.getTopLeft(find.text('note 2')).dx, epsilon: 1),
    );
    expect(
      tester.getTopRight(find.text('Cost')).dx,
      moreOrLessEquals(tester.getTopRight(find.text('21')).dx, epsilon: 1),
    );
    await tester.tap(find.text('Run 3'));
    await tester.tap(find.text('Stop r4'));
    await tester.pumpAndSettle();
    expect(_page(tester).opened, ['r3']);
    expect(_page(tester).pressed, ['r4']);
    expect(find.text('Run 80'), findsNothing, reason: 'built as they scroll');
  });

  for (final (cards, width) in [(false, 900.0), (true, 400.0)]) {
    testWidgets(
      'the row shown beside the table is marked, ${cards ? 'cards' : 'columns'}',
      (tester) async {
        final semantics = tester.ensureSemantics();
        setSize(tester, width);
        await tester.pumpWidget(host(const _Page()));
        Color ground(String name) => tester
            .widget<Material>(
              find
                  .ancestor(
                    of: find.text(name),
                    matching: find.byType(Material),
                  )
                  .first,
            )
            .color!;
        final plain = ground('Run 1');
        expect(ground('Run 2'), plain);
        expect(find.byKey(const ValueKey('current row')), findsNothing);
        _page(tester).change(() => _page(tester).current = 'r1');
        await tester.pumpAndSettle();
        final look = ShellLook.of(tester.element(find.text('Run 1')));
        expect(ground('Run 1'), look.selected);
        expect(ground('Run 2'), plain);
        // Not by the ground alone: a bar at the row's start too.
        final bar = tester.getRect(find.byKey(const ValueKey('current row')));
        expect(bar.width, 3);
        expect(bar.left, lessThan(tester.getRect(find.text('Run 1')).left));
        expect(
          tester.getSemantics(find.bySemanticsLabel('Run 1').first),
          isSemantics(hasSelectedState: true, isSelected: true),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel('Run 2').first),
          isSemantics(hasSelectedState: true, isSelected: false),
        );
        semantics.dispose();
      },
    );
  }

  testWidgets('a row checked and the one shown beside are told apart', (
    tester,
  ) async {
    setSize(tester, 900);
    await tester.pumpWidget(host(const _Page(selects: true)));
    _page(tester).change(() {
      _page(tester)
        ..selected = {'r1'}
        ..current = 'r2';
    });
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.byKey(const ValueKey('current row')));
    expect(bar.top, lessThan(tester.getCenter(find.text('Run 2')).dy));
    expect(bar.bottom, greaterThan(tester.getCenter(find.text('Run 2')).dy));
    final checked = tester
        .widgetList<Checkbox>(find.byType(Checkbox))
        .where((box) => box.value ?? false);
    expect(checked, hasLength(1));
  });

  testWidgets('the middle button and Ctrl open aside', (tester) async {
    setSize(tester, 900);
    await tester.pumpWidget(host(const _Page()));
    await tester.tap(
      find.text('Run 1'),
      buttons: kTertiaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('Run 2'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(_page(tester).aside, ['r1', 'r2']);
    expect(_page(tester).opened, isEmpty);
  });

  testWidgets('the keyboard goes through the rows, in view all the way', (
    tester,
  ) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(host(const _Page(selects: true)));
    await tester.tap(find.text('Run 0'));
    await tester.pumpAndSettle();
    _page(tester).opened.clear();
    for (var i = 1; i <= 30; i++) {
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_inView(tester, 'Run $i'), isTrue, reason: 'row $i');
    }
    await _key(tester, LogicalKeyboardKey.enter);
    await _key(tester, LogicalKeyboardKey.space);
    expect(_page(tester).opened, ['r30']);
    expect(_page(tester).selected, {'r30'});
    await _key(tester, LogicalKeyboardKey.end);
    expect(_inView(tester, 'Run 99'), isTrue);
    await _key(tester, LogicalKeyboardKey.pageUp);
    await _key(tester, LogicalKeyboardKey.enter);
    final up = int.parse(_page(tester).opened.last.substring(1));
    expect(up, inInclusiveRange(80, 97));
    expect(_inView(tester, 'Run $up'), isTrue);
    await _key(tester, LogicalKeyboardKey.home);
    expect(_inView(tester, 'Run 0'), isTrue);
  });

  testWidgets('End and Home reach rows far away of many heights', (
    tester,
  ) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(
      host(_Page(count: 600, below: {for (var i = 0; i < 600; i += 3) 'r$i'})),
    );
    await tester.tap(find.text('Run 1'));
    await _key(tester, LogicalKeyboardKey.end);
    expect(_inView(tester, 'Run 599'), isTrue);
    await _key(tester, LogicalKeyboardKey.home);
    expect(_inView(tester, 'Run 0'), isTrue);
  });

  testWidgets('going far builds the rows there and not those between', (
    tester,
  ) async {
    setSize(tester, 900, 500);
    var built = 0;
    await tester.pumpWidget(
      host(
        _Page(
          count: 10000,
          columns: [
            ItemColumn(
              id: 'a',
              label: 'A',
              cell: (_, row) {
                built++;
                return Text(row.name);
              },
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('Run 1'));
    built = 0;
    await _key(tester, LogicalKeyboardKey.end);
    expect(_inView(tester, 'Run 9999'), isTrue);
    // Nothing below the last row but the end of the list.
    expect(
      tester.getRect(find.text('Run 9999')).bottom,
      greaterThan(tester.getRect(find.byType(CustomScrollView)).bottom - 30),
    );
    for (var i = 1; i <= 30; i++) {
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_inView(tester, 'Run ${9999 - i}'), isTrue);
    }
    await _key(tester, LogicalKeyboardKey.home);
    expect(_inView(tester, 'Run 0'), isTrue);
    expect(built, lessThan(2500));

    // Far down, the rows become few: they are drawn from the top, with none left out.
    await _key(tester, LogicalKeyboardKey.end);
    _page(tester).change(() => _page(tester).rows = runs(4));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      expect(_inView(tester, 'Run $i'), isTrue);
    }
    expect(
      tester.getRect(find.text('Run 0')).top,
      lessThan(tester.getRect(find.byType(CustomScrollView)).top + 40),
    );
  });

  testWidgets('from far down, the wheel goes up to the first row', (
    tester,
  ) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(host(const _Page(count: 80)));
    await tester.tap(find.text('Run 1'));
    await _key(tester, LogicalKeyboardKey.end);
    for (var i = 0; i < 30; i++) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
      await tester.pumpAndSettle();
    }
    expect(_inView(tester, 'Run 0'), isTrue);
    expect(
      tester.getRect(find.text('Run 0')).top,
      lessThan(tester.getRect(find.byType(CustomScrollView)).top + 40),
    );
  });

  testWidgets('Home reaches a first row that was kept alive', (tester) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(
      host(
        _Page(
          columns: [
            ItemColumn(
              id: 'a',
              label: 'A',
              cell: (_, row) => row.id == 'r0' ? const _Kept() : Text(row.name),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('Run 1'));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.text('kept'), findsNothing);
    expect(find.text('kept', skipOffstage: false), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.home);
    expect(tester.takeException(), isNull);
    expect(_inView(tester, 'kept'), isTrue);
  });

  testWidgets('the place is the row, not its number: a new row, another '
      'order, a row gone', (tester) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(host(const _Page()));
    await tester.tap(find.text('Run 2'));
    final page = _page(tester)..opened.clear();
    page.change(
      () => page.rows = [
        (id: 'new', name: 'New', note: '', cost: 0),
        ...runs(100),
      ],
    );
    await tester.pumpAndSettle();
    await _key(tester, LogicalKeyboardKey.enter);
    page.change(() => page.rows = runs(8).reversed.toList());
    await tester.pumpAndSettle();
    await _key(tester, LogicalKeyboardKey.enter);
    expect(page.opened, ['r2', 'r2']);
    // Gone: the row that has its place now.
    page.change(
      () => page.rows = [
        for (final each in page.rows)
          if (each.id != 'r2') each,
      ],
    );
    await tester.pumpAndSettle();
    await _key(tester, LogicalKeyboardKey.enter);
    expect(page.opened.last, 'r1');
    page.change(() => page.rows = []);
    await tester.pumpAndSettle();
    expect(find.text('No runs'), findsOneWidget);
  });

  testWidgets('a key for a control in a cell does not reach the row', (
    tester,
  ) async {
    setSize(tester, 900);
    await tester.pumpWidget(host(const _Page()));
    Focus.of(tester.element(find.text('Stop r1'))).requestFocus();
    await tester.pump();
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_page(tester).pressed, ['r1']);
    expect(_page(tester).opened, isEmpty);
  });

  testWidgets('Tab stops once at the rows, then at the controls of the row the '
      'keyboard is at, and goes on', (tester) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(
      host(
        const Material(
          child: Column(
            children: [
              Expanded(child: _Page(selects: true)),
              TextButton(onPressed: _nothing, child: Text('After')),
            ],
          ),
        ),
      ),
    );
    bool at(String text) =>
        Focus.of(tester.element(find.text(text))).hasPrimaryFocus;
    Future<int> tabsTo(String text) async {
      for (var tabs = 1; tabs < 20; tabs++) {
        await _key(tester, LogicalKeyboardKey.tab);
        if (find.text(text).evaluate().isNotEmpty && at(text)) return tabs;
      }
      return -1;
    }

    // Select all, the header that sorts, the rows, then the first row's button.
    expect(await tabsTo('Stop r0'), 4);
    expect(await tabsTo('After'), 1);
    // A press on a control of another row takes the keyboard's place there.
    Focus.of(tester.element(find.text('Stop r3'))).requestFocus();
    await tester.pumpAndSettle();
    expect(await tabsTo('After'), 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await _key(tester, LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(at('Stop r3'), isTrue);
  });

  testWidgets('Tab into rows that were scrolled is at one in view, and brings '
      'the place in when there is one', (tester) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(host(const _Page()));
    Future<void> wheel(double by) async {
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(find.byType(CustomScrollView)),
          scrollDelta: Offset(0, by),
        ),
      );
      await tester.pumpAndSettle();
    }

    final page = _page(tester);
    await wheel(1500);
    await _key(tester, LogicalKeyboardKey.tab);
    await _key(tester, LogicalKeyboardKey.tab);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(page.opened, hasLength(1));
    final first = page.opened.single;
    expect(first, isNot('r0'));
    expect(_inView(tester, 'Run ${first.substring(1)}'), isTrue);

    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pumpAndSettle();
    await wheel(-5000);
    expect(_inView(tester, 'Run 0'), isTrue);
    await _key(tester, LogicalKeyboardKey.tab);
    await _key(tester, LogicalKeyboardKey.tab);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(page.opened, [first, first]);
    expect(_inView(tester, 'Run ${first.substring(1)}'), isTrue);
  });

  testWidgets('selecting: one, all shown, and those not shown stay', (
    tester,
  ) async {
    for (final width in [900.0, 400.0]) {
      setSize(tester, width);
      await tester.pumpWidget(
        host(_Page(key: UniqueKey(), count: 3, selects: true)),
      );
      final page = _page(tester)..change(() {});
      page.change(() => page.selected = {'hidden'});
      await tester.pumpAndSettle();
      final boxes = find.byType(Checkbox);
      bool? all() => tester.widget<Checkbox>(boxes.first).value;
      expect(all(), isFalse);
      await tester.tap(boxes.at(1));
      await tester.pumpAndSettle();
      expect(page.selected, {'hidden', 'r0'});
      expect(all(), isNull);
      await tester.tap(boxes.first);
      await tester.pumpAndSettle();
      expect((page.selected.length, all()), (4, true));
      await tester.tap(boxes.first);
      await tester.pumpAndSettle();
      expect(page.selected, {'hidden'});
      expect(all(), isFalse);
      expect(page.opened, isEmpty);
    }
  });

  testWidgets('a header asks for a sort by its column, and says the sort', (
    tester,
  ) async {
    setSize(tester, 900);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(const _Page()));
    await tester.tap(find.text('Name'));
    await tester.tap(find.text('Cost'), warnIfMissed: false);
    final page = _page(tester);
    expect(page.asked, ['name']);
    page.change(() => page.sort = (column: 'name', ascending: false));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Name, sorted descending')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });

  testWidgets('columns leave in their order, none overflows at any width', (
    tester,
  ) async {
    final left = <String>[];
    for (var width = 900.0; width >= 40; width -= 20) {
      setSize(tester, width);
      await tester.pumpWidget(
        host(
          _Page(
            cardsBelow: 0,
            columns: [
              for (final (id, leaves) in [('A', null), ('B', 2), ('C', 1)])
                ItemColumn(
                  id: id,
                  label: 'Column $id',
                  minWidth: 150,
                  leaves: leaves,
                  cell: (_, row) => Text('$id ${row.name}'),
                ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'at $width');
      for (final id in ['A', 'B', 'C']) {
        if (!left.contains(id) && find.text('Column $id').evaluate().isEmpty) {
          left.add(id);
        }
      }
    }
    expect(left, ['C', 'B']);
  });

  testWidgets(
    'cards: labels, an empty field without one, actions beside the first, and '
    'the row pressed',
    (tester) async {
      setSize(tester, 400);
      await tester.pumpWidget(host(const _Page(count: 2)));
      expect(tester.takeException(), isNull);
      expect(find.text('Note'), findsOneWidget);
      expect(find.text('Cost'), findsNWidgets(2));
      expect(find.text('Actions'), findsNothing);
      expect(
        tester.getBottomLeft(find.text('Stop r0')).dy,
        lessThan(tester.getTopLeft(find.text('Cost').first).dy),
      );
      await tester.tap(find.text('Run 1'));
      expect(_page(tester).opened, ['r1']);
    },
  );

  testWidgets('a row grows with its cells and what is unfolded under it', (
    tester,
  ) async {
    setSize(tester, 900);
    await tester.pumpWidget(
      host(
        _Page(
          count: 3,
          below: const {'r0'},
          columns: [
            ItemColumn(
              id: 'a',
              label: 'A',
              cell: (_, row) => SizedBox(
                height: row.id == 'r1' ? 120 : 20,
                child: Text(row.id),
              ),
            ),
          ],
        ),
      ),
    );
    expect(find.text('more of Run 0'), findsOneWidget);
    final first = tester.getCenter(find.text('r0')).dy;
    final third = tester.getCenter(find.text('r2')).dy;
    expect(third - first, greaterThan(90 + 120));
  });

  testWidgets('one that does not scroll by itself lies in the page', (
    tester,
  ) async {
    setSize(tester, 900, 400);
    await tester.pumpWidget(host(const _Page(count: 30, scrolls: false)));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Run 0'));
    for (var i = 0; i < 29; i++) {
      await _key(tester, LogicalKeyboardKey.arrowDown);
    }
    final at = tester.getRect(find.text('Run 29'));
    expect(at.bottom, lessThanOrEqualTo(400));
  });

  testWidgets('one with nothing to do takes no focus', (tester) async {
    setSize(tester, 900);
    await tester.pumpWidget(
      host(
        _Page(
          opens: false,
          columns: [
            ItemColumn(id: 'a', label: 'A', cell: (_, row) => Text(row.id)),
          ],
        ),
      ),
    );
    await _key(tester, LogicalKeyboardKey.tab);
    expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('table rows'));
  });

  testWidgets('a cell that reads something beside its row is drawn with it', (
    tester,
  ) async {
    setSize(tester, 900);
    var unit = 'EUR';
    Widget page() => host(
      Material(
        child: ItemTable<String>(
          rows: const ['a'],
          rowId: (row) => row,
          columns: [
            ItemColumn(
              id: 'x',
              label: 'X',
              cell: (_, row) => Text('$row $unit'),
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(page());
    unit = 'USD';
    await tester.pumpWidget(page());
    expect(find.text('a USD'), findsOneWidget);
  });

  for (final width in [900.0, 400.0]) {
    testWidgets(
      'moving builds the row left and the row reached, and a build of the table asks every cell in view, at $width',
      (tester) async {
        setSize(tester, width);
        final asked = <String>{};
        final columns = [
          ItemColumn<String>(
            id: 'x',
            label: 'X',
            cell: (_, row) {
              asked.add(row);
              return Text(row);
            },
          ),
        ];
        final rows = [for (var i = 0; i < 100; i++) 'r$i'];
        Widget page() => host(
          Material(
            child: ItemTable<String>(
              rows: rows,
              rowId: (row) => row,
              columns: columns,
              onOpen: (_) {},
              onOpenAside: (_) {},
            ),
          ),
        );
        Future<Set<String>> after(Future<void> Function() what) async {
          asked.clear();
          await what();
          await tester.pumpAndSettle();
          return {...asked};
        }

        await tester.pumpWidget(page());
        expect(await after(() => _key(tester, LogicalKeyboardKey.tab)), {'r0'});
        expect(await after(() => _key(tester, LogicalKeyboardKey.arrowDown)), {
          'r0',
          'r1',
        });
        expect(await after(() => _key(tester, LogicalKeyboardKey.arrowDown)), {
          'r1',
          'r2',
        });
        expect(await after(() => _key(tester, LogicalKeyboardKey.arrowUp)), {
          'r2',
          'r1',
        });
        expect(await after(() => tester.tap(find.text('r4'))), {'r1', 'r4'});
        expect(
          await after(
            () => tester.tap(find.text('r5'), buttons: kMiddleMouseButton),
          ),
          {'r4', 'r5'},
        );
        expect(
          await after(
            () async => FocusManager.instance.primaryFocus!.unfocus(),
          ),
          {'r5'},
        );
        final all = await after(() => tester.pumpWidget(page()));
        expect(all, containsAll(['r0', 'r1', 'r2', 'r3', 'r4', 'r5']));
      },
    );

    testWidgets('a screen reader hears each cell with its column, the row and '
        'where the keyboard is, at $width', (tester) async {
      setSize(tester, width);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(const _Page(count: 3, selects: true)));
      expect(find.bySemanticsLabel(RegExp(r'^Cost\s+7$')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^Name\s+Run 1$')), findsOneWidget);
      expect(find.bySemanticsLabel('Select Run 1'), findsOneWidget);
      expect(find.bySemanticsLabel('Select all shown'), findsOneWidget);
      final row = find.bySemanticsLabel('Run 1');
      expect(
        tester.getSemantics(row),
        isSemantics(isFocusable: true, isFocused: false, hasTapAction: true),
      );
      await tester.tap(find.text('Run 1'));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(row), isSemantics(isFocused: true));
      handle.dispose();
    });
  }

  testWidgets('right to left, and text twice as large', (tester) async {
    for (final width in [900.0, 360.0]) {
      setSize(tester, width);
      await tester.pumpWidget(
        host(
          _Page(key: UniqueKey(), selects: true),
          textScale: 2,
          direction: TextDirection.rtl,
        ),
      );
      expect(tester.takeException(), isNull);
    }
    setSize(tester, 900);
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.text('Name')).dx,
      greaterThan(tester.getCenter(find.text('Cost')).dx),
    );
  });

  testWidgets('the last rows stay at the bottom while the window grows', (
    tester,
  ) async {
    setSize(tester, 900, 400);
    tester.view.display.size = const Size(1200, 1200);
    tester.view.display.devicePixelRatio = 1;
    addTearDown(tester.view.display.reset);
    await tester.pumpWidget(host(const _Page(count: 500)));
    await tester.tap(find.text('Run 1'));
    await _key(tester, LogicalKeyboardKey.end);
    for (var height = 450.0; height <= 1200; height += 50) {
      setSize(tester, 900, height);
      await tester.pump();
      expect(
        tester.getRect(find.text('Run 499')).bottom,
        inInclusiveRange(height - 45, height),
        reason: '$height',
      );
    }
  });

  testWidgets('with onOpenAside alone, a press with Ctrl opens aside and one '
      'without does nothing', (tester) async {
    setSize(tester, 900, 500);
    final aside = <String>[];
    await tester.pumpWidget(
      host(
        Material(
          child: ItemTable<Run>(
            rows: runs(3),
            rowId: (row) => row.id,
            onOpenAside: (row) => aside.add(row.id),
            columns: [
              ItemColumn(id: 'a', label: 'A', cell: (_, row) => Text(row.name)),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('Run 1'));
    expect(aside, isEmpty);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('Run 2'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(aside, ['r2']);
  });
}
