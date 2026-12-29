// Steering.automatic: a pointer until a remote's or a pad's key, then arrows, and a pointer again at a moved mouse or a touch.
import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

const _down = LogicalKeyboardKey.arrowDown;
const _ok = LogicalKeyboardKey.select;

/// What the app is told it is steered with.
Steering _steered = Steering.pointer;

Widget _app(
  Widget home, {
  TextDirection direction = TextDirection.ltr,
  double text = 1,
  ShellReach? reach,
}) => MaterialApp(
  builder: (context, child) => Directionality(
    textDirection: direction,
    child: MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(text)),
      child: ShellReachScope(
        reach: reach ?? const ShellReach(steering: Steering.automatic),
        child: Builder(
          builder: (context) {
            _steered = ShellReach.of(context).steering;
            return child!;
          },
        ),
      ),
    ),
  ),
  home: Material(child: home),
);

/// Two buttons in a column, the first of which has the focus, and what each was pressed.
class _Two extends StatefulWidget {
  const _Two();

  @override
  State<_Two> createState() => _TwoState();
}

class _TwoState extends State<_Two> {
  int first = 0, second = 0;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextButton(
        autofocus: true,
        onPressed: () => first++,
        child: const Text('first'),
      ),
      TextButton(onPressed: () => second++, child: const Text('second')),
    ],
  );
}

_TwoState _two(WidgetTester tester) => tester.state(find.byType(_Two));

/// The label of the button that has the focus.
String? _focused(WidgetTester tester) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return null;
  String? label;
  void look(Element element) {
    if (element.widget case Text(:final data)) label ??= data;
    element.visitChildren(look);
  }

  (context as Element).visitChildren(look);
  return label;
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
  await tester.pump();
}

Future<TestGesture> _mouse(WidgetTester tester, Offset at) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: at);
  addTearDown(mouse.removePointer);
  await tester.pump();
  return mouse;
}

void main() {
  testWidgets(
    'a frame with a lazy list turns from pointer to arrows as the app '
    'says',
    (tester) async {
      Widget app(Steering steering) => _app(
        ShellFrame(
          layout: ShellLayout(),
          sections: [
            AppSection(
              id: 'runs',
              label: 'Runs',
              icon: Icons.play_arrow,
              main: (context) => ListView.builder(
                itemCount: 100,
                itemBuilder: (context, i) => Text('Run $i'),
              ),
            ),
          ],
        ),
        reach: ShellReach(steering: steering),
      );
      await tester.pumpWidget(app(Steering.pointer));
      await tester.pumpAndSettle();
      final row = tester.element(find.text('Run 1'));
      await tester.pumpWidget(app(Steering.arrows));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.element(find.text('Run 1')), same(row));
    },
  );

  testWidgets('a page keeps the arrows it binds with CallbackShortcuts', (
    tester,
  ) async {
    final heard = <LogicalKeyboardKey>[];
    const own = [
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
    ];
    await tester.pumpWidget(
      _app(
        CallbackShortcuts(
          bindings: {
            for (final key in own) SingleActivator(key): () => heard.add(key),
          },
          child: const _Two(),
        ),
      ),
    );
    await tester.pump();
    for (final key in own) {
      await _key(tester, key);
    }
    expect(heard, own);
    expect(_steered, Steering.pointer);
    await _key(tester, _down);
    expect(_steered, Steering.arrows);
  });

  for (final scoped in [false, true]) {
    testWidgets('leaves keys in another app alone (pointer scope: $scoped)', (
      tester,
    ) async {
      final other = FocusNode();
      final automatic = FocusNode();
      final listener = FocusNode();
      addTearDown(other.dispose);
      addTearDown(automatic.dispose);
      addTearDown(listener.dispose);
      var heard = 0;
      await tester.pumpWidget(
        Row(
          textDirection: TextDirection.ltr,
          children: [
            Expanded(
              child: _app(
                Focus(focusNode: automatic, child: const Text('Remote')),
              ),
            ),
            Expanded(
              child: MaterialApp(
                builder: scoped
                    ? (context, child) => ShellReachScope(
                        reach: const ShellReach(),
                        child: child!,
                      )
                    : null,
                home: KeyboardListener(
                  focusNode: listener,
                  onKeyEvent: (event) {
                    if (event is KeyDownEvent && event.logicalKey == _down) {
                      heard++;
                    }
                  },
                  child: Focus(focusNode: other, child: const Text('Other')),
                ),
              ),
            ),
          ],
        ),
      );
      other.requestFocus();
      await tester.pump();
      await _key(tester, _down);
      expect(_steered, Steering.pointer);
      expect(heard, 1);
      automatic.requestFocus();
      await tester.pump();
      await _key(tester, _down);
      expect(_steered, Steering.arrows);
    });
  }

  testWidgets(
    'is a pointer until an arrow, whose first press only marks the focus',
    (tester) async {
      await tester.pumpWidget(_app(const _Two()));
      await tester.pump();
      expect(_steered, Steering.pointer);
      await _key(tester, _down);
      expect(_steered, Steering.arrows);
      expect(_focused(tester), 'first');
      await _key(tester, _down);
      expect(_focused(tester), 'second');
    },
  );

  testWidgets(
    'the first OK of a remote only marks, held or not, and the next presses',
    (tester) async {
      await tester.pumpWidget(_app(const _Two()));
      await tester.pump();
      await tester.sendKeyDownEvent(_ok);
      await tester.pump();
      await tester.sendKeyRepeatEvent(_ok);
      await tester.sendKeyUpEvent(_ok);
      await tester.pump();
      expect(_steered, Steering.arrows);
      expect(_two(tester).first, 0);
      await _key(tester, _ok);
      expect(_two(tester).first, 1);
    },
  );

  testWidgets(
    'a pad\'s A turns it and only marks; another button turns it and keeps its use',
    (tester) async {
      var back = 0;
      Widget home() => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.gameButtonB): () => back++,
        },
        child: const _Two(),
      );
      await tester.pumpWidget(_app(home()));
      await tester.pump();
      await _key(tester, LogicalKeyboardKey.gameButtonA);
      expect(_steered, Steering.arrows);
      expect(_two(tester).first, 0);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(home()));
      await tester.pump();
      expect(
        _steered,
        Steering.pointer,
        reason: 'a new screen begins as a pointer',
      );
      await _key(tester, LogicalKeyboardKey.gameButtonB);
      expect(_steered, Steering.arrows);
      expect(back, 1);
    },
    // A browser's simulated keyboard has no pad.
    skip: kIsWeb,
  );

  testWidgets(
    'keys that a keyboard has, and arrows with a modifier, leave it a pointer',
    (tester) async {
      await tester.pumpWidget(_app(const _Two()));
      await tester.pump();
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.enter);
      await _key(tester, LogicalKeyboardKey.keyA);
      await _key(tester, LogicalKeyboardKey.space);
      for (final modifier in [
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.altLeft,
        LogicalKeyboardKey.metaLeft,
      ]) {
        await tester.sendKeyDownEvent(modifier);
        await tester.sendKeyEvent(_down);
        await tester.sendKeyUpEvent(modifier);
        await tester.pump();
      }
      expect(_steered, Steering.pointer);
    },
  );

  testWidgets(
    'an arrow in a text field is the caret\'s, and at keys of the app\'s own the app\'s, where OK is heard too',
    (tester) async {
      final text = TextEditingController(text: 'ab');
      addTearDown(text.dispose);
      final heard = <LogicalKeyboardKey>[];
      final own = FocusNode();
      addTearDown(own.dispose);
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              TextField(autofocus: true, controller: text),
              Focus(
                focusNode: own,
                onKeyEvent: (_, event) {
                  if (event is KeyDownEvent) heard.add(event.logicalKey);
                  return KeyEventResult.handled;
                },
                child: const Text('a view of another computer'),
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(_steered, Steering.pointer);
      // In a browser the caret is moved by its own input, which a simulated key does not reach.
      if (!kIsWeb) expect(text.selection.baseOffset, 1);
      own.requestFocus();
      await tester.pump();
      await _key(tester, _down);
      expect(_steered, Steering.pointer);
      await _key(tester, _ok);
      expect(_steered, Steering.arrows);
      expect(heard, [_down, _ok]);
    },
  );

  testWidgets(
    'a mouse that moves makes it a pointer again, one that rests does not',
    (tester) async {
      await tester.pumpWidget(_app(const _Two()));
      await tester.pump();
      final mouse = await _mouse(tester, const Offset(300, 300));
      await _key(tester, _down);
      expect(_steered, Steering.arrows);
      await mouse.moveTo(const Offset(300, 300));
      await tester.pump();
      expect(_steered, Steering.arrows);
      await mouse.moveTo(const Offset(320, 300));
      await tester.pump();
      expect(_steered, Steering.pointer);
      // And the key after that only marks again.
      await _key(tester, _down);
      expect(_steered, Steering.arrows);
      expect(_focused(tester), 'first');
    },
  );

  testWidgets('a touch and a press of the mouse make it a pointer again', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const _Two()));
    await tester.pump();
    for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
      await _key(tester, _down);
      expect(_steered, Steering.arrows, reason: kind.name);
      await tester.tapAt(const Offset(500, 500), kind: kind);
      await tester.pump();
      expect(_steered, Steering.pointer, reason: kind.name);
    }
  });

  testWidgets('a steering that is said stays as said', (tester) async {
    for (final steering in [Steering.pointer, Steering.arrows]) {
      await tester.pumpWidget(
        _app(const _Two(), reach: ShellReach(steering: steering)),
      );
      await tester.pump();
      await _key(tester, _down);
      expect(_steered, steering);
      await tester.tapAt(const Offset(500, 500));
      await tester.pump();
      expect(_steered, steering);
    }
  });

  testWidgets(
    'with nothing that has the focus, the first arrow comes to something',
    (tester) async {
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              TextButton(onPressed: () {}, child: const Text('one')),
              TextButton(onPressed: () {}, child: const Text('two')),
            ],
          ),
        ),
      );
      await tester.pump();
      await _key(tester, _down);
      expect(_steered, Steering.arrows);
      expect(_focused(tester), 'one');
    },
  );

  testWidgets('what turns keeps the focus, what was typed and every State', (
    tester,
  ) async {
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(
      _app(
        SelectableTextArea(
          child: Column(
            children: [
              TextField(controller: text),
              const _Two(),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'kept');
    _focusOn(tester, 'first');
    await tester.pump();
    final state = _two(tester);
    await _key(tester, _down);
    expect(_steered, Steering.arrows);
    expect(_two(tester), same(state));
    expect(_focused(tester), 'first');
    expect(text.text, 'kept');
    await tester.tapAt(const Offset(700, 500));
    await tester.pump();
    expect(_two(tester), same(state));
    expect(text.text, 'kept');
  });

  for (final (name, width, scale, direction) in [
    ('wide', 1400.0, 1.0, TextDirection.ltr),
    ('rail of icons, right to left', 1000.0, 1.0, TextDirection.rtl),
    ('rail of icons, large text', 1000.0, 2.0, TextDirection.ltr),
    ('drawer', 700.0, 1.0, TextDirection.ltr),
    ('phone, large text, right to left', 390.0, 2.0, TextDirection.rtl),
  ]) {
    testWidgets('a frame does not move as it turns ($name)', (tester) async {
      setSize(tester, width);
      final layout = ShellLayout();
      addTearDown(layout.dispose);
      await tester.pumpWidget(
        _app(
          ShellFrame(sections: threeSections(), layout: layout),
          text: scale,
          direction: direction,
        ),
      );
      await tester.pumpAndSettle();
      final before = _places(tester);
      final state = counter(tester, 'a');
      await _key(tester, _down);
      await tester.pumpAndSettle();
      expect(_steered, Steering.arrows);
      expect(_places(tester), before);
      expect(counter(tester, 'a'), same(state));
      await tester.tapAt(Offset(width - 5, 790));
      await tester.pumpAndSettle();
      expect(_steered, Steering.pointer);
      expect(_places(tester), before);
    });
  }

  testWidgets(
    'the rail of icons opens over the section, which stays where it is',
    (tester) async {
      setSize(tester, 1000);
      final layout = ShellLayout();
      addTearDown(layout.dispose);
      await tester.pumpWidget(
        _app(ShellFrame(sections: threeSections(), layout: layout)),
      );
      await tester.pumpAndSettle();
      Focus.of(
        tester.element(
          find.descendant(
            of: find.byKey(SectionRail.entryKey('a')),
            matching: find.byType(Icon),
          ),
        ),
      ).requestFocus();
      await tester.pump();
      final before = _places(tester);
      final rail = tester.getSize(find.byType(SectionRail)).width;
      await _key(tester, _down);
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(SectionRail)).width, greaterThan(rail));
      expect(_places(tester), before);
      // The focus is still the entry's, and the next arrow goes to the one below.
      expect(_focusedIn(tester, SectionRail.entryKey('a')), isTrue);
      await _key(tester, _down);
      await tester.pumpAndSettle();
      expect(_focusedIn(tester, SectionRail.entryKey('b')), isTrue);
    },
  );

  testWidgets(
    'a field that had the focus by arrows is typed into after a mouse, not after a touch',
    (tester) async {
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              TextButton(
                autofocus: true,
                onPressed: () {},
                child: const Text('above'),
              ),
              const TextField(),
            ],
          ),
        ),
      );
      await tester.pump();
      final mouse = await _mouse(tester, const Offset(300, 500));
      for (final byMouse in [true, false]) {
        _focusOn(tester, 'above');
        await tester.pump();
        await _key(tester, _down);
        await _key(tester, _down);
        expect(_steered, Steering.arrows);
        expect(
          FocusManager.instance.primaryFocus?.context?.widget,
          isNot(isA<TextButton>()),
        );
        tester.testTextInput.log.clear();
        tester.testTextInput.hide();
        if (byMouse) {
          await mouse.moveTo(const Offset(320, 500));
        } else {
          await tester.tapAt(const Offset(500, 500));
        }
        await tester.pump();
        await tester.pump();
        expect(_steered, Steering.pointer);
        expect(
          tester.testTextInput.isVisible,
          byMouse,
          reason: 'mouse $byMouse',
        );
      }
    },
  );

  for (final direction in TextDirection.values) {
    testWidgets(
      'an arrow of ShortcutTable.handler that moves the focus turns it, '
      'marks where it went, and the OK after it presses (${direction.name})',
      (tester) async {
        final manager = FocusManager.instance;
        final before = manager.highlightStrategy;
        addTearDown(() => manager.highlightStrategy = before);
        manager.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
        final nodes = [FocusNode(), FocusNode(), FocusNode()];
        for (final node in nodes) {
          addTearDown(node.dispose);
        }
        var at = 0;
        final pressed = <int>[];
        final table = ShortcutTable([
          ShortcutSpec(
            id: 'next',
            what: 'Next',
            also: {LogicalKeyboardKey.arrowDown},
          ),
        ]);
        await tester.pumpWidget(
          _app(
            Focus(
              canRequestFocus: false,
              onKeyEvent: table.handler({
                'next': () {
                  nodes[++at].requestFocus();
                  return true;
                },
              }),
              child: Column(
                children: [
                  for (var i = 0; i < 3; i++)
                    TextButton(
                      focusNode: nodes[i],
                      autofocus: i == 0,
                      onPressed: () => pressed.add(i),
                      child: Text('item $i'),
                    ),
                ],
              ),
            ),
            direction: direction,
          ),
        );
        await tester.pumpAndSettle();
        expect(_steered, Steering.pointer);
        expect(manager.highlightMode, FocusHighlightMode.touch);

        await _key(tester, _down);
        expect(nodes[1].hasPrimaryFocus, isTrue);
        expect(_steered, Steering.arrows);
        expect(manager.highlightMode, FocusHighlightMode.traditional);
        await _key(tester, _ok);
        expect(pressed, [1]);

        // After a touch it turns back, and the next arrow acts and marks again.
        await tester.tapAt(const Offset(500, 500));
        await tester.pumpAndSettle();
        expect(_steered, Steering.pointer);
        expect(manager.highlightMode, FocusHighlightMode.touch);
        await _key(tester, _down);
        expect(nodes[2].hasPrimaryFocus, isTrue);
        expect(_steered, Steering.arrows);
        expect(manager.highlightMode, FocusHighlightMode.traditional);
        await _key(tester, _ok);
        expect(pressed, [1, 2]);
      },
    );
  }

  testWidgets(
    'an arrow of ShortcutTable.handler that opens a dialog turns it and marks '
    'what opened',
    (tester) async {
      final manager = FocusManager.instance;
      final before = manager.highlightStrategy;
      addTearDown(() => manager.highlightStrategy = before);
      manager.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
      final pressed = <String>[];
      final table = ShortcutTable([
        ShortcutSpec(
          id: 'open',
          what: 'Open',
          also: {LogicalKeyboardKey.arrowDown},
        ),
      ]);
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => Focus(
              canRequestFocus: false,
              onKeyEvent: table.handler({
                'open': () {
                  showShellDialog<void>(
                    context,
                    builder: (context) => ShellDialog(
                      title: 'Ask',
                      body: const Text('?'),
                      actions: [
                        TextButton(
                          autofocus: true,
                          onPressed: () {
                            pressed.add('Yes');
                            Navigator.pop(context);
                          },
                          child: const Text('Yes'),
                        ),
                      ],
                    ),
                  );
                  return true;
                },
              }),
              child: const _Two(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _key(tester, _down);
      await tester.pumpAndSettle();
      expect(_steered, Steering.arrows);
      expect(manager.highlightMode, FocusHighlightMode.traditional);
      await _key(tester, _ok);
      await tester.pumpAndSettle();
      expect(pressed, ['Yes']);
    },
  );

  testWidgets(
    'an arrow of ShortcutTable.handler that leaves the focus where it is, a '
    'modified arrow, or a plain Focus handler turns nothing',
    (tester) async {
      final manager = FocusManager.instance;
      final before = manager.highlightStrategy;
      addTearDown(() => manager.highlightStrategy = before);
      manager.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
      final first = FocusNode(), second = FocusNode(), own = FocusNode();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      addTearDown(own.dispose);
      var volume = 0;
      final table = ShortcutTable([
        ShortcutSpec(
          id: 'vol',
          what: 'Volume',
          also: {LogicalKeyboardKey.arrowUp},
        ),
        const ShortcutSpec(id: 'jump', what: 'Jump', keys: 'Shift+Down'),
      ]);
      await tester.pumpWidget(
        _app(
          Focus(
            canRequestFocus: false,
            onKeyEvent: table.handler({
              'vol': () {
                volume++;
                first.requestFocus();
                return true;
              },
              'jump': () {
                second.requestFocus();
                return true;
              },
            }),
            child: Column(
              children: [
                TextButton(
                  focusNode: first,
                  autofocus: true,
                  onPressed: () {},
                  child: const Text('first'),
                ),
                TextButton(
                  focusNode: second,
                  onPressed: () {},
                  child: const Text('second'),
                ),
                Focus(
                  focusNode: own,
                  onKeyEvent: (_, event) {
                    if (event is KeyDownEvent &&
                        event.logicalKey == LogicalKeyboardKey.arrowRight) {
                      second.requestFocus();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: const Text('own'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Same focus: turns nothing.
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(volume, 1);
      expect(_steered, Steering.pointer);
      expect(manager.highlightMode, FocusHighlightMode.touch);
      // Modified arrow: turns nothing.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await _key(tester, _down);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(second.hasPrimaryFocus, isTrue);
      expect(_steered, Steering.pointer);
      // Plain Focus handler (not ShortcutTable.handler): turns nothing.
      own.requestFocus();
      await tester.pumpAndSettle();
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(second.hasPrimaryFocus, isTrue);
      expect(_steered, Steering.pointer);
    },
  );

  testWidgets(
    'a focus that moves after an arrow of ShortcutTable.handler left it where '
    'it was turns nothing',
    (tester) async {
      final first = FocusNode(), second = FocusNode();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      final table = ShortcutTable([
        ShortcutSpec(
          id: 'vol',
          what: 'Volume',
          also: {LogicalKeyboardKey.arrowUp},
        ),
      ]);
      await tester.pumpWidget(
        _app(
          Focus(
            canRequestFocus: false,
            // Nothing is built again for it, as for a player's volume.
            onKeyEvent: table.handler({'vol': () => true}),
            child: Column(
              children: [
                TextButton(
                  focusNode: first,
                  autofocus: true,
                  onPressed: () {},
                  child: const Text('first'),
                ),
                TextButton(
                  focusNode: second,
                  onPressed: () {},
                  child: const Text('second'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The first may change how Flutter shows the focus; at the second
      // nothing is drawn.
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
      }
      // The app's own move, later.
      second.requestFocus();
      await tester.pumpAndSettle();
      expect(second.hasPrimaryFocus, isTrue);
      expect(_steered, Steering.pointer);
    },
  );

  for (final direction in TextDirection.values) {
    testWidgets(
      'on Android up and down leave a single-line field, turn it and mark '
      'where it went; left and right stay in the field (${direction.name})',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final manager = FocusManager.instance;
        final before = manager.highlightStrategy;
        addTearDown(() => manager.highlightStrategy = before);
        manager.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
        final text = TextEditingController(text: 'abc');
        final above = FocusNode(), below = FocusNode(), field = FocusNode();
        addTearDown(text.dispose);
        addTearDown(above.dispose);
        addTearDown(below.dispose);
        addTearDown(field.dispose);
        var pressed = 0;
        await tester.pumpWidget(
          _app(
            Column(
              children: [
                TextButton(
                  focusNode: above,
                  onPressed: () {},
                  child: const Text('above'),
                ),
                TextField(focusNode: field, autofocus: true, controller: text),
                TextButton(
                  focusNode: below,
                  onPressed: () => pressed++,
                  child: const Text('below'),
                ),
              ],
            ),
            direction: direction,
          ),
        );
        await tester.pumpAndSettle();
        text.selection = const TextSelection.collapsed(offset: 2);
        for (final key in [
          LogicalKeyboardKey.arrowLeft,
          LogicalKeyboardKey.arrowRight,
        ]) {
          await _key(tester, key);
          expect(field.hasPrimaryFocus, isTrue, reason: '$key');
          expect(_steered, Steering.pointer, reason: '$key');
        }
        await _key(tester, _down);
        expect(below.hasPrimaryFocus, isTrue);
        expect(_steered, Steering.arrows);
        expect(manager.highlightMode, FocusHighlightMode.traditional);
        await _key(tester, _ok);
        expect(pressed, 1);

        // Turn back to pointer by touch, focus field again, and leave upward.
        await tester.tap(find.byType(TextField));
        await tester.pumpAndSettle();
        expect(_steered, Steering.pointer);
        expect(field.hasPrimaryFocus, isTrue);
        await _key(tester, LogicalKeyboardKey.arrowUp);
        expect(above.hasPrimaryFocus, isTrue);
        expect(_steered, Steering.arrows);
      },
    );
  }

  testWidgets(
    'on Android a single-line field keeps up and down when Autocomplete, a '
    'walk: false list, or an app binding has a use for them, and multi-line '
    'fields keep them',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final below = FocusNode();
      addTearDown(below.dispose);

      // Multi-line field keeps up and down.
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              const TextField(autofocus: true, maxLines: 3),
              TextButton(
                focusNode: below,
                onPressed: () {},
                child: const Text('below'),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _key(tester, _down);
      expect(below.hasPrimaryFocus, isFalse);
      expect(_steered, Steering.pointer);

      // Autocomplete with options open keeps down; with none open leaves.
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              Autocomplete<String>(
                optionsBuilder: (value) => value.text == 'a'
                    ? const ['apple', 'apricot']
                    : const Iterable<String>.empty(),
              ),
              TextButton(
                focusNode: below,
                onPressed: () {},
                child: const Text('below'),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'a');
      await tester.pumpAndSettle();
      expect(find.text('apple'), findsOneWidget);
      await _key(tester, _down);
      expect(below.hasPrimaryFocus, isFalse);
      expect(_steered, Steering.pointer);
      await tester.enterText(find.byType(TextField), 'z');
      await tester.pumpAndSettle();
      await _key(tester, _down);
      expect(below.hasPrimaryFocus, isTrue);
      expect(_steered, Steering.arrows);

      // Reset to pointer and unfocus before mounting the next tree.
      await tester.tapAt(const Offset(500, 500));
      below.unfocus();
      await tester.pumpAndSettle();

      // App's own binding around the field keeps down.
      var bound = 0;
      await tester.pumpWidget(
        _app(
          CallbackShortcuts(
            bindings: {const SingleActivator(_down): () => bound++},
            child: Column(
              children: [
                const TextField(autofocus: true),
                TextButton(
                  focusNode: below,
                  onPressed: () {},
                  child: const Text('below'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(below.hasPrimaryFocus, isFalse);
      await _key(tester, _down);
      expect(bound, 1);
      expect(below.hasPrimaryFocus, isFalse);
      expect(_steered, Steering.pointer);

      // PictureFrame list with walk: false keeps down.
      final layers = PictureLayers()..open('search');
      addTearDown(layers.dispose);
      await tester.pumpWidget(
        _app(
          PictureFrame(
            layers: layers,
            picture: const ColoredBox(color: Colors.black),
            lists: {
              'search': PictureList(
                edge: PictureEdge.start,
                walk: false,
                builder: (_) => Column(
                  children: [
                    const TextField(autofocus: true),
                    TextButton(
                      focusNode: below,
                      onPressed: () {},
                      child: const Text('below'),
                    ),
                  ],
                ),
              ),
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(below.hasPrimaryFocus, isFalse);
      await _key(tester, _down);
      expect(below.hasPrimaryFocus, isFalse);
      expect(_steered, Steering.pointer);
    },
  );

  for (final (name, key, layout)
      in <(String, LogicalKeyboardKey, Widget Function(Widget, Widget))>[
        ('a field alone', LogicalKeyboardKey.arrowUp, (field, _) => field),
        (
          'a field with something below only',
          LogicalKeyboardKey.arrowUp,
          (field, button) => Column(children: [field, button]),
        ),
        (
          'a field with something at its side only',
          _down,
          (field, button) => Row(
            children: [
              Expanded(child: field),
              button,
            ],
          ),
        ),
      ]) {
    testWidgets(
      'on Android, $name with nothing that way keeps the arrow and turns '
      'nothing',
      (tester) async {
        final text = TextEditingController(text: 'abc');
        addTearDown(text.dispose);
        await tester.pumpWidget(
          _app(
            layout(
              TextField(autofocus: true, controller: text),
              TextButton(onPressed: () {}, child: const Text('other')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        text.selection = const TextSelection.collapsed(offset: 2);
        await _key(tester, key);
        expect(_steered, Steering.pointer);
        // The key is the field's: to the start of its one line, or its end. In a browser the page's own field moves the
        // caret.
        if (!kIsWeb) expect(text.selection.baseOffset, key == _down ? 3 : 0);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  testWidgets(
    'an arrow that ShortcutTable.handler refuses turns it where the focus goes '
    'on, and the OK after it presses',
    (tester) async {
      final manager = FocusManager.instance;
      final before = manager.highlightStrategy;
      addTearDown(() => manager.highlightStrategy = before);
      final second = FocusNode();
      addTearDown(second.dispose);
      var pressed = 0;
      final table = ShortcutTable([
        ShortcutSpec(id: 'next', what: 'Next', also: {_down}),
      ]);
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              Focus(
                canRequestFocus: false,
                // As at the end of a list, so that the key goes on.
                onKeyEvent: table.handler({'next': () => false}),
                child: TextButton(
                  autofocus: true,
                  onPressed: () {},
                  child: const Text('list'),
                ),
              ),
              TextButton(
                focusNode: second,
                onPressed: () => pressed++,
                child: const Text('under'),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      // As a remote over HDMI, whose keys light nothing by themselves.
      manager.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
      await _key(tester, _down);
      expect(second.hasPrimaryFocus, isTrue);
      expect(_steered, Steering.arrows);
      expect(manager.highlightMode, FocusHighlightMode.traditional);
      // An OK that a test can press on both.
      await _key(tester, LogicalKeyboardKey.enter);
      expect(pressed, 1);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );

  testWidgets('an arrow in a pointer scope below turns nothing', (
    tester,
  ) async {
    var inner = Steering.arrows;
    await tester.pumpWidget(
      _app(
        ShellReachScope(
          reach: const ShellReach(),
          child: Builder(
            builder: (context) {
              inner = ShellReach.of(context).steering;
              return const _Two();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _key(tester, _down);
    expect(_steered, Steering.pointer);
    expect(inner, Steering.pointer);
  });

  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux,
  ]) {
    testWidgets(
      'off Android (${platform.name}) up and down stay in a single-line field',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final below = FocusNode();
        addTearDown(below.dispose);
        await tester.pumpWidget(
          _app(
            Column(
              children: [
                const TextField(autofocus: true),
                TextButton(
                  focusNode: below,
                  onPressed: () {},
                  child: const Text('below'),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _key(tester, _down);
        expect(below.hasPrimaryFocus, isFalse);
        expect(_steered, Steering.pointer);
      },
    );
  }
}

/// Whether what has the focus is inside what has [key].
bool _focusedIn(WidgetTester tester, Key key) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context is! Element) return false;
  final at = tester.element(find.byKey(key));
  var inside = identical(context, at);
  context.visitAncestorElements((element) {
    inside |= identical(element, at);
    return !inside;
  });
  return inside;
}

/// Gives the focus to the button that says [label], or to what is inside [inside].
void _focusOn(WidgetTester tester, String label) =>
    Focus.of(tester.element(find.text(label))).requestFocus();

/// Where each part of the frame is.
Map<String, Rect> _places(WidgetTester tester) => {
  for (final (name, finder) in [
    ('main', find.byType(Counter)),
    ('button', find.byKey(const ValueKey('a button'))),
    ('side', find.byType(SidePane)),
    ('row', find.byKey(const ValueKey('side a 0'))),
  ])
    if (finder.evaluate().isNotEmpty) name: tester.getRect(finder.first),
};
