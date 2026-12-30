import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';

const _all = ['Red star', 'Blue star', 'Red moon', 'Red planet'];
const _facets = [
  TableFacet('color', label: 'Color', multiple: true),
  TableFacet(
    'kind',
    label: 'Kind',
    values: [
      TableFacetValue('star', label: 'Star'),
      TableFacetValue('moon', label: 'Moon'),
    ],
  ),
];

TableFilterResult<String> _apply(TableFilters filters) => filters.apply(
  _all,
  searchText: (row) => row,
  facets: _facets,
  valuesOf: (row, facet) => switch (facet) {
    'color' => [row.split(' ').first, row.split(' ').first],
    'kind' => [row.split(' ').last],
    _ => [],
  },
);

void main() {
  test('filter choices are immutable and round-trip as one address value', () {
    final colors = {'red, azul', '雪 & blue'};
    final filters = TableFilters(
      query: ' x + y ',
      chosen: {'color/色': colors, 'empty': {}},
    );
    colors.clear();
    final address = Uri(queryParameters: {'filters': filters.encode()});
    final read = TableFilters.tryParse(address.queryParameters['filters']!);
    expect(read, filters);
    expect(read!.query, ' x + y ');
    expect(read.activeCount, 3);
    expect(read.chosen.keys, ['color/色']);
    expect(
      read.encode(),
      TableFilters(
        query: read.query,
        chosen: {
          'color/色': {'雪 & blue', 'red, azul'},
        },
      ).encode(),
    );
    expect(TableFilters.tryParse('{"chosen":{"color":[3]}}'), isNull);
    expect(TableFilters.tryParse('not JSON'), isNull);
    expect(TableFilters(query: '  ').activeCount, 0);
  });

  test('search and facets intersect, with counts ignoring their own facet', () {
    final filters = TableFilters(
      query: '  R  ',
      chosen: {
        'color': {'Red', 'Blue'},
        'kind': {'star'},
      },
    );
    final result = _apply(filters);
    expect(result.rows, ['Red star', 'Blue star']);
    expect(result.total, 4);
    expect(
      {for (final v in result.facets.first.values) v.id: v.count},
      {'Red': 1, 'Blue': 1},
    );
    expect(
      {for (final v in result.facets.last.values) v.id: v.count},
      {'star': 2, 'moon': 1, 'planet': 1},
    );
    expect(result.facets.last.values.first.label, 'Star');
    expect(_apply(filters.withValues('kind', {'missing'})).rows, isEmpty);
    expect(_apply(filters.withValues('unknown', {'x'})).rows, isEmpty);
  });

  test('letters with marks are found by the plain ones, and the other way', () {
    expect(
      foldForSearch('CAMIÓN Ñandú Łódź Straße'),
      'camion nandu lodz straße',
    );
    // A mark written after its letter, as some file systems do.
    expect(foldForSearch('camio\u0301n'), 'camion');
    expect(foldForSearch('İstanbul'), 'istanbul');
    const rows = ['Camión rojo', 'Camion azul', 'Piña'];
    List<String> found(String query) =>
        TableFilters(query: query).apply(rows, searchText: (row) => row).rows;
    expect(found('camion'), ['Camión rojo', 'Camion azul']);
    expect(found('CAMIÓN'), ['Camión rojo', 'Camion azul']);
    expect(found('pina'), ['Piña']);
  });
}
