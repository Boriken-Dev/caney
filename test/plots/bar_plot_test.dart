// BarPlot: where the bars stand (from zero, below it, stacked and beside each other, none for a missing value), which labels
// fit, what is told at the pointer, a touch and the arrows, and the sentence a screen reader hears.
import 'package:caney/appearance.dart';
import 'package:caney/plots.dart';
import 'package:caney/shell.dart';
import 'package:caney/src/plots/bar_plot.dart' show BarsPainter;
import 'package:caney/src/plots/bar_shape.dart';
import 'package:caney/src/plots/plot_axis.dart' show PlotScale;
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'plots_support.dart';

const nan = double.nan;
const values = PlotAxis(format: whole);
const size = Size(100, 100);

BarData data(List<List<double>> series, {int? count, bool stacked = false}) =>
    BarData(count ?? series.first.length, series, stacked: stacked);

List<Bar> bars(
  BarData of, {
  PlotAxis axis = values,
  Size room = size,
  bool mirrored = false,
}) => barsOf(of, barScale(axis, of), room, mirrored: mirrored);

/// A plot of two shelves a month.
BarPlot shelves({bool stacked = false, TextDirection? direction}) => BarPlot(
  label: 'Shelves',
  labels: const ['Jan', 'Feb', 'Mar'],
  series: const [
    BarSeries(name: 'Oak', values: [3, 0, 9]),
    BarSeries(name: 'Pine', values: [1, nan, 4]),
  ],
  valueAxis: values,
  stacked: stacked,
  direction: direction ?? TextDirection.ltr,
);

const one = BarPlot(
  label: 'Load',
  labels: ['Jan', 'Feb', 'Mar', 'Apr'],
  series: [
    BarSeries(values: [2, nan, 8, -3]),
  ],
  valueAxis: values,
);

/// The area of the plot itself, inside its labels.
Rect plotRect(WidgetTester tester) => tester.getRect(
  find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is BarsPainter,
  ),
);

void main() {
  testWidgets('a value that is not finite is missing', (tester) async {
    final found = data([
      [1, double.infinity, double.negativeInfinity, 3],
    ]);
    expect((found.values, found.missing), (2, 2));
    expect(bars(found), hasLength(2));
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        BarPlot(
          label: 'Load',
          labels: const ['Jan', 'Feb'],
          series: const [
            BarSeries(values: [2, double.infinity]),
          ],
          valueAxis: PlotAxis(format: (value) => '${value.round()}'),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      find.bySemanticsLabel(RegExp('1 value, Jan: 2, 1 missing')),
      findsOneWidget,
    );
    semantics.dispose();
  });

  test(
    'stacked, the values and the missing ones are both counted by stack',
    () {
      final found = data([
        [1, nan, nan],
        [2, 3, nan],
      ], stacked: true);
      expect((found.values, found.missing), (2, 1));
    },
  );

  test('a few bars in much room are not spread over it', () {
    final one = bars(
      data([
        [5],
      ]),
      room: const Size(600, 100),
    ).single.rect;
    expect(one.width, 64);
    expect(one.center.dx, 300);
  });

  test('the scale has 0 in it, and rounds its other ends outward', () {
    PlotScale scale(List<double> of, [PlotAxis axis = values]) =>
        barScale(axis, data([of]));
    expect(scale([52, 61]).first, 0);
    expect(scale([52, 61]).last, 80);
    expect(scale([-7, -2]).first, -8);
    expect(scale([-7, -2]).last, 0);
    expect(scale([3, -4]).first, lessThanOrEqualTo(-4));
    expect(scale([]).last, 1);
    expect(scale([nan, nan]).last, 1);
    // An app's ends widen it and narrow it, but never past 0.
    const given = PlotAxis(first: 10, last: 500, format: whole);
    expect(scale([52, 61], given).first, 0);
    expect(scale([52, 61], given).last, 500);
    // Stacked, it is as long as the longest stack.
    expect(
      barScale(
        values,
        data([
          [5, -5],
          [5, -5],
        ], stacked: true),
      ).last,
      10,
    );
  });

  test('bars stand on 0, up and down, and a missing one is not a zero', () {
    final found = bars(
      data([
        [10, -10, 0, nan],
      ]),
    );
    expect(found, hasLength(3));
    final [up, down, zero] = [for (final bar in found) bar.rect];
    expect(up.bottom, 50);
    expect(up.top, 0);
    expect(down.top, 50);
    expect(down.bottom, 100);
    // A zero is a line at the base.
    expect(zero.height, 1);
    expect(zero.bottom, 50);
    // Each in its own quarter, in order.
    expect(up.center.dx, closeTo(12.5, 1));
    expect(zero.center.dx, closeTo(62.5, 1));
  });

  test('series stand beside each other, or on each other', () {
    final series = [
      [4.0, -2.0],
      [6.0, -3.0],
    ];
    final beside = bars(data(series));
    expect(beside, hasLength(4));
    expect(beside[0].series, 0);
    expect(beside[1].series, 1);
    expect(beside[0].rect.right, lessThanOrEqualTo(beside[1].rect.left));
    expect(beside[0].rect.bottom, beside[1].rect.bottom);

    final stacked = bars(data(series, stacked: true));
    expect(stacked[0].rect.left, stacked[1].rect.left);
    // The second stands on the first, and below 0 hangs under it.
    expect(stacked[1].rect.bottom, lessThanOrEqualTo(stacked[0].rect.top));
    expect(stacked[3].rect.top, greaterThanOrEqualTo(stacked[2].rect.bottom));
  });

  test('right to left the first is at the right', () {
    final found = bars(
      data([
        [1, 2],
      ]),
      mirrored: true,
    );
    expect(found[0].rect.center.dx, greaterThan(found[1].rect.center.dx));
  });

  test('more bars than pixels are drawn by the pixel, with no peak lost', () {
    final many = [for (var i = 0; i < 100000; i++) i == 70001 ? 10.0 : 1.0];
    final found = bars(data([many]));
    expect(found.length, lessThanOrEqualTo(100));
    expect(found.map((bar) => bar.rect.top).reduce((a, b) => a < b ? a : b), 0);
    final two = bars(data([many, many], stacked: true));
    expect(two.length, lessThanOrEqualTo(200));
  });

  test('labels are left out before they are drawn over each other', () {
    double measure(String text) => text.length * 7;
    for (final (count, width) in [(12, 600.0), (500, 300.0), (31, 200.0)]) {
      for (final mirrored in [false, true]) {
        final marks = barLabels(
          [for (var i = 0; i < count; i++) 'Week ${i + 1}'],
          width,
          measure,
          mirrored: mirrored,
        );
        expect(marks, isNotEmpty);
        final sorted = [...marks]..sort((a, b) => a.at.compareTo(b.at));
        for (var i = 1; i < sorted.length; i++) {
          expect(
            sorted[i].at - sorted[i - 1].at,
            greaterThanOrEqualTo(
              (measure(sorted[i].label) + measure(sorted[i - 1].label)) / 2,
            ),
            reason: '$count in $width',
          );
        }
      }
    }
    // One too long for its room is cut, and says so.
    final long = barLabels(['x' * 200], 200, measure, mirrored: false);
    expect(long.single.label, endsWith('…'));
    expect(measure(long.single.label), lessThanOrEqualTo(200));
  });

  testWidgets('the pointer, a touch and the arrows each tell a value', (
    tester,
  ) async {
    await tester.pumpWidget(host(one));
    final plot = plotRect(tester);
    Offset slot(int i) =>
        Offset(plot.left + plot.width * (i + .5) / 4, plot.center.dy);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: slot(2));
    await mouse.moveTo(slot(2));
    await tester.pump();
    expect(find.text('Mar: 8'), findsOneWidget);
    await mouse.moveTo(slot(1));
    await tester.pump();
    expect(find.text('Feb: no value'), findsOneWidget);
    await mouse.removePointer();
    await tester.pump();

    await tester.tapAt(slot(3));
    await tester.pump();
    expect(find.text('Apr: -3'), findsOneWidget);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }

    await press(LogicalKeyboardKey.arrowLeft);
    expect(find.text('Mar: 8'), findsOneWidget);
    await press(LogicalKeyboardKey.home);
    expect(find.text('Jan: 2'), findsOneWidget);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(find.text('Jan: 2'), findsOneWidget);
    await press(LogicalKeyboardKey.end);
    expect(find.text('Apr: -3'), findsOneWidget);

    await tester.dragFrom(slot(0), Offset(plot.width / 4, 0));
    await tester.pump();
    expect(find.text('Feb: no value'), findsOneWidget);
  });

  testWidgets('several series are named, with the total of a stack', (
    tester,
  ) async {
    await tester.pumpWidget(host(shelves()));
    expect(find.text('Oak'), findsOneWidget);
    expect(find.text('Pine'), findsOneWidget);
    await tester.tapAt(plotRect(tester).center);
    await tester.pump();
    expect(find.text('Feb: Oak 0, Pine no value'), findsOneWidget);
    await tester.pumpWidget(host(shelves(stacked: true)));
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    expect(find.text('Mar: Oak 9, Pine 4, total 13'), findsOneWidget);
  });

  testWidgets('a screen reader hears one sentence, and a value to adjust', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host(one));
    final nodes = nodesOf(tester);
    expect(
      nodes.map((node) => node.label),
      contains('Load. 3 values, least Apr: -3, greatest Mar: 8, 1 missing'),
    );
    final slider = nodes.singleWhere((node) => node.label == 'Position');
    expect(slider.value, 'Jan: 2');
    expect(slider.increasedValue, 'Feb: no value');
    expect(slider.hasAction(SemanticsAction.increase), isTrue);
    await tester.pumpWidget(host(shelves()));
    expect(
      nodesOf(tester).map((node) => node.label),
      contains(
        'Shelves. 5 values, least Feb, Oak: 0, greatest Mar, Oak: 9, 1 missing',
      ),
    );
    await tester.pumpWidget(
      host(
        const BarPlot(label: 'Load', labels: [], series: [], valueAxis: values),
      ),
    );
    expect(
      nodesOf(tester).map((node) => node.label),
      contains('Load. no values'),
    );
    semantics.dispose();
  });

  testWidgets('right to left the arrows go the other way', (tester) async {
    await tester.pumpWidget(host(shelves(direction: TextDirection.rtl)));
    final plot = plotRect(tester);
    await tester.tapAt(Offset(plot.right - 2, plot.center.dy));
    await tester.pump();
    expect(find.text('Jan: Oak 3, Pine 1'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(find.text('Feb: Oak 0, Pine no value'), findsOneWidget);
  });

  testWidgets('a remote takes hold with OK and lets go with it', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => ShellReachScope(
          reach: const ShellReach(steering: Steering.arrows),
          child: child!,
        ),
        home: Scaffold(
          body: Column(
            children: [
              TextButton(
                autofocus: true,
                onPressed: () {},
                child: const Text('above'),
              ),
              const SizedBox(height: 200, child: one),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.arrowDown);
    expect(find.text('Jan: 2'), findsNothing);
    await press(LogicalKeyboardKey.select);
    expect(find.text('Jan: 2'), findsOneWidget);
    await press(LogicalKeyboardKey.arrowRight);
    expect(find.text('Feb: no value'), findsOneWidget);
    await press(LogicalKeyboardKey.select);
    await press(LogicalKeyboardKey.arrowUp);
    expect(find.text('Feb: no value'), findsNothing);
  });

  testWidgets('in Spanish, and in any room', (tester) async {
    await tester.pumpWidget(
      host(PlotWordsScope(words: AppWords('es').plots, child: shelves())),
    );
    await tester.tapAt(plotRect(tester).center);
    await tester.pump();
    expect(find.text('Feb: Oak 0, Pine sin valor'), findsOneWidget);
    for (final (width, height) in [
      (0.0, 0.0),
      (20.0, 20.0),
      (80.0, 300.0),
      (900.0, 40.0),
    ]) {
      await tester.pumpWidget(
        host(shelves(stacked: true), width: width, height: height, scale: 2),
      );
      expect(tester.takeException(), isNull, reason: '$width x $height');
    }
  });
}
