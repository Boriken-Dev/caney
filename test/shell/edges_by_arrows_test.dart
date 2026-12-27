// Where an arrow goes that finds nothing more in its part of the frame: from the rail into the section, from a list to its detail
// and back, and out of the section to what is around it.
import 'package:caney/caney.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

const _up = LogicalKeyboardKey.arrowUp, _down = LogicalKeyboardKey.arrowDown;
const _left = LogicalKeyboardKey.arrowLeft,
    _right = LogicalKeyboardKey.arrowRight;

Widget _button(String name) => TextButton(onPressed: () {}, child: Text(name));

/// Runs beside the one that is chosen, whose page has two buttons, under a head of the section's own.
class _Runs extends StatefulWidget {
  const _Runs({this.chosen});

  final String? chosen;

  @override
  State<_Runs> createState() => _RunsState();
}

class _RunsState extends State<_Runs> {
  late String? chosen = widget.chosen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _button('new'),
      Expanded(
        child: ListDetail(
          listMin: 200,
          detailMin: 200,
          size: 300,
          onClose: () => setState(() => chosen = null),
          list: ItemTable<String>(
            rows: [for (var i = 0; i < 40; i++) 'run $i'],
            rowId: (row) => row,
            current: chosen,
            cardsBelow: 0,
            onOpen: (row) => setState(() => chosen = row),
            columns: [
              ItemColumn(
                id: 'name',
                label: 'Name',
                cell: (_, row) => Text(row),
              ),
            ],
          ),
          detail: chosen == null
              ? null
              : Column(
                  children: [_button('stop $chosen'), _button('drop $chosen')],
                ),
        ),
      ),
    ],
  );
}

Widget _app({
  Steering steering = Steering.arrows,
  String? chosen = 'run 30',
  Widget? head,
  Widget? foot,
  TextDirection direction = TextDirection.ltr,
  ShellLayout? layout,
}) => MaterialApp(
  builder: (context, child) => Directionality(
    textDirection: direction,
    child: ShellReachScope(
      reach: ShellReach(steering: steering),
      child: child!,
    ),
  ),
  home: ShellFrame(
    layout: layout ?? ShellLayout(),
    topBar: SizedBox(height: 48, child: Row(children: [_button('search')])),
    railHead: head,
    railFoot: foot,
    statusBar: foot == null
        ? null
        : SizedBox(height: 40, child: Row(children: [_button('status')])),
    sections: [
      AppSection(
        id: 'runs',
        label: 'Runs',
        icon: Icons.list,
        main: (_) => _Runs(chosen: chosen),
      ),
      AppSection(
        id: 'about',
        label: 'About',
        icon: Icons.info,
        main: (_) => Column(children: [_button('one'), _button('two')]),
      ),
    ],
  ),
);

Future<void> _press(WidgetTester tester, List<LogicalKeyboardKey> keys) async {
  for (final key in keys) {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }
}

/// The words of the button that has the focus, `row` and the row for a table, or `rail` and the section.
String _where(WidgetTester tester) {
  final node = FocusManager.instance.primaryFocus!;
  final name = node.debugLabel ?? '';
  if (name.startsWith('section ')) return 'rail ${name.substring(8)}';
  if (name == 'rows') return 'row ${_row(tester)}';
  final text = find.descendant(
    of: find.byElementPredicate((element) => element == node.context),
    matching: find.byType(Text),
  );
  return text.evaluate().isEmpty
      ? '$node'
      : tester.widget<Text>(text.first).data!;
}

/// The row the keyboard is at, by the ring around it.
String? _row(WidgetTester tester) {
  for (final box in find.byType(DecoratedBox).evaluate()) {
    final decoration = (box.widget as DecoratedBox).decoration;
    final border = decoration is BoxDecoration ? decoration.border : null;
    if (border is! Border || border.top.width < 2) continue;
    if (border.top.color.a == 0) continue;
    final text = find.descendant(
      of: find.byElementPredicate((element) => element == box),
      matching: find.byType(Text),
    );
    if (text.evaluate().isNotEmpty) return tester.widget<Text>(text.first).data;
  }
  return null;
}

void main() {
  Future<void> start(WidgetTester tester, Widget app) async {
    setSize(tester, 1200, 700);
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
  }

  testWidgets('the first arrow comes to the chosen row, not to the rail', (
    tester,
  ) async {
    await start(tester, _app());
    await _press(tester, [_down]);
    expect(_where(tester), startsWith('row'));
    expect(find.text('run 30').hitTestable(), findsOneWidget);
    await _press(tester, [_down, LogicalKeyboardKey.select]);
    expect(find.text('stop run 31'), findsOneWidget);
  });

  group('a rail of icons', () {
    Future<void> television(WidgetTester tester, Widget app) async {
      setSize(tester, 960, 540);
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
    }

    Finder label(String name) => find.descendant(
      of: find.byType(SectionRail),
      matching: find.text(name),
    );
    double rail(WidgetTester tester) =>
        tester.getSize(find.byType(SectionRail)).width;

    for (final direction in TextDirection.values) {
      testWidgets('says its names while the keys are in it, over the section: '
          '${direction.name}', (tester) async {
        final (toEnd, toStart) = direction == TextDirection.ltr
            ? (_right, _left)
            : (_left, _right);
        await television(tester, _app(chosen: null, direction: direction));
        final section = tester.getRect(find.byType(_Runs));
        expect(label('Runs'), findsNothing);
        await _press(tester, [toEnd, toStart]);
        expect(_where(tester), 'rail runs');
        expect(_row(tester), 'Runs', reason: 'the ring is there as it opens');
        expect(rail(tester), 226);
        expect(label('About').hitTestable(), findsOneWidget);
        expect(tester.getRect(find.byType(_Runs)), section);
        await _press(tester, [_down, LogicalKeyboardKey.select]);
        expect(_where(tester), 'rail about');
        await _press(tester, [toEnd]);
        expect(_where(tester), 'one');
        expect((rail(tester), label('Runs').evaluate().length), (56, 0));
      });
    }

    testWidgets('is left up and down by its own ends, not into the section '
        'it lies over', (tester) async {
      await television(tester, _app(chosen: 'run 3', foot: _button('foot')));
      // Beside the table are the foot of the rail, and the bar under both, which only touches its corner.
      await _press(tester, [_down, _left]);
      expect((_where(tester), rail(tester)), ('foot', 226));
      await _press(tester, [_down]);
      expect(_where(tester), 'status');
      await _press(tester, [_up]);
      expect(_where(tester), 'foot');
      await _press(tester, [_up]);
      expect(_where(tester), 'rail runs');
      await _press(tester, [_down]);
      expect(_where(tester), 'rail about');
      await _press(tester, [_down]);
      expect(_where(tester), 'foot');
      await _press(tester, [_up, _up, _up]);
      expect(_where(tester), 'search');
    });

    testWidgets('that the person folded stays folded', (tester) async {
      final layout = ShellLayout()..setRailLabelled(false);
      await television(tester, _app(chosen: null, layout: layout));
      await _press(tester, [_right, _left]);
      expect((_where(tester), rail(tester)), ('rail runs', 56));
    });

    testWidgets('stays as it is with a pointer', (tester) async {
      await television(tester, _app(steering: Steering.pointer));
      Focus.of(
        tester.element(
          find.descendant(
            of: find.byType(SectionRail),
            matching: find.byIcon(Icons.list),
          ),
        ),
      ).requestFocus();
      await tester.pumpAndSettle();
      expect((_where(tester), rail(tester)), ('rail runs', 56));
    });
  });

  testWidgets('with nothing chosen the first arrow comes to the first thing of '
      'the section', (tester) async {
    await start(tester, _app(chosen: null));
    await _press(tester, [_right]);
    expect(_where(tester), 'new');
  });

  for (final direction in TextDirection.values) {
    final (toEnd, toStart) = direction == TextDirection.ltr
        ? (_right, _left)
        : (_left, _right);
    testWidgets(
      'from the list to its detail, back to the row, to the rail, and '
      'in again: ${direction.name}',
      (tester) async {
        await start(tester, _app(direction: direction));
        await _press(tester, [_down, _up, toEnd]);
        expect(_where(tester), 'stop run 30');
        await _press(tester, [_down]);
        expect(_where(tester), 'drop run 30');
        await _press(tester, [toStart]);
        expect(_where(tester), startsWith('row'));
        await _press(tester, [toEnd]);
        expect(_where(tester), 'drop run 30');
        await _press(tester, [toStart, toStart]);
        expect(_where(tester), 'rail runs');
        await _press(tester, [toStart]);
        expect(_where(tester), 'rail runs');
        await _press(tester, [toEnd]);
        expect(_where(tester), startsWith('row'));
        expect(find.text('run 29').hitTestable(), findsOneWidget);
      },
    );
  }

  testWidgets(
    'up from the first row to what is over the list, then the bar, and '
    'there it ends',
    (tester) async {
      await start(tester, _app(chosen: 'run 0'));
      await _press(tester, [_down, _up]);
      expect(_where(tester), 'new');
      await _press(tester, [_up]);
      expect(_where(tester), 'search');
      await _press(tester, [_up]);
      expect(_where(tester), 'search');
    },
  );

  testWidgets('another section is entered where it was left', (tester) async {
    await start(tester, _app());
    await _press(tester, [_down, _left, _down]);
    expect(_where(tester), 'rail about');
    await _press(tester, [LogicalKeyboardKey.select, _right]);
    expect(_where(tester), 'one');
    await _press(tester, [_down, _left, _right]);
    expect(_where(tester), 'two');
    await _press(tester, [_left, _up, LogicalKeyboardKey.select, _right]);
    expect(_where(tester), startsWith('row'));
  });

  testWidgets('a held arrow stops at the edge of the list', (tester) async {
    await start(tester, _app());
    await _press(tester, [_down, _right]);
    await tester.sendKeyDownEvent(_left);
    for (var i = 0; i < 5; i++) {
      await tester.sendKeyRepeatEvent(_left);
    }
    await tester.sendKeyUpEvent(_left);
    await tester.pumpAndSettle();
    expect(_where(tester), startsWith('row'));
  });

  testWidgets('two things beside each other over the rail are gone along', (
    tester,
  ) async {
    await start(
      tester,
      _app(
        head: Row(
          children: [
            for (final name in ['a', 'b'])
              SizedBox(
                width: 28,
                child: InkWell(onTap: () {}, child: Text(name)),
              ),
          ],
        ),
      ),
    );
    await _press(tester, [_down, _left]);
    Focus.of(tester.element(find.text('a'))).requestFocus();
    await tester.pump();
    await _press(tester, [_right]);
    expect(_where(tester), 'b');
    await _press(tester, [_right]);
    expect(_where(tester), startsWith('row'));
  });

  testWidgets('a held arrow goes from no part of the frame into another', (
    tester,
  ) async {
    await start(tester, _app());
    Future<void> hold(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(key);
      for (var i = 0; i < 50; i++) {
        await tester.sendKeyRepeatEvent(key);
        await tester.pump();
      }
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();
    }

    // Up through the section, not into the bar.
    await _press(tester, [_down]);
    await hold(_up);
    expect(_where(tester), startsWith('row'));
    await _press(tester, [_up]);
    expect(_where(tester), 'new');
    // From the bar the first press comes to the section, and its repeats stay there.
    await _press(tester, [_up]);
    expect(_where(tester), 'search');
    // The repeats of a press that began elsewhere.
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyDownEvent(_up);
      await tester.sendKeyRepeatEvent(_down);
      await tester.sendKeyUpEvent(_up);
      await tester.pumpAndSettle();
      expect(_where(tester), 'search');
    }
  });

  testWidgets('the first arrow after a detail opened as a page over its list '
      'comes into it, not to what is over both', (tester) async {
    setSize(tester, 390, 700);
    await tester.pumpWidget(_app(chosen: null));
    await tester.pumpAndSettle();
    await tester.tap(find.text('run 3'));
    await tester.pumpAndSettle();
    await _press(tester, [_down]);
    expect(_where(tester), 'stop run 3');
  });

  testWidgets('with a pointer the frame builds nothing as the keys come into '
      'the rail', (tester) async {
    var builds = 0;
    setSize(tester, 1200, 700);
    await tester.pumpWidget(
      MaterialApp(
        home: ShellFrame(
          layout: ShellLayout(),
          sections: [
            for (final id in ['a', 'b'])
              AppSection(
                id: id,
                label: id,
                icon: Icons.list,
                side: (_) {
                  builds++;
                  return const SizedBox();
                },
                main: (_) => _button('in $id'),
              ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final before = builds;
    for (var i = 0; i < 5; i++) {
      Focus.of(tester.element(find.text('in a'))).requestFocus();
      await tester.pump();
      FocusManager.instance.rootScope.descendants
          .firstWhere((node) => node.debugLabel == 'section b')
          .requestFocus();
      await tester.pump();
    }
    expect(builds, before);
  });

  testWidgets('with a pointer an arrow at the end of a list goes nowhere', (
    tester,
  ) async {
    await start(tester, _app(steering: Steering.pointer));
    await tester.tap(find.text('new'));
    Focus.of(tester.element(find.text('stop run 30'))).requestFocus();
    await tester.pump();
    await _press(tester, [_left]);
    expect(_where(tester), 'stop run 30');
  });
}
