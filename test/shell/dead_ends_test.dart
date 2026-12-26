// Screens walked with arrows alone: everything a person can press is come to from everything else, and under a sheet, a menu or a
// dialog everything in it and nothing beneath.
import 'package:caney/caney.dart';
import 'package:caney/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

const _down = LogicalKeyboardKey.arrowDown;

Widget _button(String name, [VoidCallback? press]) =>
    TextButton(onPressed: press ?? () {}, child: Text(name));

Widget _buttons(List<String> names) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [for (final each in names) _button(each)],
);

Widget _table({String? current}) => ItemTable<String>(
  rows: const ['one', 'two', 'three'],
  rowId: (row) => row,
  current: current,
  cardsBelow: 0,
  onOpen: (_) {},
  columns: [
    ItemColumn(id: 'name', label: 'Name', cell: (_, row) => Text(row)),
    ItemColumn(
      id: 'do',
      label: 'Actions',
      actions: true,
      cell: (_, row) => _button('edit $row'),
    ),
  ],
);

Widget _listDetail({required bool page, bool within = false, Widget? detail}) =>
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _button('over the list'),
        Expanded(
          child: ListDetail(
            listMin: page ? 2000 : 150,
            detailMin: 150,
            size: 260,
            onClose: () {},
            list: _table(current: 'two'),
            detail: within
                ? _listDetail(page: false)
                : detail ?? _buttons(['first of it', 'last of it']),
          ),
        ),
      ],
    );

final _text = ListView(
  children: [for (var i = 0; i < 100; i++) Text('line $i')],
);

typedef _Shape = ({Size size, TextDirection direction});

final _shapes = <_Shape>[
  for (final size in const [Size(1280, 720), Size(960, 540)])
    for (final direction in TextDirection.values)
      (size: size, direction: direction),
];

Widget _app(
  Widget section, {
  TextDirection direction = TextDirection.ltr,
  ShellLayout? layout,
  bool rail = true,
  bool bars = true,
  Widget Function(BuildContext)? side,
  bool panels = false,
}) => MaterialApp(
  builder: (context, child) => Directionality(
    textDirection: direction,
    child: ShellReachScope(reach: const ShellReach.television(), child: child!),
  ),
  home: ShellFrame(
    layout: layout ?? ShellLayout(),
    topBar: bars
        ? SizedBox(height: 48, child: Row(children: [_button('search')]))
        : null,
    statusBar: bars
        ? SizedBox(height: 40, child: Row(children: [_button('status')]))
        : null,
    railFoot: rail ? _button('foot') : null,
    right: panels
        ? ShellPanel(title: 'Right', body: (_) => _buttons(['in right']))
        : null,
    bottom: panels
        ? ShellPanel(title: 'Bottom', body: (_) => _buttons(['in bottom']))
        : null,
    sections: [
      AppSection(
        id: 'one',
        label: 'One',
        icon: Icons.list,
        side: side,
        main: (_) => section,
      ),
      if (rail)
        AppSection(
          id: 'two',
          label: 'Two',
          icon: Icons.info,
          main: (_) => _button('two'),
        ),
    ],
  ),
);

Future<ArrowWalk> _walk(WidgetTester tester, {int within = 8}) =>
    walkWithArrows((key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }, within: within);

Future<void> _start(WidgetTester tester, Widget app, Size size) async {
  setSize(tester, size.width, size.height);
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

/// Everything there is come to and left, [names] among it.
Future<void> _whole(
  WidgetTester tester,
  List<String> names, {
  int within = 8,
}) async {
  final walk = await _walk(tester, within: within);
  expect(walk.missed, isEmpty, reason: '$walk');
  expect(walk.traps, isEmpty, reason: '$walk');
  for (final name in names) {
    expect(walk.reached, contains(contains(name)), reason: '$walk');
  }
}

void main() {
  for (final (:size, :direction) in _shapes) {
    final shape = '${size.width.round()} wide, ${direction.name}';

    group(shape, () {
      for (final (x, y) in [
        for (final y in const [-1.0, 0.0, 1.0])
          for (final x in const [-1.0, 0.0, 1.0]) (x, y),
      ]) {
        testWidgets('one button at $x, $y', (tester) async {
          await _start(
            tester,
            _app(
              Align(alignment: Alignment(x, y), child: _button('alone')),
              direction: direction,
            ),
            size,
          );
          await _whole(tester, [
            'alone',
            'search',
            'status',
            'foot',
            'section two',
          ]);
        });
      }

      for (final slot in PanelSlot.values) {
        testWidgets('one button and the ${slot.name} panel', (tester) async {
          final layout = ShellLayout();
          await _start(
            tester,
            _app(
              Align(alignment: Alignment.topLeft, child: _button('alone')),
              direction: direction,
              layout: layout,
              panels: true,
            ),
            size,
          );
          layout.setPanelOpen(slot, true);
          await tester.pumpAndSettle();
          await _whole(tester, ['in ${slot.name}']);
        });
      }

      testWidgets('a pane at the side', (tester) async {
        await _start(
          tester,
          _app(
            _buttons(['alone']),
            direction: direction,
            side: (_) => _table(current: 'two'),
          ),
          size,
        );
        await _whole(tester, ['alone', 'edit three', 'section two']);
      });

      for (final page in [false, true]) {
        testWidgets('a list and its detail, ${page ? 'a page' : 'beside'}', (
          tester,
        ) async {
          await _start(
            tester,
            _app(_listDetail(page: page), direction: direction),
            size,
          );
          await _whole(tester, ['over the list', 'last of it', 'section two']);
        });
      }

      testWidgets('text alone, short', (tester) async {
        await _start(
          tester,
          _app(const Center(child: Text('Nothing here')), direction: direction),
          size,
        );
        await _whole(tester, ['search', 'status', 'foot', 'section two']);
      });
    });
  }

  testWidgets('a list whose detail is a list with one', (tester) async {
    await _start(
      tester,
      _app(_listDetail(page: false, within: true)),
      const Size(1280, 720),
    );
    await _whole(tester, ['last of it', 'section two']);
  });

  testWidgets('a section alone, with nothing around it', (tester) async {
    await _start(
      tester,
      _app(_buttons(['a', 'b']), rail: false, bars: false),
      const Size(960, 540),
    );
    await _whole(tester, ['a', 'b']);
  });

  final opened = <String, void Function(BuildContext)>{
    'a sheet': (context) => showModalBottomSheet<void>(
      context: context,
      builder: (_) => _buttons(['yes', 'no']),
    ),
    'a menu': (context) => showMenu<String>(
      context: context,
      position: RelativeRect.fill,
      items: const [
        PopupMenuItem(value: 'yes', child: Text('yes')),
        PopupMenuItem(value: 'no', child: Text('no')),
      ],
    ),
    for (final root in [true, false])
      'a dialog of the ${root ? 'app' : 'section'}': (context) =>
          showDialog<void>(
            context: context,
            useRootNavigator: root,
            builder: (_) =>
                AlertDialog(actions: [_button('yes'), _button('no')]),
          ),
  };
  for (final MapEntry(key: name, value: open) in opened.entries) {
    testWidgets('under $name nothing is come to', (tester) async {
      var times = 0;
      await _start(
        tester,
        _app(
          Builder(
            builder: (context) => Center(
              child: _button('open', () {
                times++;
                open(context);
              }),
            ),
          ),
        ),
        const Size(1280, 720),
      );
      await tester.sendKeyEvent(_down);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(times, 1);
      await _whole(tester, ['yes', 'no']);
      final walk = await _walk(tester);
      expect(walk.reached, hasLength(2), reason: '$walk');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      expect(times, 1);
    });
  }

  testWidgets('a slider is come to and left', (tester) async {
    await _start(
      tester,
      _app(
        Column(
          children: [
            _button('before'),
            Slider(value: .5, onChanged: (_) {}),
            _button('after'),
          ],
        ),
      ),
      const Size(1280, 720),
    );
    await _whole(tester, ['before', 'after', 'section two']);
  });

  group('text longer than the screen', () {
    ScrollPosition at(WidgetTester tester) => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byWidget(_text),
            matching: find.byType(Scrollable),
          ),
        )
        .position;

    Future<void> read(WidgetTester tester) async {
      for (var i = 0; i < 30 && at(tester).extentAfter > 0; i++) {
        final before = at(tester).pixels;
        await tester.sendKeyEvent(_down);
        await tester.pumpAndSettle();
        // Nothing of it is passed over.
        expect(
          at(tester).pixels - before,
          inInclusiveRange(1, at(tester).viewportDimension / 2),
        );
      }
      expect(find.text('line 99'), findsOneWidget);
    }

    testWidgets('is read with arrows, and left', (tester) async {
      await _start(tester, _app(_text), const Size(960, 540));
      await read(tester);
      // At its end Down stays; to the sides is what is there.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      await _whole(tester, ['section two', 'search', 'foot'], within: 30);
    });

    testWidgets('is read from the button over it', (tester) async {
      await _start(
        tester,
        _app(
          Column(
            children: [
              _button('close'),
              Expanded(child: _text),
            ],
          ),
        ),
        const Size(960, 540),
      );
      await tester.sendKeyEvent(_down);
      await tester.pumpAndSettle();
      await read(tester);
      await _whole(tester, ['close', 'search', 'section two'], within: 30);
    });

    testWidgets('is not passed over between two buttons', (tester) async {
      await _start(
        tester,
        _app(
          SingleChildScrollView(
            child: Column(
              children: [
                _button('first'),
                for (var i = 0; i < 100; i++) Text('line $i'),
                _button('last'),
              ],
            ),
          ),
        ),
        const Size(960, 540),
      );
      await tester.sendKeyEvent(_down);
      await tester.pumpAndSettle();
      final around = find.ancestor(
        of: find.text('first'),
        matching: find.byType(Scrollable),
      );
      final position = tester.state<ScrollableState>(around.first).position;
      bool atLast() =>
          Focus.of(tester.element(find.text('last'))).hasPrimaryFocus;
      for (var i = 0; i < 30 && !atLast(); i++) {
        final before = position.pixels;
        await tester.sendKeyEvent(_down);
        await tester.pumpAndSettle();
        expect(
          position.pixels - before,
          lessThan(position.viewportDimension / 2),
        );
      }
      expect(atLast(), isTrue);
      expect(position.extentAfter, lessThan(10));
    });
  });

  testWidgets('a pushed page is come to, with what is around it', (
    tester,
  ) async {
    await _start(
      tester,
      _app(
        Builder(
          builder: (context) => _button(
            'open',
            () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => Material(child: _buttons(['yes', 'no'])),
              ),
            ),
          ),
        ),
      ),
      const Size(1280, 720),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(_down);
    await tester.pumpAndSettle();
    await _whole(tester, ['yes', 'no', 'section two', 'search']);
    final walk = await _walk(tester);
    expect(walk.reached, isNot(contains(contains('open'))), reason: '$walk');
  });

  // What lies over a part of the screen, as a notice does, is come to only where nothing else is that way.
  for (final beneath in const [true, false]) {
    testWidgets('a notice over a part, ${beneath ? 'with' : 'without'} a '
        'button beneath the part', (tester) async {
      await _start(
        tester,
        _app(
          bars: false,
          Column(
            children: [
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: FocusScope(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: _button('in the part'),
                        ),
                      ),
                    ),
                    Align(child: _button('notice')),
                  ],
                ),
              ),
              if (beneath) _button('beneath'),
            ],
          ),
        ),
        const Size(1280, 720),
      );
      Focus.of(tester.element(find.text('in the part'))).requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(_down);
      await tester.pumpAndSettle();
      final to = find.text(beneath ? 'beneath' : 'notice');
      expect(Focus.of(tester.element(to)).hasPrimaryFocus, isTrue);
    });
  }

  testWidgets('from the rail back into a detail over its list whose content '
      'is another by then, not to what is over the list', (tester) async {
    await _start(tester, _app(_listDetail(page: true)), const Size(1280, 720));
    Focus.of(tester.element(find.text('first of it'))).requestFocus();
    await tester.pumpAndSettle();
    FocusManager.instance.rootScope.descendants
        .firstWhere((node) => node.debugLabel == 'section one')
        .requestFocus();
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      _app(_listDetail(page: true, detail: Row(children: [_button('new')]))),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    final to = tester.element(find.text('new'));
    expect(Focus.of(to).hasPrimaryFocus, isTrue);
  });
}
