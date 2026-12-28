// What a shortcut without repeats takes of a held key, and no more: beside the arrows of a remote, an inner widget,
// an action that throws and an app that was left.
import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _right = LogicalKeyboardKey.arrowRight;
const _down = LogicalKeyboardKey.arrowDown;
const _r = LogicalKeyboardKey.keyR;

/// A browser is told these are Android's, as the other key tests are.
const String? _platform = kIsWeb ? 'android' : null;

ShortcutTable _once(LogicalKeyboardKey key) => ShortcutTable([
  ShortcutSpec(id: 'a', what: 'A', also: {key}, repeats: false),
]);

Widget _app(Widget child, {Steering steering = Steering.pointer}) =>
    MaterialApp(
      home: ShellReachScope(
        reach: ShellReach(steering: steering),
        child: Material(child: child),
      ),
    );

/// A `Focus` that only listens, as around a picture and its controls.
Widget _listens(FocusOnKeyEventCallback onKeyEvent, Widget child) => Focus(
  canRequestFocus: false,
  skipTraversal: true,
  onKeyEvent: onKeyEvent,
  child: child,
);

Widget _button(String label, {FocusNode? node, bool first = false}) =>
    TextButton(
      focusNode: node,
      autofocus: first,
      onPressed: () {},
      child: Text(label),
    );

FocusNode _node() {
  final node = FocusNode();
  addTearDown(node.dispose);
  return node;
}

Future<void> _hold(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(key, platform: _platform);
  await tester.pump();
  for (var i = 0; i < 3; i++) {
    await tester.sendKeyRepeatEvent(key, platform: _platform);
    await tester.pump();
  }
  await tester.sendKeyUpEvent(key, platform: _platform);
  await tester.pump();
}

/// Keys are marked, as on a computer with a keyboard.
void _keyed() {
  FocusManager.instance.highlightStrategy =
      FocusHighlightStrategy.alwaysTraditional;
  addTearDown(
    () => FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.automatic,
  );
}

void main() {
  // First in the file: what is spent here must not have been spent before.
  testWidgets(
    'being asked what a key is does not take it from an inner widget',
    (tester) async {
      _keyed();
      final inner = <KeyEvent>[];
      await tester.pumpWidget(
        _app(
          steering: Steering.automatic,
          CallbackShortcuts(
            bindings: _once(_right).bindings({'a': () {}}),
            child: _listens((_, event) {
              inner.add(event);
              return KeyEventResult.handled;
            }, _button('b', first: true)),
          ),
        ),
      );
      await tester.pump();
      await _hold(tester, _right);
      expect(inner.whereType<KeyRepeatEvent>(), hasLength(3));
    },
  );

  testWidgets('by a remote the repeats of a spent arrow move no focus', (
    tester,
  ) async {
    _keyed();
    final slider = _node();
    final after = _node();
    await tester.pumpWidget(
      _app(
        steering: Steering.arrows,
        _listens(
          _once(_down).handler({
            'a': () {
              slider.requestFocus();
              return true;
            },
          }),
          Column(
            children: [
              _button('b', first: true),
              Slider(focusNode: slider, value: .5, onChanged: (_) {}),
              _button('after', node: after),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await _hold(tester, _down);
    expect(slider.hasPrimaryFocus, isTrue);
    // The next press is a press like any other: it goes on past the slider.
    await tester.sendKeyEvent(_down, platform: _platform);
    await tester.pump();
    expect(after.hasPrimaryFocus, isTrue);
  });

  testWidgets(
    'where keys turn the steering, the first arrow is the handler\'s',
    (tester) async {
      _keyed();
      var ran = 0;
      await tester.pumpWidget(
        _app(
          steering: Steering.automatic,
          _listens(
            _once(_right).handler({
              'a': () {
                ran++;
                return true;
              },
            }),
            _button('b', first: true),
          ),
        ),
      );
      await tester.pump();
      await tester.sendKeyEvent(_right, platform: _platform);
      expect(ran, 1);
    },
  );

  testWidgets('an arrow no handler has still turns the steering', (
    tester,
  ) async {
    _keyed();
    final heard = <LogicalKeyboardKey>[];
    final handler = _once(_right).handler({
      'a': () => true,
    });
    await tester.pumpWidget(
      _app(
        steering: Steering.automatic,
        _listens((node, event) {
          if (event is KeyDownEvent) heard.add(event.logicalKey);
          return KeyEventResult.ignored;
        }, _listens(handler, _button('b', first: true))),
      ),
    );
    await tester.pump();
    // Taken to turn: it goes to nothing else.
    await tester.sendKeyEvent(_down, platform: _platform);
    expect(heard, isEmpty);
  });

  testWidgets('the repeats of a press whose action threw reach nothing', (
    tester,
  ) async {
    final around = <KeyEvent>[];
    await tester.pumpWidget(
      _app(
        _listens(
          (_, event) {
            around.add(event);
            return KeyEventResult.ignored;
          },
          _listens(
            _once(_right).handler({'a': () => throw StateError('broke')}),
            _button('b', first: true),
          ),
        ),
      ),
    );
    await tester.pump();
    await _hold(tester, _right);
    expect(tester.takeException(), isStateError);
    expect(around.whereType<KeyRepeatEvent>(), isEmpty);
  });

  testWidgets('a callback called without a key spends none', (tester) async {
    var ran = 0;
    final callback = _once(_r).bindings({'a': () => ran++}).values.single;
    callback();
    expect(ran, 1);
  });

  group('an app that was left', () {
    late FocusNode field;
    Future<void> held(WidgetTester tester) async {
      field = _node();
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      await tester.pumpWidget(
        _app(
          CallbackShortcuts(
            bindings: _once(_r).bindings({'a': () {}}),
            child: Column(
              children: [
                const Focus(autofocus: true, child: SizedBox(height: 40)),
                TextField(focusNode: field),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.sendKeyDownEvent(_r, platform: _platform);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    }

    // A second window of the app reads as this where only the first is watched: the key is still held.
    testWidgets('keeps them spent while it is away', (tester) async {
      await held(tester);
      expect(
        await tester.sendKeyRepeatEvent(_r, platform: _platform),
        isTrue,
      );
      await tester.sendKeyUpEvent(_r, platform: _platform);
    });

    // Linux tells the next press of a key let go elsewhere as a repeat.
    testWidgets('forgets them as it is back', (tester) async {
      await held(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      field.requestFocus();
      await tester.pump();
      expect(
        await tester.sendKeyRepeatEvent(_r, platform: _platform),
        isFalse,
      );
      await tester.sendKeyUpEvent(_r, platform: _platform);
    });
  });
}
