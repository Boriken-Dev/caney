// FirstFocus: where arrows steer, what appears or takes another's place has a control with the focus, a field at rest,
// and nothing is taken from anybody else.
import 'dart:async';
import 'dart:math';

import 'package:caney/caney.dart';
import 'package:caney/terminal.dart';
import 'package:caney/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _down = LogicalKeyboardKey.arrowDown;
const _ok = LogicalKeyboardKey.select;

Widget _app(Widget home, {Steering steering = Steering.arrows}) => MaterialApp(
  builder: (context, child) => ShellReachScope(
    reach: ShellReach(steering: steering),
    child: child!,
  ),
  home: Material(child: home),
);

/// How often each button was pressed.
final _pressed = <String, int>{};

Widget _button(String name, {bool autofocus = false}) => TextButton(
  autofocus: autofocus,
  onPressed: () => _pressed[name] = (_pressed[name] ?? 0) + 1,
  child: Text(name),
);

/// The text of the button that has the focus, `field` and what is in it, or null.
String? _where() {
  final node = FocusManager.instance.primaryFocus;
  final context = node?.context;
  if (node is FocusScopeNode || context == null) return null;
  final field = context.findAncestorStateOfType<EditableTextState>();
  if (field != null) return 'field ${field.textEditingValue.text}';
  String? label;
  void look(Element element) {
    if (element.widget case Text(:final data)) label ??= data;
    element.visitChildren(look);
  }

  (context as Element).visitChildren(look);
  return label;
}

/// A browser gives the page's own field the focus as soon as the app's has it, so only a shown keyboard is asked there.
void _isAt(WidgetTester tester, String? place, {bool? keyboard}) {
  expect(_where(), place);
  if (keyboard == null || kIsWeb && !keyboard) return;
  expect(tester.testTextInput.isVisible, keyboard, reason: 'at $place');
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, WidgetBuilder dialog) async {
  unawaited(
    showShellDialog<void>(tester.element(find.text('open')), builder: dialog),
  );
  await tester.pumpAndSettle();
}

Widget _dialog(Widget body, {List<Widget> actions = const []}) =>
    ShellDialog(title: 'Edit', body: body, actions: actions);

/// A page whose content is [content] of the value of [shown], with [FirstFocus] around it.
Widget _switching(
  ValueNotifier<String> shown,
  Widget Function(String) content, {
  Widget? beside,
}) => Column(
  children: [
    ?beside,
    FirstFocus(
      child: ValueListenableBuilder(
        valueListenable: shown,
        builder: (context, value, _) =>
            KeyedSubtree(key: ValueKey(value), child: content(value)),
      ),
    ),
  ],
);

/// A field the app gives the focus itself, after the first frame.
class _Typed extends StatefulWidget {
  const _Typed(this.text);

  final TextEditingController text;

  @override
  State<_Typed> createState() => _TypedState();
}

class _TypedState extends State<_Typed> {
  final node = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => node.requestFocus());
  }

  @override
  void dispose() {
    node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      TextField(focusNode: node, controller: widget.text);
}

/// A second view, whose scenes and semantics go nowhere.
class _SecondView extends TestFlutterView {
  _SecondView(TestFlutterView view)
    : super(
        view: view,
        platformDispatcher: view.platformDispatcher,
        display: view.display,
      );

  @override
  int get viewId => 100;

  @override
  void render(Object scene, {Size? size}) {}

  @override
  void updateSemantics(Object update) {}
}

void main() {
  late TextEditingController text;
  setUp(() {
    _pressed.clear();
    text = TextEditingController(text: 'abc');
  });
  tearDown(() => text.dispose());

  group('a dialog where arrows steer', () {
    testWidgets('has its first control focused, a field with no keyboard until '
        'OK', (tester) async {
      await tester.pumpWidget(_app(_button('open', autofocus: true)));
      await _open(
        tester,
        (_) => _dialog(
          Column(
            children: [
              TextField(controller: text),
              _button('below'),
            ],
          ),
          actions: [_button('save')],
        ),
      );
      _isAt(tester, 'field abc', keyboard: false);
      await _press(tester, _down);
      _isAt(tester, 'below', keyboard: false);
      await _press(tester, LogicalKeyboardKey.arrowUp);
      await _press(tester, _ok);
      _isAt(tester, 'field abc', keyboard: true);
    });

    testWidgets('a field with autofocus rests too, the arrows go on', (
      tester,
    ) async {
      await tester.pumpWidget(_app(_button('open', autofocus: true)));
      await _open(
        tester,
        (_) => _dialog(
          Column(
            children: [
              _button('copy'),
              TextField(controller: text, autofocus: true),
              _button('below'),
            ],
          ),
        ),
      );
      _isAt(tester, 'field abc', keyboard: false);
      await _press(tester, _down);
      _isAt(tester, 'below', keyboard: false);
    });

    testWidgets('a button with autofocus has it, though not the first', (
      tester,
    ) async {
      await tester.pumpWidget(_app(_button('open', autofocus: true)));
      await _open(
        tester,
        (_) => _dialog(
          Column(
            children: [
              TextField(controller: text),
              _button('here', autofocus: true),
            ],
          ),
        ),
      );
      _isAt(tester, 'here', keyboard: false);
    });

    testWidgets('a question keeps the keys on keeping, and words alone give '
        'the first action', (tester) async {
      await tester.pumpWidget(_app(_button('open', autofocus: true)));
      unawaited(
        confirmRemoval(
          tester.element(find.text('open')),
          title: 'Delete the run',
          action: 'Delete',
        ),
      );
      await tester.pumpAndSettle();
      _isAt(tester, const ShellWords().keepIt);
      await _press(tester, _ok);
      await _open(
        tester,
        (_) => _dialog(
          const Text('Words and nothing more.'),
          actions: [_button('first'), _button('second')],
        ),
      );
      _isAt(tester, 'first');
    });

    testWidgets('a field the app asks the focus for itself is typed into at '
        'once', (tester) async {
      await tester.pumpWidget(_app(_button('open', autofocus: true)));
      await _open(tester, (_) => _dialog(_Typed(text)));
      _isAt(tester, 'field abc', keyboard: true);
    });

    testWidgets('a field outside FirstFocus with autofocus opens the keyboard '
        'as ever', (tester) async {
      await tester.pumpWidget(
        _app(TextField(controller: text, autofocus: true)),
      );
      await tester.pumpAndSettle();
      _isAt(tester, 'field abc', keyboard: true);
    });
  });

  group('with a pointer', () {
    testWidgets('nothing is moved, and autofocus opens the keyboard', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(FirstFocus(child: _button('open')), steering: Steering.pointer),
      );
      await tester.pumpAndSettle();
      expect(_where(), isNull);
      await _open(tester, (_) => _dialog(TextField(controller: text)));
      expect(_where(), isNull);
      expect(tester.testTextInput.isVisible, isFalse);
      Navigator.of(tester.element(find.text('Edit'))).pop();
      await tester.pumpAndSettle();
      await _open(
        tester,
        (_) => _dialog(TextField(controller: text, autofocus: true)),
      );
      _isAt(tester, 'field abc', keyboard: true);
    });
  });

  group('where the steering is not known', () {
    Widget page() => _app(
      FirstFocus(child: Column(children: [_button('one'), _button('two')])),
      steering: Steering.automatic,
    );

    testWidgets('nothing moves before an arrow, and the first arrow comes to '
        'the first control', (tester) async {
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(_where(), isNull);
      await _press(tester, _down);
      _isAt(tester, 'one');
      expect(_pressed, isEmpty);
    });

    testWidgets('a remote\'s OK turns it and marks the first control, pressing '
        'nothing', (tester) async {
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      await _press(tester, _ok);
      _isAt(tester, 'one');
      expect(_pressed, isEmpty);
      await _press(tester, _ok);
      expect(_pressed, {'one': 1});
    });

    testWidgets('a dialog opened by a mouse is left alone', (tester) async {
      await tester.pumpWidget(
        _app(_button('open'), steering: Steering.automatic),
      );
      await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await _open(tester, (_) => _dialog(TextField(controller: text)));
      expect(_where(), isNull);
      expect(tester.testTextInput.isVisible, isFalse);
    });
  });

  group('an EmptyState', () {
    Widget empty() => EmptyState(
      title: 'Not reached',
      actions: [_button('retry'), _button('other')],
    );

    testWidgets('gives its first action the focus where nobody has it', (
      tester,
    ) async {
      await tester.pumpWidget(_app(empty()));
      await tester.pumpAndSettle();
      _isAt(tester, 'retry');
    });

    testWidgets('takes it from nobody', (tester) async {
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              _button('beside', autofocus: true),
              Expanded(child: empty()),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      _isAt(tester, 'beside');
    });
  });

  group('what takes the place of what had the focus', () {
    late ValueNotifier<String> shown;
    setUp(() => shown = ValueNotifier('terminal'));
    tearDown(() => shown.dispose());

    Widget page(Widget Function(String) content) =>
        _app(_switching(shown, content, beside: _button('outside')));

    Future<void> into(WidgetTester tester, String name) async {
      // The focus was outside before, which is where Flutter falls back to.
      Focus.of(tester.element(find.text('outside'))).requestFocus();
      await tester.pump();
      Focus.of(tester.element(find.text(name))).requestFocus();
      await tester.pumpAndSettle();
    }

    testWidgets('gets it, and not what had it before', (tester) async {
      await tester.pumpWidget(
        page(
          (value) => value == 'terminal'
              ? _button('terminal')
              : Row(children: [_button('yes'), _button('no')]),
        ),
      );
      await tester.pumpAndSettle();
      await into(tester, 'terminal');
      shown.value = 'question';
      await tester.pumpAndSettle();
      _isAt(tester, 'yes');
      await _press(tester, _ok);
      expect(_pressed, {'yes': 1});
    });

    testWidgets('a field with autofocus rests there', (tester) async {
      await tester.pumpWidget(
        page(
          (value) => value == 'terminal'
              ? _button('terminal')
              : Column(
                  children: [
                    _button('above'),
                    TextField(controller: text, autofocus: true),
                  ],
                ),
        ),
      );
      await tester.pumpAndSettle();
      await into(tester, 'terminal');
      shown.value = 'form';
      await tester.pumpAndSettle();
      _isAt(tester, 'field abc', keyboard: false);
    });

    testWidgets('and where nothing had it before it too', (tester) async {
      await tester.pumpWidget(
        _app(
          _switching(
            shown,
            (value) => value == 'terminal'
                ? _button('terminal', autofocus: true)
                : TextField(controller: text, autofocus: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _isAt(tester, 'terminal');
      shown.value = 'form';
      await tester.pumpAndSettle();
      _isAt(tester, 'field abc', keyboard: false);
    });

    testWidgets('while the focus is elsewhere nothing moves', (tester) async {
      await tester.pumpWidget(
        page(
          (value) => value == 'terminal' ? _button('terminal') : _button('yes'),
        ),
      );
      await tester.pumpAndSettle();
      await into(tester, 'terminal');
      Focus.of(tester.element(find.text('outside'))).requestFocus();
      await tester.pumpAndSettle();
      shown.value = 'question';
      await tester.pumpAndSettle();
      _isAt(tester, 'outside');
    });

    testWidgets('that comes later gets it when it comes', (tester) async {
      await tester.pumpWidget(
        page(
          (value) => switch (value) {
            'terminal' => _button('terminal'),
            'loading' => const Text('Connecting'),
            _ => _button('yes'),
          },
        ),
      );
      await tester.pumpAndSettle();
      await into(tester, 'terminal');
      shown.value = 'loading';
      await tester.pumpAndSettle();
      shown.value = 'question';
      await tester.pumpAndSettle();
      _isAt(tester, 'yes');
    });

    testWidgets('that comes after the person did something elsewhere takes '
        'nothing', (tester) async {
      await tester.pumpWidget(
        page(
          (value) => switch (value) {
            'terminal' => _button('terminal'),
            'loading' => const Text('Connecting'),
            _ => _button('yes'),
          },
        ),
      );
      await tester.pumpAndSettle();
      await into(tester, 'terminal');
      shown.value = 'loading';
      await tester.pumpAndSettle();
      _isAt(tester, 'outside');
      await _press(tester, _ok);
      shown.value = 'question';
      await tester.pumpAndSettle();
      _isAt(tester, 'outside');
    });

    testWidgets('and what is drawn over it gets it once it is out of reach', (
      tester,
    ) async {
      final screen = FocusNode();
      addTearDown(screen.dispose);
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              _button('outside'),
              Expanded(
                child: FirstFocus(
                  child: ValueListenableBuilder(
                    valueListenable: shown,
                    builder: (context, value, _) => Stack(
                      children: [
                        ExcludeFocus(
                          excluding: value != 'terminal',
                          child: Focus(
                            focusNode: screen,
                            autofocus: true,
                            onKeyEvent: (_, _) => KeyEventResult.ignored,
                            child: const SizedBox.expand(),
                          ),
                        ),
                        if (value != 'terminal')
                          EmptyState(
                            title: 'Not reached',
                            actions: [_button('again')],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(screen.hasPrimaryFocus, isTrue);
      shown.value = 'ended';
      await tester.pumpAndSettle();
      _isAt(tester, 'again');
    });

    testWidgets('within another FirstFocus is the inner one\'s to give', (
      tester,
    ) async {
      await tester.pumpWidget(_app(_button('open', autofocus: true)));
      await _open(
        tester,
        (_) => _dialog(
          Column(
            children: [
              _button('first of the dialog'),
              FirstFocus(
                child: ValueListenableBuilder(
                  valueListenable: shown,
                  builder: (context, value, _) => value == 'terminal'
                      ? _button('terminal', autofocus: true)
                      : TextButton(
                          key: const ValueKey('yes'),
                          onPressed: () {},
                          child: const Text('yes'),
                        ),
                ),
              ),
            ],
          ),
        ),
      );
      _isAt(tester, 'terminal');
      shown.value = 'question';
      await tester.pumpAndSettle();
      _isAt(tester, 'yes');
    });

    testWidgets('under a dialog waits for it to close', (tester) async {
      await tester.pumpWidget(
        _app(
          _switching(
            shown,
            (value) => value == 'terminal' ? _button('open') : _button('yes'),
            beside: _button('outside'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await into(tester, 'open');
      await _open(tester, (_) => _dialog(_button('inside')));
      _isAt(tester, 'inside');
      shown.value = 'question';
      await tester.pumpAndSettle();
      _isAt(tester, 'inside');
      // Keys in the dialog say nothing about the page under it.
      await _press(tester, _down);
      _isAt(tester, 'inside');
      Navigator.of(tester.element(find.text('inside'))).pop();
      await tester.pumpAndSettle();
      _isAt(tester, 'yes');
    });
  });

  // Flutter puts the focus back on the field beside as what had it goes, and nothing comes in its place yet.
  group('what the person does meanwhile', () {
    late ValueNotifier<String> shown;
    late FocusNode beside;
    setUp(() {
      shown = ValueNotifier('old');
      beside = FocusNode();
    });
    tearDown(() {
      shown.dispose();
      beside.dispose();
    });

    Future<void> waiting(WidgetTester tester) async {
      await tester.pumpWidget(
        _app(
          _switching(
            shown,
            (value) => value == 'wait' ? const Text('wait') : _button(value),
            beside: Column(
              children: [
                _button('outside'),
                TextField(focusNode: beside, controller: text),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      beside.requestFocus();
      await tester.pump();
      Focus.of(tester.element(find.text('old'))).requestFocus();
      await tester.pumpAndSettle();
      shown.value = 'wait';
      await tester.pumpAndSettle();
      expect(beside.hasPrimaryFocus, isTrue);
    }

    Future<void> staysThere(WidgetTester tester) async {
      shown.value = 'done';
      await tester.pumpAndSettle();
      expect(beside.hasPrimaryFocus, isTrue, reason: 'now at ${_where()}');
    }

    testWidgets('a press there keeps it there', (tester) async {
      await waiting(tester);
      await tester.tap(find.byType(TextField), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await staysThere(tester);
    });

    testWidgets('text that comes in by the text input does', (tester) async {
      await waiting(tester);
      tester
          .state<EditableTextState>(find.byType(EditableText))
          .updateEditingValue(const TextEditingValue(text: 'typed'));
      await tester.pump();
      await staysThere(tester);
    });

    testWidgets('a focus that goes away and comes back does', (tester) async {
      await waiting(tester);
      Focus.of(tester.element(find.text('outside'))).requestFocus();
      await tester.pumpAndSettle();
      beside.requestFocus();
      await tester.pumpAndSettle();
      await staysThere(tester);
    });

    testWidgets('and a focus the app gives in the same frame does', (
      tester,
    ) async {
      await waiting(tester);
      Focus.of(tester.element(find.text('outside'))).requestFocus();
      shown.value = 'again';
      await tester.pumpAndSettle();
      shown.value = 'once more';
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => beside.requestFocus(),
      );
      await tester.pumpAndSettle();
      expect(beside.hasPrimaryFocus, isTrue);
    });
  });

  group('takes nothing', () {
    testWidgets('from an app\'s own Focus that has keys', (tester) async {
      final own = FocusNode();
      addTearDown(own.dispose);
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              Focus(
                focusNode: own,
                autofocus: true,
                onKeyEvent: (_, _) => KeyEventResult.ignored,
                child: const SizedBox(width: 10, height: 10),
              ),
              FirstFocus(child: _button('one')),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(own.hasPrimaryFocus, isTrue);
    });

    testWidgets('from a terminal that is held', (tester) async {
      final screen = TerminalScreen(onInput: (_) {});
      final node = FocusNode();
      final there = ValueNotifier(false);
      addTearDown(screen.dispose);
      addTearDown(node.dispose);
      addTearDown(there.dispose);
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              Expanded(
                child: TerminalScreenView(
                  screen,
                  focusNode: node,
                  autofocus: true,
                ),
              ),
              ValueListenableBuilder(
                valueListenable: there,
                builder: (context, value, _) => value
                    ? FirstFocus(child: _button('next'))
                    : const SizedBox(),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      there.value = true;
      await tester.pumpAndSettle();
      expect(node.hasFocus, isTrue);
    });

    testWidgets('from a menu or the command palette, as the page changes', (
      tester,
    ) async {
      final shown = ValueNotifier('start');
      addTearDown(shown.dispose);
      await tester.pumpWidget(_app(_switching(shown, _button)));
      await tester.pumpAndSettle();
      for (final open in <void Function(BuildContext)>[
        (context) => unawaited(
          showMenu<int>(
            context: context,
            position: const RelativeRect.fromLTRB(10, 10, 0, 0),
            items: const [PopupMenuItem(value: 1, child: Text('entry'))],
          ),
        ),
        (context) => unawaited(
          showCommandPalette(
            context,
            items: [CommandItem(label: 'Find name', run: () {})],
          ),
        ),
      ]) {
        open(tester.element(find.text(shown.value)));
        await tester.pumpAndSettle();
        final held = FocusManager.instance.primaryFocus;
        shown.value = '${shown.value} on';
        await tester.pumpAndSettle();
        expect(FocusManager.instance.primaryFocus, same(held));
        Navigator.of(held!.context!).pop();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('from the one beside it that had something first', (
      tester,
    ) async {
      final first = Completer<bool>(), second = Completer<bool>();
      Widget region(Completer<bool> ready, String name) => FirstFocus(
        child: FutureBuilder(
          future: ready.future,
          builder: (_, got) => got.hasData ? _button(name) : const Text('wait'),
        ),
      );
      await tester.pumpWidget(
        _app(Row(children: [region(first, 'a'), region(second, 'b')])),
      );
      second.complete(true);
      await tester.pumpAndSettle();
      _isAt(tester, 'b');
      first.complete(true);
      await tester.pumpAndSettle();
      _isAt(tester, 'b');
    });

    testWidgets('from a field of another window, and waits for this one', (
      tester,
    ) async {
      final second = _SecondView(tester.view);
      final shown = ValueNotifier('old');
      final field = FocusNode();
      addTearDown(shown.dispose);
      addTearDown(field.dispose);
      await tester.pumpWidget(
        wrapWithView: false,
        ViewCollection(
          views: [
            View(view: tester.view, child: _app(_switching(shown, _button))),
            View(
              view: second,
              child: _app(TextField(focusNode: field)),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      Focus.of(tester.element(find.text('old'))).requestFocus();
      await tester.pumpAndSettle();
      field.requestFocus();
      await tester.pumpAndSettle();
      shown.value = 'new';
      await tester.pumpAndSettle();
      expect(field.hasPrimaryFocus, isTrue, reason: 'now at ${_where()}');
    });

    testWidgets('from another window that has the focus on nothing', (
      tester,
    ) async {
      final second = _SecondView(tester.view);
      final shown = ValueNotifier('old');
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        wrapWithView: false,
        ViewCollection(
          views: [
            View(view: tester.view, child: _app(_switching(shown, _button))),
            View(view: second, child: _app(const Text('words'))),
          ],
        ),
      );
      await tester.pumpAndSettle();
      final ours = Focus.of(tester.element(find.text('old')));
      ours.requestFocus();
      await tester.pumpAndSettle();
      final theirs = FocusScope.of(tester.element(find.text('words')))
        ..requestFocus();
      await tester.pumpAndSettle();
      shown.value = 'new';
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, theirs);
      Focus.of(tester.element(find.text('new'))).enclosingScope!.requestFocus();
      await tester.pumpAndSettle();
      _isAt(tester, 'new');
    });

    testWidgets('from a focus around it', (tester) async {
      // Keys bubble to it from a control all the same.
      await tester.pumpWidget(
        _app(
          Focus(
            autofocus: true,
            onKeyEvent: (_, _) => KeyEventResult.ignored,
            child: FirstFocus(child: _button('one')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _isAt(tester, 'one');
    });

    testWidgets('from another window', (tester) async {
      final second = _SecondView(tester.view);
      Widget views({required bool both}) => ViewCollection(
        views: [
          View(view: tester.view, child: _app(_button('one'))),
          if (both)
            View(
              view: second,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: ShellReachScope(
                  reach: const ShellReach(steering: Steering.arrows),
                  child: Material(child: FirstFocus(child: _button('two'))),
                ),
              ),
            ),
        ],
      );
      await tester.pumpWidget(views(both: false), wrapWithView: false);
      await tester.pumpAndSettle();
      expect(_where(), isNull);
      await tester.pumpWidget(views(both: true), wrapWithView: false);
      await tester.pumpAndSettle();
      expect(_where(), isNull);
      Focus.of(tester.element(find.text('one'))).requestFocus();
      await tester.pumpAndSettle();
      _isAt(tester, 'one');
    });

    testWidgets('and has it once its own window has the focus', (tester) async {
      final second = _SecondView(tester.view);
      await tester.pumpWidget(
        wrapWithView: false,
        ViewCollection(
          views: [
            View(view: tester.view, child: _app(_button('one'))),
            View(
              view: second,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: ShellReachScope(
                  reach: const ShellReach(steering: Steering.arrows),
                  child: Material(child: FirstFocus(child: _button('two'))),
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(_where(), isNull);
      // As the window that is come to has it: on its scope.
      Focus.of(tester.element(find.text('two'))).enclosingScope!.requestFocus();
      await tester.pumpAndSettle();
      _isAt(tester, 'two');
    });

    testWidgets('from a PictureList, on its scope or on a row', (tester) async {
      final layers = PictureLayers();
      final banner = ValueNotifier(false);
      addTearDown(layers.dispose);
      addTearDown(banner.dispose);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder(
            valueListenable: banner,
            builder: (context, shown, _) => PictureFrame(
              layers: layers,
              picture: const ColoredBox(color: Colors.black),
              lists: {
                'walked': PictureList(
                  edge: PictureEdge.start,
                  builder: (_) =>
                      Column(children: [_button('row'), _button('next row')]),
                ),
                'still': PictureList(
                  edge: PictureEdge.end,
                  walk: false,
                  builder: (_) => const Text('a guide'),
                ),
              },
              child: shown ? FirstFocus(child: _button('banner')) : null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final list in ['walked', 'still']) {
        layers.open(list);
        await tester.pumpAndSettle();
        final held = FocusManager.instance.primaryFocus;
        banner.value = true;
        await tester.pumpAndSettle();
        expect(FocusManager.instance.primaryFocus, held, reason: list);
        banner.value = false;
        layers.close();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('from a PictureFrame in it, whose start stands', (
      tester,
    ) async {
      final layers = PictureLayers();
      addTearDown(layers.dispose);
      for (final start in [PictureStart.controls, PictureStart.picture]) {
        await tester.pumpWidget(
          _app(
            FirstFocus(
              key: ValueKey(start),
              child: PictureFrame(
                layers: layers,
                start: start,
                picture: const ColoredBox(color: Colors.black),
                top: _button('top'),
                bottom: _button('bottom'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (start == PictureStart.controls) {
          _isAt(tester, 'bottom');
        } else {
          expect(
            FocusManager.instance.primaryFocus?.debugLabel,
            'PictureFrame picture',
          );
        }
      }
    });
  });

  group('hidden or nested', () {
    testWidgets('a control put out of sight counts as gone', (tester) async {
      final hidden = ValueNotifier(false);
      addTearDown(hidden.dispose);
      for (final hide in <Widget Function(bool, Widget)>[
        (hidden, child) => Offstage(offstage: hidden, child: child),
        (hidden, child) =>
            Visibility(visible: !hidden, maintainState: true, child: child),
      ]) {
        hidden.value = false;
        await tester.pumpWidget(
          _app(
            FirstFocus(
              key: UniqueKey(),
              child: Column(
                children: [
                  ValueListenableBuilder(
                    valueListenable: hidden,
                    builder: (context, value, _) => hide(value, _button('old')),
                  ),
                  _button('seen'),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        _isAt(tester, 'old');
        hidden.value = true;
        await tester.pumpAndSettle();
        _isAt(tester, 'seen');
      }
    });

    testWidgets('one within with nothing to give leaves it to the one around', (
      tester,
    ) async {
      final shown = ValueNotifier('a');
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        _app(
          FirstFocus(
            child: Column(
              children: [
                _button('around'),
                _switching(
                  shown,
                  (value) => value == 'a'
                      ? _button('a', autofocus: true)
                      : const Text('gone'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _isAt(tester, 'a');
      shown.value = 'b';
      await tester.pumpAndSettle();
      _isAt(tester, 'around');
    });

    testWidgets('a kept panel shown again takes nothing from the page', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1450, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final shown = ValueNotifier('panel A');
      final layout = ShellLayout()..setPanelOpen(PanelSlot.right, true);
      addTearDown(shown.dispose);
      addTearDown(layout.dispose);
      await tester.pumpWidget(
        _app(
          ShellFrame(
            layout: layout,
            sections: [
              AppSection(
                id: 'home',
                label: 'Home',
                icon: Icons.home,
                main: (_) => _button('page'),
              ),
            ],
            right: ShellPanel(
              title: 'Tools',
              body: (_) => _switching(shown, _button),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Focus.of(tester.element(find.text('panel A'))).requestFocus();
      await tester.pumpAndSettle();
      layout.setPanelOpen(PanelSlot.right, false);
      await tester.pumpAndSettle();
      Focus.of(tester.element(find.text('page'))).requestFocus();
      await tester.pumpAndSettle();
      shown.value = 'panel B';
      await tester.pumpAndSettle();
      layout.setPanelOpen(PanelSlot.right, true);
      await tester.pumpAndSettle();
      _isAt(tester, 'page');
    });

    testWidgets('a kept place shown where nobody has the focus gets it', (
      tester,
    ) async {
      final shown = ValueNotifier(true);
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              _button('outside'),
              Expanded(
                child: ValueListenableBuilder(
                  valueListenable: shown,
                  builder: (context, value, _) => KeptAlive(
                    shown: value,
                    child: FirstFocus(child: _button('kept')),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      Focus.of(tester.element(find.text('outside'))).requestFocus();
      await tester.pumpAndSettle();
      shown.value = false;
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
      shown.value = true;
      await tester.pumpAndSettle();
      _isAt(tester, 'kept');
    });

    testWidgets('one shut out of the focus while it had it has it again where '
        'nobody does', (tester) async {
      final out = ValueNotifier(false);
      addTearDown(out.dispose);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder(
            valueListenable: out,
            builder: (context, value, _) => ExcludeFocus(
              excluding: value,
              child: FirstFocus(child: _button('in')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _isAt(tester, 'in');
      out.value = true;
      await tester.pumpAndSettle();
      _isAt(tester, null);
      out.value = false;
      await tester.pumpAndSettle();
      _isAt(tester, 'in');
    });

    testWidgets('what comes after an empty moment, one over another', (
      tester,
    ) async {
      final shown = ValueNotifier(0);
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        _app(
          FirstFocus(
            child: ValueListenableBuilder(
              valueListenable: shown,
              builder: (context, value, _) => AnimatedSwitcher(
                duration: const Duration(milliseconds: 140),
                child: KeyedSubtree(
                  key: ValueKey(value),
                  child: _button('item $value'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (var i = 1; i < 12; i++) {
        shown.value = i;
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      _isAt(tester, 'item 11');
    });

    testWidgets('a SearchField that asks rests, and OK types', (tester) async {
      await tester.pumpWidget(_app(_button('open', autofocus: true)));
      await _open(
        tester,
        (_) => _dialog(const SearchField(autofocus: true, hint: 'Find names')),
      );
      _isAt(tester, 'field ', keyboard: false);
      expect(find.bySemanticsLabel('Find names'), findsOneWidget);
      await _press(tester, _ok);
      expect(tester.testTextInput.isVisible, isTrue);
    });
  });

  testWidgets('with a pointer an EmptyState is as ever: Tab comes to it', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        EmptyState(title: 'Empty', actions: [_button('retry')]),
        steering: Steering.pointer,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('retry'), findsOneWidget);
    expect(_where(), isNull);
    await _press(tester, LogicalKeyboardKey.tab);
    _isAt(tester, 'retry');
  });

  testWidgets(
    'a random walk takes nobody\'s focus and leaves none without it',
    (tester) async {
      for (var seed = 0; seed < _walks; seed++) {
        await _walk(tester, seed);
      }
    },
  );

  group('of rows that scroll', () {
    testWidgets('the first in view has it, and nothing scrolls', (
      tester,
    ) async {
      final scroll = ScrollController(initialScrollOffset: 480);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _app(
          FirstFocus(
            child: ListView(
              controller: scroll,
              children: [
                for (var i = 0; i < 60; i++)
                  SizedBox(height: 48, child: _button('row $i')),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _isAt(tester, 'row 10');
      expect(scroll.offset, 480);
    });

    testWidgets('rows have it at the one that is chosen', (tester) async {
      final opened = <int>[];
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              Expanded(
                child: FirstFocus(
                  child: ItemTable<int>(
                    rows: List.generate(5, (i) => i),
                    rowId: (i) => '$i',
                    current: '3',
                    onOpen: opened.add,
                    columns: const [
                      ItemColumn(id: 'n', label: 'N', cell: _rowCell),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _press(tester, _ok);
      expect(opened, [3]);
    });
  });

  group('a walk by arrows', () {
    testWidgets('over a dialog misses nothing and is not trapped', (
      tester,
    ) async {
      await tester.pumpWidget(_app(_button('open', autofocus: true)));
      await _open(
        tester,
        (_) => _dialog(
          Column(
            children: [
              TextField(controller: text, autofocus: true),
              _button('below'),
            ],
          ),
          actions: [_button('cancel'), _button('save')],
        ),
      );
      final walk = await walkWithArrows((key) => _press(tester, key));
      expect(walk.missed, isEmpty);
      expect(walk.traps, isEmpty);
      expect(walk.lost, isEmpty);
      expect(text.text, 'abc');
    });

    testWidgets('over what takes another\'s place too', (tester) async {
      final shown = ValueNotifier('terminal');
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        _app(
          _switching(
            shown,
            (value) => value == 'terminal'
                ? _button('terminal', autofocus: true)
                : EmptyState(
                    title: 'Not reached',
                    actions: [_button('retry'), _button('leave')],
                  ),
            beside: _button('outside'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      shown.value = 'gone';
      await tester.pumpAndSettle();
      _isAt(tester, 'retry');
      final walk = await walkWithArrows((key) => _press(tester, key));
      expect(walk.missed, isEmpty);
      expect(walk.traps, isEmpty);
      expect(walk.lost, isEmpty);
    });
  });

  group('FirstFocus.here', () {
    testWidgets(
      'a plain autofocus in a section scope steals focus from a side list, while FirstFocus.here does not',
      (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(1280, 800);
        addTearDown(tester.view.reset);
        for (final useHere in [false, true]) {
          final layout = ShellLayout(store: MemoryLayoutStore());
          final content = ValueNotifier('terminal');
          addTearDown(content.dispose);
          await tester.pumpWidget(
            _app(
              ShellFrame(
                layout: layout,
                sections: [
                  AppSection(
                    id: 's',
                    label: 'Sessions',
                    icon: Icons.terminal,
                    side: (_) => SidePane(
                      title: 'List',
                      body: ListView(
                        children: [SideRow(title: 'Session 1', onTap: () {})],
                      ),
                    ),
                    main: (_) => FirstFocus(
                      child: ValueListenableBuilder(
                        valueListenable: content,
                        builder: (_, value, _) => value == 'terminal'
                            ? _button('terminal')
                            : Column(
                                children: [
                                  _button('first'),
                                  useHere
                                      ? FirstFocus.here(child: _button('retry'))
                                      : _button('retry', autofocus: true),
                                ],
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();
          Focus.of(tester.element(find.text('Session 1'))).requestFocus();
          await tester.pumpAndSettle();
          _isAt(tester, 'Session 1');
          content.value = 'end';
          await tester.pumpAndSettle();
          _isAt(tester, useHere ? 'Session 1' : 'retry');
        }
      },
    );

    testWidgets('picks the marked control at start and on replacement', (
      tester,
    ) async {
      final shown = ValueNotifier('a');
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        _app(
          FirstFocus(
            child: ValueListenableBuilder(
              valueListenable: shown,
              builder: (_, value, _) => value == 'a'
                  ? Column(
                      children: [
                        _button('one'),
                        FirstFocus.here(child: _button('two')),
                      ],
                    )
                  : Column(
                      children: [
                        _button('three'),
                        FirstFocus.here(child: _button('four')),
                      ],
                    ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _isAt(tester, 'two');
      shown.value = 'b';
      await tester.pumpAndSettle();
      _isAt(tester, 'four');
    });

    testWidgets(
      'rests a marked field, holds a key-owning control, and skips disabled',
      (tester) async {
        final field = FocusNode();
        addTearDown(field.dispose);
        await tester.pumpWidget(
          _app(
            FirstFocus(
              child: Column(
                children: [
                  _button('above'),
                  FirstFocus.here(
                    child: TextField(focusNode: field, controller: text),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(field.hasPrimaryFocus, isTrue);
        // A browser gives the page's own field the focus as soon as the app's has it.
        if (!kIsWeb) expect(tester.testTextInput.isVisible, isFalse);

        final ownKeys = FocusNode();
        var keys = 0;
        addTearDown(ownKeys.dispose);
        await tester.pumpWidget(
          _app(
            FirstFocus(
              child: Column(
                children: [
                  _button('above'),
                  FirstFocus.here(
                    child: Focus(
                      focusNode: ownKeys,
                      onKeyEvent: (_, event) {
                        if (event is KeyDownEvent) keys++;
                        return KeyEventResult.handled;
                      },
                      child: const Text('terminal'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(ownKeys.hasPrimaryFocus, isTrue);
        await _press(tester, LogicalKeyboardKey.arrowRight);
        expect(keys, 1);

        await tester.pumpWidget(
          _app(
            FirstFocus(
              child: Column(
                children: [
                  _button('fallback'),
                  const FirstFocus.here(
                    child: TextButton(onPressed: null, child: Text('off')),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        _isAt(tester, 'fallback');
      },
    );

    for (final (what, rival) in [
      ('a field with autofocus', () => const TextField(autofocus: true)),
      ('a button with autofocus', () => _button('rival', autofocus: true)),
      (
        'an autofocus in a scope of its own',
        () => const FocusScope(child: TextField(autofocus: true)),
      ),
    ]) {
      testWidgets('comes before $what', (tester) async {
        for (final first in [true, false]) {
          final marked = FirstFocus.here(child: _button('marked'));
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(
            _app(
              FirstFocus(
                child: Column(
                  children: [if (first) marked, rival(), if (!first) marked],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          _isAt(tester, 'marked', keyboard: false);
        }
      });
    }

    testWidgets('comes before an autofocus as content takes another\'s place', (
      tester,
    ) async {
      final shown = ValueNotifier(false);
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        _app(
          FirstFocus(
            child: ValueListenableBuilder(
              valueListenable: shown,
              builder: (_, value, _) => value
                  ? Column(
                      children: [
                        const TextField(autofocus: true),
                        FirstFocus.here(child: _button('marked')),
                      ],
                    )
                  : _button('before'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _isAt(tester, 'before');
      shown.value = true;
      await tester.pumpAndSettle();
      _isAt(tester, 'marked', keyboard: false);
    });

    testWidgets('yields to what the app asks for as it appears', (
      tester,
    ) async {
      final asked = FocusNode();
      addTearDown(asked.dispose);
      var done = false;
      await tester.pumpWidget(
        _app(
          FirstFocus(
            child: Builder(
              builder: (context) {
                if (!done) {
                  done = true;
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => asked.requestFocus(),
                  );
                }
                return Column(
                  children: [
                    const TextField(autofocus: true),
                    FirstFocus.here(child: _button('marked')),
                    TextButton(
                      focusNode: asked,
                      onPressed: () {},
                      child: const Text('asked'),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _isAt(tester, 'asked');
    });

    testWidgets('passes over what is no stop', (tester) async {
      final holder = FocusNode(skipTraversal: true);
      addTearDown(holder.dispose);
      await tester.pumpWidget(
        _app(
          FirstFocus(
            child: Column(
              children: [
                _button('above'),
                FirstFocus.here(
                  child: Column(
                    children: [
                      Focus(focusNode: holder, child: const Text('holder')),
                      _button('one'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _isAt(tester, 'one');
    });

    testWidgets('begins a ChoiceStrip at the chosen option', (tester) async {
      await tester.pumpWidget(
        _app(
          FirstFocus(
            child: Column(
              children: [
                _button('above'),
                FirstFocus.here(
                  child: ChoiceStrip(
                    label: 'Season',
                    options: [
                      for (var i = 1; i <= 20; i++)
                        SegmentOption(value: i, label: 'Season $i'),
                    ],
                    selected: 10,
                    onChanged: (_) {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _isAt(tester, 'Season 10');
      expect(find.text('Season 10').hitTestable(), findsOneWidget);
    });

    testWidgets(
      'stays within its own FirstFocus and does nothing for pointer',
      (tester) async {
        await tester.pumpWidget(
          _app(
            FirstFocus(
              child: Column(
                children: [
                  _button('outer'),
                  FirstFocus(child: FirstFocus.here(child: _button('inner'))),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // The inner FirstFocus claims its own marked control; outer does not steal it.
        _isAt(tester, 'inner');

        final node = FocusNode();
        addTearDown(node.dispose);
        await tester.pumpWidget(
          _app(
            FirstFocus(
              child: FirstFocus.here(
                child: TextButton(
                  focusNode: node,
                  onPressed: () {},
                  child: const Text('pointer'),
                ),
              ),
            ),
            steering: Steering.pointer,
          ),
        );
        await tester.pumpAndSettle();
        expect(node.hasFocus, isFalse);
      },
    );
  });
}

Widget _rowCell(BuildContext context, int item) => Text('item $item');

/// Walks of the random test: a few in the suite, many with `--dart-define=FIRST_FOCUS_WALKS=300`.
const _walks = int.fromEnvironment('FIRST_FOCUS_WALKS', defaultValue: 4);

/// Whether a person can be at [node].
bool _usable(FocusNode node) {
  final context = node.context;
  return node is! FocusScopeNode &&
      context != null &&
      context.mounted &&
      !node.skipTraversal &&
      node.canRequestFocus &&
      node.ancestors.every((around) => around.descendantsAreFocusable) &&
      (ModalRoute.of(context)?.isCurrent ?? true) &&
      context.findAncestorWidgetOfExactType<Offstage>()?.offstage != true;
}

/// Content of one of several [kind]s; those that ask for the focus by `autofocus` do only where [asks].
Widget _content(
  int kind,
  String name,
  VoidCallback pressed, {
  required bool asks,
}) {
  Widget button(String what, {bool autofocus = false, bool enabled = true}) =>
      TextButton(
        autofocus: autofocus,
        onPressed: enabled ? pressed : null,
        child: Text('$name $what'),
      );
  return switch (kind) {
    0 => Column(children: [button('one'), button('two')]),
    1 => Column(
      children: [
        button('above'),
        TextField(autofocus: asks),
      ],
    ),
    2 => const Text('loading'),
    3 => EmptyState(title: 'none', actions: [button('retry')]),
    4 => Column(
      children: [
        Offstage(child: button('off')),
        button('on'),
      ],
    ),
    5 => Column(children: [button('not', enabled: false), button('is')]),
    6 => Column(
      children: [
        button('over'),
        const FirstFocus(child: Text('nothing within')),
      ],
    ),
    7 => Visibility(
      visible: false,
      maintainState: true,
      child: button('unseen'),
    ),
    8 => FirstFocus(child: Column(children: [button('inner'), button('next')])),
    _ => button('asks', autofocus: asks),
  };
}

const _kinds = 10;

Future<void> _walk(WidgetTester tester, int seed) async {
  final random = Random(seed);
  // Kind and generation of each of the two places whose content changes.
  final places = [ValueNotifier((0, 0)), ValueNotifier((0, 0))];
  final panel = ValueNotifier(true);
  var pressed = 0;
  var dialog = false;
  void change(int place) {
    final (_, generation) = places[place].value;
    places[place].value = (
      random.nextInt(_kinds),
      // Half the time in place, on the same elements.
      random.nextBool() ? generation : generation + 1,
    );
  }

  Widget place(int i) => FirstFocus(
    child: ValueListenableBuilder(
      valueListenable: places[i],
      builder: (context, value, _) => KeyedSubtree(
        key: ValueKey(value.$2),
        // Flutter's own `autofocus` under a dialog takes the focus out of it
        // where the page has it on nothing, with no FirstFocus too.
        child: _content(value.$1, 'p$i', asks: !dialog, () {
          pressed++;
          change(i);
        }),
      ),
    ),
  );

  await tester.pumpWidget(
    _app(
      KeyedSubtree(
        key: UniqueKey(),
        child: FirstFocus(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    _button('beside'),
                    const TextField(),
                    _button('open'),
                  ],
                ),
              ),
              Expanded(child: place(0)),
              Expanded(
                child: ValueListenableBuilder(
                  valueListenable: panel,
                  builder: (context, shown, _) =>
                      KeptAlive(shown: shown, child: place(1)),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  // What the person is at by their own doing, and whether they left the focus on nothing.
  FocusNode? chosen;
  var loose = false, looseUnder = false;
  final steps = <String>[];
  for (var step = 0; step < 80; step++) {
    final before = FocusManager.instance.primaryFocus;
    final presses = pressed;
    final stops = [
      ...FocusManager.instance.rootScope.descendants.where(_usable),
    ];
    var own = false, leaves = false;
    final action = random.nextInt(12);
    switch (action) {
      case 0 || 1 || 2:
        steps.add('change');
        change(random.nextInt(2));
      case 3:
        steps.add('panel');
        panel.value = !panel.value;
      case 4:
        chosen = null;
        // A dialog that closes gives the page back as the person left it.
        if (dialog) {
          loose = looseUnder;
          steps.add('close');
          Navigator.of(tester.element(find.text('Edit'))).pop();
        } else {
          steps.add('dialog');
          looseUnder = loose;
          loose = false;
          unawaited(
            showShellDialog<void>(
              tester.element(find.text('open')),
              builder: (_) => _dialog(
                const TextField(),
                actions: [_button('cancel'), _button('save')],
              ),
            ),
          );
        }
        dialog = !dialog;
      case 5 || 6:
        own = true;
        final key = [
          _down,
          LogicalKeyboardKey.arrowUp,
          LogicalKeyboardKey.arrowLeft,
          LogicalKeyboardKey.arrowRight,
        ][random.nextInt(4)];
        steps.add(key.keyLabel);
        await tester.sendKeyEvent(key);
      case 7:
        own = true;
        steps.add('OK');
        await tester.sendKeyEvent(_ok);
      case 8:
        final others = [...stops.where((node) => node != before)];
        if (others.isNotEmpty) {
          own = true;
          steps.add('screen reader');
          others[random.nextInt(others.length)].requestFocus();
        }
      case 9:
        if (stops.isNotEmpty) {
          own = true;
          steps.add('mouse');
          // A mouse that presses outside a field takes the focus from it.
          leaves =
              before?.context?.findAncestorStateOfType<EditableTextState>() !=
              null;
          await tester.tapAt(
            stops[random.nextInt(stops.length)].rect.center,
            kind: PointerDeviceKind.mouse,
          );
        }
      default:
        final at = before?.context
            ?.findAncestorStateOfType<EditableTextState>();
        if (at != null && _usable(before!)) {
          own = true;
          steps.add('type');
          at.updateEditingValue(TextEditingValue(text: 'typed $step'));
        }
    }
    await tester.pumpAndSettle();
    final now = FocusManager.instance.primaryFocus!;
    final reason =
        'walk $seed, ${steps.length > 8 ? steps.sublist(steps.length - 8) : steps}, '
        'places ${places.map((p) => p.value.$1).toList()}, panel ${panel.value}, at ${_where()}';
    final changed = pressed != presses;
    final kept = chosen;
    if (!own && kept != null && _usable(kept)) {
      expect(now, kept, reason: 'taken: $reason');
    }
    if (own) {
      chosen = !changed && _usable(now) ? now : null;
      loose = !_usable(now) && (loose || leaves || !changed);
    } else {
      if (now != chosen) chosen = null;
      if (_usable(now)) loose = false;
    }
    if (!loose && FocusManager.instance.rootScope.descendants.any(_usable)) {
      expect(_usable(now), isTrue, reason: 'nowhere: $reason');
    }
  }
  if (dialog) {
    Navigator.of(tester.element(find.text('Edit'))).pop();
    await tester.pumpAndSettle();
  }
  for (final place in places) {
    place.dispose();
  }
  panel.dispose();
}
