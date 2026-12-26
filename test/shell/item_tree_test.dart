// ItemTree: its keys, what stays with an item when the data is read again, what is built of many rows, and what a screen reader
// is told.
import 'dart:async';

import 'package:caney/shell.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

class _Item {
  const _Item(this.id, [this.inside = const []]);

  final String id;
  final List<_Item> inside;
}

const _some = [
  _Item('home', [
    _Item('attic', [_Item('lamp'), _Item('box')]),
    _Item('cellar', [_Item('wine')]),
    _Item('hall'),
  ]),
  _Item('garden', [_Item('apple tree'), _Item('pear tree'), _Item('shed')]),
  _Item('road'),
];

final _did = <String>[];

ItemTree<_Item> _tree({
  List<_Item> roots = _some,
  TreeController? controller,
  String? selected,
  bool chooses = true,
  bool Function(_Item)? startsOpen,
  TreeRow Function(BuildContext, _Item)? row,
  bool menu = false,
  Object? Function(_Item)? drag,
  bool selectableText = false,
  bool scrolls = true,
  String filter = '',
}) => ItemTree<_Item>(
  roots: roots,
  children: (item) => item.inside,
  itemId: (item) => item.id,
  name: (item) => item.id,
  row: row,
  label: 'Places',
  controller: controller,
  selected: selected,
  onSelect: chooses ? (item) => _did.add(item.id) : null,
  startsOpen: startsOpen,
  menu: menu
      ? (item) => [
          ShellMenuItem(
            label: 'Paint ${item.id}',
            onPressed: () => _did.add('paint ${item.id}'),
          ),
        ]
      : null,
  drag: drag,
  selectableText: selectableText,
  scrolls: scrolls,
  filter: filter,
);

Widget _host(Widget tree, {TextDirection direction = TextDirection.ltr}) =>
    host(Material(child: tree), direction: direction);

/// The rows drawn, from the top.
List<String> _shown(WidgetTester tester) {
  final texts = tester
      .widgetList<Text>(
        find.descendant(
          of: find.byType(ItemTree<_Item>),
          matching: find.byType(Text),
        ),
      )
      .toList();
  double top(Text text) => tester.getTopLeft(find.byWidget(text)).dy;
  texts.sort((a, b) => top(a).compareTo(top(b)));
  return [for (final text in texts) text.data!];
}

/// The node of the row that [name] begins.
FinderBase<SemanticsNode> _node(String name) =>
    find.semantics.byLabel(RegExp('^${RegExp.escape(name)}, level'));

/// The row the keyboard is at, by what a screen reader is told.
String? _at(WidgetTester tester) {
  final focused = find.semantics
      .byFlag(SemanticsFlag.isFocused)
      .evaluate()
      .toList();
  return focused.isEmpty ? null : focused.single.label.split(',').first;
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String text) async {
  for (final each in text.split('')) {
    await tester.sendKeyDownEvent(
      each == ' '
          ? LogicalKeyboardKey.space
          : each == '*'
          ? LogicalKeyboardKey.numpadMultiply
          : LogicalKeyboardKey(each.codeUnitAt(0)),
      character: each,
    );
    await tester.sendKeyUpEvent(
      each == ' '
          ? LogicalKeyboardKey.space
          : each == '*'
          ? LogicalKeyboardKey.numpadMultiply
          : LogicalKeyboardKey(each.codeUnitAt(0)),
    );
  }
  await tester.pump();
}

const _down = LogicalKeyboardKey.arrowDown;
const _up = LogicalKeyboardKey.arrowUp;
const _left = LogicalKeyboardKey.arrowLeft;
const _right = LogicalKeyboardKey.arrowRight;

/// 10 folders of [each] items.
List<_Item> _many(int each) => [
  for (var i = 0; i < 10; i++)
    _Item('f$i', [for (var j = 0; j < each; j++) _Item('f$i/$j')]),
];

void main() {
  setUp(_did.clear);

  testWidgets('a press chooses, and the arrow at the start opens and closes', (
    tester,
  ) async {
    await tester.pumpWidget(_host(_tree()));
    expect(_shown(tester), ['home', 'garden', 'road']);
    await tester.tap(find.text('garden'));
    await tester.pump();
    expect(_did, ['garden']);
    expect(_shown(tester), hasLength(3));
    expect(find.byIcon(Icons.chevron_right), findsNWidgets(2));

    await tester.tap(find.byIcon(Icons.chevron_right).first);
    await tester.pump();
    expect(_did, ['garden']);
    expect(_shown(tester), [
      'home',
      'attic',
      'cellar',
      'hall',
      'garden',
      'road',
    ]);
    expect(
      tester.getTopLeft(find.text('attic')).dx,
      greaterThan(tester.getTopLeft(find.text('home')).dx),
    );
    expect(
      tester.getTopLeft(find.text('hall')).dx,
      tester.getTopLeft(find.text('attic')).dx,
      reason: 'with an arrow or without',
    );
    await tester.tap(find.byIcon(Icons.expand_more));
    await tester.pump();
    expect(_shown(tester), hasLength(3));
  });

  testWidgets('with nothing to choose a press opens and closes', (
    tester,
  ) async {
    await tester.pumpWidget(_host(_tree(chooses: false)));
    await tester.tap(find.text('garden'));
    await tester.pump();
    expect(_shown(tester), hasLength(6));
    await _press(tester, LogicalKeyboardKey.enter);
    expect(_shown(tester), hasLength(3));
    await _press(tester, LogicalKeyboardKey.space);
    expect(_shown(tester), hasLength(6));
  });

  testWidgets('one Tab stop, and the keys that go through the rows', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            Expanded(child: _tree(startsOpen: (item) => item.id == 'home')),
            TextButton(onPressed: () {}, child: const Text('after')),
          ],
        ),
      ),
    );
    await _press(tester, LogicalKeyboardKey.tab);
    expect(_at(tester), 'home');
    await _press(tester, _down);
    await _press(tester, _down);
    expect(_at(tester), 'cellar');
    await _press(tester, _up);
    expect(_at(tester), 'attic');
    await _press(tester, LogicalKeyboardKey.end);
    expect(_at(tester), 'road');
    await _press(tester, _down);
    expect(_at(tester), 'road');
    await _press(tester, LogicalKeyboardKey.home);
    expect(_at(tester), 'home');
    await _press(tester, LogicalKeyboardKey.pageDown);
    expect(_at(tester), 'road');
    await _press(tester, LogicalKeyboardKey.pageUp);
    expect(_at(tester), 'home');
    expect(_did, isEmpty, reason: 'going there is not choosing');
    await _press(tester, _down);
    await _press(tester, LogicalKeyboardKey.enter);
    await _press(tester, LogicalKeyboardKey.space);
    expect(_did, ['attic', 'attic']);
    await _press(tester, LogicalKeyboardKey.tab);
    expect(_at(tester), 'after');
  });

  for (final direction in TextDirection.values) {
    testWidgets('${direction.name}: the arrows open, go in, close and go out', (
      tester,
    ) async {
      final (open, close) = direction == TextDirection.ltr
          ? (_right, _left)
          : (_left, _right);
      await tester.pumpWidget(_host(_tree(), direction: direction));
      await _press(tester, LogicalKeyboardKey.tab);
      await _press(tester, open);
      expect(_at(tester), 'home');
      expect(_shown(tester), hasLength(6));
      await _press(tester, open);
      expect(_at(tester), 'attic');
      await _press(tester, _down);
      await _press(tester, _down);
      expect(_at(tester), 'hall');
      await _press(tester, open);
      expect(_at(tester), 'hall', reason: 'nothing is in it');
      await _press(tester, close);
      expect(_at(tester), 'home');
      expect(_shown(tester), hasLength(6));
      await _press(tester, close);
      expect(_shown(tester), hasLength(3));
      await _press(tester, close);
      expect(_at(tester), 'home');
      expect(_did, isEmpty);
      if (direction == TextDirection.rtl) {
        expect(find.byIcon(Icons.chevron_left), findsNWidgets(2));
      }
    });
  }

  testWidgets('* opens all that are beside it', (tester) async {
    await tester.pumpWidget(_host(_tree()));
    await _press(tester, LogicalKeyboardKey.tab);
    await _type(tester, '*');
    expect(_shown(tester), [
      'home',
      'attic',
      'cellar',
      'hall',
      'garden',
      'apple tree',
      'pear tree',
      'shed',
      'road',
    ]);
    expect(_at(tester), 'home');
  });

  testWidgets('typing goes to the next row that begins so', (tester) async {
    await tester.pumpWidget(_host(_tree(startsOpen: (_) => true)));
    await _press(tester, LogicalKeyboardKey.tab);
    await _type(tester, 'h');
    expect(_at(tester), 'hall');
    await _type(tester, 'h');
    expect(_at(tester), 'home', reason: 'round');
    await tester.pump(const Duration(seconds: 2));
    await _type(tester, 'pear t');
    expect(_at(tester), 'pear tree');
    expect(_did, isEmpty, reason: 'a space that is typed chooses nothing');
    await tester.pump(const Duration(seconds: 2));
    await _type(tester, 'q');
    expect(_at(tester), 'pear tree');
    await tester.pump(const Duration(seconds: 2));
    await _press(tester, LogicalKeyboardKey.space);
    expect(_did, ['pear tree']);
  });

  testWidgets('what is open, the keyboard and the scroll stay with the ids of '
      'new data', (tester) async {
    setSize(tester, 400, 400);
    final open = TreeController();
    addTearDown(open.dispose);
    await tester.pumpWidget(_host(_tree(roots: _many(100), controller: open)));
    open.open('f1');
    await tester.pump();
    await tester.drag(find.byType(Scrollable), const Offset(0, -1500));
    await tester.pumpAndSettle();
    final seen = _shown(tester)[3];
    await tester.tap(find.text(seen));
    await tester.pumpAndSettle();
    final top = tester.getTopLeft(find.text(seen)).dy;
    await tester.pumpWidget(
      _host(
        _tree(
          roots: [
            const _Item('new', [_Item('in new')]),
            const _Item('newer'),
            ..._many(100),
          ],
          controller: open,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text(seen)).dy, closeTo(top, .5));
    expect(_at(tester), seen);
    await _press(tester, _down);
    expect(_at(tester), 'f1/${int.parse(seen.split('/').last) + 1}');
  });

  testWidgets('the keyboard goes to what held the row that is gone', (
    tester,
  ) async {
    final open = TreeController({'home': true, 'attic': true});
    addTearDown(open.dispose);
    await tester.pumpWidget(_host(_tree(controller: open)));
    await tester.tap(find.text('box'));
    await tester.pump();
    expect(_at(tester), 'box');
    open.close('home');
    await tester.pump();
    expect(_at(tester), 'home');
    open.open('home');
    await tester.pump();
    expect(_shown(tester), contains('box'), reason: 'attic is still open');
  });

  testWidgets('the controller has what was turned, to keep and give back', (
    tester,
  ) async {
    final open = TreeController();
    addTearDown(open.dispose);
    var told = 0;
    open.addListener(() => told++);
    await tester.pumpWidget(
      _host(_tree(controller: open, startsOpen: (item) => item.id == 'home')),
    );
    expect(open.turned, isEmpty);
    await tester.tap(find.byIcon(Icons.expand_more));
    await tester.pump();
    expect(open.turned, {'home': false});
    expect(told, 1);
    open.close('home');
    expect(told, 1);
    final again = TreeController(open.turned);
    addTearDown(again.dispose);
    await tester.pumpWidget(
      _host(_tree(controller: again, startsOpen: (item) => item.id == 'home')),
    );
    expect(_shown(tester), hasLength(3));
    open.open('garden');
    await tester.pump();
    expect(_shown(tester), hasLength(3), reason: 'no longer its controller');
  });

  testWidgets('an item is shown: what it is in opens, and it is in view', (
    tester,
  ) async {
    setSize(tester, 400, 400);
    final open = TreeController();
    addTearDown(open.dispose);
    open.show('f7/90');
    await tester.pumpWidget(_host(_tree(roots: _many(100), controller: open)));
    await tester.pumpAndSettle();
    expect(find.text('f7/90').hitTestable(), findsOneWidget);
    expect(open.turned, {'f7': true});
    expect(_at(tester), isNull, reason: 'the focus stays where it is');
    open.show('f0/3', within: ['f0']);
    await tester.pumpAndSettle();
    expect(find.text('f0/3').hitTestable(), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.tab);
    expect(_at(tester), 'f0/3');
    open.show('nowhere');
    await tester.pumpAndSettle();
    expect(_at(tester), 'f0/3');
  });

  testWidgets('of 50,000 rows those in view are built, and a step builds two', (
    tester,
  ) async {
    setSize(tester, 400, 600);
    final open = TreeController();
    addTearDown(open.dispose);
    final built = <String>[];
    await tester.pumpWidget(
      _host(
        _tree(
          roots: _many(5000),
          controller: open,
          startsOpen: (_) => true,
          row: (context, item) {
            built.add(item.id);
            return const TreeRow();
          },
        ),
      ),
    );
    expect(built.length, lessThan(40));
    await _press(tester, LogicalKeyboardKey.tab);
    built.clear();
    await _press(tester, _down);
    expect(built, unorderedEquals(['f0', 'f0/0']));
    built.clear();
    await _press(tester, LogicalKeyboardKey.end);
    expect(_at(tester), 'f9/4999');
    expect(built.length, lessThan(120));
    expect(find.text('f9/4999').hitTestable(), findsOneWidget);
    built.clear();
    open.close('f0');
    await tester.pumpAndSettle();
    expect(find.text('f9/4999').hitTestable(), findsOneWidget);
    expect(built.length, lessThan(120));
  });

  testWidgets('a row has any height, and its buttons are reached by Tab from '
      'it', (tester) async {
    await tester.pumpWidget(
      _host(
        _tree(
          row: (context, item) => TreeRow(
            leading: const Icon(Icons.house),
            title: Text(
              item.id == 'garden'
                  ? 'one\ntwo\nthree\nfour\nfive\nsix'
                  : item.id,
              maxLines: 6,
            ),
            subtitle: item.id == 'road' ? 'long' : null,
            trailing: [
              ToolButton(
                icon: Icons.stop,
                tooltip: 'Stop ${item.id}',
                onPressed: () => _did.add('stop ${item.id}'),
              ),
            ],
          ),
        ),
      ),
    );
    final heights = [
      for (final id in ['home', 'one\ntwo\nthree\nfour\nfive\nsix'])
        tester.getSize(find.text(id)).height,
    ];
    expect(heights[1], closeTo(heights[0] * 6, 1));
    await _press(tester, LogicalKeyboardKey.tab);
    await _press(tester, _down);
    await _press(tester, LogicalKeyboardKey.tab);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(_did, ['stop garden']);
    await tester.tap(find.byTooltip('Stop road'));
    expect(_did, ['stop garden', 'stop road']);
    expect(_node('road, long'), findsOne);
  });

  testWidgets('the menu of a row: the right button, the key and a screen '
      'reader', (tester) async {
    await tester.pumpWidget(_host(_tree(menu: true)));
    await tester.tapAt(
      tester.getCenter(find.text('garden')),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paint garden'));
    await tester.pumpAndSettle();
    expect(_did, ['paint garden']);
    expect(_at(tester), 'garden');
    await _press(tester, _down);
    await _press(tester, LogicalKeyboardKey.contextMenu);
    expect(find.text('Paint road'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.escape);
    expect(_at(tester), 'road');
    tester.semantics.customAction(
      _node('home'),
      CustomSemanticsAction(label: const ShellWords().openMenu),
    );
    await tester.pumpAndSettle();
    expect(find.text('Paint home'), findsOneWidget);
  });

  testWidgets('a mouse drags a row out; a finger scrolls', (tester) async {
    setSize(tester, 600, 300);
    final got = <String>[];
    await tester.pumpWidget(
      _host(
        Row(
          children: [
            Expanded(
              child: _tree(
                roots: _many(3),
                startsOpen: (_) => true,
                drag: (item) => item.inside.isEmpty ? item.id : null,
              ),
            ),
            Expanded(
              child: DragTarget<String>(
                onAcceptWithDetails: (drop) => got.add(drop.data),
                builder: (context, _, _) => const SizedBox.expand(),
              ),
            ),
          ],
        ),
      ),
    );
    Future<void> drag(String id, PointerDeviceKind kind) async {
      final held = await tester.startGesture(
        tester.getCenter(find.text(id)),
        kind: kind,
      );
      await held.moveBy(const Offset(30, 0));
      await held.moveTo(const Offset(500, 100));
      await tester.pump();
      if (kind == PointerDeviceKind.mouse && id.contains('/')) {
        expect(find.text(id), findsNWidgets(2));
      }
      await held.up();
      await tester.pumpAndSettle();
    }

    await drag('f0/1', PointerDeviceKind.mouse);
    expect(got, ['f0/1']);
    await drag('f0', PointerDeviceKind.mouse);
    await drag('f0/1', PointerDeviceKind.touch);
    expect(got, ['f0/1']);
    expect(_did, isEmpty);
    await tester.drag(find.text('f0/1'), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(find.text('f0').hitTestable(), findsNothing);
  });

  testWidgets('text that can be selected: a mouse selects and copies it, a '
      'press and the keys are the rows\'', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await tester.pumpWidget(_host(_tree(selectableText: true)));
    Future<void> copy(String from, String to) async {
      final held = await tester.startGesture(
        tester.getTopLeft(find.text(from)) + const Offset(1, 5),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await held.moveBy(const Offset(40, 0));
      await tester.pump();
      await held.moveTo(
        tester.getTopRight(find.text(to)) + const Offset(20, 5),
      );
      await tester.pump();
      await held.up();
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    await copy('garden', 'garden');
    expect(_did, isEmpty);
    expect(copied, 'garden');
    await copy('home', 'road');
    expect(copied, 'home\ngarden\nroad');
    await tester.tap(find.text('road'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(_did, ['road']);
    await _press(tester, _up);
    expect(_at(tester), 'garden');
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('a screen reader is told a list, and of each row its level, its '
      'place and whether it is open', (tester) async {
    await tester.pumpWidget(
      _host(_tree(startsOpen: (item) => item.id == 'home', selected: 'attic')),
    );
    final list = find.semantics.byLabel('Places').evaluate().single;
    expect(list.role, SemanticsRole.list);
    list.visitChildren((item) {
      expect(item.role, SemanticsRole.listItem);
      return true;
    });
    expect(list.childrenCount, 6);
    for (final said in [
      'home, level 1, 1 of 3, open',
      'attic, level 2, 1 of 3, closed',
      'hall, level 2, 3 of 3',
      'garden, level 1, 2 of 3, closed',
      'road, level 1, 3 of 3',
    ]) {
      expect(find.semantics.byLabel(said), findsOne);
    }
    expect(
      _node('attic'),
      isSemantics(isButton: true, isSelected: true, hasSelectedState: true),
    );
    final arrow = find.semantics.byLabel('Open garden');
    expect(
      arrow,
      isSemantics(isButton: true, hasExpandedState: true, isExpanded: false),
    );
    tester.semantics.tap(arrow);
    await tester.pump();
    expect(_shown(tester), contains('shed'));
    tester.semantics.tap(_node('shed'));
    await tester.pump();
    expect(_did, ['shed']);
    // No stop without a name among the rows.
    void look(SemanticsNode node) => node.visitChildren((child) {
      if (child.getSemanticsData().hasAction(SemanticsAction.tap) ||
          child.getSemanticsData().customSemanticsActionIds!.isNotEmpty) {
        expect(child.label, isNotEmpty);
      }
      look(child);
      return true;
    });
    look(find.semantics.byLabel('Places').evaluate().single);
  });

  testWidgets('in a page that scrolls all its rows are there', (tester) async {
    await tester.pumpWidget(
      _host(
        SingleChildScrollView(
          child: Column(
            children: [
              _tree(scrolls: false, startsOpen: (_) => true),
              const Text('below'),
            ],
          ),
        ),
      ),
    );
    expect(_shown(tester), hasLength(12));
    await _press(tester, LogicalKeyboardKey.tab);
    await _press(tester, LogicalKeyboardKey.end);
    expect(_at(tester), 'road');
    expect(
      find.semantics.byLabel('Places').evaluate().single.childrenCount,
      12,
    );
  });

  group('what is asked for as it opens', () {
    late List<(String, Completer<List<_Item>>)> asked;
    setUp(() => asked = []);

    /// Folders end in "/"; what is in them comes when the test answers.
    ItemTree<_Item> later({
      TreeController? controller,
      String filter = '',
      List<_Item> roots = const [_Item('a/'), _Item('b/'), _Item('note')],
    }) => ItemTree<_Item>(
      roots: roots,
      children: (item) => item.id.endsWith('/') ? null : const [],
      load: (item) {
        final answer = Completer<List<_Item>>();
        asked.add((item.id, answer));
        return answer.future;
      },
      itemId: (item) => item.id,
      name: (item) => item.id,
      controller: controller,
      filter: filter,
      onSelect: (item) => _did.add(item.id),
      menu: (item) => [ShellMenuItem(label: 'Of ${item.id}', onPressed: () {})],
    );

    Future<void> open(WidgetTester tester, int at) async {
      await tester.tap(find.byIcon(Icons.chevron_right).at(at));
      await tester.pump();
    }

    testWidgets('it says that it is on its way, and then shows it; it is asked '
        'for once', (tester) async {
      await tester.pumpWidget(_host(later()));
      expect(asked, isEmpty, reason: 'nothing is open');
      expect(find.byIcon(Icons.chevron_right), findsNWidgets(2));
      await open(tester, 0);
      expect(_shown(tester), ['a/', 'Loading…', 'b/', 'note']);
      expect(
        find.semantics.byLabel('Loading…'),
        isSemantics(isLiveRegion: true),
      );
      expect(asked.single.$1, 'a/');
      asked.single.$2.complete(const [_Item('a/1'), _Item('a/2/')]);
      await tester.pumpAndSettle();
      expect(_shown(tester), ['a/', 'a/1', 'a/2/', 'b/', 'note']);
      expect(_node('a/1'), findsOne);
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pump();
      await open(tester, 0);
      expect(_shown(tester), contains('a/1'));
      expect(asked, hasLength(1));
    });

    testWidgets('it failed, with the reason, and Enter or the button asks '
        'again', (tester) async {
      await tester.pumpWidget(_host(later()));
      await _press(tester, LogicalKeyboardKey.tab);
      await _press(tester, _right);
      await _press(tester, _down);
      asked.single.$2.completeError('the host does not answer');
      await tester.pumpAndSettle();
      const why = 'This could not be read: the host does not answer';
      expect(_shown(tester), ['a/', why, 'b/', 'note']);
      expect(_at(tester), why, reason: 'the keyboard is still there');
      expect(asked, hasLength(1), reason: 'it does not try by itself');
      await _press(tester, LogicalKeyboardKey.contextMenu);
      expect(find.textContaining('Of '), findsNothing);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(asked, hasLength(2));
      expect(_shown(tester), contains('Loading…'));
      asked.last.$2.completeError('no');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Try again'));
      await tester.pumpAndSettle();
      expect(asked, hasLength(3));
      asked.last.$2.complete(const [_Item('a/1')]);
      await tester.pumpAndSettle();
      expect(_shown(tester), ['a/', 'a/1', 'b/', 'note']);
      expect(_at(tester), 'a/1', reason: 'what took its place');
      expect(_did, isEmpty);
    });

    testWidgets('it is empty', (tester) async {
      await tester.pumpWidget(_host(later()));
      await open(tester, 1);
      asked.single.$2.complete(const []);
      await tester.pumpAndSettle();
      expect(_shown(tester), ['a/', 'b/', 'Nothing here', 'note']);
    });

    testWidgets('an answer for what is closed or gone is dropped', (
      tester,
    ) async {
      final controller = TreeController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(later(controller: controller)));
      await open(tester, 0);
      controller.close('a/');
      await tester.pump();
      asked.single.$2.complete(const [_Item('late')]);
      await tester.pumpAndSettle();
      controller.open('a/');
      await tester.pumpAndSettle();
      expect(asked, hasLength(2));
      expect(_shown(tester), ['a/', 'Loading…', 'b/', 'note']);
      await tester.pumpWidget(
        _host(later(controller: controller, roots: const [_Item('b/')])),
      );
      asked.last.$2.completeError('late');
      await tester.pumpAndSettle();
      expect(_shown(tester), ['b/']);
      await tester.pumpWidget(_host(later(controller: controller)));
      await tester.pumpAndSettle();
      expect(asked, hasLength(3));
      await tester.pumpWidget(const SizedBox());
      asked.last.$2.complete(const []);
      await tester.pumpAndSettle();
    });

    testWidgets('reload asks again for what is open, and shows what was there '
        'till then', (tester) async {
      final controller = TreeController({'a/': true, 'b/': true});
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(later(controller: controller)));
      asked[0].$2.complete(const [_Item('a/1')]);
      asked[1].$2.complete(const [_Item('b/1')]);
      await tester.pumpAndSettle();
      controller.close('b/');
      await tester.pump();
      controller.reload();
      await tester.pump();
      expect(asked.map((each) => each.$1), ['a/', 'b/', 'a/']);
      expect(_shown(tester), ['a/', 'a/1', 'b/', 'note']);
      asked.last.$2.complete(const [_Item('a/2')]);
      await tester.pumpAndSettle();
      expect(_shown(tester), ['a/', 'a/2', 'b/', 'note']);
      controller.open('b/');
      await tester.pump();
      expect(asked.last.$1, 'b/');
      expect(_shown(tester), contains('b/1'));
    });

    testWidgets(
      'a row that asks for more: the scroll stays, and the keyboard is '
      'at the first new row',
      (tester) async {
        setSize(tester, 400, 600);
        final controller = TreeController({'big/': true});
        addTearDown(controller.dispose);
        var most = 50;
        String? selected;
        final asked = <int>[];
        await tester.pumpWidget(
          _host(
            StatefulBuilder(
              builder: (context, set) => ItemTree<_Item>(
                roots: const [_Item('big/'), _Item('note')],
                children: (item) => item.id.endsWith('/') ? null : const [],
                load: (item) async {
                  asked.add(most);
                  await Future<void>.delayed(const Duration(milliseconds: 100));
                  return [
                    for (var i = 0; i < most; i++) _Item('file $i'),
                    _Item('more $most'),
                  ];
                },
                itemId: (item) => item.id,
                name: (item) => item.id,
                controller: controller,
                selected: selected,
                onSelect: (item) {
                  if (!item.id.startsWith('more')) {
                    return set(() => selected = item.id);
                  }
                  most += 50;
                  controller.reload('big/');
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();
        await _press(tester, LogicalKeyboardKey.tab);
        await _press(tester, LogicalKeyboardKey.end);
        await _press(tester, _up);
        expect(_at(tester), 'more 50');
        final top = tester.getTopLeft(find.text('file 45')).dy;
        await _press(tester, LogicalKeyboardKey.enter);
        expect(_shown(tester), contains('more 50'), reason: 'until the answer');
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();
        expect(asked, [50, 100]);
        expect(tester.getTopLeft(find.text('file 45')).dy, closeTo(top, .5));
        expect(_at(tester), 'file 50');
        expect(selected, isNull);
        // By a press, with the row in the middle.
        await _press(tester, LogicalKeyboardKey.end);
        await tester.tap(find.text('more 100'));
        final before = tester.getTopLeft(find.text('file 95')).dy;
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.text('file 95')).dy, closeTo(before, .5));
        expect(_at(tester), 'file 100');
        await _press(tester, _down);
        expect(_at(tester), 'file 101');
      },
    );

    testWidgets('an item far in is shown once all on the way has come, unless '
        'the person goes elsewhere', (tester) async {
      final controller = TreeController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(later(controller: controller)));
      controller.show('a/b/file', within: ['a/', 'a/b/']);
      await tester.pumpAndSettle();
      asked[0].$2.complete(const [_Item('a/b/')]);
      await tester.pumpAndSettle();
      expect(asked.last.$1, 'a/b/');
      asked.last.$2.complete(const [_Item('a/b/file')]);
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.tab);
      expect(_at(tester), 'a/b/file');
      controller.show('b/file', within: ['b/']);
      await tester.pumpAndSettle();
      await _press(tester, _up);
      asked.last.$2.complete(const [_Item('b/file')]);
      await tester.pumpAndSettle();
      expect(_at(tester), 'a/b/');
    });

    testWidgets('a filter says that not all is searched', (tester) async {
      await tester.pumpWidget(_host(later(filter: 'x')));
      const partly = 'Only what was opened before is searched';
      expect(_shown(tester), ['Nothing matches', partly]);
      await tester.pumpWidget(_host(later(filter: 'b')));
      expect(_shown(tester), ['b/', partly]);
      expect(asked, isEmpty);
      await open(tester, 0);
      asked.single.$2.complete(const [_Item('in it')]);
      await tester.pumpAndSettle();
      expect(_shown(tester), ['b/', 'in it', partly]);
      await tester.pumpWidget(_host(later()));
      await tester.pumpAndSettle();
      expect(_shown(tester), ['a/', 'b/', 'note']);
    });
  });

  testWidgets('a filter shows what matches with what it is in, and gives back '
      'what was open', (tester) async {
    final open = TreeController({'garden': true});
    addTearDown(open.dispose);
    Widget tree(String filter) =>
        _host(_tree(controller: open, filter: filter));
    await tester.pumpWidget(tree(''));
    final before = _shown(tester);
    await tester.pumpWidget(tree('WINE'));
    expect(_shown(tester), ['home', 'cellar', 'wine']);
    expect(
      _node('cellar').evaluate().single.label,
      'cellar, level 2, 1 of 1, open',
    );
    await tester.pumpWidget(tree('tree pe'));
    expect(_shown(tester), ['garden', 'pear tree'], reason: 'all the words');
    await tester.pumpWidget(tree('attic'));
    expect(_shown(tester), ['home', 'attic', 'lamp', 'box']);
    await tester.tap(find.byIcon(Icons.expand_more).last);
    await tester.pump();
    expect(_shown(tester), ['home', 'attic'], reason: 'closed by the person');
    await tester.pumpWidget(tree('nothing like it'));
    expect(_shown(tester), ['Nothing matches']);
    expect(open.turned, {'garden': true});
    await tester.pumpWidget(tree(' '));
    expect(_shown(tester), before);
  });

  testWidgets('a filter may look in more than the name', (tester) async {
    await tester.pumpWidget(
      _host(
        ItemTree<_Item>(
          roots: _some,
          children: (item) => item.inside,
          itemId: (item) => item.id,
          name: (item) => item.id,
          searched: (item) => '${item.id} number ${item.id.length}',
          filter: 'number 9',
        ),
      ),
    );
    expect(_shown(tester), ['garden', 'pear tree']);
  });

  testWidgets('a second press on a row opens it, and the first chose it at '
      'once; so does Enter on the row that is chosen', (tester) async {
    var chosen = '';
    await tester.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (context, set) => ItemTree<_Item>(
            roots: _some,
            children: (item) => item.inside,
            itemId: (item) => item.id,
            name: (item) => item.id,
            selected: chosen,
            onSelect: (item) {
              _did.add(item.id);
              set(() => chosen = item.id);
            },
            onOpen: (item) => _did.add('open ${item.id}'),
            row: (context, item) => TreeRow(
              trailing: [
                ToolButton(
                  icon: Icons.stop,
                  tooltip: 'Stop ${item.id}',
                  onPressed: () => _did.add('stop'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final road = find.text('road');
    await tester.tap(road, kind: PointerDeviceKind.mouse);
    expect(_did, ['road'], reason: 'at once');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(road, kind: PointerDeviceKind.mouse);
    expect(_did, ['road', 'open road']);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(road, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(road, kind: PointerDeviceKind.mouse);
    expect(_did.skip(2), ['road', 'road'], reason: 'too slow');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('garden'), kind: PointerDeviceKind.mouse);
    expect(_did.last, 'garden', reason: 'another row');
    await tester.pump(const Duration(seconds: 1));

    _did.clear();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byIcon(Icons.chevron_right).last);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byIcon(Icons.expand_more).last);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byTooltip('Stop garden'));
    }
    expect(_did, ['stop', 'stop']);
    await tester.pump(const Duration(seconds: 1));

    _did.clear();
    await _press(tester, LogicalKeyboardKey.enter);
    await _press(tester, _down);
    await _press(tester, LogicalKeyboardKey.enter);
    await _press(tester, LogicalKeyboardKey.enter);
    await _press(tester, LogicalKeyboardKey.space);
    expect(_did, ['open garden', 'road', 'open road', 'road']);
    tester.semantics.customAction(
      _node('home'),
      CustomSemanticsAction(label: const ShellWords().treeOpen),
    );
    expect(_did.last, 'open home');
  });

  testWidgets('what a key, an opened row and a letter of the filter ask for of '
      '50,000 rows', (tester) async {
    setSize(tester, 400, 600);
    final open = TreeController();
    addTearDown(open.dispose);
    final asked = <String, int>{};
    void ask(String what) => asked[what] = (asked[what] ?? 0) + 1;
    final roots = _many(5000);
    Widget tree(String filter) => _host(
      ItemTree<_Item>(
        roots: roots,
        children: (item) {
          ask('children');
          return item.inside;
        },
        itemId: (item) {
          ask('itemId');
          return item.id;
        },
        name: (item) {
          ask('name');
          return item.id;
        },
        searched: (item) {
          ask('searched');
          return item.id;
        },
        row: (context, item) {
          ask('row');
          return const TreeRow();
        },
        controller: open,
        startsOpen: (_) => true,
        filter: filter,
      ),
    );
    await tester.pumpWidget(tree(''));
    await _press(tester, LogicalKeyboardKey.tab);
    asked.clear();
    await _press(tester, _down);
    expect(asked, {'name': 2, 'row': 2});

    asked.clear();
    open.close('f9');
    await tester.pumpAndSettle();
    expect(asked['children'], 45010);
    expect(asked['itemId'], 45010);
    expect(asked['row'], lessThan(40));
    expect(asked['name'], asked['row']);

    asked.clear();
    await tester.pumpWidget(tree('9'));
    expect(asked['children'], 50010);
    // f9 with all in it, the other nine, and those of them that have a 9.
    expect(asked['itemId'], 5010 + 9 * 1355);
    // What is in f9 shows with it, and is not looked in.
    expect(asked['searched'], 45010);
    expect(asked['row'], lessThan(40));
  });

  testWidgets('two items with one id fail with words', (tester) async {
    await tester.pumpWidget(
      _host(_tree(roots: const [_Item('one'), _Item('two'), _Item('one')])),
    );
    expect(
      '${tester.takeException()}',
      allOf(contains('Two items of an ItemTree have the id'), contains('one')),
    );
  });

  testWidgets('children without an end fail with words, open or looked in by '
      'the filter', (tester) async {
    Widget endless({required bool open, String filter = ''}) => _host(
      ItemTree<String>(
        key: UniqueKey(),
        roots: const ['a'],
        children: (item) => ['${item}a', '${item}b'],
        itemId: (item) => item,
        name: (item) => item,
        startsOpen: (_) => open,
        filter: filter,
      ),
    );
    await tester.pumpWidget(endless(open: false));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(endless(open: true));
    expect('${tester.takeException()}', contains('more than 500 levels'));
    await tester.pumpWidget(endless(open: false, filter: 'x'));
    expect('${tester.takeException()}', contains('more than 500 levels'));
  });
}
