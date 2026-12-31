// TableFilterBar in the room it has: wide where its filters fit on a line, folded where they do not, its tools on
// more lines where one is too few, and nothing lost as it turns from one into the other.
import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _facets = [
  TableFacet(
    'state',
    label: 'State',
    values: [TableFacetValue('Running', count: 2)],
  ),
  TableFacet(
    'operation',
    label: 'Operation',
    values: [TableFacetValue('Night watch', count: 1)],
  ),
  TableFacet('station', label: 'Station'),
  TableFacet('agent', label: 'Agent'),
];

/// A choice in a line, as a page puts beside its bar's filters.
Widget _viewChoice() => ConstrainedBox(
  constraints: const BoxConstraints(maxWidth: 300),
  child: SegmentedChoice<bool>(
    label: 'Show as',
    compact: true,
    options: const [
      SegmentOption(value: false, label: 'Groups'),
      SegmentOption(value: true, label: 'Table'),
    ],
    selected: false,
    onChanged: (_) {},
  ),
);

List<Widget> _buttons(int count) => [
  for (var i = 0; i < count; i++)
    ToolButton(icon: Icons.star, tooltip: 'Tool $i', onPressed: () {}),
];

typedef _Bar = ({
  ValueNotifier<TableFilters> filters,
  ValueNotifier<int> shown,
});

Future<_Bar> _pump(
  WidgetTester tester, {
  required double width,
  double scale = 1,
  String language = 'en',
  List<TableFacet> facets = _facets,
  List<Widget>? tools,
  bool searchable = true,
  bool? folded,
  int filterLines = 1,
  TextDirection direction = TextDirection.ltr,
  TableFilters filters = const TableFilters.empty(),
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 900);
  addTearDown(tester.view.reset);
  final chosen = ValueNotifier(filters);
  addTearDown(chosen.dispose);
  final shown = ValueNotifier(4000);
  addTearDown(shown.dispose);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: Directionality(
          textDirection: direction,
          child: ShellWordsScope(
            words: AppWords(language).shell,
            child: child!,
          ),
        ),
      ),
      home: Scaffold(
        body: ListenableBuilder(
          listenable: Listenable.merge([chosen, shown]),
          builder: (context, _) => Column(
            children: [
              TableFilterBar<String>(
                filters: chosen.value,
                onChanged: (next) => chosen.value = next,
                facets: facets,
                searchable: searchable,
                shown: shown.value,
                total: 4000,
                folded: folded,
                filterLines: filterLines,
                tools: tools ?? [_viewChoice(), ..._buttons(1)],
              ),
              const Text('first row'),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (filters: chosen, shown: shown);
}

Future<void> _resize(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 900);
  await tester.pumpAndSettle();
}

/// Folded, the search is a button and no field.
bool _folded() => find.byType(SearchField).evaluate().isEmpty;

/// The search and every facet's chip are on one line.
void _expectOneLine(WidgetTester tester, List<TableFacet> facets, String why) {
  final line = tester.getCenter(find.byType(SearchField)).dy;
  for (final facet in facets) {
    expect(
      tester.getCenter(find.text(facet.label)).dy,
      moreOrLessEquals(line, epsilon: 4),
      reason: '$why: ${facet.label}',
    );
  }
}

void main() {
  testWidgets('a wide bar\'s tools that do not fit wrap', (tester) async {
    for (final width in [320.0, 599.0, 600.0, 900.0, 1600.0]) {
      for (final scale in [1.0, 2.0]) {
        for (final language in ['en', 'es']) {
          final said = '$width, $scale, $language';
          await _pump(
            tester,
            width: width,
            scale: scale,
            language: language,
            facets: const [],
            searchable: false,
            tools: [_viewChoice(), ..._buttons(14)],
          );
          expect(tester.takeException(), isNull, reason: said);
          for (var i = 0; i < 14; i++) {
            final at = tester.getRect(find.byTooltip('Tool $i'));
            expect(at.left, greaterThanOrEqualTo(0), reason: '$said, $i');
            expect(at.right, lessThanOrEqualTo(width), reason: '$said, $i');
            expect(
              at.bottom,
              lessThanOrEqualTo(tester.getTopLeft(find.text('first row')).dy),
              reason: '$said, $i',
            );
          }
        }
      }
    }
  });

  testWidgets('folds where its filters do not fit on a line', (tester) async {
    for (final scale in [1.0, 2.0]) {
      for (final language in ['en', 'es']) {
        for (final width in [
          320.0,
          599.0,
          600.0,
          700.0,
          960.0,
          1100.0,
          1600.0,
        ]) {
          final said = '$width, $scale, $language';
          await _pump(tester, width: width, scale: scale, language: language);
          expect(tester.takeException(), isNull, reason: said);
          if (!_folded()) _expectOneLine(tester, _facets, said);
          // Under a phone's width it is one row of buttons, fit or not.
          if (width < 600) expect(_folded(), isTrue, reason: said);
          if (width == 700) expect(_folded(), isTrue, reason: said);
          if (width == 1600 && scale == 1) {
            expect(_folded(), isFalse, reason: said);
          }
        }
      }
    }
  });

  testWidgets('with few filters it stays wide', (tester) async {
    await _pump(
      tester,
      width: 800,
      facets: const [TableFacet('state', label: 'State')],
      tools: _buttons(1),
    );
    expect(_folded(), isFalse);
    _expectOneLine(tester, const [TableFacet('state', label: 'State')], '800');
  });

  testWidgets('turns once between 600 and 1600, the same both ways', (
    tester,
  ) async {
    await _pump(tester, width: 600);
    final widths = [for (var w = 600.0; w <= 1600; w += 10) w];
    final up = <bool>[], down = <bool>[];
    for (final width in widths) {
      await _resize(tester, width);
      up.add(_folded());
    }
    for (final width in widths.reversed) {
      await _resize(tester, width);
      down.add(_folded());
    }
    expect(down.reversed.toList(), up);
    final turn = up.indexOf(false);
    expect(turn, greaterThan(0));
    expect(up.sublist(turn), everyElement(isFalse));
  });

  testWidgets('what is chosen, searched or counted turns nothing', (
    tester,
  ) async {
    final bar = await _pump(tester, width: 600);
    // The narrowest wide one.
    var width = 600.0;
    while (_folded()) {
      width += 2;
      await _resize(tester, width);
    }
    for (final (text, width_) in [
      ('at the edge', width),
      ('under', width - 2),
    ]) {
      await _resize(tester, width_);
      final was = _folded();
      bar.filters.value = TableFilters(
        query: 'a long search text',
        chosen: {
          'state': {'Running'},
          'operation': {'Night watch'},
        },
      );
      await tester.pumpAndSettle();
      expect(_folded(), was, reason: '$text, chosen');
      bar.shown.value = 1;
      await tester.pumpAndSettle();
      expect(_folded(), was, reason: '$text, counted');
      bar.filters.value = const TableFilters.empty();
      bar.shown.value = 4000;
      await tester.pumpAndSettle();
    }
  });

  testWidgets('what is being typed stays as it folds and unfolds', (
    tester,
  ) async {
    for (final narrow in [700.0, 412.0]) {
      final bar = await _pump(tester, width: 1600);
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'night');
      TextEditingController text() =>
          tester.widget<EditableText>(find.byType(EditableText)).controller;
      bool typing() => tester
          .widget<EditableText>(find.byType(EditableText))
          .focusNode
          .hasPrimaryFocus;
      text().selection = const TextSelection.collapsed(offset: 2);
      await tester.pumpAndSettle();
      await _resize(tester, narrow);
      expect(find.byTooltip('Close the search'), findsOneWidget);
      expect(text().text, 'night', reason: '$narrow');
      expect(text().selection.baseOffset, 2, reason: '$narrow');
      expect(typing(), isTrue, reason: '$narrow');
      await _resize(tester, 1600);
      expect(find.byTooltip('Close the search'), findsNothing);
      expect(text().text, 'night', reason: '$narrow');
      expect(text().selection.baseOffset, 2, reason: '$narrow');
      expect(typing(), isTrue, reason: '$narrow');
      expect(bar.filters.value.query, 'night');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the dialog of a folded bar stays as it unfolds', (tester) async {
    final bar = await _pump(tester, width: 700);
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    await _resize(tester, 1600);
    expect(find.byType(ShellDialog), findsOneWidget);
    await tester.tap(find.text('State').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Running (2)'));
    await tester.pumpAndSettle();
    expect(bar.filters.value.chosen['state'], {'Running'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('folded and unfolded by the app\'s word', (tester) async {
    await _pump(tester, width: 1600, folded: true);
    expect(_folded(), isTrue);
    expect(find.byTooltip('Filters'), findsOneWidget);
    for (final width in [320.0, 600.0]) {
      for (final scale in [1.0, 2.0]) {
        await _pump(tester, width: width, scale: scale, folded: false);
        expect(_folded(), isFalse, reason: '$width, $scale');
        expect(find.byTooltip('Filters'), findsNothing);
        expect(tester.takeException(), isNull, reason: '$width, $scale');
      }
    }
  });

  testWidgets('with more lines for the filters it folds later', (tester) async {
    await _pump(tester, width: 900, tools: _buttons(1));
    expect(_folded(), isTrue);
    await _pump(tester, width: 900, tools: _buttons(1), filterLines: 2);
    expect(_folded(), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('right to left it starts at the right', (tester) async {
    await _pump(tester, width: 1600, direction: TextDirection.rtl);
    expect(
      tester.getCenter(find.byType(SearchField)).dx,
      greaterThan(tester.getCenter(find.text('State')).dx),
    );
    expect(
      tester.getCenter(find.text('State')).dx,
      greaterThan(tester.getCenter(find.byTooltip('Tool 0')).dx),
    );
    await _resize(tester, 700);
    expect(
      tester.getCenter(find.byTooltip(AppWords('en').shell.search)).dx,
      greaterThan(tester.getCenter(find.byTooltip('Tool 0')).dx),
    );
  });
}
