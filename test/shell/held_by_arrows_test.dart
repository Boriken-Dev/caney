// What arrows move something within: a plot, a grid, a terminal. They go on past it until OK takes hold of it, and OK lets go. And the
// walk that finds what arrows do not reach or do not leave.
import 'dart:convert';

import 'package:caney/caney.dart';
import 'package:caney/src/plots/plot_layout.dart' show PlotReadout;
import 'package:caney/terminal.dart';
import 'package:caney/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _up = LogicalKeyboardKey.arrowUp;
const _left = LogicalKeyboardKey.arrowLeft,
    _right = LogicalKeyboardKey.arrowRight;
const _ok = LogicalKeyboardKey.select;

Widget _button(String name) =>
    TextButton(autofocus: name == 'first', onPressed: () {}, child: Text(name));

/// [child] in the middle of four buttons.
Widget _around(Widget child, {Steering steering = Steering.arrows}) =>
    MaterialApp(
      builder: (context, child) => ShellReachScope(
        reach: ShellReach(steering: steering),
        child: child!,
      ),
      home: Scaffold(
        body: Column(
          children: [
            _button('first'),
            Expanded(
              child: Row(
                children: [
                  _button('before'),
                  Expanded(child: child),
                  _button('after'),
                ],
              ),
            ),
            _button('last'),
          ],
        ),
      ),
    );

Future<void> Function(LogicalKeyboardKey) _press(WidgetTester tester) =>
    (key) async {
      await tester.sendKeyEvent(key);
      await tester.pump(const Duration(milliseconds: 50));
    };

/// The words of the button that has the focus; null for something else.
String? _on() {
  String? words;
  void look(Element element) {
    if (element.widget case final Text text) words ??= text.data;
    element.visitChildren(look);
  }

  final context = FocusManager.instance.primaryFocus?.context;
  if (context?.findAncestorWidgetOfExactType<TextButton>() == null) return null;
  (context! as Element).visitChildren(look);
  return words;
}

String _whole(double value) => value.toStringAsFixed(0);

IntensityGrid _grid() => IntensityGrid(
  label: 'Activity',
  values: [for (var i = 0; i < 200; i++) i.toDouble()],
  rows: 10,
  columns: 20,
  rowAxis: PlotAxis(format: (row) => 'r${_whole(row)}'),
  columnAxis: PlotAxis(format: (column) => 'c${_whole(column)}'),
  valueAxis: const PlotAxis(format: _whole),
);

String _said(WidgetTester tester) =>
    tester.widget<PlotReadout>(find.byType(PlotReadout)).text;

void main() {
  for (final (name, plot) in [
    ('grid', _grid()),
    (
      'series',
      SeriesPlot(
        label: 'Level',
        values: [for (var i = 0; i < 50; i++) i.toDouble()],
        axis: const PlotAxis(format: _whole),
        valueAxis: const PlotAxis(format: _whole),
      ),
    ),
  ]) {
    testWidgets('arrows go past a $name until OK takes hold of it', (
      tester,
    ) async {
      final press = _press(tester);
      await tester.pumpWidget(_around(plot));
      await tester.pump(const Duration(milliseconds: 50));
      Future<void> walk(List<LogicalKeyboardKey> keys, String? to) async {
        for (final key in keys) {
          await press(key);
        }
        expect(_on(), to, reason: '$keys');
      }

      await tester.tap(find.text('before'));
      Focus.of(tester.element(find.text('before'))).requestFocus();
      await tester.pump();
      await walk([_right], null);
      expect(_said(tester), isEmpty, reason: 'nobody reads it yet');
      await walk([_right], 'after');
      await walk([_left], null);
      await walk([_left], 'before');
      // Held, the arrows are the plot's.
      await walk([_right, _ok], null);
      final at = _said(tester);
      expect(at, isNotEmpty);
      await walk([_right, _right], null);
      expect(_said(tester), isNot(at));
      // And let go, they go on again.
      await walk([_ok], null);
      expect(_said(tester), isEmpty);
      await walk([_right], 'after');
      // One that was left is not held when the arrows come back.
      await walk([_left, _left], 'before');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('with a keyboard a plot has its arrows at once, and Enter is not '
      'its', (tester) async {
    await tester.pumpWidget(_around(_grid(), steering: Steering.pointer));
    await tester.pump(const Duration(milliseconds: 50));
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(_on(), null);
    final at = _said(tester);
    expect(at, isNotEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(_right);
    await tester.pump();
    expect(_said(tester), isNot(at));
  });

  testWidgets('arrows go past a terminal, and are the program\'s once OK took '
      'hold of it', (tester) async {
    var typed = '';
    final screen = TerminalScreen(
      onInput: (bytes) => typed += utf8.decode(bytes),
    );
    addTearDown(screen.dispose);
    await tester.pumpWidget(_around(TerminalScreenView(screen)));
    await tester.pump(const Duration(milliseconds: 50));
    final press = _press(tester);
    Focus.of(tester.element(find.text('before'))).requestFocus();
    await tester.pump();
    tester.testTextInput.log.clear();
    await press(_right);
    expect(_on(), null);
    expect(tester.testTextInput.isVisible, isFalse);
    await press(_right);
    expect(_on(), 'after');
    await press(_left);
    expect(typed, '');
    await press(_ok);
    expect(tester.testTextInput.isVisible, isTrue);
    expect(typed, '');
    await press(_up);
    expect(typed, '\x1b[A');
    await press(LogicalKeyboardKey.enter);
    expect(typed, '\x1b[A\r', reason: 'Enter is the program\'s');
    await press(_ok);
    await press(_left);
    expect(_on(), 'before');
    expect(typed, '\x1b[A\r');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  group('the walk', () {
    testWidgets('reaches and leaves all of a screen, plots and choices too', (
      tester,
    ) async {
      await tester.pumpWidget(
        _around(
          Column(
            children: [
              SegmentedChoice<int>(
                label: 'Show',
                options: const [
                  SegmentOption(value: 0, label: 'All'),
                  SegmentOption(value: 1, label: 'Some'),
                  SegmentOption(value: 2, label: 'Never', enabled: false),
                  SegmentOption(value: 3, label: 'One'),
                ],
                selected: 0,
                onChanged: (_) {},
              ),
              Expanded(child: _grid()),
              Expanded(
                child: ItemTable<int>(
                  rows: const [0, 1, 2],
                  rowId: (row) => '$row',
                  cardsBelow: 0,
                  onOpen: (_) {},
                  columns: [
                    ItemColumn(
                      id: 'name',
                      label: 'Name',
                      cell: (_, row) => _button('row $row'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      final walk = await walkWithArrows(_press(tester));
      expect(walk.missed, isEmpty, reason: '$walk');
      expect(walk.traps, isEmpty, reason: '$walk');
      expect(
        walk.reached.where((each) => each.contains('row ')).length,
        greaterThanOrEqualTo(3),
        reason: '$walk',
      );
    });

    testWidgets('tells what no arrow comes to, and what keeps them', (
      tester,
    ) async {
      await tester.pumpWidget(
        _around(
          Column(
            children: [
              Focus(
                debugLabel: 'keeps',
                onKeyEvent: (_, _) => KeyEventResult.handled,
                child: const SizedBox(width: 200, height: 40),
              ),
              Stack(children: [_button('above'), _button('under')]),
            ],
          ),
        ),
      );
      await tester.pump();
      final walk = await walkWithArrows(_press(tester), within: 3);
      expect(walk.traps, ['keeps'], reason: '$walk');
      expect(walk.missed, hasLength(1), reason: '$walk');
      expect(walk.missed.single, anyOf('above', 'under'));
      expect(walk.reached, contains('last'), reason: '$walk');
    });
  });
}
