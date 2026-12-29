// When the focus is marked: while keys are in use, not after a touch, and not where a pointer brought it. A remote's
// first OK or arrow after a touch, or on a screen not yet keyed, only marks the focus.
import 'dart:convert';

import 'package:caney/appearance.dart';
import 'package:caney/command_line.dart';
import 'package:caney/links.dart';
import 'package:caney/plots.dart';
import 'package:caney/shell.dart';
import 'package:caney/src/plots/plot_layout.dart' show PlotReadout;
import 'package:caney/src/shell/focus_ring.dart';
import 'package:caney/terminal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'keys_in_use.dart';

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

/// One of caney's that handles keys, for a remote: [acted] collects what was opened or chosen.
typedef _Own = ({
  String name,
  String node,
  Widget Function(List<String> acted) build,
  String Function(WidgetTester tester, List<String> acted) done,
  String? row,
  LogicalKeyboardKey ok,
});

String _opened(WidgetTester tester, List<String> acted) => acted.join(' ');

/// A plot says where it is only while OK has hold of it.
String _readout(WidgetTester tester, List<String> acted) =>
    tester.widget<PlotReadout>(find.byType(PlotReadout)).text;

/// [plot] with a button under it, to where an arrow would go on.
Widget _above(Widget plot) => Column(
  children: [
    SizedBox(height: 300, child: plot),
    TextButton(onPressed: () {}, child: const Text('under')),
  ],
);

String _whole(double value) => value.toStringAsFixed(0);

final _own = <_Own>[
  (
    name: "a table's rows",
    node: 'rows',
    build: (acted) => ItemTable<String>(
      rows: const ['first', 'second'],
      rowId: (row) => row,
      columns: [
        ItemColumn(id: 'name', label: 'Name', cell: (_, row) => Text(row)),
      ],
      onOpen: acted.add,
    ),
    done: _opened,
    row: 'first',
    ok: LogicalKeyboardKey.select,
  ),
  (
    name: "a tree's rows",
    node: 'rows',
    build: (acted) => ItemTree<String>(
      roots: const ['first', 'second'],
      children: (_) => const [],
      itemId: (item) => item,
      name: (item) => item,
      label: 'Places',
      onSelect: acted.add,
    ),
    done: _opened,
    row: 'first',
    ok: LogicalKeyboardKey.select,
  ),
  (
    name: 'a link',
    node: 'first link',
    build: (acted) => Column(
      children: [
        for (final name in ['first', 'second'])
          _Link(name: name, onOpen: () => acted.add(name)),
      ],
    ),
    done: _opened,
    row: null,
    ok: LogicalKeyboardKey.enter,
  ),
  (
    name: 'a series',
    node: 'series position',
    build: (_) => _above(
      SeriesPlot(
        label: 'Level',
        values: [for (var i = 0; i < 50; i++) i.toDouble()],
        axis: const PlotAxis(format: _whole),
        valueAxis: const PlotAxis(format: _whole),
      ),
    ),
    done: _readout,
    row: null,
    ok: LogicalKeyboardKey.select,
  ),
  (
    name: 'a grid',
    node: 'grid',
    build: (_) => _above(
      IntensityGrid(
        label: 'Activity',
        values: [for (var i = 0; i < 200; i++) i.toDouble()],
        rows: 10,
        columns: 20,
        rowAxis: const PlotAxis(format: _whole),
        columnAxis: const PlotAxis(format: _whole),
        valueAxis: const PlotAxis(format: _whole),
      ),
    ),
    done: _readout,
    row: null,
    ok: LogicalKeyboardKey.select,
  ),
];

/// A link whose node has its name, as a label of its own.
class _Link extends StatefulWidget {
  const _Link({required this.name, required this.onOpen});

  final String name;
  final VoidCallback onOpen;

  @override
  State<_Link> createState() => _LinkState();
}

class _LinkState extends State<_Link> {
  late final _node = FocusNode(debugLabel: '${widget.name} link');

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppLink(
    focusNode: _node,
    onOpen: widget.onOpen,
    child: Text(widget.name),
  );
}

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

    testWidgets('by a remote, and after a touch by its first arrow', (
      tester,
    ) async {
      await tester.pumpWidget(_app(const _Choice(), reach: _tv));
      _focusOn(tester, 'One');
      await tester.pumpAndSettle();
      expect(_filled(tester, _names), ['One']);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_filled(tester, _names), ['Two']);
      // After a touch the first arrow marks where the focus is, and moves nothing.
      await _touch(tester);
      expect(_filled(tester, _names), isEmpty);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_filled(tester, _names), ['Two']);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_filled(tester, _names), ['Three']);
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
      testWidgets('a $kind button is ringed from the start under arrows, and '
          'not after a touch', (tester) async {
        final node = FocusNode();
        addTearDown(node.dispose);
        await tester.pumpWidget(_app(Center(child: button(node)), reach: _tv));
        await tester.pumpAndSettle();
        expect(node.hasPrimaryFocus, isTrue);
        expect(_ringed(tester, 'Go'), isTrue);
        await _touch(tester);
        expect(_ringed(tester, 'Go'), isFalse);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(_ringed(tester, 'Go'), isTrue);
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

  group(
    'a remote\'s first key after a touch only marks what has the focus',
    () {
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
        testWidgets(
          'an OK acts at the start, and presses nothing after a touch: '
          '${key.debugName}',
          (tester) async {
            final pressed = <String>[];
            await tester.pumpWidget(_app(two(pressed), reach: _tv));
            await tester.pumpAndSettle();
            expect(_ringed(tester, 'one'), isTrue);
            await _key(tester, key);
            expect(pressed, ['one']);
            await _touch(tester);
            expect(_ringed(tester, 'one'), isFalse);
            await tester.sendKeyDownEvent(key);
            await tester.pumpAndSettle();
            expect(_ringed(tester, 'one'), isTrue);
            // Held, and let go.
            await tester.sendKeyRepeatEvent(key);
            await tester.sendKeyUpEvent(key);
            await tester.pumpAndSettle();
            expect(pressed, ['one']);
            await _key(tester, key);
            expect(pressed, ['one', 'one']);
          },
        );
      }

      testWidgets(
        'the first arrow moves at the start, and moves nothing after a '
        'touch',
        (tester) async {
          final pressed = <String>[];
          await tester.pumpWidget(_app(two(pressed), reach: _tv));
          await tester.pumpAndSettle();
          expect(_ringed(tester, 'one'), isTrue);
          await _key(tester, LogicalKeyboardKey.arrowDown);
          expect(_ringed(tester, 'two'), isTrue);
          await _touch(tester);
          expect(_ringed(tester, 'two'), isFalse);
          await _key(tester, LogicalKeyboardKey.arrowUp);
          expect(_ringed(tester, 'two'), isTrue);
          await _key(tester, LogicalKeyboardKey.arrowUp);
          expect(_ringed(tester, 'one'), isTrue);
        },
      );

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
    },
  );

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

  group('a key only marks after a touch, or on a screen not yet keyed', () {
    testWidgets('a terminal gets Enter and Up straight after a touch', (
      tester,
    ) async {
      var typed = '';
      final screen = TerminalScreen(
        onInput: (bytes) => typed += utf8.decode(bytes),
      );
      addTearDown(screen.dispose);
      await tester.pumpWidget(_app(TerminalScreenView(screen), reach: _tv));
      await tester.pump(const Duration(milliseconds: 50));
      for (final (key, sent) in [
        (LogicalKeyboardKey.enter, '\r'),
        (LogicalKeyboardKey.arrowUp, '\x1b[A'),
      ]) {
        typed = '';
        await tester.tapAt(const Offset(400, 300));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.sendKeyEvent(key);
        await tester.pump(const Duration(milliseconds: 50));
        expect(typed, sent, reason: '$key');
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('a node with keys of its own gets them after a touch', (
      tester,
    ) async {
      final got = <LogicalKeyboardKey>[];
      await tester.pumpWidget(
        _app(
          Center(
            child: Focus(
              autofocus: true,
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent) got.add(event.logicalKey);
                return KeyEventResult.handled;
              },
              child: const Text('own'),
            ),
          ),
          reach: _tv,
        ),
      );
      await tester.pumpAndSettle();
      const keys = [
        LogicalKeyboardKey.select,
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.arrowUp,
      ];
      for (final key in keys) {
        await _touch(tester);
        await _key(tester, key);
      }
      expect(got, keys);
    });

    Widget one(List<String> pressed) => Center(
      child: TextButton(
        autofocus: true,
        onPressed: () => pressed.add('one'),
        child: const Text('one'),
      ),
    );

    testWidgets('a letter ends it', (tester) async {
      final pressed = <String>[];
      await tester.pumpWidget(_app(one(pressed), reach: _tv));
      await tester.pumpAndSettle();
      await _touch(tester);
      await _key(tester, LogicalKeyboardKey.keyA);
      await _key(tester, LogicalKeyboardKey.select);
      expect(pressed, ['one']);
    });

    testWidgets('a modifier does not end it after a touch', (tester) async {
      final pressed = <String>[];
      await tester.pumpWidget(_app(one(pressed), reach: _tv));
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        await _touch(tester);
        await _key(tester, LogicalKeyboardKey.shiftLeft);
        expect(_ringed(tester, 'one'), isFalse);
        await _key(tester, LogicalKeyboardKey.select);
        expect(pressed, isEmpty);
        expect(_ringed(tester, 'one'), isTrue);
      }
    });

    testWidgets(
      'not after a mouse press: an OK on the focus it brought acts at '
      'once, and an arrow moves',
      (tester) async {
        keysInUse();
        final manager = FocusManager.instance;
        addTearDown(
          () => manager.highlightStrategy = FocusHighlightStrategy.automatic,
        );
        final pressed = <String>[];
        final first = FocusNode();
        addTearDown(first.dispose);
        await tester.pumpWidget(
          _app(
            Column(
              children: [
                Listener(
                  onPointerDown: (_) => first.requestFocus(),
                  child: TextButton(
                    focusNode: first,
                    onPressed: () => pressed.add('one'),
                    child: const Text('one'),
                  ),
                ),
                TextButton(
                  onPressed: () => pressed.add('two'),
                  child: const Text('two'),
                ),
              ],
            ),
            reach: _tv,
          ),
        );
        final mouse = await _mouse(tester);
        await _click(tester, mouse, tester.getCenter(find.text('one')));
        expect(_ringed(tester, 'one'), isFalse);
        await _key(tester, LogicalKeyboardKey.select);
        expect(pressed, ['one', 'one']);
        expect(_ringed(tester, 'one'), isTrue);
        await _click(tester, mouse, tester.getCenter(find.text('one')));
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(_ringed(tester, 'two'), isTrue);
      },
    );

    testWidgets('a focus the app moves after a hover is marked, and pressed at '
        'once', (tester) async {
      final pressed = <String>[];
      final next = FocusNode();
      addTearDown(next.dispose);
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              TextButton(
                autofocus: true,
                onPressed: () => pressed.add('one'),
                child: const Text('one'),
              ),
              TextButton(
                focusNode: next,
                onPressed: () => pressed.add('two'),
                child: const Text('two'),
              ),
            ],
          ),
          reach: _tv,
        ),
      );
      await tester.pumpAndSettle();
      final mouse = await _mouse(tester);
      await mouse.moveTo(const Offset(700, 500));
      await tester.pumpAndSettle();
      next.requestFocus();
      await tester.pumpAndSettle();
      expect(_ringed(tester, 'two'), isTrue);
      await _key(tester, LogicalKeyboardKey.select);
      expect(pressed, ['two']);
    });

    testWidgets('an app that says touch itself is not locked out', (
      tester,
    ) async {
      final manager = FocusManager.instance;
      addTearDown(
        () => manager.highlightStrategy = FocusHighlightStrategy.automatic,
      );
      final pressed = <String>[];
      await tester.pumpWidget(_app(one(pressed), reach: _tv));
      await tester.pumpAndSettle();
      manager.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
      await tester.pumpAndSettle();
      for (var i = 0; i < 6; i++) {
        await _key(tester, LogicalKeyboardKey.select);
      }
      expect(pressed, List.filled(6, 'one'));
    });
  });

  group("caney's own with keys only mark first after a touch, as a button does", () {
    for (final own in _own) {
      testWidgets(own.name, (tester) async {
        final acted = <String>[];
        await tester.pumpWidget(_app(own.build(acted), reach: _tv));
        await tester.pumpAndSettle();
        final node = FocusManager.instance.rootScope.descendants.firstWhere(
          (node) => node.debugLabel == own.node,
        );
        node.requestFocus();
        await tester.pumpAndSettle();
        // A row draws its own ring; what else has the focus has one around it.
        bool marked() => _around(
          tester,
          own.row == null
              ? find.byElementPredicate((each) => each == node.context)
              : find.text(own.row!),
        );
        String done() => own.done(tester, acted);
        var before = done();
        expect(marked(), isTrue);

        // Marked from the start: the first OK acts.
        await _key(tester, own.ok);
        expect(done(), isNot(before));

        // An arrow after a touch, which moves nothing either.
        before = done();
        await _touch(tester);
        expect(marked(), isFalse);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(done(), before);
        expect(FocusManager.instance.primaryFocus, node);
        expect(marked(), isTrue);
        await _key(tester, own.ok);
        expect(done(), isNot(before));

        // And an OK after a touch.
        before = done();
        await _touch(tester);
        await _key(tester, own.ok);
        expect(done(), before);
        await _key(tester, own.ok);
        expect(done(), isNot(before));
        expect(acted.where((name) => name != 'first'), isEmpty);
      });
    }

    testWidgets(
      'the button that records a shortcut, which keeps its keys while '
      'it records',
      (tester) async {
        final given = <Map<String, String>>[];
        await tester.pumpWidget(
          _app(
            ShortcutSettings(
              table: ShortcutTable(const [
                ShortcutSpec(id: 'find', what: 'Find', keys: 'Ctrl+K'),
              ]),
              onChanged: given.add,
            ),
            reach: _tv,
          ),
        );
        _focusOn(tester, 'Ctrl+K');
        await tester.pumpAndSettle();
        final waits = find.text('Press the keys');
        expect(_ringed(tester, 'Ctrl+K'), isTrue);
        await _key(tester, LogicalKeyboardKey.select);
        expect(waits, findsOneWidget);
        // Straight after a touch too.
        await _touch(tester);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(given, [
          {'find': 'Down'},
        ]);
        expect(waits, findsNothing);
        // Done with them, it is a button again.
        await _touch(tester);
        await _key(tester, LogicalKeyboardKey.select);
        expect(waits, findsNothing);
        await _key(tester, LogicalKeyboardKey.select);
        expect(waits, findsOneWidget);
      },
    );
  });

  // As on Windows, where the marks are there from the start.
  group('a focus that no pointer brought stays marked, with a pointer resting '
      'or moving', () {
    final windows = TargetPlatformVariant.only(TargetPlatform.windows);

    Future<(FocusNode, FocusNode)> two(WidgetTester tester) async {
      final one = FocusNode(), two = FocusNode();
      addTearDown(one.dispose);
      addTearDown(two.dispose);
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              for (final (node, name) in [(one, 'one'), (two, 'two')])
                TextButton(
                  focusNode: node,
                  onPressed: () {},
                  child: Text(name),
                ),
            ],
          ),
        ),
      );
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_ringed(tester, 'one'), isTrue);
      return (one, two);
    }

    Future<void> leaveAndReturn(WidgetTester tester, TestGesture? mouse) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      await mouse?.moveTo(const Offset(700, 500));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }

    testWidgets('moved by the app after a hover', (tester) async {
      final (_, second) = await two(tester);
      final mouse = await _mouse(tester);
      await mouse.moveTo(const Offset(700, 500));
      await tester.pumpAndSettle();
      second.requestFocus();
      await tester.pumpAndSettle();
      expect(_ringed(tester, 'two'), isTrue);
    }, variant: windows);

    testWidgets('moved by a screen reader after a hover', (tester) async {
      final handle = tester.ensureSemantics();
      await two(tester);
      final mouse = await _mouse(tester);
      await mouse.moveTo(const Offset(700, 500));
      await tester.pumpAndSettle();
      tester.semantics.performAction(
        find.semantics.byLabel('two'),
        SemanticsAction.focus,
      );
      await tester.pumpAndSettle();
      expect(_ringed(tester, 'two'), isTrue);
      handle.dispose();
    }, variant: windows);

    testWidgets('in a window left and come back to, a hover between', (
      tester,
    ) async {
      await two(tester);
      await leaveAndReturn(tester, await _mouse(tester));
      expect(_ringed(tester, 'one'), isTrue);
    }, variant: windows);

    testWidgets('in a window left and come back to after a press on nothing', (
      tester,
    ) async {
      await two(tester);
      final mouse = await _mouse(tester);
      await _click(tester, mouse, const Offset(700, 500));
      expect(_ringed(tester, 'one'), isTrue);
      await leaveAndReturn(tester, null);
      expect(_ringed(tester, 'one'), isTrue);
    }, variant: windows);

    testWidgets('a press that moves a table\'s row takes the mark, and a key '
        'brings it back', (tester) async {
      await tester.pumpWidget(
        _app(
          ItemTable<String>(
            rows: const ['first', 'second', 'third'],
            rowId: (row) => row,
            columns: [
              ItemColumn(
                id: 'name',
                label: 'Name',
                cell: (_, row) => Text(row),
              ),
            ],
            onOpen: (_) {},
          ),
        ),
      );
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_around(tester, find.text('second')), isTrue);
      final mouse = await _mouse(tester);
      await _click(tester, mouse, tester.getCenter(find.text('third')));
      expect(_around(tester, find.text('third')), isFalse);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_around(tester, find.text('second')), isTrue);
    }, variant: windows);
  });

  testWidgets('an app may set the highlight strategy while it builds', (
    tester,
  ) async {
    final manager = FocusManager.instance;
    addTearDown(
      () => manager.highlightStrategy = FocusHighlightStrategy.automatic,
    );
    final touch = ValueNotifier(false);
    addTearDown(touch.dispose);
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            // Nothing of Flutter's here that would itself be marked dirty.
            const FocusRing(
              radius: BorderRadius.zero,
              child: Focus(autofocus: true, child: Text('in')),
            ),
            ValueListenableBuilder(
              valueListenable: touch,
              builder: (_, touch, _) {
                if (touch) {
                  manager.highlightStrategy =
                      FocusHighlightStrategy.alwaysTouch;
                }
                return const SizedBox();
              },
            ),
          ],
        ),
      ),
    );
    // Marks and moves nothing: in a browser Tab would leave the one thing there is.
    await _key(tester, LogicalKeyboardKey.end);
    expect(_around(tester, find.text('in')), isTrue);
    touch.value = true;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_around(tester, find.text('in')), isFalse);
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

  group('Steering.arrows begins marked', () {
    for (final direction in TextDirection.values) {
      testWidgets(
        'focus is marked before any key, first OK presses and first arrow '
        'moves, and after a touch the next key only marks (${direction.name})',
        (tester) async {
          final manager = FocusManager.instance;
          final before = manager.highlightStrategy;
          addTearDown(() => manager.highlightStrategy = before);
          manager.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
          final pressed = <String>[];
          await tester.pumpWidget(
            MaterialApp(
              theme: _theme(),
              builder: (context, child) => Directionality(
                textDirection: direction,
                child: ShellReachScope(reach: _tv, child: child!),
              ),
              home: Material(
                child: Column(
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
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(manager.highlightMode, FocusHighlightMode.traditional);
          expect(_ringed(tester, 'one'), isTrue);
          // First OK presses immediately.
          await _key(tester, LogicalKeyboardKey.select);
          expect(pressed, ['one']);
          // First arrow moves immediately.
          await _key(tester, LogicalKeyboardKey.arrowDown);
          expect(_ringed(tester, 'two'), isTrue);
          // After a touch the mark goes and the next key only marks.
          await _touch(tester);
          expect(_ringed(tester, 'two'), isFalse);
          await _key(tester, LogicalKeyboardKey.select);
          expect(pressed, ['one']);
          expect(_ringed(tester, 'two'), isTrue);
          await _key(tester, LogicalKeyboardKey.select);
          expect(pressed, ['one', 'two']);
        },
      );
    }

    testWidgets(
      'a scope changing from automatic to arrows and back while shown marks '
      'and unmarks',
      (tester) async {
        final manager = FocusManager.instance;
        final before = manager.highlightStrategy;
        addTearDown(() => manager.highlightStrategy = before);
        manager.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
        final pressed = <String>[];
        Widget screen(Steering steering) => _app(
          Center(
            child: TextButton(
              autofocus: true,
              onPressed: () => pressed.add('one'),
              child: const Text('one'),
            ),
          ),
          reach: ShellReach(steering: steering),
        );
        await tester.pumpWidget(screen(Steering.automatic));
        await tester.pumpAndSettle();
        expect(manager.highlightMode, FocusHighlightMode.touch);
        expect(_ringed(tester, 'one'), isFalse);

        // Changing to arrows marks immediately and first OK presses.
        await tester.pumpWidget(screen(Steering.arrows));
        await tester.pumpAndSettle();
        expect(manager.highlightMode, FocusHighlightMode.traditional);
        expect(_ringed(tester, 'one'), isTrue);
        await _key(tester, LogicalKeyboardKey.select);
        expect(pressed, ['one']);

        // Changing back to automatic unmarks and first OK only marks.
        await tester.pumpWidget(screen(Steering.automatic));
        await tester.pumpAndSettle();
        expect(manager.highlightMode, FocusHighlightMode.touch);
        expect(_ringed(tester, 'one'), isFalse);
        await _key(tester, LogicalKeyboardKey.select);
        expect(pressed, ['one']);
        expect(manager.highlightMode, FocusHighlightMode.traditional);

        // Turned automatic -> arrows stays lit, and back to automatic unmarks.
        await tester.pumpWidget(screen(Steering.arrows));
        await tester.pumpAndSettle();
        expect(manager.highlightMode, FocusHighlightMode.traditional);
        await tester.pumpWidget(screen(Steering.automatic));
        await tester.pumpAndSettle();
        expect(manager.highlightMode, FocusHighlightMode.touch);
      },
    );

    for (final after in [Steering.pointer, Steering.automatic]) {
      testWidgets(
        'on a phone no mark is left where arrows go to ${after.name} with no '
        'key pressed',
        (tester) async {
          final manager = FocusManager.instance;
          final before = manager.highlightStrategy;
          addTearDown(() => manager.highlightStrategy = before);
          Widget screen(Steering steering) => _app(
            Center(
              child: TextButton(
                autofocus: true,
                onPressed: () {},
                child: const Text('one'),
              ),
            ),
            reach: ShellReach(steering: steering),
          );
          expect(manager.highlightMode, FocusHighlightMode.touch);
          await tester.pumpWidget(screen(Steering.arrows));
          await tester.pumpAndSettle();
          expect(manager.highlightMode, FocusHighlightMode.traditional);
          await tester.pumpWidget(screen(after));
          await tester.pumpAndSettle();
          expect(manager.highlightStrategy, before);
          expect(manager.highlightMode, FocusHighlightMode.touch);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.android),
      );
    }

    testWidgets(
      'a highlightStrategy the app sets while shown stays through a key, also '
      'where it had alwaysTraditional before',
      (tester) async {
        final manager = FocusManager.instance;
        final before = manager.highlightStrategy;
        addTearDown(() => manager.highlightStrategy = before);
        manager.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
        await tester.pumpWidget(
          _app(
            Center(
              child: TextButton(
                autofocus: true,
                onPressed: () {},
                child: const Text('one'),
              ),
            ),
            reach: _tv,
          ),
        );
        await tester.pumpAndSettle();
        manager.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
        await _key(tester, LogicalKeyboardKey.arrowUp);
        expect(manager.highlightStrategy, FocusHighlightStrategy.alwaysTouch);
      },
    );

    testWidgets(
      'preserves highlightStrategy set by the app before or while shown',
      (tester) async {
        final manager = FocusManager.instance;
        final before = manager.highlightStrategy;
        addTearDown(() => manager.highlightStrategy = before);

        // Set to alwaysTraditional before mounting: kept when last scope goes.
        manager.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
        await tester.pumpWidget(
          _app(
            Center(
              child: TextButton(
                autofocus: true,
                onPressed: () {},
                child: const Text('one'),
              ),
            ),
            reach: _tv,
          ),
        );
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        expect(
          manager.highlightStrategy,
          FocusHighlightStrategy.alwaysTraditional,
        );

        // Set to alwaysTouch while shown: kept when last scope goes.
        manager.highlightStrategy = FocusHighlightStrategy.automatic;
        await tester.pumpWidget(
          _app(
            Center(
              child: TextButton(
                autofocus: true,
                onPressed: () {},
                child: const Text('one'),
              ),
            ),
            reach: _tv,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          manager.highlightStrategy,
          FocusHighlightStrategy.alwaysTraditional,
        );
        manager.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        expect(manager.highlightStrategy, FocusHighlightStrategy.alwaysTouch);
      },
    );
  });
}
