import 'package:caney/caney.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _all = ['Red star', 'Blue star', 'Red moon', 'Red planet'];

final _column = ItemColumn<String>(
  id: 'name',
  label: 'Name',
  cell: (_, row) => Text(row),
);

void main() {
  testWidgets('remote walks filters and the table, and opens a facet', (
    tester,
  ) async {
    final state = ValueNotifier(const TableFilters.empty());
    addTearDown(state.dispose);
    var row = '';
    // One line of chips, in the test's wide font.
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1400, 600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => ShellReachScope(
          reach: const ShellReach(steering: Steering.arrows),
          child: child!,
        ),
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: state,
            builder: (context, filters, _) {
              final result = filters.apply(
                _all,
                facets: const [
                  TableFacet('color', label: 'Color'),
                  TableFacet('kind', label: 'Kind'),
                ],
                valuesOf: (row, facet) => [
                  facet == 'color' ? row.split(' ').first : row.split(' ').last,
                ],
              );
              return FirstFocus(
                child: Column(
                  children: [
                    TableFilterBar<String>(
                      filters: filters,
                      onChanged: (next) => state.value = next,
                      facets: result.facets,
                      shown: result.rows.length,
                      total: result.total,
                      searchable: false,
                    ),
                    Expanded(
                      child: ItemTable<String>(
                        rows: result.rows,
                        rowId: (row) => row,
                        columns: [_column],
                        onOpen: (value) => row = value,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.select);
    expect(find.byType(ShellDialog), findsOneWidget);
    expect(find.text('star (2)'), findsOneWidget);
    await press(LogicalKeyboardKey.select);
    expect(state.value.chosen['kind'], {'star'});
    // Back closes the values; down from the chip is the table, whose own keys they are there.
    await press(LogicalKeyboardKey.escape);
    expect(find.byType(ShellDialog), findsNothing);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.select);
    expect(row, 'Red star');
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.select);
    expect(row, 'Blue star');
    // And up from its first row is the bar again.
    await press(LogicalKeyboardKey.arrowUp);
    await press(LogicalKeyboardKey.arrowUp);
    expect(
      FocusManager.instance.primaryFocus!.rect.bottom,
      lessThanOrEqualTo(tester.getTopLeft(find.byType(ItemTable<String>)).dy),
    );
  });

  testWidgets(
    'compact host controls say and remove choices and distinguish empty results',
    (tester) async {
      final state = ValueNotifier(
        TableFilters(
          query: 'star',
          chosen: {
            'color': {'Red', 'Blue'},
          },
        ),
      );
      addTearDown(state.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 340,
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: ValueListenableBuilder(
                    valueListenable: state,
                    builder: (context, filters, _) => Column(
                      children: [
                        TableFilterBar<String>(
                          filters: filters,
                          onChanged: (next) => state.value = next,
                          facets: const [
                            TableFacet(
                              'color',
                              label: 'Color',
                              multiple: true,
                              values: [
                                TableFacetValue('Red', count: 2),
                                TableFacetValue('Blue', count: 1),
                              ],
                            ),
                          ],
                          shown: 0,
                          total: filters.activeCount == 0 ? 0 : 8,
                        ),
                        Expanded(
                          child: tableFilterEmpty(
                            filters: filters,
                            total: filters.activeCount == 0 ? 0 : 8,
                            onChanged: (next) => state.value = next,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('0 of 8 rows'), findsOneWidget);
      expect(find.text('No rows match the filters'), findsOneWidget);
      await tester.tap(find.text('Filters (3)'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'star',
      );
      await tester.tap(find.text('Color: Red'));
      await tester.pumpAndSettle();
      expect(state.value.chosen['color'], {'Blue'});
      expect(find.text('Color: Red'), findsNothing);
      await tester.tap(find.text('Clear filters').last);
      await tester.pumpAndSettle();
      expect(state.value, const TableFilters.empty());
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('No rows'), findsOneWidget);
      // With nothing chosen the button says no number.
      expect(find.text('Filters'), findsOneWidget);
    },
  );

  testWidgets(
    'bulk actions only receive shown rows and clearing forgets hidden picks',
    (tester) async {
      final selected = ValueNotifier({'Red star', 'Red moon'});
      addTearDown(selected.dispose);
      List<String>? actedOn;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: selected,
              builder: (context, ids, _) => TableFilterBar<String>(
                filters: TableFilters(query: 'star'),
                onChanged: (_) {},
                facets: const [],
                shown: 2,
                total: 4,
                selection: TableSelection(
                  rows: const ['Red star', 'Blue star'],
                  rowId: (row) => row,
                  selected: ids,
                  onClear: () => selected.value = {},
                  actions: [
                    TableAction('Mark', onPressed: (rows) => actedOn = rows),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('1 selected'), findsOneWidget);
      expect(find.text('1 selected row hidden, left out'), findsOneWidget);
      // In the place of the filters: they cannot be pressed.
      expect(find.byType(SearchField).hitTestable(), findsNothing);
      await tester.tap(find.text('Mark'));
      expect(actedOn, ['Red star']);
      selected.value = {'Red moon'};
      await tester.pumpAndSettle();
      expect(find.byType(SearchField).hitTestable(), findsOneWidget);
      expect(find.text('Mark'), findsNothing);
      expect(find.text('1 selected row hidden, left out'), findsOneWidget);
      await tester.tap(find.text('Clear selection'));
      await tester.pumpAndSettle();
      expect(selected.value, isEmpty);
    },
  );

  testWidgets('ticking a row leaves the rows where they are', (tester) async {
    var selected = <String>{};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                TableFilterBar<String>(
                  filters: const TableFilters.empty(),
                  onChanged: (_) {},
                  facets: const [TableFacet('kind', label: 'Kind')],
                  shown: _all.length,
                  total: _all.length,
                  selection: TableSelection(
                    rows: _all,
                    rowId: (row) => row,
                    selected: selected,
                    onClear: () => setState(() => selected = {}),
                  ),
                ),
                Expanded(
                  child: ItemTable<String>(
                    rows: _all,
                    rowId: (row) => row,
                    columns: [_column],
                    selected: selected,
                    onSelected: (next) => setState(() => selected = next),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final before = tester.getTopLeft(find.text('Blue star'));
    await tester.tap(find.text('Red star'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Blue star')), before);
  });

  test('built-in filter words follow the language and the count', () {
    final spanish = AppWords('es').shell;
    expect(spanish.filtersCount(2), 'Filtros (2)');
    expect(
      spanish.tableHiddenSelection(1),
      '1 fila seleccionada oculta, no se incluye',
    );
    expect(
      spanish.tableHiddenSelection(2),
      '2 filas seleccionadas ocultas, no se incluyen',
    );
  });
}
