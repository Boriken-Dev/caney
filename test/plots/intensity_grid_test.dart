// IntensityGrid: the image made once, what a missing cell is, zoom and pan, what goes on to the page, the keyboard's cell, the
// readout and how it is said, right to left, odd sizes and numbers, and images let go.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:caney/plots.dart';
import 'package:caney/src/plots/grid_raster.dart';
import 'package:caney/src/plots/intensity_grid.dart' show GridPainter;
import 'package:caney/src/plots/plot_axis.dart' show PlotScale;
import 'package:caney/src/plots/plot_layout.dart' show PlotReadout;
import 'package:caney/src/plots/plot_region.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'plots_support.dart';

Float32List _numbers(int count) =>
    Float32List.fromList([for (var i = 0; i < count; i++) i.toDouble()]);

IntensityGrid _grid({
  List<double>? values,
  int rows = 10,
  int columns = 20,
  double? centre,
  PlotRamp? ramp,
  TextDirection direction = TextDirection.ltr,
  String Function(int, int, double)? readout,
}) => IntensityGrid(
  label: 'Activity',
  values: values ?? _numbers(rows * columns),
  rows: rows,
  columns: columns,
  rowAxis: PlotAxis(format: (row) => 'r${whole(row)}'),
  columnAxis: PlotAxis(format: (column) => 'c${whole(column)}'),
  valueAxis: const PlotAxis(format: whole),
  centre: centre,
  ramp: ramp,
  direction: direction,
  readout: readout,
);

/// A moment later too: in a browser an image is made in a timer, which no test may leave behind.
Future<void> _show(WidgetTester tester, Widget widget) async {
  await tester.pumpWidget(widget);
  await tester.pump(const Duration(milliseconds: 1));
}

/// The plot itself, without its labels.
Rect _plot(WidgetTester tester) => tester.getRect(find.byType(PlotRegion));

GridPainter _painter(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((each) => each.painter)
    .whereType<GridPainter>()
    .single;

String _said(WidgetTester tester) =>
    tester.widget<PlotReadout>(find.byType(PlotReadout)).text;

Future<void> _wheel(
  WidgetTester tester,
  Offset at,
  Offset by, {
  bool zoom = false,
}) async {
  if (zoom) await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
  final mouse = TestPointer(9, PointerDeviceKind.mouse)..hover(at);
  await tester.sendEventToBinding(mouse.scroll(by));
  if (zoom) await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
  await tester.pump();
}

/// The images there are, by the engine's own notices.
int _images = 0;
void _made(ui.Image _) => _images++;
void _gone(ui.Image _) => _images--;

void main() {
  setUp(() {
    _images = 0;
    ui.Image.onCreate = _made;
    ui.Image.onDispose = _gone;
  });
  tearDown(() {
    ui.Image.onCreate = null;
    ui.Image.onDispose = null;
  });

  group('the image', () {
    Future<Uint8List> pixels(
      WidgetTester tester,
      List<double> values, {
      double? centre,
    }) async {
      final bytes = await tester.runAsync(() async {
        GridRaster? raster;
        raster = GridRaster(
          values: values,
          rows: 1,
          columns: values.length,
          scale: ValueScale(
            PlotScale.values(
              const PlotAxis(format: whole),
              extentOfTest(values),
            ),
            centre,
          ),
          ramp: const PlotRamp([Color(0xFF000000), Color(0xFFFFFFFF)]),
          onReady: (_) {},
        );
        while (!raster.ready) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        final data = await raster.tiles.single.image.toByteData();
        raster.dispose();
        return data!.buffer.asUint8List();
      });
      return bytes!;
    }

    testWidgets('has nothing where a value is missing, and a zero is drawn', (
      tester,
    ) async {
      final bytes = await pixels(tester, [
        0, double.nan, 10, double.infinity, double.negativeInfinity, //
      ]);
      Uint8List cell(int i) => bytes.sublist(i * 4, i * 4 + 4);
      expect(cell(0), [0, 0, 0, 255]);
      expect(cell(1), [0, 0, 0, 0]);
      expect(cell(2), [255, 255, 255, 255]);
      // What is not finite is missing too.
      expect(cell(3), [0, 0, 0, 0]);
      expect(cell(4), [0, 0, 0, 0]);
      expect(_images, 0);
    });

    testWidgets('has the centre in the middle, and both sides as far', (
      tester,
    ) async {
      final bytes = await pixels(tester, [-1, 0, 1, 4], centre: 0);
      final middle = bytes[4];
      // The middle of black and white by eye, which is not that of their bytes.
      expect(middle, inInclusiveRange(95, 105));
      expect(bytes[0], lessThan(middle));
      expect(bytes[8], greaterThan(middle));
      expect(bytes[12], 255);
      // Values that are all one lie in the middle too.
      expect((await pixels(tester, [7, 7]))[0], middle);
    });

    testWidgets('of 2,000 by 512 is made once, however it is moved', (
      tester,
    ) async {
      final values = CountingList(Float32List(2000 * 512)..[77] = 3);
      final grid = _grid(values: values, rows: 512, columns: 2000);
      await _show(tester, host(grid));
      await settleImages(tester);
      expect(_images, 1);
      final raster = _painter(tester).raster;
      expect(raster, isNotNull);
      values.reads = 0;

      final centre = _plot(tester).center;
      await _wheel(tester, centre, const Offset(0, -600), zoom: true);
      expect(_painter(tester).x.span, lessThan(0.1));
      final from = _painter(tester).x.from;
      final finger = await tester.startGesture(centre);
      for (var i = 0; i < 60; i++) {
        await finger.moveBy(const Offset(-4, 0));
        await tester.pump();
      }
      await finger.up();
      expect(_painter(tester).x.from, greaterThan(from));
      expect(_painter(tester).raster, same(raster));
      expect(_images, 1);
      // Only what the readout and the semantics say.
      expect(values.reads, lessThan(200));

      // A parent that builds again with the same data makes none either.
      await _show(tester, host(grid));
      await _show(
        tester,
        host(_grid(values: values, rows: 512, columns: 2000)),
      );
      await settleImages(tester);
      expect(_painter(tester).raster, same(raster));
    });

    testWidgets('is made again for other data and another theme', (
      tester,
    ) async {
      await _show(tester, host(_grid()));
      await settleImages(tester);
      final first = _painter(tester).raster;
      await tester.pumpWidget(host(_grid(values: _numbers(200)..[3] = 9)));
      // The old one stays until the new one is there.
      expect(_painter(tester).raster, same(first));
      await settleImages(tester);
      final second = _painter(tester).raster;
      expect(second, isNot(same(first)));
      expect(_images, 1);
      await _show(
        tester,
        host(_grid(values: second!.values), theme: sceneTheme(Brightness.dark)),
      );
      await tester.pumpAndSettle();
      await settleImages(tester);
      expect(_painter(tester).raster!.ramp, isNot(second.ramp));
      expect(_images, 1);
    });

    testWidgets('of a grid longer than a graphics card takes is in parts', (
      tester,
    ) async {
      await _show(tester, host(_grid(rows: 3, columns: 5000)));
      await settleImages(tester);
      expect(_images, 3);
      expect([
        for (final tile in _painter(tester).raster!.tiles) tile.cells.width,
      ], unorderedEquals([2048, 2048, 904]));
      await _show(tester, const SizedBox());
      expect(_images, 0);
    });

    testWidgets('is let go with the grid, also when it comes after', (
      tester,
    ) async {
      await _show(tester, host(_grid()));
      await settleImages(tester);
      expect(_images, 1);
      await _show(tester, const SizedBox());
      expect(_images, 0);

      await _show(tester, host(_grid()));
      await _show(tester, const SizedBox());
      await settleImages(tester);
      expect(_images, 0);

      // Data that changes faster than images are made leaves one.
      for (var i = 0; i < 5; i++) {
        await _show(tester, host(_grid(values: _numbers(200))));
      }
      await settleImages(tester);
      expect(_images, 1);
      await _show(tester, host(_grid(values: const [], rows: 0)));
      expect(_images, 0);
    });
  });

  group('the page around it', () {
    late ScrollController scroll;
    Future<void> page(WidgetTester tester) async {
      scroll = ScrollController();
      addTearDown(scroll.dispose);
      await _show(
        tester,
        MaterialApp(
          home: Scaffold(
            body: ListView(
              controller: scroll,
              children: [
                SizedBox(height: 300, child: _grid()),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      );
    }

    testWidgets('has the wheel and the drag that the grid does not use', (
      tester,
    ) async {
      await page(tester);
      final centre = _plot(tester).center;
      await _wheel(tester, centre, const Offset(0, 40));
      expect(scroll.offset, 40);
      await tester.dragFrom(centre, const Offset(0, -60));
      await tester.pump();
      expect(scroll.offset, greaterThan(60));
      expect(_painter(tester).y.span, 1);
    });

    testWidgets('stays under a pan, and has the wheel again at the edge', (
      tester,
    ) async {
      await page(tester);
      final centre = _plot(tester).center;
      await _wheel(tester, centre, const Offset(0, -200), zoom: true);
      expect(scroll.offset, 0);
      expect(_painter(tester).y.span, lessThan(1));
      var from = _painter(tester).y.from;
      await _wheel(tester, centre, const Offset(0, 20));
      expect(_painter(tester).y.from, greaterThan(from));
      expect(scroll.offset, 0);
      from = _painter(tester).y.from;
      await tester.dragFrom(centre, const Offset(0, 50));
      await tester.pump();
      expect(_painter(tester).y.from, lessThan(from));
      expect(scroll.offset, 0);
      // Up to the last row, and then on.
      await _wheel(tester, centre, const Offset(0, 4000));
      expect(scroll.offset, 0);
      await _wheel(tester, centre, const Offset(0, 40));
      expect(scroll.offset, 40);
    });
  });

  testWidgets('a page that goes sideways has the drag until there is a pan', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await _show(
      tester,
      MaterialApp(
        home: Scaffold(
          body: ListView(
            scrollDirection: Axis.horizontal,
            controller: scroll,
            children: [
              SizedBox(width: 600, child: _grid()),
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
    await _wheel(tester, centre, const Offset(0, -200), zoom: true);
    await tester.dragFrom(centre, const Offset(-60, 0));
    await tester.pump();
    expect(scroll.offset, 0);
  });

  testWidgets('a drag moves the cells with the finger', (tester) async {
    await _show(tester, host(_grid()));
    final plot = _plot(tester);
    await _wheel(tester, plot.center, const Offset(0, -200), zoom: true);
    final finger = await tester.startGesture(plot.center);
    await finger.moveBy(const Offset(-30, 0));
    await finger.moveBy(const Offset(-1, 0));
    await tester.pump();
    final before = _painter(tester).x;
    await finger.moveBy(const Offset(-25, -10));
    await tester.pump();
    final after = _painter(tester).x;
    expect(
      (after.from - before.from) / before.span * plot.width,
      closeTo(25, 1e-6),
    );
    await finger.up();
  });

  testWidgets('two fingers enlarge it about their middle', (tester) async {
    await _show(tester, host(_grid()));
    final centre = _plot(tester).center;
    final a = await tester.startGesture(centre - const Offset(50, 0));
    final b = await tester.startGesture(
      centre + const Offset(50, 0),
      pointer: 8,
    );
    await a.moveBy(const Offset(-50, 0));
    await b.moveBy(const Offset(50, 0));
    await tester.pump();
    final x = _painter(tester).x;
    expect(x.span, lessThan(0.6));
    expect(x.toWhole(0.5), closeTo(0.5, 0.06));
    // Lifting one leaves the other to move it, and nothing jumps.
    await b.up();
    await a.moveBy(const Offset(10, 0));
    await tester.pump();
    expect(_painter(tester).x.span, x.span);
    await a.up();
  });

  testWidgets('a trackpad pans and pinches, and leaves the rest', (
    tester,
  ) async {
    await _show(tester, host(_grid()));
    final centre = _plot(tester).center;
    final pad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
    await pad.panZoomStart(centre);
    await pad.panZoomUpdate(centre, pan: const Offset(-40, 0));
    await tester.pump();
    expect(_painter(tester).x.from, 0);
    await pad.panZoomUpdate(centre, pan: const Offset(-40, 0), scale: 2);
    await tester.pump();
    final near = _painter(tester).x;
    expect(near.span, 0.5);
    await pad.panZoomUpdate(centre, pan: const Offset(-90, 0), scale: 2);
    await tester.pump();
    expect(_painter(tester).x.from, greaterThan(near.from));
    await pad.panZoomEnd();
  });

  group('the keyboard', () {
    Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }

    testWidgets('moves a cell with one Tab stop', (tester) async {
      await _show(
        tester,
        host(
          Column(
            children: [
              Expanded(child: _grid()),
              TextButton(onPressed: () {}, child: const Text('After')),
            ],
          ),
        ),
      );
      await press(tester, LogicalKeyboardKey.tab);
      expect(_said(tester), 'r0, c0: 0');
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_said(tester), 'r1, c1: 21');
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(_said(tester), 'r0, c0: 0');
      await press(tester, LogicalKeyboardKey.end);
      expect(_said(tester), 'r0, c19: 19');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await press(tester, LogicalKeyboardKey.end);
      expect(_said(tester), 'r9, c19: 199');
      await press(tester, LogicalKeyboardKey.home);
      expect(_said(tester), 'r0, c0: 0');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      expect(_said(tester), 'r0, c10: 10');
      await press(tester, LogicalKeyboardKey.home);
      expect(_said(tester), 'r0, c0: 0');

      await press(tester, LogicalKeyboardKey.tab);
      expect(
        Focus.of(tester.element(find.text('After'))).hasPrimaryFocus,
        isTrue,
      );
      expect(_said(tester), '');
    });

    testWidgets('zooms at its cell and keeps it in view', (tester) async {
      await _show(tester, host(_grid()));
      await press(tester, LogicalKeyboardKey.tab);
      await press(tester, LogicalKeyboardKey.end);
      await tester.sendKeyEvent(LogicalKeyboardKey.equal, character: '+');
      await tester.pump();
      final x = _painter(tester).x;
      expect(x.span, closeTo(1 / 1.5, 1e-9));
      expect(x.from + x.span, closeTo(1, 0.03));
      await press(tester, LogicalKeyboardKey.home);
      expect(_painter(tester).x.from, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0, character: '0');
      await tester.pump();
      expect(_painter(tester).x.span, 1);
    });

    testWidgets('has a ring to see, and only then', (tester) async {
      await _show(tester, host(_grid()));
      bool ring() => tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((each) => each.decoration)
          .whereType<BoxDecoration>()
          .any((each) => each.border?.top.width == 2);
      expect(ring(), isFalse);
      await press(tester, LogicalKeyboardKey.tab);
      expect(ring(), isTrue);
    });
  });

  group('the readout', () {
    testWidgets('follows the mouse, and says a missing cell so', (
      tester,
    ) async {
      await _show(tester, host(_grid(values: _numbers(200)..[0] = double.nan)));
      final plot = _plot(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(plot.topLeft + const Offset(3, 3));
      await tester.pump();
      expect(_said(tester), 'r0, c0: no value');
      await mouse.moveTo(plot.bottomRight - const Offset(3, 3));
      await tester.pump();
      expect(_said(tester), 'r9, c19: 199');
      await mouse.moveTo(const Offset(790, 590));
      await tester.pump();
      expect(_said(tester), '');
    });

    testWidgets('is the app\'s own words where it gives them', (tester) async {
      await _show(
        tester,
        host(
          _grid(
            readout: (row, column, value) => '$row/$column is ${whole(value)}',
          ),
        ),
      );
      await tester.tapAt(_plot(tester).topLeft + const Offset(3, 3));
      await tester.pump();
      expect(_said(tester), '0/0 is 0');
    });

    testWidgets('is told by the pointer as it changes, by the keyboard with '
        'the focus, once each', (tester) async {
      final semantics = tester.ensureSemantics();
      await _show(tester, host(_grid()));
      SemanticsData labelled(String text) =>
          nodesOf(tester)
              .singleWhere((each) => each.label.split('\n').contains(text));

      final whole = labelled('Activity');
      expect(whole.hint, contains('Arrow keys'));
      // There to be found before anything has the focus.
      expect(
        labelled('r0, c0: 0').flagsCollection.isFocused,
        ui.Tristate.isFalse,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      final cell = labelled('r0, c1: 1');
      expect(cell.flagsCollection.isFocused, ui.Tristate.isTrue);
      expect(cell.flagsCollection.isLiveRegion, isFalse);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(_plot(tester).bottomRight - const Offset(3, 3));
      await tester.pump();
      expect(labelled('r9, c19: 199').flagsCollection.isLiveRegion, isTrue);
      semantics.dispose();
    });

    testWidgets('moves by a screen reader\'s own actions', (tester) async {
      final semantics = tester.ensureSemantics();
      await _show(tester, host(_grid()));
      void act(String label, String action) => tester.semantics.customAction(
        find.semantics.byLabel(label),
        CustomSemanticsAction(label: action),
      );
      act('r0, c0: 0', 'Next column');
      await tester.pump();
      act('r0, c1: 1', 'Next row');
      await tester.pump();
      act('r1, c1: 21', 'Previous column');
      await tester.pump();
      act('r1, c0: 20', 'Previous row');
      await tester.pump();
      expect(find.semantics.byLabel('r0, c0: 0'), findsOne);
      semantics.dispose();
    });

    testWidgets('is in the app\'s language', (tester) async {
      await _show(
        tester,
        host(
          PlotWordsScope(
            words: const _Words(),
            child: _grid(values: _numbers(200)..[0] = double.nan),
          ),
        ),
      );
      await tester.tapAt(_plot(tester).topLeft + const Offset(3, 3));
      await tester.pump();
      expect(_said(tester), 'c0 r0 = nada');
    });
  });

  testWidgets('right to left text leaves the columns, and the app turns them', (
    tester,
  ) async {
    await _show(tester, host(_grid(), text: TextDirection.rtl));
    final corner = _plot(tester).topLeft + const Offset(3, 3);
    await tester.tapAt(corner);
    await tester.pump();
    expect(_said(tester), 'r0, c0: 0');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(_said(tester), 'r0, c1: 1');

    await _show(tester, host(_grid(direction: TextDirection.rtl)));
    // The labels of the rows are at the other side then.
    expect(_plot(tester).left, 0);
    await tester.tapAt(_plot(tester).topLeft + const Offset(3, 3));
    await tester.pump();
    expect(_said(tester), 'r0, c19: 19');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(_said(tester), 'r0, c18: 18');
  });

  testWidgets('the keyboard\'s cell stays within data that shrinks', (
    tester,
  ) async {
    await _show(tester, host(_grid()));
    await tester.tapAt(_plot(tester).bottomRight - const Offset(3, 3));
    await _show(tester, host(_grid(rows: 2, columns: 3)));
    expect(_said(tester), 'r1, c2: 5');
  });

  testWidgets('no size and no numbers are too few', (tester) async {
    const none = double.nan;
    final odd = [
      _grid(values: const [], rows: 0, columns: 0),
      _grid(values: const [], rows: 0, columns: 5),
      _grid(values: const [3], rows: 1, columns: 1),
      _grid(values: const [none, none], rows: 1, columns: 2),
      _grid(values: const [none, none], rows: 1, columns: 2, centre: none),
      _grid(
        values: const [double.infinity, double.negativeInfinity],
        rows: 2,
        columns: 1,
        centre: 0,
      ),
      _grid(
        values: const [-double.maxFinite, double.maxFinite],
        rows: 2,
        columns: 1,
      ),
      _grid(values: const [4, 4, 4], rows: 3, columns: 1, centre: 4),
      _grid(rows: 1000, columns: 2),
    ];
    for (final grid in odd) {
      for (final (width, height) in [
        (0.0, 0.0),
        (1.0, 300.0),
        (300.0, 1.0),
        (60.0, 60.0),
        (170.0, 90.0),
        (500.0, 300.0),
      ]) {
        for (final scale in [1.0, 3.0]) {
          await _show(
            tester,
            host(grid, width: width, height: height, scale: scale),
          );
          await settleImages(tester);
          if (width == 0 || height == 0) continue;
          final at = tester.getRect(find.byType(IntensityGrid)).center;
          await tester.tapAt(at);
          await _wheel(tester, at, const Offset(0, -400), zoom: true);
          await _wheel(tester, at, const Offset(30, 30));
          for (final key in [
            LogicalKeyboardKey.arrowRight,
            LogicalKeyboardKey.arrowDown,
            LogicalKeyboardKey.end,
          ]) {
            await tester.sendKeyEvent(key);
          }
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      }
    }
  });

  testWidgets('with no bounded size it has one of its own', (tester) async {
    await _show(
      tester,
      MaterialApp(
        home: Scaffold(body: ListView(children: [_grid()])),
      ),
    );
    expect(tester.getSize(find.byType(IntensityGrid)), const Size(800, 240));
  });
}

({double least, double greatest})? extentOfTest(List<double> values) {
  final finite = values.where((each) => each.isFinite).toList()..sort();
  return finite.isEmpty ? null : (least: finite.first, greatest: finite.last);
}

class _Words extends PlotWords {
  const _Words();

  @override
  String cell(String row, String column, String value) =>
      '$column $row = $value';

  @override
  String get missing => 'nada';
}
