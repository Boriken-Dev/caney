// TableFilterBar as it folds: one row of the count and icons, the search that opens over it, the filters' dialog, the
// sort menu, the app's own tools, and the chips of what holds.
import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _colors = TableFacet(
  'color',
  label: 'Color',
  multiple: true,
  values: [TableFacetValue('Red', count: 2), TableFacetValue('Blue', count: 1)],
);

typedef _Shown = ({
  ValueNotifier<TableFilters> filters,
  List<String> sorted,
  List<String> tools,
});

Future<_Shown> _pump(
  WidgetTester tester, {
  TableFilters filters = const TableFilters.empty(),
  double width = 412,
  FocusNode? searchFocus,
  bool sorts = true,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 800);
  addTearDown(tester.view.reset);
  final state = ValueNotifier(filters);
  addTearDown(state.dispose);
  final sorted = <String>[], tools = <String>[];
  var sort = (column: 'name', ascending: true);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, set) => ValueListenableBuilder(
            valueListenable: state,
            builder: (context, filters, _) => Column(
              children: [
                TableFilterBar<String>(
                  filters: filters,
                  onChanged: (next) => state.value = next,
                  facets: const [_colors],
                  shown: 2,
                  total: 4,
                  searchFocus: searchFocus,
                  sort: sorts ? sort : null,
                  onSort: sorts
                      ? (id) => set(() {
                          sorted.add(id);
                          sort = (
                            column: id,
                            ascending: sort.column != id || !sort.ascending,
                          );
                        })
                      : null,
                  columns: [
                    ItemColumn(
                      id: 'name',
                      label: 'Name',
                      sortable: true,
                      cell: (_, row) => Text(row),
                    ),
                    ItemColumn(
                      id: 'size',
                      label: 'Size',
                      sortable: true,
                      cell: (_, row) => Text(row),
                    ),
                    ItemColumn(
                      id: 'note',
                      label: 'Note',
                      cell: (_, row) => Text(row),
                    ),
                  ],
                  tools: [
                    ToolButton(
                      icon: Icons.refresh,
                      tooltip: 'Refresh',
                      onPressed: () => tools.add('refresh'),
                    ),
                  ],
                ),
                const Text('first row'),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (filters: state, sorted: sorted, tools: tools);
}

double _rowTop(WidgetTester tester) =>
    tester.getTopLeft(find.text('first row')).dy;

void main() {
  testWidgets('one row: the count, then search, filters, sort and the tools', (
    tester,
  ) async {
    final shown = await _pump(tester);
    expect(find.byType(TextField), findsNothing);
    final places = [
      tester.getCenter(find.text('2 of 4 rows')),
      for (final tip in ['Search', 'Filters', 'Sort', 'Refresh'])
        tester.getCenter(find.byTooltip(tip)),
    ];
    expect({for (final each in places) each.dy.round()}, hasLength(1));
    expect([
      for (final each in places) each.dx,
    ], orderedEquals([for (final each in places) each.dx]..sort()));
    expect(_rowTop(tester), lessThanOrEqualTo(48));
    await tester.tap(find.byTooltip('Refresh'));
    expect(shown.tools, ['refresh']);
  });

  testWidgets('the search opens over the row and becomes a chip', (
    tester,
  ) async {
    final shown = await _pump(tester);
    final top = _rowTop(tester);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(_rowTop(tester), top);
    expect(find.text('2 of 4 rows'), findsNothing);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
    await tester.enterText(find.byType(TextField), 'red');
    await tester.pumpAndSettle();
    expect(shown.filters.value.query, 'red');
    // Nothing is said twice while the field is open.
    expect(find.text('Search: red'), findsNothing);
    await tester.tap(find.byTooltip('Close the search'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Search: red'), findsOneWidget);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      'red',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search: red'));
    await tester.pumpAndSettle();
    expect(shown.filters.value.query, '');
    expect(_rowTop(tester), top);
  });

  testWidgets('Escape empties the search, then closes it; Back closes it', (
    tester,
  ) async {
    final shown = await _pump(tester, filters: TableFilters(query: 'red'));
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(shown.filters.value.query, '');
    expect(find.byType(TextField), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    // The keyboard is back on the button that opened it.
    expect(
      Focus.of(tester.element(find.byIcon(Icons.search))).hasPrimaryFocus,
      isTrue,
    );
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('the filters open in a dialog, and what holds is chips', (
    tester,
  ) async {
    final shown = await _pump(tester);
    final top = _rowTop(tester);
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    // The search has its own button.
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Color'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Red (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Blue (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Color: Red'), findsOneWidget);
    expect(find.text('Color: Blue'), findsOneWidget);
    expect(find.byTooltip('Filters (2)'), findsOneWidget);
    expect(_rowTop(tester), greaterThan(top));
    await tester.tap(find.text('Color: Red'));
    await tester.pumpAndSettle();
    expect(shown.filters.value.chosen['color'], {'Blue'});
    expect(find.text('Clear filters'), findsNothing);
    await tester.tap(find.text('Color: Blue'));
    await tester.pumpAndSettle();
    expect(_rowTop(tester), top);
  });

  testWidgets('with two that hold, one press clears all', (tester) async {
    final shown = await _pump(
      tester,
      filters: TableFilters(
        query: 'a',
        chosen: {
          'color': {'Red'},
        },
      ),
    );
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(shown.filters.value, const TableFilters.empty());
  });

  testWidgets('the sort button lists the sortable columns, the sorted marked', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final shown = await _pump(tester);
    await tester.tap(find.byTooltip('Sort'));
    await tester.pumpAndSettle();
    expect(find.text('Note'), findsNothing);
    expect(find.text('Name'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Name, sorted ascending')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
    await tester.tap(find.text('Name'));
    await tester.pumpAndSettle();
    expect(shown.sorted, ['name']);
    await tester.tap(find.byTooltip('Sort'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
    await tester.tap(find.text('Size'));
    await tester.pumpAndSettle();
    expect(shown.sorted, ['name', 'size']);
    semantics.dispose();
  });

  testWidgets('where nothing sorts there is no sort button', (tester) async {
    await _pump(tester, sorts: false);
    expect(find.byTooltip('Sort'), findsNothing);
  });

  testWidgets('the app\'s key brings the focus to the search button', (
    tester,
  ) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await _pump(tester, searchFocus: node);
    node.requestFocus();
    await tester.pumpAndSettle();
    expect(
      Focus.of(tester.element(find.byIcon(Icons.search))).hasPrimaryFocus,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode,
      same(node),
    );
    expect(node.hasPrimaryFocus, isTrue);
  });

  testWidgets('a ticked row moves no row', (tester) async {
    // One line of the selection, in the test's wide font.
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(560, 800);
    addTearDown(tester.view.reset);
    Future<double> under(Set<String> selected) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(visualDensity: VisualDensity.standard),
          home: Scaffold(
            body: Column(
              children: [
                TableFilterBar<String>(
                  filters: const TableFilters.empty(),
                  onChanged: (_) {},
                  shown: 1,
                  total: 1,
                  selection: TableSelection(
                    rows: const ['a'],
                    rowId: (row) => row,
                    selected: selected,
                    onClear: () {},
                    actions: [TableAction('Stop', onPressed: (_) {})],
                  ),
                ),
                const Text('first row'),
              ],
            ),
          ),
        ),
      );
      return _rowTop(tester);
    }

    expect(await under({'a'}), await under({}));
  });

  testWidgets('wide, the bar is as before with the tools at its end', (
    tester,
  ) async {
    final shown = await _pump(tester, width: 900);
    expect(find.byType(SearchField), findsOneWidget);
    expect(find.text('Color'), findsOneWidget);
    expect(find.byTooltip('Sort'), findsNothing);
    expect(
      tester.getCenter(find.byTooltip('Refresh')).dx,
      greaterThan(tester.getCenter(find.text('2 of 4 rows')).dx),
    );
    await tester.tap(find.byTooltip('Refresh'));
    expect(shown.tools, ['refresh']);
  });
}
