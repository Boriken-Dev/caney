// FirstFocus: where arrows steer, what appears or takes another's place has a control with the focus, a field at rest,
// and nothing is taken from anybody else.
import 'dart:async';

import 'package:caney/caney.dart';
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
}

Widget _rowCell(BuildContext context, int item) => Text('item $item');
