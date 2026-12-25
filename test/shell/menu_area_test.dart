// MenuArea and ItemTable.menu: the right button, a held finger, the keys and a screen reader open the menu; presses, scrolling, text and what
// lies further in keep theirs.
import 'package:caney/links.dart';
import 'package:caney/shell.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

final _did = <String>[];

ShellMenuItem _entry(String label) =>
    ShellMenuItem(label: label, onPressed: () => _did.add(label));

ShellMenuItems _items(String of) =>
    () => [_entry('Stop $of'), _entry('Name $of')];

Widget _rows({int count = 40}) => Material(
  child: ListView(
    children: [
      for (var i = 0; i < count; i++)
        MenuArea(
          items: _items('$i'),
          child: SideRow(
            title: 'Host $i',
            onTap: () => _did.add('open $i'),
            trailing: [
              ToolMenu(
                icon: Icons.more_horiz,
                tooltip: 'More for $i',
                items: _items('$i'),
              ),
            ],
          ),
        ),
    ],
  ),
);

Future<void> _right(WidgetTester tester, Offset at) async {
  await tester.tapAt(
    at,
    buttons: kSecondaryMouseButton,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
}

Future<void> _menuKey(WidgetTester tester, {bool f10 = false}) async {
  if (f10) {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  } else {
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
  }
  await tester.pumpAndSettle();
}

Future<void> _escape(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

/// The room of an entry of the open menu.
Rect _menu(WidgetTester tester, String entry) => tester.getRect(
  find.ancestor(of: find.text(entry), matching: find.byType(TextButton)),
);

/// Puts the keyboard at what is around [finder].
Future<FocusNode> _focus(WidgetTester tester, Finder finder) async {
  final node = Focus.of(tester.element(finder))..requestFocus();
  await tester.pumpAndSettle();
  expect(node.hasPrimaryFocus, isTrue);
  return node;
}

final _action = CustomSemanticsAction(label: const ShellWords().openMenu);

void main() {
  setUp(_did.clear);

  testWidgets('the right button opens it at the pointer, and a press is the '
      'row\'s', (tester) async {
    await tester.pumpWidget(host(_rows()));
    final node = await _focus(tester, find.text('Host 1'));
    final at = tester.getCenter(find.text('Host 3'));
    await _right(tester, at);
    expect(find.text('Stop 3'), findsOneWidget);
    expect(find.text('Stop 2'), findsNothing);
    expect(_menu(tester, 'Stop 3').left, closeTo(at.dx, 1));
    expect(_menu(tester, 'Stop 3').top, inInclusiveRange(at.dy, at.dy + 12));
    expect(_did, isEmpty);
    await tester.tap(find.text('Stop 3'));
    await tester.pumpAndSettle();
    expect(_did, ['Stop 3']);
    expect(node.hasPrimaryFocus, isTrue, reason: 'where the keyboard was');
    await tester.tap(find.text('Host 3'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(_did, ['Stop 3', 'open 3']);
  });

  testWidgets('a held finger opens it there; a drag scrolls and a tap is the '
      'row\'s', (tester) async {
    await tester.pumpWidget(host(_rows()));
    final at = tester.getCenter(find.text('Host 3'));
    await tester.longPressAt(at);
    await tester.pumpAndSettle();
    expect(_menu(tester, 'Name 3').left, closeTo(at.dx, 1));
    expect(_did, isEmpty);
    await _escape(tester);
    await tester.drag(find.text('Host 3'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('Host 3').hitTestable(), findsNothing);
    expect(find.textContaining('Stop'), findsNothing);
    await tester.tap(find.text('Host 9'));
    await tester.pumpAndSettle();
    expect(_did, ['open 9']);
    // A mouse held down is a press that takes its time.
    final mouse = await tester.startGesture(
      tester.getCenter(find.text('Host 9')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Stop'), findsNothing);
    await mouse.up();
  });

  for (final f10 in [true, false]) {
    testWidgets('${f10 ? 'Shift+F10' : 'the menu key'} opens it under the row, '
        'or under the control in it that has the focus', (tester) async {
      await tester.pumpWidget(host(_rows()));
      final row = await _focus(tester, find.text('Host 2'));
      await _menuKey(tester, f10: f10);
      var at = tester.getRect(find.byType(SideRow).at(2));
      expect(_menu(tester, 'Stop 2').left, closeTo(at.left + 8, 1));
      expect(
        _menu(tester, 'Stop 2').top,
        inInclusiveRange(at.bottom, at.bottom + 12),
      );
      await _escape(tester);
      expect(find.text('Stop 2'), findsNothing);
      expect(row.hasPrimaryFocus, isTrue);

      final button = await _focus(tester, find.byIcon(Icons.more_horiz).at(2));
      await _menuKey(tester, f10: f10);
      at = tester.getRect(find.byType(IconButton).at(2));
      expect(_menu(tester, 'Stop 2').top, greaterThanOrEqualTo(at.bottom - 1));
      expect(_menu(tester, 'Stop 2').right, greaterThan(at.left));
      await tester.tap(find.text('Name 2'));
      await tester.pumpAndSettle();
      expect(_did, ['Name 2']);
      expect(button.hasPrimaryFocus, isTrue);
    });
  }

  testWidgets('right to left, the keys open it at the right end', (
    tester,
  ) async {
    await tester.pumpWidget(host(_rows(), direction: TextDirection.rtl));
    await _focus(tester, find.text('Host 2'));
    await _menuKey(tester);
    final at = tester.getRect(find.byType(SideRow).at(2));
    expect(_menu(tester, 'Stop 2').right, closeTo(at.right - 8, 40));
  });

  testWidgets('of two, and of a link in one, the inner has its menu', (
    tester,
  ) async {
    final link = FocusNode();
    addTearDown(link.dispose);
    await tester.pumpWidget(
      host(
        Material(
          child: MenuArea(
            items: _items('outer'),
            child: Column(
              children: [
                const TextButton(onPressed: null, child: Text('off')),
                MenuArea(
                  items: _items('inner'),
                  child: TextButton(onPressed: () {}, child: const Text('in')),
                ),
                AppLink(
                  onOpen: () {},
                  focusNode: link,
                  menu: _items('link'),
                  child: const Text('A run'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    for (final (text, name) in [
      ('off', 'outer'),
      ('in', 'inner'),
      ('A run', 'link'),
    ]) {
      final opens = [
        () => _right(tester, tester.getCenter(find.text(text))),
        () => tester.longPress(find.text(text)),
        if (text != 'off')
          () async {
            if (text == 'in') {
              await _focus(tester, find.text(text));
            } else {
              link.requestFocus();
              await tester.pump();
            }
            await _menuKey(tester);
          },
      ];
      for (final open in opens) {
        await open();
        await tester.pumpAndSettle();
        expect(find.textContaining('Stop'), findsOneWidget);
        expect(find.text('Stop $name'), findsOneWidget);
        await _escape(tester);
      }
    }
  });

  testWidgets('text in it is selected, and has its own menu', (tester) async {
    await tester.pumpWidget(
      host(
        Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: MenuArea(
              items: _items('note'),
              child: const SizedBox(
                width: 400,
                height: 200,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SelectionArea(child: Text('a note to select')),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final text = tester.getRect(find.text('a note to select'));
    final mouse = await tester.startGesture(
      text.centerLeft + const Offset(1, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await mouse.moveTo(text.centerRight);
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byType(SelectionArea),
        matching: find.byType(RichText),
      ),
    );
    expect(paragraph.selections, isNotEmpty);
    await _right(tester, text.center);
    expect(find.text('Stop note'), findsNothing);
    await _right(tester, const Offset(300, 150));
    expect(find.text('Stop note'), findsOneWidget);
  });

  testWidgets('in a page whose text can be selected it has the right button', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        Material(
          child: SelectionArea(
            child: MenuArea(items: _items('1'), child: const Text('Host 1')),
          ),
        ),
      ),
    );
    await _right(tester, tester.getCenter(find.text('Host 1')));
    expect(find.text('Stop 1'), findsOneWidget);
  });

  testWidgets('a drag begun by a held finger in it stays one', (tester) async {
    await tester.pumpWidget(
      host(
        Material(
          child: Column(
            children: [
              MenuArea(
                items: _items('1'),
                child: const LongPressDraggable<int>(
                  data: 1,
                  feedback: Text('carried'),
                  child: Text('Host 1'),
                ),
              ),
              DragTarget<int>(
                onAcceptWithDetails: (_) => _did.add('dropped'),
                builder: (_, _, _) =>
                    const SizedBox(width: 200, height: 200, child: Text('to')),
              ),
            ],
          ),
        ),
      ),
    );
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Host 1')),
    );
    await tester.pump(const Duration(seconds: 1));
    await finger.moveTo(tester.getCenter(find.text('to')));
    await tester.pump();
    await finger.up();
    await tester.pumpAndSettle();
    expect(_did, ['dropped']);
    expect(find.text('Stop 1'), findsNothing);
  });

  testWidgets('a screen reader has the row in one piece, with an action that '
      'opens the menu', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_rows(count: 3)));
    expect(
      tester.getSemantics(find.text('Host 1')),
      isSemantics(
        label: 'Host 1',
        isButton: true,
        hasTapAction: true,
        customActions: [_action],
      ),
    );
    tester.semantics.customAction(find.semantics.byLabel('Host 1'), _action);
    await tester.pumpAndSettle();
    expect(find.text('Stop 1'), findsOneWidget);
    handle.dispose();
  });

  for (final (what, width) in [('in columns', 900.0), ('as cards', 400.0)]) {
    group('a table $what', () {
      Widget table({bool opens = true, int count = 200}) => host(
        Material(
          child: ItemTable<int>(
            rows: [for (var i = 0; i < count; i++) i],
            rowId: (row) => '$row',
            rowName: (row) => 'Row $row',
            onOpen: opens ? (row) => _did.add('open $row') : null,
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
                cell: (_, row) => ToolMenu(
                  icon: Icons.more_horiz,
                  tooltip: 'More for $row',
                  items: _items('$row'),
                ),
              ),
            ],
          ),
        ),
      );

      testWidgets('the right button and a held finger are for the row there', (
        tester,
      ) async {
        setSize(tester, width, 700);
        await tester.pumpWidget(table());
        final at = tester.getCenter(find.text('Host 3'));
        await _right(tester, at);
        expect(_menu(tester, 'Stop 3').left, closeTo(at.dx, 1));
        await tester.tap(find.text('Stop 3'));
        await tester.pumpAndSettle();
        await tester.longPress(find.text('Host 2'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Name 2'));
        await tester.pumpAndSettle();
        expect(_did, ['Stop 3', 'Name 2']);
        // The keyboard goes on from the row the menu was of.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        expect(_did, ['Stop 3', 'Name 2', 'open 3']);
      });

      testWidgets('the keys are for the row the keyboard is at, wherever it '
          'is', (tester) async {
        setSize(tester, width, 700);
        await tester.pumpWidget(table(opens: false));
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        await _menuKey(tester);
        final row = tester.getRect(find.text('Host 1'));
        expect(
          _menu(tester, 'Stop 1').top,
          inInclusiveRange(row.bottom - 1, row.bottom + 70),
        );
        await _escape(tester);
        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -3000),
        );
        await tester.pumpAndSettle();
        expect(find.text('Host 1'), findsNothing);
        await _menuKey(tester, f10: true);
        expect(find.text('Host 1'), findsOneWidget);
        expect(find.text('Stop 1'), findsOneWidget);
        await _escape(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await _menuKey(tester);
        expect(find.text('Stop 2'), findsOneWidget);
        await _escape(tester);
        // At a control in the row.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await _menuKey(tester);
        expect(find.text('Stop 2'), findsOneWidget);
        final button = tester.getRect(find.byTooltip('More for 2'));
        expect(
          _menu(tester, 'Stop 2').top,
          inInclusiveRange(button.bottom - 1, button.bottom + 12),
        );
      });

      testWidgets('a screen reader opens it from the row', (tester) async {
        final handle = tester.ensureSemantics();
        setSize(tester, width, 700);
        await tester.pumpWidget(table(count: 5));
        tester.semantics.customAction(find.semantics.byLabel('Row 4'), _action);
        await tester.pumpAndSettle();
        expect(find.text('Stop 4'), findsOneWidget);
        handle.dispose();
      });
    });
  }
}
