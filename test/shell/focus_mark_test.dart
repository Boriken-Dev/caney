// When the focus is marked: while keys are in use, not after a touch, only by a key that moves or finds it, and never
// by the pointer. A remote's first OK or arrow to a focus nobody sees only marks it.
import 'package:caney/appearance.dart';
import 'package:caney/command_line.dart';
import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A focus colour that nothing else is drawn in.
const _focus = Color(0xFFFF00FF);

ThemeData _theme({bool themed = true, AppLook? of}) {
  final base = of ?? BasicLooks.neutral;
  final side = base.side(Brightness.light);
  return AppLook(
    id: 'mark',
    label: 'Mark',
    light: side.copyWith(tokens: side.tokens.copyWith(focus: _focus)),
    dark: base.side(Brightness.dark),
    componentThemes: themed,
  ).theme(Brightness.light);
}

Widget _app(
  Widget home, {
  ShellReach? reach,
  bool themed = true,
  ThemeData? theme,
}) => MaterialApp(
  theme: theme ?? _theme(themed: themed),
  builder: reach == null
      ? null
      : (context, child) => ShellReachScope(reach: reach, child: child!),
  home: Material(child: home),
);

const _tv = ShellReach.television();

/// Where a touch or a press lands on nothing.
const _empty = Offset(780, 580);

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _touch(WidgetTester tester) async {
  await tester.tapAt(_empty);
  await tester.pumpAndSettle();
}

Future<TestGesture> _mouse(WidgetTester tester) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: _empty);
  addTearDown(mouse.removePointer);
  return mouse;
}

Future<void> _click(WidgetTester tester, TestGesture mouse, Offset at) async {
  await mouse.moveTo(at);
  await mouse.down(at);
  await mouse.up();
  await tester.pumpAndSettle();
}

Material _material(WidgetTester tester, String text) => tester.widget<Material>(
  find.ancestor(of: find.text(text), matching: find.byType(Material)).first,
);

/// Whether the button with [text] has a ring in the focus colour.
bool _ringed(WidgetTester tester, String text) =>
    switch (_material(tester, text).shape) {
      final OutlinedBorder shape =>
        shape.side.style != BorderStyle.none &&
            shape.side.color == _focus &&
            shape.side.width > 0,
      _ => false,
    };

/// Which of [labels], options of a choice, are filled with the focus colour.
List<String> _filled(WidgetTester tester, List<String> labels) => [
  for (final label in labels)
    if (_material(tester, label).color == _focus) label,
];

/// Whether a [FocusRing] is drawn around what [inside] finds.
bool _around(WidgetTester tester, Finder inside) => tester
    .widgetList<DecoratedBox>(
      find.ancestor(of: inside, matching: find.byType(DecoratedBox)),
    )
    .any((box) {
      final decoration = box.decoration;
      return box.position == DecorationPosition.foreground &&
          decoration is BoxDecoration &&
          decoration.border is Border &&
          (decoration.border! as Border).top.color == _focus;
    });

/// A choice whose options come in the order of [_Choice.order].
class _Choice extends StatefulWidget {
  const _Choice();

  @override
  State<_Choice> createState() => _ChoiceState();
}

class _ChoiceState extends State<_Choice> {
  int chosen = 1;
  List<int> order = [1, 2, 3];

  static const names = {1: 'One', 2: 'Two', 3: 'Three'};

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: SegmentedChoice<int>(
      label: 'Show',
      options: [
        for (final value in order)
          SegmentOption(value: value, label: names[value]!),
      ],
      selected: chosen,
      onChanged: (value) => setState(() => chosen = value),
    ),
  );
}

const _names = ['One', 'Two', 'Three'];

void _focusOn(WidgetTester tester, String text) =>
    Focus.of(tester.element(find.text(text))).requestFocus();

void main() {
  group('a choice keeps its mark through every build', () {
    testWidgets('by Tab, an arrow and Space', (tester) async {
      await tester.pumpWidget(_app(const _Choice()));
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_filled(tester, _names), ['One']);
      // In a browser the arrows of a keyboard scroll, and Tab goes on to the next part.
      await _key(
        tester,
        kIsWeb ? LogicalKeyboardKey.tab : LogicalKeyboardKey.arrowRight,
      );
      expect(_filled(tester, _names), ['Two']);
      await _key(tester, LogicalKeyboardKey.space);
      expect(tester.state<_ChoiceState>(find.byType(_Choice)).chosen, 2);
      expect(_filled(tester, _names), ['Two']);
      // In the frame that builds it, and not only a later one.
      tester.element(find.byType(_Choice)).markNeedsBuild();
      await tester.pump();
      expect(_filled(tester, _names), ['Two']);
    });

    testWidgets('by the first arrow of a remote', (tester) async {
      await tester.pumpWidget(_app(const _Choice(), reach: _tv));
      _focusOn(tester, 'One');
      await tester.pumpAndSettle();
      expect(_filled(tester, _names), isEmpty);
      // It marks where the focus is, and moves nothing.
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_filled(tester, _names), ['One']);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_filled(tester, _names), ['Two']);
    });

    testWidgets('after a mouse chose another, and then a key', (tester) async {
      await tester.pumpWidget(_app(const _Choice()));
      await _key(tester, LogicalKeyboardKey.tab);
      final mouse = await _mouse(tester);
      await _click(tester, mouse, tester.getCenter(find.text('Three')));
      expect(tester.state<_ChoiceState>(find.byType(_Choice)).chosen, 3);
      await _key(tester, LogicalKeyboardKey.end);
      expect(_filled(tester, _names), ['One']);
    });

    testWidgets('when its options change places', (tester) async {
      await tester.pumpWidget(_app(const _Choice()));
      await _key(tester, LogicalKeyboardKey.tab);
      tester.state<_ChoiceState>(find.byType(_Choice))
        ..order = [2, 1, 3]
        ..chosen = 1;
      tester.element(find.byType(_Choice)).markNeedsBuild();
      await tester.pumpAndSettle();
      // The keys stay at the same place in the row, which is now "Two".
      final at = FocusManager.instance.primaryFocus!.context!;
      final here = _names.where(
        (name) => find
            .descendant(
              of: find.byElementPredicate((each) => each == at),
              matching: find.text(name),
            )
            .evaluate()
            .isNotEmpty,
      );
      expect(_filled(tester, _names), here.toList());
    });
  });

  group("the theme's own rings follow the keys", () {
    for (final (kind, button) in [
      (
        'filled',
        (FocusNode node) => FilledButton(
          focusNode: node,
          autofocus: true,
          onPressed: () {},
          child: const Text('Go'),
        ),
      ),
      (
        'outlined',
        (FocusNode node) => OutlinedButton(
          focusNode: node,
          autofocus: true,
          onPressed: () {},
          child: const Text('Go'),
        ),
      ),
      (
        'text',
        (FocusNode node) => TextButton(
          focusNode: node,
          autofocus: true,
          onPressed: () {},
          child: const Text('Go'),
        ),
      ),
    ]) {
      testWidgets('a $kind button is not ringed before the first key, nor '
          'after a touch', (tester) async {
        final node = FocusNode();
        addTearDown(node.dispose);
        await tester.pumpWidget(_app(Center(child: button(node)), reach: _tv));
        await tester.pumpAndSettle();
        expect(node.hasPrimaryFocus, isTrue);
        expect(_ringed(tester, 'Go'), isFalse);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(_ringed(tester, 'Go'), isTrue);
        await _touch(tester);
        expect(_ringed(tester, 'Go'), isFalse);
      });
    }
  });

  group('one rule for every piece, with a pointer too', () {
    for (final reach in [null, const ShellReach()]) {
      final how = reach == null ? 'with no scope' : 'under a pointer\'s scope';

      testWidgets('no mark stays after a touch, $how', (tester) async {
        await tester.pumpWidget(
          _app(
            Column(
              children: [
                ToolButton(icon: Icons.tv, tooltip: 'Watch', onPressed: () {}),
                TextButton(onPressed: () {}, child: const Text('Go')),
                const _Choice(),
              ],
            ),
            reach: reach,
          ),
        );
        await _key(tester, LogicalKeyboardKey.tab);
        expect(_around(tester, find.byIcon(Icons.tv)), isTrue);
        await _touch(tester);
        expect(_around(tester, find.byIcon(Icons.tv)), isFalse);
        await _key(tester, LogicalKeyboardKey.tab);
        expect(_ringed(tester, 'Go'), isTrue);
        await _touch(tester);
        expect(_ringed(tester, 'Go'), isFalse);
        await _key(tester, LogicalKeyboardKey.tab);
        expect(_filled(tester, _names), ['One']);
        await _touch(tester);
        expect(_filled(tester, _names), isEmpty);
      });

      testWidgets('a key that moves or finds marks the focus that is there, a '
          'modifier alone does not, $how', (tester) async {
        await tester.pumpWidget(
          _app(
            Column(
              children: [
                ToolButton(icon: Icons.tv, tooltip: 'Watch', onPressed: () {}),
              ],
            ),
            reach: reach,
          ),
        );
        Focus.of(tester.element(find.byIcon(Icons.tv))).requestFocus();
        await tester.pumpAndSettle();
        await _touch(tester);
        await _key(tester, LogicalKeyboardKey.shiftLeft);
        expect(_around(tester, find.byIcon(Icons.tv)), isFalse);
        await _key(tester, LogicalKeyboardKey.controlLeft);
        expect(_around(tester, find.byIcon(Icons.tv)), isFalse);
        // It moves nothing from a button.
        await _key(tester, LogicalKeyboardKey.end);
        expect(_around(tester, find.byIcon(Icons.tv)), isTrue);
      });
    }

    testWidgets(
      'a letter leaves the mark where an app has keys in use from the '
      'start',
      (tester) async {
        final manager = FocusManager.instance;
        final before = manager.highlightStrategy;
        addTearDown(() => manager.highlightStrategy = before);
        await tester.pumpWidget(
          _app(
            Center(
              child: ToolButton(
                icon: Icons.tv,
                tooltip: 'Watch',
                onPressed: () {},
              ),
            ),
          ),
        );
        manager.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
        Focus.of(tester.element(find.byIcon(Icons.tv))).requestFocus();
        await tester.pumpAndSettle();
        expect(_around(tester, find.byIcon(Icons.tv)), isTrue);
        await _key(tester, LogicalKeyboardKey.keyA);
        // And at the next build of it, which anything may ask for.
        tester.element(find.byType(ToolButton)).markNeedsBuild();
        await tester.pump();
        expect(_around(tester, find.byIcon(Icons.tv)), isTrue);
      },
    );

    testWidgets('a modifier alone marks nothing on an untouched screen', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Center(
            child: ToolButton(
              icon: Icons.tv,
              tooltip: 'Watch',
              onPressed: () {},
            ),
          ),
        ),
      );
      Focus.of(tester.element(find.byIcon(Icons.tv))).requestFocus();
      await tester.pumpAndSettle();
      await _key(tester, LogicalKeyboardKey.shiftLeft);
      expect(_around(tester, find.byIcon(Icons.tv)), isFalse);
    });
  });

  group('a remote that finds the focus unmarked only marks it', () {
    Widget two(List<String> pressed) => Column(
      children: [
        TextButton(
          autofocus: true,
          onPressed: () => pressed.add('one'),
          child: const Text('one'),
        ),
        TextButton(
          onPressed: () => pressed.add('two'),
          child: const Text('two'),
        ),
      ],
    );

    for (final key in [
      LogicalKeyboardKey.select,
      LogicalKeyboardKey.enter,
      // A test in a browser cannot send a pad's button.
      if (!kIsWeb) LogicalKeyboardKey.gameButtonA,
    ]) {
      testWidgets('an OK presses nothing, at the start and after a touch: '
          '${key.debugName}', (tester) async {
        final pressed = <String>[];
        await tester.pumpWidget(_app(two(pressed), reach: _tv));
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(key);
        await tester.pumpAndSettle();
        expect(_ringed(tester, 'one'), isTrue);
        // Held, and let go.
        await tester.sendKeyRepeatEvent(key);
        await tester.sendKeyUpEvent(key);
        await tester.pumpAndSettle();
        expect(pressed, isEmpty);
        await _key(tester, key);
        expect(pressed, ['one']);
        await _touch(tester);
        expect(_ringed(tester, 'one'), isFalse);
        await _key(tester, key);
        expect(pressed, ['one']);
        expect(_ringed(tester, 'one'), isTrue);
        await _key(tester, key);
        expect(pressed, ['one', 'one']);
      });
    }

    testWidgets('the first arrow moves nothing', (tester) async {
      final pressed = <String>[];
      await tester.pumpWidget(_app(two(pressed), reach: _tv));
      await tester.pumpAndSettle();
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_ringed(tester, 'one'), isTrue);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_ringed(tester, 'two'), isTrue);
    });

    testWidgets('where nothing has the focus the first arrow comes to '
        'something, and marks it', (tester) async {
      await tester.pumpWidget(
        _app(
          Center(
            child: TextButton(onPressed: () {}, child: const Text('one')),
          ),
          reach: _tv,
        ),
      );
      await tester.pumpAndSettle();
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_ringed(tester, 'one'), isTrue);
    });

    testWidgets('a keyboard with a pointer acts at once', (tester) async {
      final pressed = <String>[];
      await tester.pumpWidget(_app(two(pressed)));
      await tester.pumpAndSettle();
      await _key(tester, LogicalKeyboardKey.enter);
      await _key(tester, LogicalKeyboardKey.space);
      expect(pressed, ['one', 'one']);
      await _touch(tester);
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_ringed(tester, 'two'), isTrue);
    });
  });

  group('the pointer marks nothing', () {
    Widget menu() => Center(
      child: ToolMenu(
        icon: Icons.more_vert,
        tooltip: 'More',
        items: () => [
          ShellMenuItem(label: 'First', onPressed: () {}),
          ShellMenuItem(label: 'Second', onPressed: () {}),
        ],
      ),
    );

    for (final themed in [true, false]) {
      testWidgets('an entry of a menu is ringed for a focus a key brought, '
          'component themes $themed', (tester) async {
        await tester.pumpWidget(_app(menu(), themed: themed));
        final mouse = await _mouse(tester);
        await _click(
          tester,
          mouse,
          tester.getCenter(find.byIcon(Icons.more_vert)),
        );
        final first = tester.getCenter(find.text('First'));
        await mouse.moveTo(first);
        await tester.pumpAndSettle();
        expect(_ringed(tester, 'First'), isFalse);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(_ringed(tester, 'Second'), isTrue);
        // Back to the entry under the pointer, which has not moved.
        await _key(tester, LogicalKeyboardKey.arrowUp);
        expect(_ringed(tester, 'First'), isTrue);
        await mouse.moveTo(tester.getCenter(find.text('Second')));
        await tester.pumpAndSettle();
        expect(_ringed(tester, 'Second'), isFalse);
        // Out of the menu, with no key pressed.
        await mouse.moveTo(_empty);
        await tester.pumpAndSettle();
        expect(_ringed(tester, 'Second'), isFalse);
      });
    }

    Widget command() => const Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, child: CommandLine('caney run')),
    );

    testWidgets('a press on a command, with Ctrl held too, and a key after it '
        'that leaves the focus there', (tester) async {
      await tester.pumpWidget(_app(command()));
      // Each word of a command keeps its spaces.
      final word = find.text('caney ');
      final mouse = await _mouse(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await _click(tester, mouse, tester.getCenter(word));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      final node = FocusManager.instance.primaryFocus;
      expect(node, isNotNull);
      expect(_around(tester, word), isFalse);
      await _key(tester, LogicalKeyboardKey.end);
      expect(FocusManager.instance.primaryFocus, node);
      expect(_around(tester, word), isTrue);
    });
  });

  // Without component themes: caney's pieces ring by themselves.
  group('the menus of narrow choices', () {
    testWidgets('ring the entry that has the focus', (tester) async {
      await tester.pumpWidget(
        _app(
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 90,
              child: SegmentedChoice<int>(
                label: 'Narrow',
                options: const [
                  SegmentOption(value: 1, label: 'Table'),
                  SegmentOption(value: 2, label: 'Board'),
                ],
                selected: 1,
                onChanged: (_) {},
              ),
            ),
          ),
          themed: false,
        ),
      );
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.enter);
      // To the first entry, and on to the second, whose word the button does not have.
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_ringed(tester, 'Board'), isTrue);
    });

    testWidgets('the looks\' menu among them', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(260, 900);
      addTearDown(tester.view.reset);
      final appearance = Appearance(
        looks: [BasicLooks.neutral, BasicLooks.paper],
      );
      addTearDown(appearance.dispose);
      await tester.pumpWidget(
        _app(AppearanceSettings(appearance: appearance), themed: false),
      );
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.enter);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_ringed(tester, 'Paper'), isTrue);
    });
  });

  testWidgets("caney's menu has the dialog's colour and edge without component "
      'themes', (tester) async {
    // Colours that no default of Flutter's has.
    final plain = _theme(themed: false, of: BasicLooks.contrast);
    final look = plain.extension<LookTokens>()!.copyWith(
      raised: const Color(0xFFFFEEDD),
      border: const Color(0xFF334455),
    );
    final theme = plain.copyWith(extensions: [look]);
    await tester.pumpWidget(
      _app(
        theme: theme,
        Center(
          child: ToolMenu(
            icon: Icons.more_vert,
            tooltip: 'More',
            items: () => [ShellMenuItem(label: 'First', onPressed: () {})],
          ),
        ),
      ),
    );
    await tester.tap(find.byType(ToolMenu));
    await tester.pumpAndSettle();
    final menu = tester
        .widgetList<Material>(
          find.ancestor(
            of: find.text('First'),
            matching: find.byType(Material),
          ),
        )
        .firstWhere((material) => material.elevation > 0);
    expect(menu.color, look.raised);
    final edge = (menu.shape! as OutlinedBorder).side;
    expect((edge.style, edge.color), (BorderStyle.solid, look.border));
  });
}
