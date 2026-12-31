// TableFilters in a page's address: read from its query and written into it, and a list under a ScreenAddress
// that a link and a reload open filtered, with typing written late and in the entry shown.
import 'dart:async';

import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _names = ['state', 'owner'];
const _rows = [
  (name: 'ci build', state: 'failed', owner: 'ana'),
  (name: 'ci docs', state: 'done', owner: 'ana'),
  (name: 'release', state: 'failed', owner: 'bo'),
];
const _facets = [
  TableFacet('state', label: 'State'),
  TableFacet('owner', label: 'Owner'),
];

/// The lines FILTERS.md gives a page.
class _Runs extends ChangeNotifier {
  Uri at = Uri(path: '/runs');
  TableFilters filters = const TableFilters.empty();
  ItemSort? sort;
  Timer? _later;
  bool away = false;

  void open(Uri address) {
    _later?.cancel();
    away = address.path != '/runs';
    if (!away) {
      at = address;
      filters = TableFilters.fromAddress(address, facets: _names);
      sort = TableFilters.sortFrom(address);
    }
    notifyListeners();
  }

  void narrow(TableFilters next) {
    final typing = next.query != filters.query && next.query.isNotEmpty;
    filters = next;
    _later?.cancel();
    _later = Timer(Duration(milliseconds: typing ? 400 : 0), _write);
    notifyListeners();
  }

  void sortBy(String column) {
    sort = (
      column: column,
      ascending: sort?.column != column || !sort!.ascending,
    );
    _later?.cancel();
    _write();
  }

  void _write() {
    at = filters.inAddress(at, facets: _names, sort: sort);
    notifyListeners();
  }

  @override
  void dispose() {
    _later?.cancel();
    super.dispose();
  }
}

void main() {
  group('the query of an address', () {
    test('is read: q, each facet once for a value, and the sort', () {
      final address = Uri.parse(
        '/runs?q=ci+b&state=failed&state=done&from=mail&sort=-age',
      );
      expect(
        TableFilters.fromAddress(address, facets: _names),
        TableFilters(
          query: 'ci b',
          chosen: {
            'state': {'failed', 'done'},
          },
        ),
      );
      expect(TableFilters.sortFrom(address), (column: 'age', ascending: false));
      expect(TableFilters.sortFrom(Uri.parse('/runs?sort=age')), (
        column: 'age',
        ascending: true,
      ));
      expect(TableFilters.sortFrom(Uri.parse('/runs?sort=')), isNull);
      expect(TableFilters.sortFrom(Uri.parse('/runs')), isNull);
    });

    test('is written over what the filters own, and the rest stays', () {
      final address = Uri.parse(
        '/runs?tab=a&tab=b&state=old&owner=old&q=old&sort=old#top',
      );
      final written =
          TableFilters(
            query: ' ci & a=b +#% piña ',
            chosen: {
              'state': {'failed', 'done'},
            },
          ).inAddress(
            address,
            facets: _names,
            sort: (column: 'a', ascending: true),
          );
      expect(written.path, '/runs');
      expect(written.fragment, 'top');
      expect(written.queryParametersAll, {
        'tab': ['a', 'b'],
        'q': ['ci & a=b +#% piña'],
        'state': ['done', 'failed'],
        'sort': ['a'],
      });
      expect(
        TableFilters.fromAddress(written, facets: _names).query,
        'ci & a=b +#% piña',
      );
    });

    test('is left out where nothing holds', () {
      const none = TableFilters.empty();
      expect(
        '${none.inAddress(Uri.parse('/runs?q=a&state=x&sort=a'), facets: _names)}',
        '/runs',
      );
      expect(
        '${none.inAddress(Uri.parse('app://host/runs?q=a#why?'), facets: _names)}',
        'app://host/runs#why?',
      );
      expect('${none.inAddress(Uri.parse('/runs#why?q=a'))}', '/runs#why?q=a');
    });

    test('that is no text names no filter', () {
      final address = Uri.parse('/runs?q=%E9');
      expect(
        TableFilters.fromAddress(address, facets: _names),
        const TableFilters.empty(),
      );
      expect(TableFilters.sortFrom(address), isNull);
      expect(
        '${const TableFilters.empty().withQuery('a').inAddress(address)}',
        '/runs?q=a',
      );
    });
  });

  group('a list under a ScreenAddress', () {
    late TestPageAddress history;
    late _Runs runs;

    Future<void> start(WidgetTester tester, {TestPageAddress? over}) async {
      history = over ?? TestPageAddress('/');
      final model = runs = _Runs()..away = true;
      final address = ScreenAddress(
        information: addressRouteInformationProvider(history),
        follows: true,
        changes: model,
        shown: () => model.away ? Uri(path: '/') : model.at,
        show: model.open,
        home: (context) => Scaffold(
          body: ListenableBuilder(
            listenable: model,
            builder: (context, _) {
              if (model.away) return const Text('start');
              final result = model.filters.apply(
                _rows,
                searchText: (row) => row.name,
                facets: _facets,
                valuesOf: (row, facet) => [
                  facet == 'state' ? row.state : row.owner,
                ],
              );
              return Column(
                children: [
                  TableFilterBar<Object>(
                    filters: model.filters,
                    onChanged: model.narrow,
                    facets: result.facets,
                    shown: result.rows.length,
                    total: result.total,
                  ),
                  for (final row in result.rows) Text('row ${row.name}'),
                ],
              );
            },
          ),
        ),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        address.dispose();
        model.dispose();
      });
      await tester.pumpWidget(MaterialApp.router(routerConfig: address.config));
      await tester.pumpAndSettle();
    }

    Future<void> width(WidgetTester tester, double width) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    testWidgets('is opened filtered by a link and again by a reload', (
      tester,
    ) async {
      await width(tester, 1400);
      await start(
        tester,
        over: TestPageAddress('/runs?q=ci&state=failed&from=mail'),
      );
      expect(find.text('row ci build'), findsOneWidget);
      expect(find.text('row ci docs'), findsNothing);
      expect(find.text('row release'), findsNothing);
      expect(find.text('ci'), findsOneWidget);
      expect(history.routes, ['>/runs?q=ci&state=failed&from=mail']);

      await tester.pumpWidget(const SizedBox());
      await start(tester, over: history);
      expect(find.text('row ci build'), findsOneWidget);
      expect(find.text('row release'), findsNothing);
    });

    testWidgets('has the search written a moment after the last key, a choice '
        'at once, both in the entry shown, and Back leaves it', (tester) async {
      await width(tester, 1400);
      await start(tester);
      runs.open(Uri.parse('/runs?from=mail'));
      await tester.pumpAndSettle();
      expect(history.routes, ['/', '>/runs?from=mail']);

      await tester.enterText(find.byType(TextField).first, 'c');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('row release'), findsNothing);
      expect(history.routes.last, '>/runs?from=mail');
      await tester.enterText(find.byType(TextField).first, 'ci');
      await tester.pump(const Duration(milliseconds: 300));
      expect(history.routes.last, '>/runs?from=mail');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(history.routes, ['/', '>/runs?from=mail&q=ci']);

      runs.narrow(runs.filters.withValues('state', {'done'}));
      await tester.pumpAndSettle();
      expect(history.routes, ['/', '>/runs?from=mail&q=ci&state=done']);
      runs
        ..sortBy('name')
        ..sortBy('name');
      await tester.pumpAndSettle();
      expect(history.routes, [
        '/',
        '>/runs?from=mail&q=ci&state=done&sort=-name',
      ]);

      history.personBack();
      await tester.pumpAndSettle();
      expect(find.text('start'), findsOneWidget);
      history.personForward();
      await tester.pumpAndSettle();
      expect(find.text('row ci docs'), findsOneWidget);
      expect(find.text('row ci build'), findsNothing);
    });

    testWidgets("keeps what was typed where the browser's Back closes a "
        "folded bar's search or dialog", (tester) async {
      await width(tester, 400);
      await start(tester);
      runs.open(Uri.parse('/runs'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'ci');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      history.personBack();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(runs.filters.query, 'ci');
      expect(history.routes, ['/', '>/runs?q=ci']);

      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      runs.narrow(runs.filters.withValues('owner', {'ana'}));
      await tester.pumpAndSettle();
      history.personBack();
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(runs.filters.chosen, {
        'owner': {'ana'},
      });
      expect(history.routes, ['/', '>/runs?q=ci&owner=ana']);

      history.personBack();
      await tester.pumpAndSettle();
      expect(find.text('start'), findsOneWidget);
    });
  });
}
