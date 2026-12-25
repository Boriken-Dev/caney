// What the plots' tests share: lists that count how often they are read, a host, and the scene of the goldens.
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:caney/plots.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A list that counts how often an element is read.
class CountingList extends ListBase<double> {
  CountingList(this._values);

  final List<double> _values;
  int reads = 0;

  @override
  int get length => _values.length;

  @override
  set length(int _) => throw UnsupportedError('fixed');

  @override
  double operator [](int index) {
    reads++;
    return _values[index];
  }

  @override
  void operator []=(int index, double value) => _values[index] = value;
}

String whole(double value) => value.isFinite ? '${value.round()}' : '$value';

Widget host(
  Widget child, {
  double width = 600,
  double height = 300,
  TextDirection text = TextDirection.ltr,
  ThemeData? theme,
  double scale = 1,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: theme,
  builder: (context, home) => Directionality(
    textDirection: text,
    child: MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: home!,
    ),
  ),
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, height: height, child: child),
    ),
  ),
);

/// Lets the images of the grids come, which no pump alone does.
Future<void> settleImages(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 1));
  }
}

/// Every node of the semantics tree that is there to be read.
List<SemanticsData> nodesOf(WidgetTester tester) {
  final found = <SemanticsData>[];
  void visit(SemanticsNode node) {
    if (!node.isInvisible) found.add(node.getSemanticsData());
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(
    tester.binding.rootPipelineOwner.semanticsOwner?.rootSemanticsNode ??
        tester
            .binding
            .renderViews
            .first
            .owner!
            .semanticsOwner!
            .rootSemanticsNode!,
  );
  return found;
}

ThemeData sceneTheme(Brightness brightness, {String? font}) => ThemeData(
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFF3557A6),
    brightness: brightness,
  ),
  fontFamily: font,
);

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String clock(double seconds) {
  final whole = seconds.floor();
  return '${whole ~/ 60}:${'${whole % 60}'.padLeft(2, '0')}';
}

/// Half minutes.
List<PlotTick> clockTicks(double from, double to, int most) => [
  for (var at = (from / 30).ceil() * 30; at <= to; at += 30)
    PlotTick(at.toDouble(), clock(at.toDouble())),
];

/// A year of days, a spectrogram, differences around 0, a waveform to trim and a curve of loudness.
class PlotScene extends StatelessWidget {
  const PlotScene({super.key});

  @override
  Widget build(BuildContext context) {
    final random = math.Random(4);
    final days = Float32List(53 * 7);
    for (var i = 0; i < days.length; i++) {
      final row = i ~/ 53, column = i % 53;
      final past = column == 52 && row > 3 || column == 0 && row < 2;
      days[i] = past
          ? double.nan
          : row > 4 || random.nextDouble() < 0.2
          ? 0
          : (random.nextDouble() * 12 * (1 + math.sin(column / 7)) / 2)
                .roundToDouble();
    }
    final sound = Float32List(300 * 96);
    for (var row = 0; row < 96; row++) {
      for (var column = 0; column < 300; column++) {
        final pitch = 96 - row.toDouble();
        final base = 14 + 6 * math.sin(column / 22);
        var level = -78 + random.nextDouble() * 8;
        for (var k = 1; k < 6; k++) {
          final off = (pitch - base * k) / 1.6;
          level +=
              (62 - k * 8) *
              math.exp(-off * off) *
              (0.6 + 0.4 * math.sin(column / 9).abs());
        }
        sound[row * 300 + column] = math.min(level, -6);
      }
    }
    final change = Float32List(12 * 5);
    for (var i = 0; i < change.length; i++) {
      change[i] = i == 17
          ? double.nan
          : 9 * math.sin(i % 12 / 2.4 + i ~/ 12) - 1.5 * (i ~/ 12);
    }
    final wave = Float32List(200000);
    for (var i = 0; i < wave.length; i++) {
      final t = i / wave.length;
      final loud = 0.15 + 0.8 * math.pow(math.sin(t * math.pi * 5).abs(), 2);
      wave[i] = loud * math.sin(i / 3) * (0.4 + 0.6 * random.nextDouble());
    }
    final curve = Float32List(90);
    for (var i = 0; i < curve.length; i++) {
      curve[i] = i > 40 && i < 46
          ? double.nan
          : -20 + 7 * math.sin(i / 9) + 2 * random.nextDouble();
    }
    String level(double value) => '${value.round()} dB';
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        SizedBox(
          height: 156,
          child: IntensityGrid(
            label: 'Commits a day',
            values: days,
            rows: 7,
            columns: 53,
            rowAxis: PlotAxis(
              format: (row) => _days[row.round()],
              ticks: (from, to, most) => [
                for (final row in [0, 2, 4])
                  PlotTick(row.toDouble(), _days[row]),
              ],
            ),
            columnAxis: PlotAxis(
              format: (week) => 'week ${week.round() + 1}',
              ticks: (from, to, most) => [
                for (var month = 0; month < 12; month++)
                  PlotTick(month * 52 / 12 + 1, _months[month]),
              ],
            ),
            valueAxis: PlotAxis(format: whole),
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          height: 200,
          child: IntensityGrid(
            label: 'Spectrogram',
            values: sound,
            rows: 96,
            columns: 300,
            rowAxis: PlotAxis(
              first: 12000,
              last: 0,
              format: (hertz) => '${(hertz / 1000).round()} kHz',
            ),
            columnAxis: const PlotAxis(
              first: 0,
              last: 90,
              format: clock,
              ticks: clockTicks,
            ),
            valueAxis: PlotAxis(first: -80, last: 0, format: level),
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          height: 160,
          child: IntensityGrid(
            label: 'Difference from last year',
            values: change,
            rows: 5,
            columns: 12,
            rowAxis: PlotAxis(format: (row) => 'Site ${row.round() + 1}'),
            columnAxis: PlotAxis(format: (month) => _months[month.round()]),
            valueAxis: PlotAxis(first: -12, last: 12, format: whole),
            centre: 0,
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          height: 170,
          child: SeriesPlot(
            label: 'Recording',
            values: wave,
            axis: const PlotAxis(
              first: 0,
              last: 184,
              format: clock,
              ticks: clockTicks,
            ),
            valueAxis: PlotAxis(
              first: -1,
              last: 1,
              format: (value) => value.toStringAsFixed(1),
            ),
            area: true,
            range: (start: 38, end: 121),
            onRangeChanged: (_) {},
            position: 74,
            onPosition: (_) {},
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          height: 170,
          child: SeriesPlot(
            label: 'Loudness',
            values: curve,
            axis: const PlotAxis(
              first: 0,
              last: 89,
              format: clock,
              ticks: clockTicks,
            ),
            valueAxis: PlotAxis(format: level),
          ),
        ),
      ],
    );
  }
}
