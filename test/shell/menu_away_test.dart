// A press beside an open menu closes it, also on what the menu is of, and does what it does with no menu open.
import 'package:caney/shell.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

final _did = <String>[];

ShellMenuItems _items(String of) =>
    () => [
      ShellMenuItem(label: 'Stop $of', onPressed: () => _did.add('Stop $of')),
      ShellMenuItem(label: 'Name $of', onPressed: () => _did.add('Name $of')),
    ];

Widget _more(String of) => ToolMenu(
  icon: Icons.more_horiz,
  tooltip: 'More for $of',
  items: _items(of),
);

final _places = <String, Widget>{
  'areas': ListView(
    children: [
      for (var i = 0; i < 10; i++)
        MenuArea(
          items: _items('$i'),
          child: SideRow(
            title: 'Host $i',
            onTap: () => _did.add('open $i'),
            trailing: [_more('$i')],
          ),
        ),
    ],
  ),
  'a table': ItemTable<int>(
    rows: [for (var i = 0; i < 10; i++) i],
    rowId: (row) => '$row',
    rowName: (row) => 'Row $row',
    onOpen: (row) => _did.add('open $row'),
    menu: (row) => _items('$row')(),
    columns: [
      ItemColumn(
        id: 'name',
        label: 'Name',
        cell: (_, row) => Text('Host $row'),
      ),
      ItemColumn(
        id: 'more',
        label: 'More',
        actions: true,
        cell: (_, row) => _more('$row'),
      ),
    ],
  ),
  'a tree': ItemTree<int>(
    roots: [for (var i = 0; i < 10; i++) i],
    children: (_) => const [],
    itemId: (item) => '$item',
    name: (item) => 'Host $item',
    onSelect: (item) => _did.add('open $item'),
    menu: (item) => _items('$item')(),
    row: (_, item) => TreeRow(trailing: [_more('$item')]),
  ),
  'tabs': Align(
    alignment: Alignment.topCenter,
    child: TabStrip(
      label: 'Hosts',
      tabs: [
        for (var i = 0; i < 6; i++)
          ShellTab(id: '$i', label: 'Host $i', icon: Icons.computer),
      ],
      selected: '0',
      onSelect: (id) => _did.add('open $id'),
      menu: (id) => _items(id)(),
    ),
  ),
};

Future<void> _press(
  WidgetTester tester,
  Finder at, {
  int buttons = kPrimaryMouseButton,
}) async {
  await tester.tapAt(
    tester.getCenter(at),
    buttons: buttons,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(_did.clear);

  for (final MapEntry(key: what, value: place) in _places.entries) {
    group('$what:', () {
      Future<void> show(WidgetTester tester) async {
        setSize(tester, 1100, 800);
        await tester.pumpWidget(host(Material(child: place)));
      }

      testWidgets('a press on another closes the menu and is that one\'s', (
        tester,
      ) async {
        await show(tester);
        await _press(tester, find.text('Host 1'), buttons: kSecondaryButton);
        expect(find.text('Stop 1'), findsOneWidget);
        await _press(tester, find.text('Host 5'));
        expect(find.text('Stop 1'), findsNothing);
        expect(_did, ['open 5']);
      });

      testWidgets('a press on the one it is of closes it', (tester) async {
        await show(tester);
        await _press(tester, find.text('Host 5'), buttons: kSecondaryButton);
        // Its start, which the menu that opened at its middle does not cover.
        await tester.tapAt(
          tester.getTopLeft(find.text('Host 5')) + const Offset(2, 2),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(find.text('Stop 5'), findsNothing);
        expect(_did, ['open 5']);
      });

      testWidgets('the right button on another brings that one\'s', (
        tester,
      ) async {
        await show(tester);
        await _press(tester, find.text('Host 1'), buttons: kSecondaryButton);
        await _press(tester, find.text('Host 5'), buttons: kSecondaryButton);
        expect(find.text('Stop 1'), findsNothing);
        expect(find.text('Stop 5'), findsOneWidget);
      });

      if (what == 'tabs') return;

      testWidgets('a press beside a button\'s menu closes it', (tester) async {
        await show(tester);
        await _press(tester, find.byTooltip('More for 1'));
        expect(find.text('Stop 1'), findsOneWidget);
        await _press(tester, find.text('Host 1'));
        expect(find.text('Stop 1'), findsNothing);
        expect(_did, ['open 1']);
      });

      testWidgets('of a row\'s menu and its button\'s one is open', (
        tester,
      ) async {
        await show(tester);
        await _press(tester, find.text('Host 5'), buttons: kSecondaryButton);
        await _press(tester, find.byTooltip('More for 1'));
        expect(find.text('Stop 5'), findsNothing);
        expect(find.text('Stop 1'), findsOneWidget);
        await _press(tester, find.byTooltip('More for 1'));
        expect(find.text('Stop 1'), findsNothing);
        expect(_did, isEmpty);
      });
    });
  }
}
