// ResizeDivider, SplitPane, SidePane and SideRow: drag, keys, limits, reset, right to left, nesting, a spoken label and value,
// text at twice its size, and the colours of the look.
import 'package:caney/look.dart';
import 'package:caney/shell.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _first = Key('first');
const _second = Key('second');

Widget _host(
  Widget child, {
  TextDirection? direction,
  double scale = 1,
  ThemeData? theme,
}) => MaterialApp(
  theme: theme,
  builder: (context, home) => Directionality(
    textDirection: direction ?? TextDirection.ltr,
    child: MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: home!,
    ),
  ),
  home: Scaffold(body: Center(child: child)),
);

Widget _split({
  double width = 800,
  double height = 400,
  double size = 260,
  double? defaultSize,
  double minSize = 100,
  double maxSize = 500,
  double otherMin = 100,
  Axis axis = Axis.horizontal,
  SplitPart sized = SplitPart.first,
  ValueChanged<double>? onChanged,
  ValueChanged<double>? onEnd,
  Widget? first,
  Widget? second,
  String? label,
}) => SizedBox(
  width: width,
  height: height,
  child: SplitPane(
    axis: axis,
    sized: sized,
    size: size,
    defaultSize: defaultSize,
    minSize: minSize,
    maxSize: maxSize,
    otherMin: otherMin,
    onChanged: onChanged,
    onEnd: onEnd,
    label: label,
    first: first ?? const ColoredBox(key: _first, color: Colors.red),
    second: second ?? const ColoredBox(key: _second, color: Colors.blue),
  ),
);

double _w(WidgetTester tester, Key key) =>
    tester.getSize(find.byKey(key)).width;
double _h(WidgetTester tester, Key key) =>
    tester.getSize(find.byKey(key)).height;

Future<void> _key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

class _Spanish extends ShellWords {
  const _Spanish();
  @override
  String get resize => 'Cambiar el tamaño';
  @override
  String pixels(int count) => '$count píxeles';
}

void main() {
  group('ResizeDivider', () {
    Widget divider({
      Axis axis = Axis.horizontal,
      required List<double> deltas,
      required List<String> events,
      String? value,
    }) => SizedBox(
      width: 400,
      height: 400,
      child: Row(
        children: [
          Expanded(
            child: Align(
              child: SizedBox(
                width: axis == Axis.horizontal ? 9 : 300,
                height: axis == Axis.horizontal ? 300 : 9,
                child: ResizeDivider(
                  axis: axis,
                  label: 'Resize the side',
                  value: value,
                  onDelta: deltas.add,
                  onEnd: () => events.add('end'),
                  onReset: () => events.add('reset'),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    testWidgets('a drag reports each move and ends once', (tester) async {
      final deltas = <double>[], events = <String>[];
      await tester.pumpWidget(_host(divider(deltas: deltas, events: events)));
      await _drag(tester, find.byType(ResizeDivider), const Offset(60, 0));
      await tester.pump();
      expect(deltas.fold<double>(0, (a, b) => a + b), 60);
      expect(events, ['end']);
    });

    testWidgets(
      'the arrow keys move it by 16 and Shift by 64, each key a finished change',
      (tester) async {
        final deltas = <double>[], events = <String>[];
        await tester.pumpWidget(_host(divider(deltas: deltas, events: events)));
        await tester.tap(find.byType(ResizeDivider));
        await tester.pump(const Duration(milliseconds: 500));
        await _key(tester, LogicalKeyboardKey.arrowRight);
        await _key(tester, LogicalKeyboardKey.arrowLeft);
        await _key(tester, LogicalKeyboardKey.arrowRight, shift: true);
        await _key(tester, LogicalKeyboardKey.arrowLeft, shift: true);
        expect(deltas, [16, -16, 64, -64]);
        expect(events, ['end', 'end', 'end', 'end']);
        await _key(tester, LogicalKeyboardKey.arrowUp);
        expect(deltas.length, 4, reason: 'up and down are for the other axis');
      },
    );

    testWidgets('Home and a double click reset it', (tester) async {
      final deltas = <double>[], events = <String>[];
      await tester.pumpWidget(_host(divider(deltas: deltas, events: events)));
      await tester.tap(find.byType(ResizeDivider));
      await tester.pump(const Duration(milliseconds: 500));
      await _key(tester, LogicalKeyboardKey.home);
      expect(events, ['reset']);
      await tester.tap(find.byType(ResizeDivider));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byType(ResizeDivider));
      await tester.pump(const Duration(milliseconds: 500));
      expect(events, ['reset', 'reset']);
    });

    testWidgets(
      'the other axis answers to up and down and to a vertical drag',
      (tester) async {
        final deltas = <double>[], events = <String>[];
        await tester.pumpWidget(
          _host(divider(axis: Axis.vertical, deltas: deltas, events: events)),
        );
        await tester.tap(find.byType(ResizeDivider));
        await tester.pump(const Duration(milliseconds: 500));
        await _key(tester, LogicalKeyboardKey.arrowDown);
        await _key(tester, LogicalKeyboardKey.arrowUp);
        expect(deltas, [16, -16]);
        deltas.clear();
        await _drag(tester, find.byType(ResizeDivider), const Offset(0, 30));
        expect(deltas.fold<double>(0, (a, b) => a + b), 30);
      },
    );

    testWidgets('right to left: toward the end is toward the left', (
      tester,
    ) async {
      final deltas = <double>[], events = <String>[];
      await tester.pumpWidget(
        _host(
          divider(deltas: deltas, events: events),
          direction: TextDirection.rtl,
        ),
      );
      await _drag(tester, find.byType(ResizeDivider), const Offset(-40, 0));
      expect(deltas.fold<double>(0, (a, b) => a + b), 40);
      deltas.clear();
      await tester.tap(find.byType(ResizeDivider));
      await tester.pump(const Duration(milliseconds: 500));
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(deltas, [16, -16]);
    });

    testWidgets(
      'says its label and value, can be adjusted by a screen reader, and has a hint',
      (tester) async {
        final handle = tester.ensureSemantics();
        final deltas = <double>[], events = <String>[];
        await tester.pumpWidget(
          _host(divider(deltas: deltas, events: events, value: '260 pixels')),
        );
        final node = tester.getSemantics(find.byType(ResizeDivider));
        expect(node.label, 'Resize the side');
        expect(node.value, '260 pixels');
        expect(node.hint, const ShellWords().resizeHint);
        expect(node.flagsCollection.isSlider, isTrue);
        tester.semantics.performAction(
          find.semantics.byLabel('Resize the side'),
          SemanticsAction.increase,
        );
        tester.semantics.performAction(
          find.semantics.byLabel('Resize the side'),
          SemanticsAction.decrease,
        );
        expect(deltas, [16, -16]);
        expect(events, ['end', 'end']);
        handle.dispose();
      },
    );

    testWidgets('the line is accent coloured while it has the focus', (
      tester,
    ) async {
      final deltas = <double>[], events = <String>[];
      final tokens = LookTokens.fromScheme(
        ColorScheme.fromSeed(seedColor: Colors.teal),
      );
      await tester.pumpWidget(
        _host(
          divider(deltas: deltas, events: events),
          theme: ThemeData(extensions: [tokens]),
        ),
      );
      Color? line() => tester
          .widgetList<ColoredBox>(
            find.descendant(
              of: find.byType(ResizeDivider),
              matching: find.byType(ColoredBox),
            ),
          )
          .map((box) => box.color)
          .lastOrNull;
      expect(line(), tokens.border);
      await tester.tap(find.byType(ResizeDivider));
      await tester.pump(const Duration(milliseconds: 500));
      expect(line(), tokens.accent);
    });
  });

  group('SplitPane', () {
    testWidgets(
      'sizes the first pane, leaves the divider 1 and gives the rest to the second',
      (tester) async {
        await tester.pumpWidget(_host(_split()));
        expect(_w(tester, _first), 260);
        expect(_w(tester, _second), 800 - 260 - 1);
        expect(_h(tester, _first), 400);
      },
    );

    testWidgets('sizes the second pane when told to', (tester) async {
      await tester.pumpWidget(
        _host(_split(sized: SplitPart.second, size: 300)),
      );
      expect(_w(tester, _second), 300);
      expect(_w(tester, _first), 800 - 300 - 1);
    });

    testWidgets('the bar stays at the pointer that went past a limit and came '
        'back', (tester) async {
      await tester.pumpWidget(_host(_split()));
      final mouse = await tester.startGesture(
        tester.getCenter(find.byType(ResizeDivider)),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(-400, 0));
      await tester.pump();
      expect(_w(tester, _first), 100);
      await mouse.moveBy(const Offset(200, 0));
      await tester.pump();
      expect(_w(tester, _first), 100, reason: 'the pointer is not back yet');
      await mouse.moveBy(const Offset(240, 0));
      await tester.pump();
      expect(_w(tester, _first), 300);
      await mouse.up();
      await tester.pumpAndSettle();
    });

    testWidgets('a drag changes the size, reports it, and tells the end once', (
      tester,
    ) async {
      final changed = <double>[], ended = <double>[];
      await tester.pumpWidget(
        _host(_split(onChanged: changed.add, onEnd: ended.add)),
      );
      await _drag(tester, find.byType(ResizeDivider), const Offset(60, 0));
      await tester.pump();
      expect(_w(tester, _first), 320);
      expect(changed.last, 320);
      expect(ended, [320]);
    });

    testWidgets(
      'dragging the second pane\'s divider toward the end makes it smaller',
      (tester) async {
        await tester.pumpWidget(
          _host(_split(sized: SplitPart.second, size: 300)),
        );
        await _drag(tester, find.byType(ResizeDivider), const Offset(50, 0));
        await tester.pump();
        expect(_w(tester, _second), 250);
      },
    );

    testWidgets('a drag stops at the largest and the smallest size', (
      tester,
    ) async {
      await tester.pumpWidget(_host(_split()));
      await _drag(tester, find.byType(ResizeDivider), const Offset(400, 0));
      await tester.pump();
      expect(_w(tester, _first), 500);
      await _drag(tester, find.byType(ResizeDivider), const Offset(-900, 0));
      await tester.pump();
      expect(_w(tester, _first), 100);
    });

    testWidgets(
      'keys stop at the same limits, and at what the other pane needs',
      (tester) async {
        await tester.pumpWidget(
          _host(_split(width: 400, maxSize: 1000, otherMin: 120)),
        );
        await tester.tap(find.byType(ResizeDivider));
        await tester.pump(const Duration(milliseconds: 500));
        for (var i = 0; i < 10; i++) {
          await _key(tester, LogicalKeyboardKey.arrowRight, shift: true);
        }
        expect(_w(tester, _first), 400 - 1 - 120);
        expect(_w(tester, _second), 120);
        for (var i = 0; i < 20; i++) {
          await _key(tester, LogicalKeyboardKey.arrowLeft, shift: true);
        }
        expect(_w(tester, _first), 100);
      },
    );

    testWidgets('Home and a double click go back to the default', (
      tester,
    ) async {
      final ended = <double>[];
      await tester.pumpWidget(
        _host(_split(defaultSize: 240, onEnd: ended.add)),
      );
      await _drag(tester, find.byType(ResizeDivider), const Offset(100, 0));
      await tester.pump();
      expect(_w(tester, _first), 360);
      await tester.tap(find.byType(ResizeDivider));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byType(ResizeDivider));
      await tester.pump(const Duration(milliseconds: 500));
      expect(_w(tester, _first), 240);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_w(tester, _first), 256);
      await _key(tester, LogicalKeyboardKey.home);
      expect(_w(tester, _first), 240);
      expect(ended.last, 240);
    });

    testWidgets('with no default, Home goes to the first size though the app '
        'gives back each size it is told', (tester) async {
      var size = 260.0;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (_, set) =>
                _split(size: size, onChanged: (to) => set(() => size = to)),
          ),
        ),
      );
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(size, 292);
      await _key(tester, LogicalKeyboardKey.home);
      expect(size, 260);
      expect(tester.getSize(find.byKey(_first)).width, 260);
    });

    testWidgets('when both minimums do not fit nothing overflows', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(_split(width: 150, minSize: 100, otherMin: 100)),
      );
      expect(tester.takeException(), isNull);
      expect(_w(tester, _first) + 1 + _w(tester, _second), 150);
      expect(
        _w(tester, _second),
        100,
        reason: 'the sized pane gives way first',
      );
      await tester.pumpWidget(
        _host(_split(width: 60, minSize: 100, otherMin: 100)),
      );
      expect(tester.takeException(), isNull);
      expect(_w(tester, _first) + 1 + _w(tester, _second), 60);
    });

    testWidgets('follows a size the app gives it', (tester) async {
      await tester.pumpWidget(_host(_split(size: 200)));
      expect(_w(tester, _first), 200);
      await tester.pumpWidget(_host(_split(size: 340)));
      expect(_w(tester, _first), 340);
    });

    testWidgets('splits a height too', (tester) async {
      await tester.pumpWidget(
        _host(
          _split(
            axis: Axis.vertical,
            size: 120,
            sized: SplitPart.second,
            maxSize: 300,
            otherMin: 50,
          ),
        ),
      );
      expect(_h(tester, _second), 120);
      await _drag(tester, find.byType(ResizeDivider), const Offset(0, -50));
      await tester.pump();
      expect(_h(tester, _second), 170);
      await tester.tap(find.byType(ResizeDivider));
      await tester.pump(const Duration(milliseconds: 500));
      await _key(tester, LogicalKeyboardKey.arrowUp, shift: true);
      await _key(tester, LogicalKeyboardKey.arrowUp, shift: true);
      await _key(tester, LogicalKeyboardKey.arrowUp, shift: true);
      expect(_h(tester, _second), 300);
    });

    testWidgets('nests: each divider moves its own pane', (tester) async {
      const inner = Key('inner');
      await tester.pumpWidget(
        _host(
          _split(
            second: _split(
              width: 500,
              size: 150,
              sized: SplitPart.second,
              first: const ColoredBox(key: inner, color: Colors.green),
              second: const ColoredBox(
                key: Key('innermost'),
                color: Colors.yellow,
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final dividers = find.byType(ResizeDivider);
      expect(dividers, findsNWidgets(2));
      await _drag(tester, dividers.first, const Offset(-30, 0));
      await tester.pump();
      expect(_w(tester, const Key('innermost')), 180);
      expect(_w(tester, _first), 260);
    });

    testWidgets(
      'right to left: the first pane is at the right and dragging left makes it larger',
      (tester) async {
        await tester.pumpWidget(_host(_split(), direction: TextDirection.rtl));
        expect(
          tester.getTopLeft(find.byKey(_first)).dx,
          greaterThan(tester.getTopLeft(find.byKey(_second)).dx),
        );
        await _drag(tester, find.byType(ResizeDivider), const Offset(-40, 0));
        await tester.pump();
        expect(_w(tester, _first), 300);
        await tester.tap(find.byType(ResizeDivider));
        await tester.pump(const Duration(milliseconds: 500));
        await _key(tester, LogicalKeyboardKey.arrowRight);
        expect(
          _w(tester, _first),
          284,
          reason: 'toward the right is toward the start',
        );
      },
    );

    testWidgets('speaks its label and the size in the words of the app', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_host(_split()));
      var node = tester.getSemantics(find.byType(ResizeDivider));
      expect(node.label, 'Resize');
      expect(node.value, '260 pixels');
      await tester.pumpWidget(
        _host(
          ShellWordsScope(
            words: const _Spanish(),
            child: _split(label: 'Barra lateral'),
          ),
        ),
      );
      node = tester.getSemantics(find.byType(ResizeDivider));
      expect(node.label, 'Barra lateral');
      expect(node.value, '260 píxeles');
      await tester.pumpWidget(
        _host(ShellWordsScope(words: const _Spanish(), child: _split())),
      );
      expect(
        tester.getSemantics(find.byType(ResizeDivider)).label,
        'Cambiar el tamaño',
      );
      handle.dispose();
    });
  });

  group('SidePane and SideRow', () {
    Widget pane({
      String title = 'Library',
      Widget? trailing,
      List<Widget> above = const [],
      Widget? footer,
      String selected = 'a',
      List<String>? taps,
      String long =
          'A name that is much longer than the room the pane has for it',
    }) => SizedBox(
      width: 260,
      height: 400,
      child: SidePane(
        title: title,
        trailing: trailing,
        aboveDivider: above,
        footer: footer,
        body: ListView(
          children: [
            for (final id in const ['a', 'b'])
              SideRow(
                key: Key('row $id'),
                leading: const Icon(Icons.folder),
                title: id == 'a' ? long : 'Row $id',
                subtitle: id == 'a' ? '$long, and more' : 'Detail $id',
                selected: id == selected,
                onTap: () => taps?.add(id),
                trailing: const [Icon(Icons.more_vert)],
              ),
          ],
        ),
      ),
    );

    testWidgets(
      'has a title, a trailing control, controls above the divider and a footer in order',
      (tester) async {
        await tester.pumpWidget(
          _host(
            pane(
              trailing: const Icon(Icons.add, key: Key('add')),
              above: const [Text('above')],
              footer: const Text('footer'),
            ),
          ),
        );
        double top(Finder finder) => tester.getTopLeft(finder).dy;
        expect(top(find.text('Library')), lessThan(top(find.text('above'))));
        expect(top(find.text('above')), lessThan(top(find.text('Row b'))));
        expect(top(find.text('Row b')), lessThan(top(find.text('footer'))));
        expect(
          tester.getTopLeft(find.byKey(const Key('add'))).dx,
          greaterThan(tester.getTopLeft(find.text('Library')).dx),
        );
      },
    );

    testWidgets('takes its ground and the selected row from the look', (
      tester,
    ) async {
      final base = ColorScheme.fromSeed(seedColor: Colors.purple);
      final tokens = LookTokens.fromScheme(base)
          .copyWith(surface: const Color(0xFF204060));
      await tester.pumpWidget(
        _host(
          pane(),
          theme: ThemeData(colorScheme: base, extensions: [tokens]),
        ),
      );
      final ground = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(SidePane),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(ground.color, const Color(0xFF204060));
      final selected = tester.widget<Material>(
        find
            .ancestor(
              of: find.descendant(
                of: find.byKey(const Key('row a')),
                matching: find.byType(InkWell),
              ),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(selected.color, ShellLook.fromLook(tokens).selected);
    });

    testWidgets(
      'a row says it is selected, is a button, and answers a tap and Enter',
      (tester) async {
        final handle = tester.ensureSemantics();
        final taps = <String>[];
        await tester.pumpWidget(_host(pane(taps: taps)));
        expect(
          tester.getSemantics(find.byKey(const Key('row a'))),
          isSemantics(
            isSelected: true,
            hasSelectedState: true,
            isButton: true,
            hasTapAction: true,
          ),
        );
        await tester.tap(find.text('Row b'));
        expect(taps, ['b']);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        expect(taps.length, 2);
        handle.dispose();
      },
    );

    testWidgets('right to left puts the icon at the start, on the right', (
      tester,
    ) async {
      await tester.pumpWidget(_host(pane(), direction: TextDirection.rtl));
      expect(
        tester.getCenter(find.byIcon(Icons.folder).first).dx,
        greaterThan(tester.getCenter(find.text('Row b')).dx),
      );
      expect(
        tester.getCenter(find.byIcon(Icons.more_vert).first).dx,
        lessThan(tester.getCenter(find.text('Row b')).dx),
      );
    });

    testWidgets('does not overflow at twice the text size', (tester) async {
      await tester.pumpWidget(
        _host(
          pane(
            title: 'A title that is longer than the pane',
            trailing: const Icon(Icons.add),
            above: const [
              Padding(
                padding: EdgeInsets.all(8),
                child: Text('A line of controls above'),
              ),
            ],
          ),
          scale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('a finger beside the bar', () {
    Future<void> dragFrom(
      WidgetTester tester,
      Offset at,
      Offset by, {
      PointerDeviceKind kind = PointerDeviceKind.touch,
    }) async {
      final gesture = await tester.startGesture(at, kind: kind);
      await gesture.moveBy(by / 2);
      await gesture.moveBy(by / 2);
      await gesture.up();
      await tester.pumpAndSettle();
    }

    for (final direction in TextDirection.values) {
      for (final sized in SplitPart.values) {
        testWidgets('takes hold of it (${direction.name}, ${sized.name})', (
          tester,
        ) async {
          final ends = <double>[];
          await tester.pumpWidget(
            _host(
              _split(sized: sized, onEnd: ends.add),
              direction: direction,
            ),
          );
          final key = sized == SplitPart.first ? _first : _second;
          final bar = tester.getRect(find.byType(ResizeDivider));
          expect(bar.width, 5, reason: 'over both panes');
          // Toward the end of the text for the first pane, toward the start for the second: larger.
          final grows =
              (direction == TextDirection.ltr) == (sized == SplitPart.first);
          for (final x in [bar.left - 6, bar.right + 6]) {
            final before = _w(tester, key);
            final now = tester.getRect(find.byType(ResizeDivider));
            await dragFrom(
              tester,
              Offset(x + now.left - bar.left, bar.center.dy + 90),
              Offset(grows ? 40 : -40, 0),
            );
            expect(_w(tester, key), moreOrLessEquals(before + 40));
          }
          expect(ends, hasLength(2), reason: 'each drag kept once');
        });
      }
    }

    testWidgets('takes hold of one between panes one above the other', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(_split(axis: Axis.vertical, size: 200, height: 600)),
      );
      final bar = tester.getRect(find.byType(ResizeDivider));
      await dragFrom(
        tester,
        Offset(bar.left + 30, bar.bottom + 6),
        const Offset(0, 50),
      );
      expect(_h(tester, _first), moreOrLessEquals(250));
    });

    testWidgets('leaves taps, scrolls and a mouse to the panes', (
      tester,
    ) async {
      var taps = 0;
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          _split(
            first: ListView.builder(
              controller: scroll,
              itemExtent: 50,
              itemBuilder: (_, i) =>
                  TextButton(onPressed: () => taps++, child: Text('$i')),
            ),
          ),
        ),
      );
      final bar = tester.getRect(find.byType(ResizeDivider));
      final beside = Offset(bar.left - 5, bar.top + 25);
      await tester.tapAt(beside);
      await tester.pumpAndSettle();
      expect(taps, 1);
      await dragFrom(
        tester,
        beside + const Offset(0, 200),
        const Offset(0, -150),
      );
      expect(scroll.offset, greaterThan(50));
      await dragFrom(
        tester,
        beside,
        const Offset(60, 0),
        kind: PointerDeviceKind.mouse,
      );
      expect(tester.getRect(find.byType(ResizeDivider)), bar);
    });
  });

  testWidgets(
    'the bar has a mark in the outline, and the accent while it is used',
    (tester) async {
      await tester.pumpWidget(_host(_split()));
      final context = tester.element(find.byType(ResizeDivider));
      final mark = find.descendant(
        of: find.byType(ResizeDivider),
        matching: find.byType(DecoratedBox),
      );
      Color? color() =>
          (tester.widget<DecoratedBox>(mark).decoration as BoxDecoration).color;
      expect(tester.getSize(mark), const Size(4, 32));
      expect(color(), Theme.of(context).colorScheme.outline);
      await tester.tap(find.byType(ResizeDivider));
      await tester.pump(const Duration(milliseconds: 500));
      expect(color(), LookTokens.of(context).accent);
    },
  );
}

Future<void> _drag(WidgetTester tester, Finder finder, Offset offset) async {
  await tester.drag(finder, offset);
  await tester.pump(const Duration(milliseconds: 500));
}
