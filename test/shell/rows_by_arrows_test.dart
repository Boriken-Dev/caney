// The rows of a table and of a tree where arrows, OK and Back are all there is.
import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';
import 'keys_in_use.dart';

const _up = LogicalKeyboardKey.arrowUp, _down = LogicalKeyboardKey.arrowDown;
const _left = LogicalKeyboardKey.arrowLeft,
    _right = LogicalKeyboardKey.arrowRight;
const _ok = LogicalKeyboardKey.select;

final _did = <String>[];

Widget _button(String name) =>
    TextButton(onPressed: () => _did.add(name), child: Text(name));

/// [rows] among buttons on every side.
Widget _app(
  Widget rows, {
  Steering steering = Steering.arrows,
  TextDirection direction = TextDirection.ltr,
}) => MaterialApp(
  builder: (context, child) => Directionality(
    textDirection: direction,
    child: ShellReachScope(
      reach: ShellReach(steering: steering),
      child: child!,
    ),
  ),
  home: Material(
    child: Column(
      children: [
        _button('above'),
        Expanded(
          child: Row(
            children: [
              _button('before'),
              Expanded(child: rows),
              _button('after'),
            ],
          ),
        ),
        _button('below'),
      ],
    ),
  ),
);

Widget _table({
  bool opens = true,
  Set<String>? selected,
  List<String> rows = const ['one', 'two', 'three'],
  Widget? below,
  bool menu = false,
}) => ItemTable<String>(
  menu: menu ? _menu : null,
  rows: rows,
  below: below == null ? null : (_, _) => below,
  rowId: (row) => row,
  rowName: (row) => row,
  cardsBelow: 0,
  onOpen: opens ? (row) => _did.add('open $row') : null,
  selected: selected,
  onSelected: selected == null ? null : (now) => _did.add('select $now'),
  columns: [
    ItemColumn(id: 'name', label: 'Name', cell: (_, row) => Text(row)),
    ItemColumn(
      id: 'do',
      label: 'Actions',
      width: 340,
      actions: true,
      cell: (_, row) => Row(
        children: [
          if (row != 'three') ...[_button('edit $row'), _button('drop $row')],
        ],
      ),
    ),
  ],
);

List<ShellMenuItem> _menu(String item) => [
  for (final each in const ['rename', 'copy'])
    ShellMenuItem(label: each, onPressed: () => _did.add('$each $item')),
];

Widget _tree({bool menu = false}) => ItemTree<String>(
  menu: menu ? _menu : null,
  roots: const ['house', 'road'],
  children: (item) => item == 'house' ? const ['hall'] : const [],
  itemId: (item) => item,
  name: (item) => item,
  label: 'Places',
  onSelect: (item) => _did.add('choose $item'),
  row: (_, item) => TreeRow(trailing: [_button('more $item')]),
);

Future<void> _press(WidgetTester tester, List<LogicalKeyboardKey> keys) async {
  for (final key in keys) {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }
}

/// Holds [key] for [times] repeats.
Future<void> _hold(
  WidgetTester tester,
  LogicalKeyboardKey key,
  int times,
) async {
  await tester.sendKeyDownEvent(key);
  for (var i = 0; i < times; i++) {
    await tester.sendKeyRepeatEvent(key);
    await tester.pumpAndSettle();
  }
  await tester.sendKeyUpEvent(key);
  await tester.pumpAndSettle();
}

/// What OK does where the focus is now.
Future<String> _here(WidgetTester tester) async {
  _did.clear();
  await _press(tester, [_ok]);
  return _did.join(', ');
}

/// Puts the focus on the button [name] without pressing it.
Future<void> _at(WidgetTester tester, String name) async {
  Focus.of(tester.element(find.text(name))).requestFocus();
  await tester.pumpAndSettle();
}

void main() {
  setUp(keysInUse);

  setUp(_did.clear);

  for (final (name, rows, did) in [
    ('a table', _table(menu: true), 'open one'),
    ('a tree', _tree(menu: true), 'choose house'),
  ]) {
    testWidgets('$name: a held OK opens the menu of a row and presses nothing '
        'in it, and a short one is the row\'s', (tester) async {
      setSize(tester, 900, 500);
      await tester.pumpWidget(_app(rows));
      await _at(tester, 'above');
      await _press(tester, [_down]);
      expect(await _here(tester), did);
      _did.clear();
      await _hold(tester, _ok, 5);
      expect(find.text('rename'), findsOneWidget);
      expect(_did, isEmpty);
      await _press(tester, [_down, _ok]);
      expect(_did, ['copy ${did.split(' ').last}']);
      expect(find.text('rename'), findsNothing);
      // The focus is on the row again, and OK as before.
      expect(await _here(tester), did);
    });
  }

  for (final (name, rows, did) in [
    ('a table', _table(menu: true), 'open one'),
    ('a tree', _tree(menu: true), 'choose house'),
  ]) {
    testWidgets(
      '$name: Back closes the menu a held OK opened, and the focus is '
      'on the row',
      (tester) async {
        setSize(tester, 900, 500);
        await tester.pumpWidget(_app(rows));
        await _at(tester, 'above');
        await _press(tester, [_down]);
        // On the first entry, and moved in the menu.
        for (final moved in const <List<LogicalKeyboardKey>>[
          [],
          [_down],
        ]) {
          await _hold(tester, _ok, 5);
          await _press(tester, moved);
          expect(find.text('rename'), findsOneWidget);
          _did.clear();
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.text('rename'), findsNothing);
          expect(_did, isEmpty);
          expect(await _here(tester), did);
        }
      },
    );
  }

  testWidgets('a row with no menu is pressed as OK goes down', (tester) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(_app(_table()));
    await _at(tester, 'above');
    await _press(tester, [_down]);
    await tester.sendKeyDownEvent(_ok);
    expect(_did, ['open one']);
    await tester.sendKeyUpEvent(_ok);
    expect(_did, ['open one']);
  });

  testWidgets('with a keyboard Enter is a row\'s as it goes down, a menu or '
      'not', (tester) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(
      _app(_table(menu: true), steering: Steering.pointer),
    );
    await tester.tap(find.text('two'));
    await tester.pumpAndSettle();
    _did.clear();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    expect(_did, ['open two']);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
  });

  testWidgets('a table: in from above, along a row and back, and out again', (
    tester,
  ) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(_app(_table()));
    await _at(tester, 'above');
    await _press(tester, [_down]);
    expect(await _here(tester), 'open one');
    await _press(tester, [_right]);
    expect(await _here(tester), 'edit one');
    // Held it stops at the row's end; a new press goes on.
    await _hold(tester, _right, 4);
    expect(await _here(tester), 'drop one');
    await _press(tester, [_right]);
    expect(await _here(tester), 'after');
    await _press(tester, [_left]);
    expect(await _here(tester), 'open one');
    await _press(tester, [_right, _right, _left, _left]);
    expect(await _here(tester), 'open one');
    // From a button to the next row.
    await _press(tester, [_right, _down]);
    expect(await _here(tester), 'open two');
    // A row with no button.
    await _press(tester, [_down, _right]);
    expect(await _here(tester), 'after');
    await _press(tester, [_left]);
    expect(await _here(tester), 'open three');
    await _press(tester, [_down]);
    expect(await _here(tester), 'below');
    await _press(tester, [_up]);
    expect(await _here(tester), 'open three');
    await _press(tester, [_left]);
    expect(await _here(tester), 'before');
  });

  testWidgets('a held arrow stops at the edge, and a new press goes on', (
    tester,
  ) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(_app(_table()));
    await _at(tester, 'above');
    await _press(tester, [_down]);
    await _hold(tester, _down, 6);
    expect(await _here(tester), 'open three');
    await _hold(tester, _up, 6);
    expect(await _here(tester), 'open one');
    await _press(tester, [_right, _right]);
    await _hold(tester, _left, 6);
    expect(await _here(tester), 'open one');
    await _press(tester, [_up]);
    expect(await _here(tester), 'above');
  });

  testWidgets('right to left, start and end change sides', (tester) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(_app(_table(), direction: TextDirection.rtl));
    await _at(tester, 'above');
    await _press(tester, [_down, _left]);
    expect(await _here(tester), 'edit one');
    await _press(tester, [_right]);
    expect(await _here(tester), 'open one');
    await _press(tester, [_right]);
    expect(await _here(tester), 'before');
  });

  testWidgets('selecting: OK where a row does not open, else its box', (
    tester,
  ) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(_app(_table(opens: false, selected: const {})));
    await tester.tap(find.text('one'));
    await tester.pumpAndSettle();
    // The rows have keys of their own, so OK is theirs straight after a touch too.
    await _press(tester, [_ok]);
    expect(await _here(tester), 'select {one}');
    await tester.pumpWidget(_app(_table(selected: const {})));
    expect(await _here(tester), 'open one');
    await _press(tester, [_right]);
    expect(await _here(tester), 'select {one}');
    await _press(tester, [_right]);
    expect(await _here(tester), 'edit one');
  });

  testWidgets('a tree: end opens and then goes to the buttons; start comes '
      'back, closes, goes to the parent, and leaves', (tester) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(_app(_tree()));
    await _at(tester, 'above');
    await _press(tester, [_down]);
    expect(await _here(tester), 'choose house');
    await _press(tester, [_right]);
    expect(find.text('hall'), findsOneWidget);
    expect(await _here(tester), 'choose house');
    await _press(tester, [_right]);
    expect(await _here(tester), 'more house');
    // On to the row under it, from the button.
    await _press(tester, [_down, _right]);
    expect(await _here(tester), 'more hall');
    await _press(tester, [_left]);
    expect(await _here(tester), 'choose hall');
    await _press(tester, [_left]);
    expect(await _here(tester), 'choose house');
    await _press(tester, [_left]);
    expect(find.text('hall'), findsNothing);
    await _press(tester, [_left]);
    expect(await _here(tester), 'before');
  });

  testWidgets('controls on several lines are gone through line by line, a tall '
      'one with the line it begins beside', (tester) async {
    setSize(tester, 900, 500);
    Widget at(double left, double top, double height, String name) =>
        Positioned(
          left: left,
          top: top,
          width: 90,
          height: height,
          child: _button(name),
        );
    await tester.pumpWidget(
      _app(
        _table(
          rows: const ['three'],
          below: SizedBox(
            height: 100,
            child: Stack(
              children: [
                at(0, 50, 30, 'under'),
                at(200, 10, 80, 'tall'),
                at(0, 0, 30, 'first'),
                at(100, 50, 30, 'last'),
              ],
            ),
          ),
        ),
      ),
    );
    await _at(tester, 'above');
    await _press(tester, [_down]);
    final gone = <String>[];
    for (var i = 0; i < 4; i++) {
      await _press(tester, [_right]);
      gone.add(await _here(tester));
    }
    expect(gone, ['first', 'tall', 'under', 'last']);
  });

  testWidgets('right after a jump to a row not drawn yet, the arrow to its end '
      'stays in the rows', (tester) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(
      _app(_table(rows: [for (var i = 0; i < 400; i++) 'r$i'])),
    );
    await _at(tester, 'above');
    await _press(tester, [_down]);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.sendKeyEvent(_right);
    await tester.pumpAndSettle();
    expect(await _here(tester), 'open r399');
    await _press(tester, [_right]);
    expect(await _here(tester), 'edit r399');
  });

  testWidgets('with a pointer the arrows stay in the rows as they did', (
    tester,
  ) async {
    setSize(tester, 900, 500);
    await tester.pumpWidget(_app(_table(), steering: Steering.pointer));
    await tester.tap(find.text('one'));
    await tester.pumpAndSettle();
    await _press(tester, [_up, _down, _down, _down, _down]);
    expect(await _here(tester), 'open three');
  });
}
