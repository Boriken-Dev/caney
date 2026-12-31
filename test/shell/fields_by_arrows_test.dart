// Text fields where arrows, OK and Back are all there is: the keyboard on the screen comes when it is asked for.
import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';
import 'keys_in_use.dart';

const _up = LogicalKeyboardKey.arrowUp, _down = LogicalKeyboardKey.arrowDown;
const _left = LogicalKeyboardKey.arrowLeft,
    _right = LogicalKeyboardKey.arrowRight;
const _ok = LogicalKeyboardKey.select;

Widget _app(Widget home, {Steering steering = Steering.arrows}) => MaterialApp(
  builder: (context, child) => ShellReachScope(
    reach: ShellReach(steering: steering),
    child: child!,
  ),
  home: Material(child: home),
);

Widget _button(String name, {bool first = false}) =>
    TextButton(autofocus: first, onPressed: () {}, child: Text(name));

/// A field with a button on every side; the one above has the focus.
Widget _page(TextEditingController text, {int? lines = 1}) => Column(
  children: [
    _button('above', first: true),
    Row(
      children: [
        _button('before'),
        Expanded(
          child: TextField(controller: text, maxLines: lines),
        ),
        _button('after'),
      ],
    ),
    _button('below'),
  ],
);

Future<void> _press(WidgetTester tester, List<LogicalKeyboardKey> keys) async {
  for (final key in keys) {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }
}

/// The button that has the focus, or `field`.
String? _where(WidgetTester tester) {
  final at = FocusManager.instance.primaryFocus!.context!;
  if (at.findAncestorWidgetOfExactType<EditableText>() != null) return 'field';
  final text = find.descendant(
    of: find.byElementPredicate((element) => element == at),
    matching: find.byType(Text),
  );
  return text.evaluate().isEmpty ? null : tester.widget<Text>(text.first).data;
}

void main() {
  setUp(keysInUse);

  late TextEditingController text;
  setUp(() => text = TextEditingController(text: 'abc'));
  tearDown(() => text.dispose());

  /// The focus is at [place], and the keyboard on the screen is there or not. In a browser the page's own field has the focus
  /// as soon as the app's has it.
  void isAt(WidgetTester tester, String place, {required bool keyboard}) {
    expect(_where(tester), place);
    if (kIsWeb && !keyboard) return;
    expect(tester.testTextInput.isVisible, keyboard, reason: 'at $place');
  }

  testWidgets('an arrow comes to a field and goes on, with no keyboard', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_page(text)));
    await tester.pump();
    for (final (key, there) in [
      (_down, 'below'),
      (_left, 'before'),
      (_right, 'after'),
      (_up, 'above'),
    ]) {
      if (_where(tester) != 'above') {
        Focus.of(tester.element(find.text('above'))).requestFocus();
        await tester.pump();
      }
      await _press(tester, [_down]);
      isAt(tester, 'field', keyboard: false);
      await _press(tester, [key]);
      isAt(tester, there, keyboard: false);
    }
    expect(text.text, 'abc');
  });

  testWidgets('Down from app bar Back enters the top of a centred column', (
    tester,
  ) async {
    final first = FocusNode(), second = FocusNode();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    for (final direction in TextDirection.values) {
      await tester.pumpWidget(
        _app(
          Directionality(
            textDirection: direction,
            child: Scaffold(
              appBar: AppBar(
                leading: const BackButton(),
                title: const Text('Settings'),
              ),
              body: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: 380,
                  child: Column(
                    children: [
                      // Its focus is inset from what stands under it, more so
                      // with a box around the text.
                      Padding(
                        padding: const EdgeInsetsDirectional.only(start: 32),
                        child: TextField(focusNode: first),
                      ),
                      TextField(focusNode: second),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final back = Focus.of(tester.element(find.byType(BackButtonIcon)));
      back.requestFocus();
      await tester.pumpAndSettle();
      expect(back.hasPrimaryFocus, isTrue);

      await _press(tester, [_down]);
      expect(first.hasPrimaryFocus, isTrue, reason: '$direction');
      expect(tester.testTextInput.isVisible, isFalse);
      await _press(tester, [_down]);
      expect(second.hasPrimaryFocus, isTrue, reason: '$direction');
    }
  });

  testWidgets('OK begins to type: left and right are the caret\'s, up and down '
      'leave', (tester) async {
    await tester.pumpWidget(_app(_page(text)));
    await tester.pump();
    await _press(tester, [_down, _ok]);
    isAt(tester, 'field', keyboard: true);
    text.selection = const TextSelection.collapsed(offset: 3);
    await _press(tester, [_left, _right, _right, _right]);
    expect(_where(tester), 'field');
    await _press(tester, [_down]);
    isAt(tester, 'below', keyboard: false);
    await _press(tester, [_up]);
    isAt(tester, 'field', keyboard: false);
  });

  testWidgets('a letter of a keyboard begins to type, and is typed', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_page(text)));
    await tester.pump();
    await _press(tester, [_down]);
    text.selection = const TextSelection.collapsed(offset: 3);
    await _press(tester, [LogicalKeyboardKey.keyD]);
    isAt(tester, 'field', keyboard: true);
    expect(text.text, 'abcd');
  });

  testWidgets(
    'several lines: up and down are the caret\'s until the text ends, '
    'and a held key stops there',
    (tester) async {
      text.text = 'one\ntwo\nthree';
      await tester.pumpWidget(_app(_page(text, lines: 3)));
      await tester.pump();
      await _press(tester, [_down, _ok]);
      text.selection = const TextSelection.collapsed(offset: 0);
      await tester.sendKeyDownEvent(_down);
      for (var i = 0; i < 6; i++) {
        await tester.sendKeyRepeatEvent(_down);
      }
      await tester.sendKeyUpEvent(_down);
      await tester.pumpAndSettle();
      expect(_where(tester), 'field');
      text.selection = TextSelection.collapsed(offset: text.text.length);
      await _press(tester, [_down]);
      expect(_where(tester), 'below');
    },
  );

  testWidgets('Backspace and Delete type nothing into a field that rests', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_page(text)));
    await tester.pump();
    await _press(tester, [_down]);
    for (final key in [
      LogicalKeyboardKey.backspace,
      LogicalKeyboardKey.delete,
    ]) {
      await tester.sendKeyEvent(key, character: '\x7f');
      await tester.pump();
    }
    expect(text.text.codeUnits, isNot(contains(0x7f)));
  });

  testWidgets('after Done the next arrow is at the field again', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_page(text)));
    await tester.pump();
    await _press(tester, [_down, _ok]);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await _press(tester, [_down]);
    isAt(tester, 'field', keyboard: false);
    await _press(tester, [_down]);
    isAt(tester, 'below', keyboard: false);
  });

  testWidgets('OK presses a field that opens something', (tester) async {
    var opened = 0;
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            _button('above', first: true),
            TextField(controller: text, readOnly: true, onTap: () => opened++),
          ],
        ),
      ),
    );
    await tester.pump();
    await _press(tester, [_down, _ok]);
    expect(opened, 1);
  });

  testWidgets('once the keyboard is closed every arrow goes on, and OK brings '
      'it again', (tester) async {
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(_page(text)));
    await tester.pump();
    await _press(tester, [_down, _ok]);
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    await tester.pumpAndSettle();
    // Android closes it at Back, and tells the app nothing but the room that is there again.
    tester.testTextInput.hide();
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(_where(tester), 'field');
    await _press(tester, [_ok]);
    isAt(tester, 'field', keyboard: true);
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    await tester.pumpAndSettle();
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    await _press(tester, [_right]);
    expect(_where(tester), 'after');
  });

  testWidgets('a press on a field and Tab open the keyboard at once', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_page(text)));
    await tester.pump();
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    isAt(tester, 'field', keyboard: true);
    Focus.of(tester.element(find.text('before'))).requestFocus();
    await tester.pumpAndSettle();
    await _press(tester, [LogicalKeyboardKey.tab]);
    isAt(tester, 'field', keyboard: true);
  });

  testWidgets(
    'a field in a row is one of the row\'s controls until it is typed '
    'into',
    (tester) async {
      setSize(tester, 900, 500);
      await tester.pumpWidget(
        _app(
          ItemTable<String>(
            rows: const ['one', 'two'],
            rowId: (row) => row,
            cardsBelow: 0,
            onOpen: (_) {},
            columns: [
              ItemColumn(
                id: 'name',
                label: 'Name',
                cell: (_, row) => Text(row),
              ),
              ItemColumn(
                id: 'do',
                label: 'Do',
                width: 400,
                actions: true,
                cell: (_, row) => Row(
                  children: [
                    if (row == 'one')
                      Expanded(child: TextField(controller: text)),
                    _button('drop $row'),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      await tester.tap(find.text('one'));
      await tester.pumpAndSettle();
      // After a touch the first arrow only marks the row.
      await _press(tester, [_right]);
      expect(_where(tester), 'one');
      await _press(tester, [_right]);
      isAt(tester, 'field', keyboard: false);
      await _press(tester, [_right]);
      expect(_where(tester), 'drop one');
      await _press(tester, [_left, _ok]);
      isAt(tester, 'field', keyboard: true);
      await _press(tester, [_left]);
      expect(_where(tester), 'field');
      // Down goes to the next row, not to what lies under the field.
      await _press(tester, [_down, _right]);
      expect(_where(tester), 'drop two');
    },
  );

  testWidgets('a field that rests is typed into once there is more than '
      'arrows', (tester) async {
    final page = _page(text);
    await tester.pumpWidget(_app(page));
    await tester.pump();
    await _press(tester, [_down]);
    isAt(tester, 'field', keyboard: false);
    await tester.pumpWidget(_app(page, steering: Steering.pointer));
    await tester.pumpAndSettle();
    isAt(tester, 'field', keyboard: true);
    tester.testTextInput.enterText('typed');
    await tester.pump();
    expect(text.text, 'typed');
  });

  testWidgets(
    'with a pointer a keyboard that was closed changes nothing for the '
    'arrows after it',
    (tester) async {
      final page = _page(text);
      await tester.pumpWidget(_app(page, steering: Steering.pointer));
      await tester.pump();
      await _press(tester, [_down]);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pump();
      await tester.pumpWidget(_app(page));
      await tester.pump();
      // Typed into, not resting: left is the caret's.
      await _press(tester, [_left]);
      expect(_where(tester), 'field');
      expect(text.selection.extentOffset, 2);
    },
    skip: kIsWeb,
  );

  testWidgets(
    'with a pointer an arrow that comes to a field opens the keyboard, and '
    'the next stays in it',
    (tester) async {
      await tester.pumpWidget(_app(_page(text), steering: Steering.pointer));
      await tester.pump();
      await _press(tester, [_down]);
      isAt(tester, 'field', keyboard: true);
      await _press(tester, [_down]);
      expect(_where(tester), 'field');
    },
    skip: kIsWeb,
  );
}
