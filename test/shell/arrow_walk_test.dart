// The walk the tests of this folder go over a screen with: what it finds, and that it ends on any screen.
import 'package:caney/caney.dart';
import 'package:caney/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _button(String name) =>
    TextButton(autofocus: name == 'first', onPressed: () {}, child: Text(name));

Widget _app(Widget home) => MaterialApp(
  builder: (context, child) => ShellReachScope(
    reach: const ShellReach(steering: Steering.arrows),
    child: child!,
  ),
  home: Material(child: home),
);

/// [child] in the middle of four buttons.
Widget _around(Widget child) => _app(
  Column(
    children: [
      _button('first'),
      Expanded(
        child: Row(
          children: [
            _button('before'),
            Expanded(child: child),
            _button('after'),
          ],
        ),
      ),
      _button('last'),
    ],
  ),
);

Future<void> Function(LogicalKeyboardKey) _press(WidgetTester tester) =>
    (key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    };

/// A button whose focus node is another after each press of a key.
class _Fresh extends StatefulWidget {
  const _Fresh();

  @override
  State<_Fresh> createState() => _FreshState();
}

class _FreshState extends State<_Fresh> {
  FocusNode node = FocusNode(debugLabel: 'fresh 0');
  int made = 0;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_key);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    node.dispose();
    super.dispose();
  }

  bool _key(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final old = node;
      setState(() => node = FocusNode(debugLabel: 'fresh ${++made}'));
      node.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    });
    WidgetsBinding.instance.scheduleFrame();
    return false;
  }

  @override
  Widget build(BuildContext context) => TextButton(
    key: ObjectKey(node),
    focusNode: node,
    autofocus: true,
    onPressed: () {},
    child: const Text('again'),
  );
}

void main() {
  testWidgets('tells what no arrow comes to, and what keeps them', (
    tester,
  ) async {
    await tester.pumpWidget(
      _around(
        Column(
          children: [
            Focus(
              debugLabel: 'keeps',
              onKeyEvent: (_, _) => KeyEventResult.handled,
              child: const SizedBox(width: 200, height: 40),
            ),
            Stack(children: [_button('above'), _button('under')]),
          ],
        ),
      ),
    );
    await tester.pump();
    final walk = await walkWithArrows(_press(tester), within: 3);
    expect(walk.traps, ['keeps'], reason: '$walk');
    expect(walk.missed, hasLength(1), reason: '$walk');
    expect(walk.missed.single, anyOf('above', 'under'));
    expect(walk.reached, contains('last'), reason: '$walk');
  });

  testWidgets('a thing that gets a new focus node at each press ends it with '
      'an error that names the last places found', (tester) async {
    await tester.pumpWidget(_app(const Center(child: _Fresh())));
    await tester.pumpAndSettle();
    var presses = 0;
    Object? error;
    try {
      await walkWithArrows((key) async {
        if (++presses > 1000) throw 'still walking after 1000 presses';
        await _press(tester)(key);
      }, limit: 100);
    } catch (thrown) {
      error = thrown;
    }
    expect(error, isA<StateError>());
    expect('$error', contains('fresh'));
    expect(presses, lessThanOrEqualTo(100));
  });

  testWidgets('a ListView.builder of 60 buttons is walked', (tester) async {
    await tester.pumpWidget(
      _app(
        ListView.builder(
          itemCount: 60,
          itemBuilder: (_, i) => _button('button $i'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final walk = await walkWithArrows(_press(tester), within: 2);
    expect(walk.reached, contains('button 0'), reason: '$walk');
    expect(walk.reached, contains('button 59'), reason: '$walk');
    expect(walk.missed, isEmpty, reason: '$walk');
    expect(walk.traps, isEmpty, reason: '$walk');
  });

  testWidgets('a field between two buttons in a row is blamed for nothing, '
      'and nothing is typed into it', (tester) async {
    final text = TextEditingController(text: 'abc');
    addTearDown(text.dispose);
    await tester.pumpWidget(
      _app(
        Row(
          children: [
            _button('first'),
            Expanded(child: TextField(controller: text)),
            _button('last'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final walk = await walkWithArrows(_press(tester));
    expect(walk.missed, isEmpty, reason: '$walk');
    expect(walk.traps, isEmpty, reason: '$walk');
    expect(walk.reached, contains('last'), reason: '$walk');
    // In a browser the page's own field has the focus as soon as the app's has it.
    if (!kIsWeb) expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('an arrow that loses the focus is told', (tester) async {
    await tester.pumpWidget(
      _around(
        Center(
          child: Focus(
            debugLabel: 'drops',
            onKeyEvent: (node, event) {
              // Not as the key comes up: the arrow that came here is let go here.
              if (event is! KeyDownEvent ||
                  event.logicalKey != LogicalKeyboardKey.arrowRight) {
                return KeyEventResult.ignored;
              }
              node.unfocus();
              return KeyEventResult.handled;
            },
            child: const SizedBox(width: 100, height: 40),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final walk = await walkWithArrows(_press(tester), within: 3);
    expect(walk.lost, contains('drops, Arrow Right'), reason: '$walk');
    expect(walk.lost, hasLength(1), reason: '$walk');
  });

  for (final steering in [Steering.arrows, Steering.automatic]) {
    for (final focused in [true, false]) {
      testWidgets(
        'gives the same answer under ${steering.name} (autofocus: $focused)',
        (tester) async {
          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => ShellReachScope(
                reach: ShellReach(steering: steering),
                child: child!,
              ),
              home: Material(
                child: Column(
                  children: [
                    TextButton(onPressed: () {}, child: const Text('top')),
                    TextButton(
                      autofocus: focused,
                      onPressed: () {},
                      child: const Text('middle'),
                    ),
                    TextButton(onPressed: () {}, child: const Text('bottom')),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final walk = await walkWithArrows(_press(tester));
          expect(walk.missed, isEmpty, reason: '$walk');
          expect(walk.traps, isEmpty, reason: '$walk');
          expect(walk.lost, isEmpty, reason: '$walk');
          expect(walk.reached, containsAll(['top', 'middle', 'bottom']));
        },
      );
    }
  }
}
