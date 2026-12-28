// An arrow and what scroll views have out of sight: what is clipped away is not level with what has the focus, and what a
// move comes to is seen whole.
import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';
import 'keys_in_use.dart';

const _up = LogicalKeyboardKey.arrowUp, _down = LogicalKeyboardKey.arrowDown;
const _left = LogicalKeyboardKey.arrowLeft,
    _right = LogicalKeyboardKey.arrowRight;

/// The arrow to a line's start: Left, and Right in a text written the other way.
LogicalKeyboardKey _toStart(TextDirection direction) =>
    direction == TextDirection.ltr ? _left : _right;

Widget _app(Widget home, {TextDirection direction = TextDirection.ltr}) =>
    MaterialApp(
      builder: (context, child) => Directionality(
        textDirection: direction,
        child: ShellReachScope(
          reach: const ShellReach(steering: Steering.arrows),
          child: child!,
        ),
      ),
      home: Material(child: home),
    );

Widget _button(String name, {bool autofocus = false}) =>
    TextButton(autofocus: autofocus, onPressed: () {}, child: Text(name));

Future<void> _start(WidgetTester tester, Widget app) async {
  setSize(tester, 800, 600);
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
  keysInUse();
}

/// A dialog with [body] over Cancel, which has the focus, and Save.
Future<void> _dialog(
  WidgetTester tester,
  Widget body, {
  TextDirection direction = TextDirection.ltr,
}) async {
  await _start(
    tester,
    _app(
      Builder(
        builder: (context) => TextButton(
          autofocus: true,
          onPressed: () => showShellDialog<void>(
            context,
            builder: (context) => ShellDialog(
              title: 'Title',
              body: body,
              actions: [_button('Cancel', autofocus: true), _button('Save')],
            ),
          ),
          child: const Text('open'),
        ),
      ),
      direction: direction,
    ),
  );
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
  expect(_focused('Cancel'), isTrue);
}

Widget _rows(int count) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [for (var i = 0; i < count; i++) _button('row $i')],
);

Widget _sideways(int count) => SingleChildScrollView(
  scrollDirection: Axis.horizontal,
  child: Row(children: [for (var i = 0; i < count; i++) _button('item $i')]),
);

bool _focused(String name) => Focus.of(_contextOf(name)).hasPrimaryFocus;

BuildContext _contextOf(String name) =>
    find.text(name, skipOffstage: false).evaluate().single;

/// The words of the button that has the focus.
String _at() {
  final context = FocusManager.instance.primaryFocus!.context!;
  String? words;
  void look(Element element) {
    if (element.widget case Text(:final data?)) words ??= data;
    element.visitChildren(look);
  }

  (context as Element).visitChildren(look);
  return words ?? '${context.widget.runtimeType}';
}

/// Where the switch row is whose switch has the focus.
Rect _rowOfFocus() {
  late RenderBox row;
  FocusManager.instance.primaryFocus!.context!.visitAncestorElements((element) {
    if (element.widget is! SettingsSwitch) return true;
    row = element.findRenderObject()! as RenderBox;
    return false;
  });
  return row.localToGlobal(Offset.zero) & row.size;
}

/// What a scroll view has cut off of what has the focus; null where all of it is seen.
String? _cut() {
  final node = FocusManager.instance.primaryFocus!;
  if (node is FocusScopeNode) return null;
  final at = node.rect;
  for (
    var view = Scrollable.maybeOf(node.context!);
    view != null;
    view = Scrollable.maybeOf(view.context)
  ) {
    final box = view.context.findRenderObject()! as RenderBox;
    final seen = box.localToGlobal(Offset.zero) & box.size;
    if (at.left < seen.left - .5 ||
        at.right > seen.right + .5 ||
        at.top < seen.top - .5 ||
        at.bottom > seen.bottom + .5) {
      return '${_at()} at $at is cut by $seen';
    }
  }
  return null;
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Presses [key], after which all of what has the focus is seen.
Future<String> _move(WidgetTester tester, LogicalKeyboardKey key) async {
  await _press(tester, key);
  expect(_cut(), isNull, reason: '${key.keyLabel} left the focus out of sight');
  return _at();
}

/// Every arrow from every place: none leaves the focus cut off, and all of [names] are come to.
Future<void> _walk(WidgetTester tester, List<String> names) async {
  final cut = <String>{};
  final walk = await walkWithArrows((key) async {
    await _press(tester, key);
    final out = _cut();
    if (out != null) cut.add('${key.keyLabel}: $out');
  }, within: 2);
  expect(cut, isEmpty);
  expect(walk.reached, containsAll(names), reason: '$walk');
  expect(walk.traps, isEmpty, reason: '$walk');
  expect(walk.lost, isEmpty, reason: '$walk');
}

/// The last of the rows that are wholly in view.
String _lastSeen(WidgetTester tester, int count) {
  final view = tester.getRect(
    find.ancestor(
      of: find.text('row 0', skipOffstage: false),
      matching: find.byType(SingleChildScrollView),
    ),
  );
  var last = '';
  for (var i = 0; i < count; i++) {
    final at = tester.getRect(
      find.widgetWithText(TextButton, 'row $i', skipOffstage: false),
    );
    if (at.top >= view.top && at.bottom <= view.bottom) last = 'row $i';
  }
  return last;
}

void main() {
  for (final direction in TextDirection.values) {
    group(direction.name, () {
      testWidgets('from the first button of a long dialog the arrow to the '
          'start comes to what is seen of its body', (tester) async {
        await _dialog(tester, _rows(40), direction: direction);
        final seen = _lastSeen(tester, 40);
        final at = await _move(tester, _toStart(direction));
        // The last of those in view, or the one that the edge cuts, which is brought into view.
        final last = int.parse(seen.split(' ').last);
        expect([seen, 'row ${last + 1}'], contains(at));
      });

      testWidgets('Up from the buttons of a long dialog comes to what is seen '
          'of its body', (tester) async {
        await _dialog(tester, _rows(40), direction: direction);
        final last = int.parse(_lastSeen(tester, 40).split(' ').last);
        final at = await _move(tester, _up);
        expect(['row $last', 'row ${last + 1}'], contains(at));
      });

      testWidgets('no arrow leaves the focus out of sight in a long dialog', (
        tester,
      ) async {
        await _dialog(tester, _rows(30), direction: direction);
        await _walk(tester, ['row 0', 'row 29', 'Cancel', 'Save']);
      });

      testWidgets('Up into a body that scrolls sideways comes to what is seen '
          'of it', (tester) async {
        await _dialog(tester, _sideways(30), direction: direction);
        await _move(tester, _up);
        expect(_at(), startsWith('item '));
        await _move(tester, _down);
        expect(_at(), anyOf('Cancel', 'Save'));
      });

      testWidgets('no arrow leaves the focus out of sight in a body that '
          'scrolls sideways', (tester) async {
        await _dialog(tester, _sideways(12), direction: direction);
        await _walk(tester, ['item 0', 'item 11', 'Cancel', 'Save']);
      });

      testWidgets('beside a part that scrolls sideways, what it has out of '
          'sight is not above or below', (tester) async {
        await _start(
          tester,
          _app(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 300, child: _sideways(30)),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: _button('under', autofocus: true),
                ),
              ],
            ),
            direction: direction,
          ),
        );
        await _move(tester, _up);
        // The one nearest of those seen: the last of them.
        expect(_at(), startsWith('item '));
        expect(int.parse(_at().split(' ').last), lessThan(5));
      });

      testWidgets(
        'from beside a part that scrolls sideways, its middle is come '
        'to where it is seen',
        (tester) async {
          final scroll = ScrollController();
          addTearDown(scroll.dispose);
          await _start(
            tester,
            _app(
              Row(
                children: [
                  _button('before', autofocus: true),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: scroll,
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i < 30; i++) _button('item $i'),
                        ],
                      ),
                    ),
                  ),
                  _button('after'),
                ],
              ),
              direction: direction,
            ),
          );
          final toEnd = direction == TextDirection.ltr ? _right : _left;
          scroll.jumpTo(1000);
          await tester.pumpAndSettle();
          await _move(tester, toEnd);
          // The first of those seen there, not one that was scrolled past.
          expect(int.parse(_at().split(' ').last), inInclusiveRange(8, 11));
        },
      );

      testWidgets('no arrow leaves the focus out of sight among rows of '
          'settings and parts that scroll sideways', (tester) async {
        await _dialog(
          tester,
          Column(
            children: [
              for (var i = 0; i < 6; i++)
                SettingsSwitch(
                  title: 'switch $i',
                  value: false,
                  onChanged: (_) {},
                ),
              _sideways(12),
              for (var i = 6; i < 12; i++)
                SettingsSwitch(
                  title: 'switch $i',
                  value: false,
                  onChanged: (_) {},
                ),
              _sideways(3),
            ],
          ),
          direction: direction,
        );
        await _walk(tester, ['item 0', 'item 11', 'Cancel', 'Save']);
      });

      testWidgets('a switch that is come to brings its whole row into view', (
        tester,
      ) async {
        await _dialog(
          tester,
          Column(
            children: [
              for (var i = 0; i < 20; i++)
                SettingsSwitch(
                  title: 'switch $i',
                  description: 'What it does, said under it',
                  value: false,
                  onChanged: (_) {},
                ),
            ],
          ),
          direction: direction,
        );
        final body = tester.getRect(
          find.ancestor(
            of: find.text('switch 0'),
            matching: find.byType(SingleChildScrollView),
          ),
        );
        await _move(tester, _up);
        for (var i = 0; i < 6; i++) {
          await _move(tester, _down);
          // On through the rows, not to the buttons below the body.
          expect(_at(), isNot(anyOf('Cancel', 'Save')));
          final row = _rowOfFocus();
          expect(row.top, greaterThanOrEqualTo(body.top - .5));
          expect(row.bottom, lessThanOrEqualTo(body.bottom + .5));
        }
      });

      testWidgets('what is all scrolled away that way is come to, and into '
          'view', (tester) async {
        await _dialog(
          tester,
          Column(
            children: [
              const SizedBox(height: 900, child: Text('long words')),
              _button('at the end'),
            ],
          ),
          direction: direction,
        );
        await _move(tester, _up);
        expect(_at(), 'at the end');
        await _move(tester, _down);
        expect(_at(), anyOf('Cancel', 'Save'));
      });
    });
  }

  testWidgets('the focus is brought into view where it is given back to what '
      'was scrolled away', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await _start(
      tester,
      _app(SingleChildScrollView(controller: scroll, child: _rows(40))),
    );
    await _move(tester, _down);
    expect(_at(), 'row 0');
    await _move(tester, _down);
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pumpAndSettle();
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    await _move(tester, _down);
    expect(_at(), 'row 1');
  });
}
