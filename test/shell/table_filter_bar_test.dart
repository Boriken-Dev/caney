import 'package:caney/caney.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _all = ['Red star', 'Blue star', 'Red moon', 'Red planet'];

final _column = ItemColumn<String>(
  id: 'name',
  label: 'Name',
  cell: (_, row) => Text(row),
);

bool _focused(WidgetTester tester, Finder on) =>
    Focus.of(tester.element(on)).hasPrimaryFocus;

/// The entry of an open facet menu that says [label].
Finder _entry(String label) => find.widgetWithText(TextButton, label);

Future<ValueNotifier<TableFilters>> _pumpBar(
  WidgetTester tester,
  List<TableFacet> facets, {
  TableFilters filters = const TableFilters.empty(),
  FocusNode? searchFocus,
  double width = 800,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 600);
  addTearDown(tester.view.reset);
  final state = ValueNotifier(filters);
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: ValueListenableBuilder(
            valueListenable: state,
            builder: (context, filters, _) => TableFilterBar<String>(
              filters: filters,
              onChanged: (next) => state.value = next,
              facets: facets,
              shown: 2,
              total: 4,
              searchFocus: searchFocus,
            ),
          ),
        ),
      ),
    ),
  );
  return state;
}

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
      expect(find.text('Search: star'), findsOneWidget);
      await tester.tap(find.byTooltip('Filters (2)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Color: Red').last);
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
      expect(find.byTooltip('Filters'), findsOneWidget);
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

  const colors = TableFacet(
    'color',
    label: 'Color',
    multiple: true,
    values: [
      TableFacetValue('Red', count: 3),
      TableFacetValue('Blue', count: 1),
    ],
  );
  const kinds = TableFacet(
    'kind',
    label: 'Kind',
    values: [
      TableFacetValue('Star', count: 2),
      TableFacetValue('Moon', count: 1),
    ],
  );
  // Over a dozen, one of them long.
  final many = TableFacet(
    'town',
    label: 'Town',
    multiple: true,
    values: [
      for (var i = 0; i < 20; i++)
        TableFacetValue(
          'v$i',
          label: i == 1
              ? 'A town with a long name, Ñ'
              : 'Camión ${'$i'.padLeft(2, '0')}',
          count: i,
        ),
    ],
  );

  testWidgets('a wide bar opens a facet under its chip', (tester) async {
    final state = await _pumpBar(tester, const [colors, kinds]);
    await tester.tap(find.text('Color'));
    await tester.pumpAndSettle();
    expect(find.byType(ShellDialog), findsNothing);
    expect(find.byType(SearchField), findsOneWidget, reason: 'the bar\'s own');
    expect(
      tester.getTopLeft(_entry('Red')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Color')).dy),
    );
    // Several may be chosen, so it stays open.
    await tester.tap(_entry('Red'));
    await tester.pumpAndSettle();
    await tester.tap(_entry('Blue'));
    await tester.pumpAndSettle();
    expect(state.value.chosen['color'], {'Red', 'Blue'});
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_entry('Red'), findsNothing);
    expect(_focused(tester, find.text('Color')), isTrue);
    // One choice closes it.
    await tester.tap(find.text('Kind'));
    await tester.pumpAndSettle();
    await tester.tap(_entry('Star'));
    await tester.pumpAndSettle();
    expect(state.value.chosen['kind'], {'Star'});
    expect(_entry('Moon'), findsNothing);
    expect(_focused(tester, find.text('Kind')), isTrue);
  });

  testWidgets('a long facet is narrowed, the chosen first and not moving', (
    tester,
  ) async {
    final state = await _pumpBar(
      tester,
      [many],
      filters: TableFilters(
        chosen: {
          'town': {'v5'},
        },
      ),
    );
    await tester.tap(find.text('Town'));
    await tester.pumpAndSettle();
    final field = find.byType(TextField).last;
    expect(find.byType(TextField), findsNWidgets(2));
    double top(String label) => tester.getTopLeft(_entry(label)).dy;
    expect(top('Camión 05'), lessThan(top('Camión 00')));
    final before = top('Camión 03');
    await tester.tap(_entry('Camión 03'));
    await tester.pumpAndSettle();
    expect(state.value.chosen['town'], {'v5', 'v3'});
    expect(top('Camión 03'), before);
    // The long name is on one line.
    expect(
      tester.getSize(find.text('A town with a long name, Ñ')).height,
      tester.getSize(find.text('Camión 00')).height,
    );
    await tester.enterText(field, 'camion 1');
    await tester.pumpAndSettle();
    expect(_entry('Camión 12'), findsOneWidget);
    expect(_entry('Camión 03'), findsNothing);
    // The arrows along the line are the field's.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(
      tester.widget<TextField>(field).controller!.selection.baseOffset,
      'camion '.length,
    );
    await tester.enterText(field, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Nothing found'), findsOneWidget);
    // Escape empties the field, then closes and goes back to the chip.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_entry('Camión 00'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_entry('Camión 00'), findsNothing);
    expect(_focused(tester, find.text('Town')), isTrue);
    // Opened again, both chosen stand first.
    await tester.tap(find.text('Town'));
    await tester.pumpAndSettle();
    expect(top('Camión 03'), lessThan(top('Camión 05')));
    expect(top('Camión 05'), lessThan(top('Camión 00')));
  });

  testWidgets('a key opens a menu with the focus in it', (tester) async {
    await _pumpBar(tester, [colors, many]);
    Future<void> key(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await key(LogicalKeyboardKey.tab);
    await key(LogicalKeyboardKey.tab);
    await key(LogicalKeyboardKey.enter);
    expect(_focused(tester, find.text('Red')), isTrue);
    await key(LogicalKeyboardKey.arrowDown);
    expect(_focused(tester, find.text('Blue')), isTrue);
    await key(LogicalKeyboardKey.escape);
    expect(_focused(tester, find.text('Color')), isTrue);
    // A long one begins in its search, and a pointer on a row leaves it there.
    await key(LogicalKeyboardKey.tab);
    await key(LogicalKeyboardKey.enter);
    FocusNode search() =>
        tester.widget<EditableText>(find.byType(EditableText).last).focusNode;
    expect(search().hasPrimaryFocus, isTrue);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(_entry('Camión 02')));
    await mouse.moveBy(const Offset(2, 0));
    await tester.pumpAndSettle();
    expect(search().hasPrimaryFocus, isTrue);
    await mouse.removePointer();
    await key(LogicalKeyboardKey.arrowDown);
    expect(_focused(tester, find.text('Camión 00')), isTrue);
    await key(LogicalKeyboardKey.escape);
    expect(_focused(tester, find.text('Town')), isTrue);
  });

  testWidgets('the folded bar\'s dialog narrows a long facet too', (
    tester,
  ) async {
    final state = await _pumpBar(tester, [many], width: 400);
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Town'));
    await tester.pumpAndSettle();
    expect(find.byType(ShellDialog), findsNWidgets(2));
    await tester.enterText(find.byType(TextField).last, 'camion 19');
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsOneWidget);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    expect(state.value.chosen['town'], {'v19'});
    await tester.enterText(find.byType(TextField).last, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Nothing found'), findsOneWidget);
  });

  testWidgets(
    'the app\'s focus node goes to the search, folded to the button',
    (tester) async {
      final node = FocusNode();
      addTearDown(node.dispose);
      await _pumpBar(tester, const [colors], searchFocus: node);
      node.requestFocus();
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).focusNode,
        same(node),
      );
      expect(node.hasPrimaryFocus, isTrue);
      // A bar folded from the start: a field typed in as it folds stays open.
      await tester.pumpWidget(const SizedBox());
      await _pumpBar(tester, const [colors], searchFocus: node, width: 400);
      node.requestFocus();
      await tester.pumpAndSettle();
      expect(_focused(tester, find.byIcon(Icons.search)), isTrue);
    },
  );

  testWidgets('a screen reader hears the count and which facet is chosen', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pumpBar(
      tester,
      const [colors, kinds],
      filters: TableFilters(
        chosen: {
          'color': {'Red'},
        },
      ),
    );
    expect(
      tester.getSemantics(find.text('2 of 4 rows')),
      isSemantics(label: '2 of 4 rows', isLiveRegion: true),
    );
    expect(
      tester.getSemantics(find.text('Color')),
      isSemantics(label: 'Color', isButton: true, isSelected: true),
    );
    expect(
      tester.getSemantics(find.text('Kind')),
      isSemantics(label: 'Kind', isButton: true, isSelected: false),
    );
    semantics.dispose();
  });

  testWidgets('Tab walks the bar in order', (tester) async {
    await _pumpBar(
      tester,
      const [colors, kinds],
      filters: TableFilters(
        query: 'a',
        chosen: {
          'color': {'Red'},
        },
      ),
    );
    Future<void> tab() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }

    await tab();
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText))
          .focusNode
          .hasPrimaryFocus,
      isTrue,
    );
    for (final stop in [
      find.descendant(
        of: find.byTooltip('Clear the search'),
        matching: find.byIcon(Icons.close),
      ),
      find.text('Color'),
      find.text('Kind'),
      find.text('Color: Red'),
      find.text('Clear filters'),
    ]) {
      await tab();
      expect(_focused(tester, stop), isTrue, reason: '$stop');
    }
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
