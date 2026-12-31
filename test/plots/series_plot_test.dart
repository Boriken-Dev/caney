// SeriesPlot: the range brushed and adjusted by pointer, finger, keyboard and a screen reader, the position, zoom and pan, what goes
// on to the page, what is not worked out again, the readout, right to left, and odd sizes and numbers.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:caney/plots.dart';
import 'package:caney/src/plots/plot_layout.dart' show AxesPainter, PlotReadout;
import 'package:caney/src/plots/plot_region.dart';
import 'package:caney/src/plots/series_painters.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'plots_support.dart';

/// An app that keeps the range and the position, as it is asked to.
class _App extends StatefulWidget {
  const _App({
    super.key,
    this.values,
    this.high,
    this.last = 100,
    this.first = 0,
    this.range = (start: 20, end: 60),
    this.brushes = true,
    this.position,
    this.positions = false,
    this.direction = TextDirection.ltr,
    this.snap,
  });

  final List<double>? values, high;
  final double first, last;
  final PlotRange? range;
  final bool brushes, positions;
  final double? position;
  final TextDirection direction;
  final PlotRange Function(PlotRange range)? snap;

  @override
  State<_App> createState() => _AppState();
}

class _AppState extends State<_App> {
  static final _data = Float32List.fromList([
    for (var i = 0; i < 1001; i++) math.sin(i / 30),
  ]);

  late PlotRange? range = widget.range;
  late double? position = widget.position;
  final changed = <PlotRange>[], settled = <PlotRange>[];
  final positions = <double>[];

  void moveTo(double value) => setState(() => position = value);

  @override
  Widget build(BuildContext context) {
    if (widget.high case final high?) {
      return SeriesPlot.band(
        label: 'Recording',
        low: widget.values ?? _data,
        high: high,
        axis: PlotAxis(first: widget.first, last: widget.last, format: _said),
        valueAxis: PlotAxis(format: (value) => value.toStringAsFixed(2)),
        range: range,
        onRangeChanged: widget.brushes
            ? (now) => setState(() {
                changed.add(now);
                range = widget.snap?.call(now) ?? now;
              })
            : null,
        onRangeSettled: settled.add,
        position: position,
        onPosition: widget.positions
            ? (now) {
                positions.add(now);
                moveTo(now);
              }
            : null,
        direction: widget.direction,
      );
    }
    return SeriesPlot(
      label: 'Recording',
      values: widget.values ?? _data,
      axis: PlotAxis(first: widget.first, last: widget.last, format: _said),
      valueAxis: PlotAxis(format: (value) => value.toStringAsFixed(2)),
      range: range,
      onRangeChanged: widget.brushes
          ? (now) => setState(() {
              changed.add(now);
              range = widget.snap?.call(now) ?? now;
            })
          : null,
      onRangeSettled: settled.add,
      position: position,
      onPosition: widget.positions
          ? (now) {
              positions.add(now);
              moveTo(now);
            }
          : null,
      direction: widget.direction,
    );
  }
}

String _said(double value) {
  final text = value.toStringAsFixed(1);
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

_AppState _app(WidgetTester tester) => tester.state(find.byType(_App));

/// The plot itself, without the room its handles have at its sides.
Rect _plot(WidgetTester tester) {
  final region = tester.getRect(find.byType(PlotRegion));
  return Rect.fromLTRB(
    region.left + 12,
    region.top,
    region.right - 12,
    region.bottom,
  );
}

/// The middle of the plot's height where the axis, from 0 to 100, has [value].
Offset _at(WidgetTester tester, double value) {
  final plot = _plot(tester);
  return Offset(plot.left + plot.width * value / 100, plot.center.dy);
}

T _painter<T extends CustomPainter>(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((each) => each.painter)
    .whereType<T>()
    .single;

String _readout(WidgetTester tester) =>
    tester.widget<PlotReadout>(find.byType(PlotReadout)).text;

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

Future<void> _wheel(
  WidgetTester tester,
  Offset at,
  Offset by, {
  LogicalKeyboardKey? held,
}) async {
  if (held != null) await tester.sendKeyDownEvent(held);
  final mouse = TestPointer(9, PointerDeviceKind.mouse)..hover(at);
  await tester.sendEventToBinding(mouse.scroll(by));
  if (held != null) await tester.sendKeyUpEvent(held);
  await tester.pump();
}

void _near(PlotRange? range, double start, double end) {
  expect(range!.start, closeTo(start, 1e-6));
  expect(range.end, closeTo(end, 1e-6));
}

void main() {
  group('a handle', () {
    for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
      testWidgets('stays under a ${kind.name}, past the end and back', (
        tester,
      ) async {
        await tester.pumpWidget(host(const _App()));
        final app = _app(tester);
        final width = _plot(tester).width;
        // Not on its middle: what is held stays held.
        final from = _at(tester, 60) + const Offset(5, 0);
        final drag = await tester.startGesture(from, kind: kind);
        for (final to in [70.0, 95.0, 130.0, 300.0, 120.0, 80.0]) {
          await drag.moveTo(from + Offset((to - 60) / 100 * width, 0));
          await tester.pump();
          _near(app.range, 20, math.min(to, 100));
        }
        expect(app.settled, isEmpty);
        await drag.up();
        await tester.pump();
        expect(app.settled, [app.range]);
        _near(app.settled.single, 20, 80);
      });
    }

    testWidgets('stops at the other one, and follows again after', (
      tester,
    ) async {
      await tester.pumpWidget(host(const _App()));
      final app = _app(tester);
      final drag = await tester.startGesture(_at(tester, 20));
      for (final (to, start) in [(50.0, 50.0), (90.0, 60.0), (30.0, 30.0)]) {
        await drag.moveTo(_at(tester, to));
        await tester.pump();
        _near(app.range, start, 60);
      }
      await drag.up();
      // The end that was not moved is the app's own to the last bit.
      expect(app.range!.end, 60);
    });

    testWidgets('has 24 pixels to take hold of, near the other one too', (
      tester,
    ) async {
      for (final range in <PlotRange>[
        (start: 20, end: 60),
        (start: 50, end: 51),
        (start: 50, end: 50),
        (start: 0, end: 100),
      ]) {
        for (final start in [true, false]) {
          var held = 0;
          for (var dx = -40.0; dx < 40; dx++) {
            await tester.pumpWidget(const SizedBox());
            await tester.pumpWidget(host(_App(range: range)));
            final at = _at(tester, start ? range.start : range.end);
            await tester.tapAt(at + Offset(dx + 0.5, 0));
            await tester.pump();
            final active = _painter<MarksPainter>(tester).handles
                .map((each) => each.active)
                .toList();
            if (active[start ? 0 : 1]) held++;
          }
          expect(held, inInclusiveRange(23, 25), reason: '$range $start');
        }
      }
    });

    testWidgets('is where the app puts it, also while it is dragged', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          _App(
            snap: (range) =>
                (start: range.start, end: (range.end / 10).round() * 10.0),
          ),
        ),
      );
      final app = _app(tester);
      final drag = await tester.startGesture(_at(tester, 60));
      for (final (to, end) in [
        (62.0, 60),
        (67.0, 70),
        (68.0, 70),
        (76.0, 80),
      ]) {
        await drag.moveTo(_at(tester, to));
        await tester.pump();
        expect(app.range!.end, end);
      }
      await drag.up();
    });
  });

  group('a brush', () {
    testWidgets('makes a range from where it began, either way', (
      tester,
    ) async {
      await tester.pumpWidget(host(const _App(range: null)));
      final app = _app(tester);
      final drag = await tester.startGesture(_at(tester, 40));
      await drag.moveTo(_at(tester, 70));
      await tester.pump();
      _near(app.range, 40, 70);
      await drag.moveTo(_at(tester, 10));
      await tester.pump();
      _near(app.range, 10, 40);
      await drag.up();
      await tester.pump();
      _near(app.settled.single, 10, 40);

      // Outside the range another begins.
      await tester.dragFrom(_at(tester, 60), _at(tester, 90) - _at(tester, 60));
      await tester.pump();
      _near(app.range, 60, 90);
      expect(app.settled, hasLength(2));
    });

    testWidgets('that the app does not ask for is not there', (tester) async {
      await tester.pumpWidget(host(const _App(brushes: false)));
      expect(_painter<MarksPainter>(tester).handles, isEmpty);
      expect(_painter<CurvePainter>(tester).range, isNotNull);
      await tester.dragFrom(_at(tester, 60), const Offset(80, 0));
      await tester.pump();
      _near(_app(tester).range, 20, 60);
    });
  });

  testWidgets('a page scrolls from a drag up and a wheel over the plot', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            controller: scroll,
            children: const [
              SizedBox(height: 300, child: _App()),
              SizedBox(height: 2000),
            ],
          ),
        ),
      ),
    );
    final app = _app(tester);
    // From a handle as well.
    for (final from in [40.0, 60.0]) {
      scroll.jumpTo(0);
      await tester.pump();
      await tester.dragFrom(_at(tester, from), const Offset(0, -80));
      await tester.pump();
      expect(scroll.offset, greaterThan(50));
    }
    expect(app.changed, isEmpty);
    scroll.jumpTo(0);
    await tester.pump();
    await _wheel(tester, _at(tester, 40), const Offset(0, 30));
    expect(scroll.offset, 30);
    // Nothing to pan to: a sideways wheel is not the plot's.
    final shape = _painter<CurvePainter>(tester).shape;
    await _wheel(tester, _at(tester, 40), const Offset(30, 0));
    expect(_painter<CurvePainter>(tester).shape, same(shape));

    scroll.jumpTo(0);
    await tester.pump();
    await tester.dragFrom(_at(tester, 70), const Offset(100, 6));
    await tester.pump();
    expect(scroll.offset, 0);
    expect(app.changed, isNotEmpty);
  });

  testWidgets('a page that goes sideways has the drag until there is a pan', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            scrollDirection: Axis.horizontal,
            controller: scroll,
            children: [
              SizedBox(width: 600, child: const _App(brushes: false)),
              const SizedBox(width: 2000),
            ],
          ),
        ),
      ),
    );
    final centre = _plot(tester).center;
    await tester.dragFrom(centre, const Offset(-60, 0));
    await tester.pump();
    expect(scroll.offset, greaterThan(30));
    scroll.jumpTo(0);
    await tester.pump();
    await _wheel(
      tester,
      centre,
      const Offset(0, -200),
      held: LogicalKeyboardKey.control,
    );
    await tester.dragFrom(centre, const Offset(-60, 0));
    await tester.pump();
    expect(scroll.offset, 0);
  });

  testWidgets('Ctrl and the wheel come nearer, Shift and the wheel pan', (
    tester,
  ) async {
    await tester.pumpWidget(host(const _App()));
    final middle = _at(tester, 60);
    await _wheel(
      tester,
      middle,
      const Offset(0, -200),
      held: LogicalKeyboardKey.control,
    );
    double end() => _painter<MarksPainter>(tester).handles.last.x;
    final width = _plot(tester).width;
    // What is under the pointer stays there.
    expect(end(), closeTo(width * 0.6, 0.01));
    expect(_painter<MarksPainter>(tester).handles.first.x, lessThan(0));
    await _wheel(
      tester,
      middle,
      const Offset(0, 40),
      held: LogicalKeyboardKey.shift,
    );
    expect(end(), closeTo(width * 0.6 - 40, 0.01));
  });

  group('two fingers', () {
    testWidgets('pinch and pan, and settle a brush the first began', (
      tester,
    ) async {
      await tester.pumpWidget(host(const _App(range: null)));
      final app = _app(tester);
      final a = await tester.startGesture(_at(tester, 40));
      await a.moveTo(_at(tester, 50));
      await tester.pump();
      expect(app.settled, isEmpty);
      final b = await tester.startGesture(_at(tester, 70), pointer: 8);
      expect(app.settled, hasLength(1));
      final told = app.changed.length;
      await b.moveTo(_at(tester, 90));
      await tester.pump();
      expect(app.changed, hasLength(told));
      final x = _painter<MarksPainter>(tester).handles.first.x;
      await b.up();
      await a.moveBy(const Offset(-20, 0));
      await tester.pump();
      expect(app.changed, hasLength(told));
      expect(
        _painter<MarksPainter>(tester).handles.first.x,
        closeTo(x - 20, 0.01),
      );
      await a.up();
    });
  });

  group('the keyboard', () {
    testWidgets('has the position, the start and the end as Tab stops', (
      tester,
    ) async {
      await tester.pumpWidget(host(const _App()));
      final app = _app(tester);
      List<bool> active() => [
        for (final each in _painter<MarksPainter>(tester).handles) each.active,
      ];
      await _press(tester, LogicalKeyboardKey.tab);
      expect(active(), [false, false]);
      expect(_readout(tester), '0: 0.00');
      await _press(tester, LogicalKeyboardKey.tab);
      expect(active(), [true, false]);
      expect(_readout(tester), '20 to 60');
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(app.range, (start: 21.0, end: 60.0));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(app.range!.start, 30);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await _press(tester, LogicalKeyboardKey.end);
      expect(app.range, (start: 60.0, end: 60.0));
      final told = app.changed.length;
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(app.changed, hasLength(told));
      await _press(tester, LogicalKeyboardKey.home);
      expect(app.range!.start, 0);
      expect(app.settled, app.changed);

      await _press(tester, LogicalKeyboardKey.tab);
      expect(active(), [false, true]);
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(app.range, (start: 0.0, end: 59.0));
    });

    testWidgets('goes to round places, whatever the pointer left', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(const _App(last: 10, range: (start: 1.2345, end: 9))),
      );
      final app = _app(tester);
      await _press(tester, LogicalKeyboardKey.tab);
      await _press(tester, LogicalKeyboardKey.tab);
      for (final to in [1.3, 1.4, 1.5]) {
        await _press(tester, LogicalKeyboardKey.arrowRight);
        expect(app.range!.start, to);
      }
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(app.range!.start, 1.4);
    });

    testWidgets('steps finer when nearer, and by a point where they are few', (
      tester,
    ) async {
      await tester.pumpWidget(host(const _App()));
      final app = _app(tester);
      await _press(tester, LogicalKeyboardKey.tab);
      await _press(tester, LogicalKeyboardKey.tab);
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.equal, character: '+');
      }
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(app.range!.start, 20.2);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        host(
          const _App(
            values: [1, 2, 3, 4, 5],
            last: 4,
            range: (start: 1, end: 3),
          ),
        ),
      );
      await _press(tester, LogicalKeyboardKey.tab);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(_readout(tester), '1: 2.00');
      await _press(tester, LogicalKeyboardKey.tab);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(_app(tester).range!.start, 2);
    });

    testWidgets('brings a handle that is out of view into it', (tester) async {
      await tester.pumpWidget(host(const _App()));
      for (var i = 0; i < 4; i++) {
        await _wheel(
          tester,
          _at(tester, 99),
          const Offset(0, -100),
          held: LogicalKeyboardKey.control,
        );
      }
      expect(_painter<MarksPainter>(tester).handles.first.x, lessThan(0));
      await _press(tester, LogicalKeyboardKey.tab);
      await _press(tester, LogicalKeyboardKey.tab);
      final x = _painter<MarksPainter>(tester).handles.first.x;
      expect(x, inInclusiveRange(0, _plot(tester).width));
    });

    testWidgets('leaves keys that are not its own', (tester) async {
      final other = <LogicalKeyboardKey>[];
      await tester.pumpWidget(
        host(
          Focus(
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent) other.add(event.logicalKey);
              return KeyEventResult.handled;
            },
            child: const _App(),
          ),
        ),
      );
      await tester.tapAt(_at(tester, 40));
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.space);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(other, [LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.space]);
    });
  });

  group('the position', () {
    testWidgets('is asked for by a press, a drag and a key', (tester) async {
      await tester.pumpWidget(
        host(
          const _App(
            range: null,
            brushes: false,
            position: 10,
            positions: true,
          ),
        ),
      );
      final app = _app(tester);
      await tester.tapAt(_at(tester, 30));
      await tester.pump();
      expect(app.position, closeTo(30, 1e-6));
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(app.position, 31);
      final drag = await tester.startGesture(_at(tester, 50));
      await drag.moveTo(_at(tester, 80));
      await tester.pump();
      expect(app.position, closeTo(80, 1e-6));
      await drag.moveTo(_at(tester, 180));
      await tester.pump();
      expect(app.position, 100);
      await drag.up();
    });

    testWidgets('that only plays is the app\'s, whatever is read', (
      tester,
    ) async {
      await tester.pumpWidget(host(const _App(position: 10)));
      await tester.tapAt(_at(tester, 30));
      await tester.pump();
      expect(_app(tester).position, 10);
      expect(_readout(tester), startsWith('30: '));
      expect(
        _painter<MarksPainter>(tester).position,
        closeTo(_plot(tester).width * 0.1, 0.01),
      );
    });

    testWidgets('moves without the curve being worked out or drawn again', (
      tester,
    ) async {
      final values = CountingList(Float32List(1000000));
      await tester.pumpWidget(host(_App(values: values, position: 0)));
      final before = _painter<CurvePainter>(tester);
      // A few to say what is at each handle's place.
      values.reads = 0;
      for (var i = 1; i <= 60; i++) {
        _app(tester).moveTo(i.toDouble());
        await tester.pump();
      }
      final after = _painter<CurvePainter>(tester);
      expect(after.shape, same(before.shape));
      expect(after.shouldRepaint(before), isFalse);
      expect(values.reads, lessThan(60 * 3 * 40));
    });

    testWidgets('and a pan read a part of a million points, not all', (
      tester,
    ) async {
      final values = CountingList(Float32List(1000000));
      await tester.pumpWidget(host(_App(values: values)));
      expect(values.reads, greaterThanOrEqualTo(1000000));
      final at = _at(tester, 50);
      await _wheel(
        tester,
        at,
        const Offset(0, -200),
        held: LogicalKeyboardKey.control,
      );
      for (var i = 0; i < 10; i++) {
        values.reads = 0;
        await _wheel(tester, at, const Offset(7, 0));
        // What is in view is 367,000 points.
        expect(values.reads, inInclusiveRange(1, 30000));
      }
    });
  });

  group('a screen reader', () {
    testWidgets('has the position and the handles as values to adjust', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(host(const _App()));
      final app = _app(tester);
      SemanticsData named(String label) =>
          nodesOf(tester).singleWhere((each) => each.label == label);

      expect(named('Recording'), isNotNull);
      final start = named('Start');
      expect(start.flagsCollection.isSlider, isTrue);
      expect(
        (start.value, start.increasedValue, start.decreasedValue),
        ('20', '21', '19'),
      );
      expect(start.hint, contains('Arrow keys'));
      expect(named('End').value, '60');
      expect(named('Position').value, '0: 0.00');

      tester.semantics.increase(find.semantics.byLabel('Start'));
      await tester.pump();
      expect(app.range, (start: 21.0, end: 60.0));
      tester.semantics.decrease(find.semantics.byLabel('End'));
      await tester.pump();
      expect(app.range, (start: 21.0, end: 59.0));
      expect(app.settled, app.changed);
      tester.semantics.increase(find.semantics.byLabel('Position'));
      await tester.pump();
      expect(named('Position').value, startsWith('1: '));
      semantics.dispose();
    });

    testWidgets('is told what the pointer reads as it changes', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(host(const _App()));
      Iterable<String> live() =>
          nodesOf(tester)
              .where((each) => each.flagsCollection.isLiveRegion)
              .map((e) => e.label);
      expect(live(), isEmpty);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(_at(tester, 40));
      await tester.pump();
      expect(live(), [startsWith('40: ')]);
      expect(_readout(tester), live().single);
      await mouse.moveTo(const Offset(5, 590));
      await tester.pump();
      expect(live(), isEmpty);
      semantics.dispose();
    });
  });

  testWidgets('the readout has both ends of what one pixel shows', (
    tester,
  ) async {
    final values = Float32List.fromList([
      for (var i = 0; i < 100000; i++) i.isEven ? 0.5 : -0.25,
    ]);
    await tester.pumpWidget(host(_App(values: values, range: null)));
    await tester.tapAt(_at(tester, 40));
    await tester.pump();
    expect(_readout(tester), '40: -0.25 to 0.50');
    expect(_painter<MarksPainter>(tester).read!.y, isNull);
  });

  group('the axis goes', () {
    testWidgets('from left to right in right to left text', (tester) async {
      await tester.pumpWidget(host(const _App(), text: TextDirection.rtl));
      expect(
        _painter<MarksPainter>(tester).handles.first.x,
        closeTo(_plot(tester).width * 0.2, 0.01),
      );
      await _press(tester, LogicalKeyboardKey.tab);
      await _press(tester, LogicalKeyboardKey.tab);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(_app(tester).range!.start, 21);
    });

    testWidgets('the other way where the app says so', (tester) async {
      await tester.pumpWidget(host(const _App(direction: TextDirection.rtl)));
      final app = _app(tester);
      Offset at(double value) => _at(tester, 100 - value);
      expect(
        _painter<MarksPainter>(tester).handles.first.x,
        closeTo(_plot(tester).width * 0.8, 0.01),
      );
      final drag = await tester.startGesture(at(20));
      await drag.moveTo(at(40));
      await tester.pump();
      _near(app.range, 40, 60);
      await drag.moveTo(at(90));
      await tester.pump();
      _near(app.range, 60, 60);
      await drag.up();
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(app.range!.start, 59);
      await tester.dragFrom(at(10), at(30) - at(10));
      await tester.pump();
      _near(app.range, 10, 30);
    });

    testWidgets('down in value from its first to its last', (tester) async {
      await tester.pumpWidget(
        host(const _App(first: 100, last: 0, range: (start: 20, end: 80))),
      );
      final app = _app(tester);
      // The start is the end nearer the first, whichever way the app gave them.
      final drag = await tester.startGesture(_at(tester, 20));
      await drag.moveTo(_at(tester, 50));
      await tester.pump();
      _near(app.range, 50, 20);
      await drag.up();
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(app.range!.start, 49);
    });
  });

  testWidgets('no size, no numbers and no width of a range are too few', (
    tester,
  ) async {
    const none = double.nan;
    final odd = <Widget>[
      for (final values in const [
        <double>[],
        [3.0],
        [none, none, none],
        [5.0, 5.0, 5.0],
        [double.infinity, double.negativeInfinity, 1.0],
        [-double.maxFinite, double.maxFinite],
        [double.maxFinite, double.maxFinite],
      ])
        for (final range in <PlotRange?>[
          null,
          (start: 0, end: 0),
          (start: 300, end: -20),
          (start: none, end: 2),
          (start: double.negativeInfinity, end: double.infinity),
        ])
          _App(
            key: UniqueKey(),
            values: values,
            range: range,
            position: 500,
            positions: range == null,
          ),
      _App(key: UniqueKey(), first: 5, last: 5, position: none),
      _App(key: UniqueKey(), first: none, last: double.infinity),
      _App(key: UniqueKey(), first: -double.maxFinite, last: double.maxFinite),
    ];
    for (final plot in odd) {
      for (final (width, height) in [
        (0.0, 0.0),
        (1.0, 200.0),
        (300.0, 1.0),
        (70.0, 50.0),
        (500.0, 200.0),
      ]) {
        await tester.pumpWidget(host(plot, width: width, height: height));
        if (width == 0) continue;
        final at = tester.getRect(find.byType(SeriesPlot)).center;
        await tester.tapAt(at);
        await tester.dragFrom(at, const Offset(60, 0));
        await _wheel(
          tester,
          at,
          const Offset(0, -300),
          held: LogicalKeyboardKey.control,
        );
        await _wheel(tester, at, const Offset(30, 0));
        for (var stop = 0; stop < 3; stop++) {
          for (final key in [
            LogicalKeyboardKey.arrowRight,
            LogicalKeyboardKey.arrowLeft,
            LogicalKeyboardKey.end,
            LogicalKeyboardKey.home,
            LogicalKeyboardKey.tab,
          ]) {
            await _press(tester, key);
          }
        }
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('other data of another length begins from the whole', (
    tester,
  ) async {
    Widget plot(List<double> values) => host(
      SeriesPlot(
        label: 'Recording',
        values: values,
        axis: const PlotAxis(format: whole),
        valueAxis: const PlotAxis(first: 0, last: 9, format: whole),
      ),
    );
    await tester.pumpWidget(plot(const [1, 2, 3, 4, 5, 6, 7, 8, 9]));
    await _press(tester, LogicalKeyboardKey.tab);
    await _press(tester, LogicalKeyboardKey.end);
    expect(_readout(tester), '8: 9');
    await tester.sendKeyEvent(LogicalKeyboardKey.equal, character: '+');
    await tester.pumpWidget(plot(const [4, 5]));
    expect(_readout(tester), '1: 5');
    expect(
      _painter<CurvePainter>(tester).shape.line.getBounds().width,
      closeTo(_plot(tester).width, 0.01),
    );
  });

  test('a band whose edges differ in length is the caller\'s mistake', () {
    expect(
      () => SeriesPlot.band(
        label: 'Wave',
        low: const [1, 2],
        high: const [1],
        axis: const PlotAxis(format: whole),
        valueAxis: const PlotAxis(format: whole),
      ),
      throwsA(
        isA<AssertionError>().having(
          (error) => '${error.message}',
          'message',
          contains('a band has a low and a high for each point'),
        ),
      ),
    );
  });

  testWidgets('the readout and a screen reader say both edges', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        const _App(
          values: [1, 5, double.nan],
          high: [4, 2, 3],
          last: 2,
          range: null,
          brushes: false,
        ),
      ),
    );
    String position() =>
        nodesOf(tester).singleWhere((each) => each.label == 'Position').value;

    Future<void> at(int point) async {
      final plot = _plot(tester);
      await tester.tapAt(
        Offset(plot.left + plot.width * point / 2, plot.center.dy),
      );
      await tester.pump();
    }

    await at(0);
    expect(_readout(tester), '0: 1.00 to 4.00');
    expect(position(), '0: 1.00 to 4.00');
    await at(1);
    // Given the wrong way round: the lesser is said first, as for a pixel.
    expect(_readout(tester), '1: 2.00 to 5.00');
    expect(position(), '1: 2.00 to 5.00');
    await at(2);
    expect(_readout(tester), '2: no value');
    expect(position(), '2: no value');
    semantics.dispose();
  });

  testWidgets('one pixel of a band says the least low and the greatest high', (
    tester,
  ) async {
    final low = Float32List(100000);
    final high = Float32List(100000);
    for (var i = 0; i < low.length; i++) {
      if (i.isEven) {
        low[i] = 5;
        high[i] = 1;
      } else {
        low[i] = 2;
        high[i] = 3;
      }
    }
    await tester.pumpWidget(host(_App(values: low, high: high, range: null)));
    await tester.tapAt(_at(tester, 40));
    await tester.pump();
    expect(_readout(tester), '40: 1.00 to 5.00');
  });

  testWidgets('the scale is both edges, and no zero is forced in', (
    tester,
  ) async {
    Widget band({double? first, double? last}) => host(
      SeriesPlot.band(
        label: 'Wave',
        low: const [10, 12],
        high: const [11, 14],
        axis: const PlotAxis(format: whole),
        valueAxis: PlotAxis(first: first, last: last, format: whole),
      ),
    );
    List<String> labels() =>
        _painter<AxesPainter>(tester).layout.marksDown
            .map((mark) => mark.label)
            .toList();

    await tester.pumpWidget(band());
    expect(labels(), containsAll(['10', '14']));
    expect(labels(), isNot(contains('0')));
    await tester.pumpWidget(band(first: 0, last: 20));
    expect(labels(), containsAll(['0', '20']));
  });

  testWidgets('an infinite edge lies at the end of the scale', (tester) async {
    await tester.pumpWidget(
      host(
        SeriesPlot.band(
          label: 'Wave',
          low: const [0, double.negativeInfinity],
          high: const [double.infinity, 0],
          axis: const PlotAxis(first: 0, last: 1, format: whole),
          valueAxis: const PlotAxis(format: whole),
        ),
      ),
    );
    final bounds = _painter<CurvePainter>(tester).shape.line.getBounds();
    expect(bounds.top, closeTo(1, 0.01));
    expect(bounds.bottom, closeTo(_plot(tester).height - 1, 0.01));
  });

  testWidgets('a new list for either edge is new data', (tester) async {
    final low = Float32List.fromList(const [1, 2, 3, 4]);
    final high = Float32List.fromList(const [2, 3, 4, 5]);
    Widget plot(List<double> low, List<double> high) => host(
      SeriesPlot.band(
        label: 'Wave',
        low: low,
        high: high,
        axis: const PlotAxis(first: 0, last: 3, format: whole),
        valueAxis: const PlotAxis(format: whole),
        range: null,
      ),
    );
    await tester.pumpWidget(plot(low, high));
    final first = _painter<CurvePainter>(tester).shape;
    high[3] = 40;
    await tester.pumpWidget(plot(low, high));
    expect(_painter<CurvePainter>(tester).shape, same(first));
    final nextHigh = Float32List.fromList(high);
    await tester.pumpWidget(plot(low, nextHigh));
    final second = _painter<CurvePainter>(tester).shape;
    expect(second, isNot(same(first)));
    final plotRect = _plot(tester);
    await tester.tapAt(Offset(plotRect.right - 1, plotRect.center.dy));
    await tester.pump();
    expect(_readout(tester), '3: 4 to 40');
    await tester.pumpWidget(
      plot(Float32List.fromList(const [1, 2, 3, 9]), nextHigh),
    );
    expect(_painter<CurvePainter>(tester).shape, isNot(same(second)));
  });

  testWidgets('a new position on a band draws no curve again', (tester) async {
    final low = CountingList(Float32List(1000000));
    final high = CountingList(Float32List(1000000)..fillRange(0, 1000000, 1));
    await tester.pumpWidget(
      host(
        _App(values: low, high: high, position: 0, range: null, brushes: false),
      ),
    );
    final before = _painter<CurvePainter>(tester);
    low.reads = 0;
    high.reads = 0;
    for (var i = 1; i <= 60; i++) {
      _app(tester).moveTo(i.toDouble());
      await tester.pump();
    }
    final after = _painter<CurvePainter>(tester);
    expect(after.shape, same(before.shape));
    expect(after.shouldRepaint(before), isFalse);
    expect(low.reads, lessThan(30000));
    expect(high.reads, lessThan(30000));
  });

  testWidgets('a band is stepped by the same keys as a series', (tester) async {
    await tester.pumpWidget(
      host(
        const _App(
          values: [1, 2, 3, 4, 5],
          high: [2, 3, 4, 5, 6],
          last: 4,
          range: (start: 1, end: 3),
        ),
      ),
    );
    await _press(tester, LogicalKeyboardKey.tab);
    await _press(tester, LogicalKeyboardKey.tab);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_app(tester).range!.start, 2);
  });

  testWidgets('it goes in the middle of a drag and tells nobody', (
    tester,
  ) async {
    await tester.pumpWidget(host(const _App()));
    final app = _app(tester);
    final drag = await tester.startGesture(_at(tester, 60));
    await drag.moveTo(_at(tester, 70));
    await tester.pumpWidget(const SizedBox());
    await drag.up();
    expect(app.settled, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
