// What the plots count with: round values for labels, scales with no width, the window on an axis, the least and greatest of a run,
// and the shape of a curve of many points.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:caney/src/plots/plot_axis.dart';
import 'package:caney/src/plots/plot_window.dart';
import 'package:caney/src/plots/series_shape.dart';
import 'package:flutter_test/flutter_test.dart';

import 'plots_support.dart';

SeriesShape _shape(
  SeriesSummary summary, {
  PlotWindow window = const PlotWindow(),
  double width = 800,
  bool mirrored = false,
  double? base,
}) {
  final values = summary.values;
  final count = values is BandSamples ? values.low.length : values.length;
  return SeriesShape(
    summary,
    SeriesBins(count, window, width),
    mirrored: mirrored,
    y: (value) => (100 - value * 100).clamp(-1000.0, 1000.0),
    base: base,
  );
}

void main() {
  group('labels', () {
    test('are at round values, written as such', () {
      expect(niceValues(0, 1, 5), [0, 0.2, 0.4, 0.6, 0.8, 1]);
      expect(niceValues(0, 100, 4), [0, 50, 100]);
      expect(niceValues(-30, 12, 5), [-30, -20, -10, 0, 10]);
      expect(niceValues(12, -30, 5), [-30, -20, -10, 0, 10]);
      expect(niceValues(0.1, 0.7, 6), [
        0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, //
      ]);
      expect(niceValues(0, 4, 100, least: 1), [0, 1, 2, 3, 4]);
    });

    test('of any ends are few and finite', () {
      for (final (a, b) in [
        (0.0, 0.0),
        (5.0, 5.0),
        (double.nan, 1.0),
        (0.0, double.infinity),
        (-double.maxFinite, double.maxFinite),
        (0.0, 5e-324),
        (1e16, 1e16 + 2),
      ]) {
        final values = niceValues(a, b, 6);
        expect(values.length, lessThanOrEqualTo(7), reason: '$a $b');
        expect(values.every((each) => each.isFinite), isTrue);
      }
      expect(niceValues(0, 1, 0), isEmpty);
    });

    test('a scale goes evenly between its ends, either way', () {
      const axis = PlotAxis(first: 10, last: 2, format: whole);
      final scale = PlotScale.of(axis, 5);
      expect(scale.at(0.25), 8);
      expect(scale.fraction(8), 0.25);
      expect(scale.clamp(40), 10);
      expect(scale.clamp(-40), 2);
      expect(PlotScale.of(const PlotAxis(format: whole), 5).last, 4);
      expect(PlotScale.of(const PlotAxis(format: whole), 0).last, 0);
      const flat = PlotAxis(first: 3, last: 3, format: whole);
      expect(PlotScale.of(flat, 5).fraction(3), 0.5);
      const huge = PlotAxis(
        first: -double.maxFinite,
        last: double.maxFinite,
        format: whole,
      );
      expect(PlotScale.of(huge, 5).fraction(0), 0.5);
      const none = PlotAxis(
        first: double.nan,
        last: double.infinity,
        format: whole,
      );
      expect(PlotScale.of(none, 3).last, 2);
    });
  });

  test('a window pans with its span the same and zooms about a place', () {
    const all = PlotWindow();
    expect(all.canPan(0.1), isFalse);
    final near = all.zoomed(4, 0.5, 0.01);
    expect((near.from, near.span), (0.375, 0.25));
    expect(near.toWhole(0.5), 0.5);
    var panned = near;
    for (var i = 0; i < 50; i++) {
      panned = panned.panned(0.0173);
      expect(panned.span, near.span);
    }
    expect(panned.from, 0.75);
    expect(panned.canPan(0.1), isFalse);
    expect(panned.canPan(-0.1), isTrue);
    expect(near.zoomed(1e9, 0.5, 0.01).span, 0.01);
    expect(near.zoomed(1e-9, 0.2, 0.01), all);
    expect(near.zoomed(double.nan, 0.2, 0.01), near);
    expect(near.showing(0.4, 0.5), near);
    expect(near.showing(0.1, 0.2).from, closeTo(0.1, 1e-12));
    expect(near.showing(0.8, 0.9).from, closeTo(0.65, 1e-12));
  });

  test('the least and the greatest of any run are those of its points', () {
    final random = math.Random(7);
    final values = Float64List(3000);
    for (var i = 0; i < values.length; i++) {
      values[i] = switch (random.nextInt(40)) {
        0 => double.infinity,
        1 => double.negativeInfinity,
        < 12 => double.nan,
        _ => random.nextDouble() * 200 - 100,
      };
    }
    values.fillRange(900, 1300, double.nan);
    final summary = SeriesSummary(values);
    for (var turn = 0; turn < 3000; turn++) {
      final a = random.nextInt(3040) - 20, b = random.nextInt(3040) - 20;
      final from = math.min(a, b), to = math.max(a, b);
      final run = values
          .sublist(math.max(0, from).clamp(0, 3000), to.clamp(0, 3000))
          .where((each) => !each.isNaN);
      final found = summary.between(from, to);
      if (run.isEmpty) {
        expect(found, isNull);
      } else {
        expect(found, (low: run.reduce(math.min), high: run.reduce(math.max)));
      }
    }
    final finite = values.where((each) => each.isFinite);
    expect(summary.finite, (
      least: finite.reduce(math.min),
      greatest: finite.reduce(math.max),
    ));
    expect(SeriesSummary(const []).finite, isNull);
    expect(SeriesSummary(const []).between(0, 9), isNull);
  });

  group('of a million points', () {
    final data = Float32List(1000000);
    data[654321] = 1;
    data[123] = -1;

    test('one that is alone in its height is drawn', () {
      final summary = SeriesSummary(data);
      final bounds = _shape(summary).line.getBounds();
      expect(bounds.top, 0);
      expect(bounds.bottom, 200);
      // At any scale, whichever pixel it falls on.
      for (var near = 1.0; near < 5000; near *= 1.7) {
        final window = const PlotWindow().zoomed(near, 0.654321, 1e-6);
        expect(
          _shape(summary, window: window).line.getBounds().top,
          0,
          reason: '$near times',
        );
      }
    });

    test('a frame reads those at the edges of its bins alone', () {
      final list = CountingList(data);
      final summary = SeriesSummary(list);
      expect(list.reads, 1000000);
      var window = const PlotWindow().zoomed(3, 0.5, 1e-6);
      for (var i = 0; i < 20; i++) {
        list.reads = 0;
        _shape(summary, window: window);
        // Two blocks of 16 a pixel at the most, and what is in view is 333,333 points.
        expect(list.reads, lessThan(802 * 32));
        window = window.panned(0.001);
      }
    });

    test('a pan leaves every bin with the points it had', () {
      final window = const PlotWindow().zoomed(3, 0.5, 1e-6);
      final moved = window.panned(0.37 * window.span / 800);
      final a = SeriesBins(data.length, window, 800);
      final b = SeriesBins(data.length, moved, 800);
      for (var x = 1; x < 799; x++) {
        final place = window.toWhole((x + 0.5) / 800);
        expect(b.at(place), a.at(place));
      }
    });
  });

  test('a missing point parts the line, and one by itself is a dot', () {
    const none = double.nan;
    final summary = SeriesSummary(const [none, .5, .6, none, .2, none, .1, .3]);
    final shape = _shape(summary, width: 700, base: 100);
    expect(shape.line.computeMetrics().length, 2);
    expect(shape.alone, [const Offset(400, 80)]);
    expect(shape.area.contains(const Offset(150, 90)), isTrue);
    expect(shape.area.contains(const Offset(350, 95)), isFalse);
    final mirrored = _shape(summary, width: 700, mirrored: true);
    expect(mirrored.alone, [const Offset(300, 80)]);
  });

  test('a gap of a pixel or more parts a line of bins', () {
    final data = Float32List(80000)..fillRange(20000, 40000, double.nan);
    final shape = _shape(SeriesSummary(data));
    expect(shape.line.computeMetrics().length, 2);
  });

  test('a point of a band is there only where both values are', () {
    const none = double.nan;
    final summary = SeriesSummary(
      BandSamples(const [none, 1, 5, double.infinity], const [100, 2, 1, -4]),
    );
    // A NaN on either edge drops the point, so 100 is not a value of it.
    expect(summary.between(0, 2), isNull);
    expect(summary.between(2, 4), (low: 1, high: 2));
    // Given the wrong way round, the run is still the lesser and the greater.
    expect(summary.between(4, 6), (low: 1, high: 5));
    expect(summary.finite, (least: -4, greatest: 5));
    final shape = _shape(
      SeriesSummary(BandSamples(const [0.2, 0.9], const [0.8, 0.1])),
      width: 100,
    );
    expect(shape.area.contains(const Offset(50, 50)), isTrue);
    expect(shape.area.contains(const Offset(50, 5)), isFalse);
    expect(shape.line.computeMetrics().length, 2);
  });

  test('a missing edge parts the band, and it is not filled down to zero', () {
    const none = double.nan;
    final summary = SeriesSummary(
      BandSamples(const [0.2, 0.4, none, 0.5], const [0.8, 0.6, 0.0, 0.5]),
    );
    final shape = _shape(summary, width: 300);
    expect(shape.area.contains(const Offset(50, 50)), isTrue);
    expect(shape.area.contains(const Offset(50, 95)), isFalse);
    expect(shape.area.contains(const Offset(200, 50)), isFalse);
    expect(shape.line.computeMetrics().length, 2);
    // The equal point has nothing beside it, and is still drawn.
    expect(shape.alone, [const Offset(300, 50)]);
    expect(_shape(summary, width: 300, mirrored: true).alone, [
      const Offset(0, 50),
    ]);
    // A point with missing ones on both sides, and a spread, is still a line.
    final spread = _shape(
      SeriesSummary(
        BandSamples(
          const [double.nan, 0.2, double.nan],
          const [double.nan, 0.8, double.nan],
        ),
      ),
      width: 200,
    );
    expect(spread.alone, isEmpty);
    expect(spread.line.getBounds().height, greaterThan(10));
  });

  test('equal edges are still a line', () {
    final summary = SeriesSummary(
      BandSamples(const [0.2, 0.2, 0.2], const [0.2, 0.2, 0.2]),
    );
    final shape = _shape(summary, width: 200);
    expect(shape.line.computeMetrics().length, greaterThan(0));
    expect(shape.line.getBounds().width, greaterThan(10));
  });

  test(
    'a flat band of bins is still a line, and the fill stays between them',
    () {
      final low = Float32List(800)..fillRange(0, 800, 0.2);
      final high = Float32List(800)..fillRange(0, 800, 0.8);
      final shape = _shape(SeriesSummary(BandSamples(low, high)), width: 100);
      expect(shape.area.contains(const Offset(50, 50)), isTrue);
      expect(shape.area.contains(const Offset(50, 95)), isFalse);
      final flat = Float32List(8000);
      expect(
        _shape(SeriesSummary(BandSamples(flat, flat))).line.getBounds().height,
        greaterThanOrEqualTo(1),
      );
    },
  );

  test('a peak in either edge of a million points is drawn', () {
    final low = Float32List(1000000);
    final high = Float32List(1000000);
    low[654321] = -1;
    high[654321] = 1;
    final summary = SeriesSummary(BandSamples(low, high));
    final bounds = _shape(summary).line.getBounds();
    expect(bounds.top, 0);
    expect(bounds.bottom, greaterThanOrEqualTo(200));
    for (var near = 1.0; near < 5000; near *= 1.7) {
      final window = const PlotWindow().zoomed(near, 0.654321, 1e-6);
      expect(
        _shape(summary, window: window).line.getBounds().top,
        0,
        reason: '$near times',
      );
    }
  });

  test('a frame of a band reads the edges of its bins, not every point', () {
    final low = CountingList(Float32List(1000000));
    final high = CountingList(Float32List(1000000));
    final summary = SeriesSummary(BandSamples(low, high));
    // Each point is two samples, and each sample reads both edges.
    expect(low.reads, 2000000);
    expect(high.reads, 2000000);
    var window = const PlotWindow().zoomed(3, 0.5, 1e-6);
    for (var i = 0; i < 20; i++) {
      low.reads = 0;
      high.reads = 0;
      _shape(summary, window: window);
      expect(low.reads, lessThan(802 * 64));
      expect(high.reads, lessThan(802 * 64));
      window = window.panned(0.001);
    }
  });

  test('no band is too small to draw', () {
    const none = double.nan;
    for (final (low, high) in [
      (const <double>[], const <double>[]),
      (const [0.5], const [0.5]),
      (const [none], const [none]),
      (const [double.infinity], const [double.negativeInfinity]),
      (const [none, 1.0], const [2.0, none]),
    ]) {
      for (final width in [0.0, 0.5, 1.0, 800.0]) {
        _shape(SeriesSummary(BandSamples(low, high)), width: width);
      }
    }
  });

  test('no number of points and no size of plot is too few', () {
    for (final values in [
      const <double>[],
      const [0.5],
      const [double.nan],
      const [double.nan, double.nan],
      const [double.infinity, double.negativeInfinity],
    ]) {
      for (final width in [0.0, 0.5, 1.0, 800.0]) {
        _shape(SeriesSummary(values), width: width, base: 50);
      }
    }
  });
}
