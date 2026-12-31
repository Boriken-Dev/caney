// BriefCard: the brief head of a table's row on a card of its own. What it says, what a press, the keys and a remote do,
// what a screen reader hears, that it stays unfolded, and the whole card where there is room.
import 'package:caney/look.dart';
import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 412,
  ShellReach reach = const ShellReach(),
  TextDirection direction = TextDirection.ltr,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 800);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => ShellReachScope(
        reach: reach,
        child: Directionality(textDirection: direction, child: child!),
      ),
      home: Scaffold(body: child),
    ),
  );
}

BriefCard _card({
  String id = 'borealis',
  VoidCallback? onOpen,
  Widget? wide,
  Widget? footer,
  Widget? menu,
  bool startsOpen = false,
  double briefBelow = 600,
  FocusNode? focusNode,
  ItemBrief brief = const ItemBrief(
    name: 'Borealis',
    wrong: 'Disk almost full',
    rest: ['Windows', null, 'Desk'],
    end: '2 h',
  ),
}) => BriefCard(
  id: id,
  brief: brief,
  onOpen: onOpen,
  wide: wide,
  footer: footer,
  menu: menu,
  startsOpen: startsOpen,
  briefBelow: briefBelow,
  focusNode: focusNode,
  child: const Text('All of it'),
);

final _unfolded = find.text('All of it');
final _arrow = find.byIcon(Icons.expand_more);
final _fold = find.byIcon(Icons.expand_less);

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

/// The colour of the border of the card around [inside].
Color _border(WidgetTester tester, Finder inside) {
  final boxes = tester.widgetList<DecoratedBox>(
    find.ancestor(of: inside, matching: find.byType(DecoratedBox)),
  );
  final box = boxes.firstWhere(
    (each) => (each.decoration as BoxDecoration).border != null,
  );
  return (box.decoration as BoxDecoration).border!.top.color;
}

void main() {
  testWidgets('an app gives the focus back by a node of its own', (
    tester,
  ) async {
    final first = FocusNode(), second = FocusNode();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    var opened = 0;
    Future<void> show(FocusNode? node) =>
        _pump(tester, _card(focusNode: node, onOpen: () => opened++));
    await show(first);
    first.requestFocus();
    await tester.pump();
    await _key(tester, LogicalKeyboardKey.enter);
    expect(opened, 1);
    // Another node, and then the card's own, which goes with the card.
    await show(second);
    second.requestFocus();
    await tester.pump();
    await _key(tester, LogicalKeyboardKey.enter);
    expect(opened, 2);
    await show(null);
    await _key(tester, LogicalKeyboardKey.tab);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(opened, 3);
    await tester.pumpWidget(const SizedBox());
    first.requestFocus();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('says the brief, and unfolds by its arrow', (tester) async {
    await _pump(tester, ListView(children: [_card()]));

    expect(find.text('Borealis'), findsOneWidget);
    expect(find.text('Disk almost full'), findsOneWidget);
    expect(find.text('Windows · Desk'), findsOneWidget);
    expect(find.text('2 h'), findsOneWidget);
    expect(_unfolded, findsNothing);

    await tester.tap(_arrow);
    await tester.pump();
    expect(_unfolded, findsOneWidget);
    // It begins where the name does.
    expect(
      tester.getTopLeft(_unfolded).dx,
      tester.getTopLeft(find.text('Borealis')).dx,
    );

    await tester.tap(_fold);
    await tester.pump();
    expect(_unfolded, findsNothing);
  });

  testWidgets('a press opens, and without onOpen unfolds', (tester) async {
    var opened = 0;
    await _pump(tester, ListView(children: [_card(onOpen: () => opened++)]));
    await tester.tap(find.text('Borealis'));
    await tester.pump();
    expect(opened, 1);
    expect(_unfolded, findsNothing);

    await tester.tap(_arrow);
    await tester.pump();
    expect(opened, 1);
    // What unfolded is not pressed.
    await tester.tap(_unfolded);
    expect(opened, 1);

    await _pump(tester, ListView(children: [_card(id: 'other')]));
    await tester.tap(find.text('Borealis'));
    await tester.pump();
    expect(_unfolded, findsOneWidget);
  });

  testWidgets('the arrows unfold and fold, and Enter presses', (tester) async {
    var opened = 0;
    await _pump(tester, ListView(children: [_card(onOpen: () => opened++)]));
    final look = LookTokens.of(tester.element(find.text('Borealis')));
    expect(_border(tester, find.text('Borealis')), look.border);

    await _key(tester, LogicalKeyboardKey.tab);
    expect(_border(tester, find.text('Borealis')), look.focus);

    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(_unfolded, findsOneWidget);
    await _key(tester, LogicalKeyboardKey.arrowLeft);
    expect(_unfolded, findsNothing);
    await _key(tester, LogicalKeyboardKey.enter);
    await _key(tester, LogicalKeyboardKey.space);
    expect(opened, 2);

    // Held down, it presses once.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    expect(opened, 3);

    // The arrow button is a stop of its own, and the card has no ring then.
    await _key(tester, LogicalKeyboardKey.tab);
    expect(_border(tester, find.text('Borealis')), look.border);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(opened, 3);
    expect(_unfolded, findsOneWidget);
  });

  testWidgets('right to left the arrows are the other way', (tester) async {
    await _pump(
      tester,
      ListView(children: [_card()]),
      direction: TextDirection.rtl,
    );
    await _key(tester, LogicalKeyboardKey.tab);
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(_unfolded, findsNothing);
    await _key(tester, LogicalKeyboardKey.arrowLeft);
    expect(_unfolded, findsOneWidget);
  });

  testWidgets('a remote unfolds it and goes on into it', (tester) async {
    var done = 0;
    await _pump(
      tester,
      ListView(
        children: [
          _card(
            footer: TextButton(
              onPressed: () => done++,
              child: const Text('Restart'),
            ),
          ),
          _card(id: 'other'),
        ],
      ),
      reach: const ShellReach(steering: Steering.arrows),
    );
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.select);
    expect(find.text('Restart'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.select);
    expect(done, 1);
  });

  testWidgets('a screen reader hears a row of the name', (tester) async {
    final semantics = tester.ensureSemantics();
    var opened = 0;
    await _pump(tester, ListView(children: [_card(onOpen: () => opened++)]));

    final card = find.semantics.byLabel('Borealis');
    expect(card, findsOne);
    tester.semantics.tap(card);
    expect(opened, 1);

    expect(
      tester.getSemantics(_arrow),
      isSemantics(
        tooltip: 'More about Borealis',
        hasExpandedState: true,
        isExpanded: false,
        isButton: true,
      ),
    );
    await tester.tap(_arrow);
    await tester.pump();
    expect(tester.getSemantics(_fold), isSemantics(isExpanded: true));
    semantics.dispose();
  });

  testWidgets('starts unfolded where asked, and unfolds when asked later', (
    tester,
  ) async {
    await _pump(tester, ListView(children: [_card(startsOpen: true)]));
    expect(_unfolded, findsOneWidget);
    // Folded by the person, it stays so while the same is asked.
    await tester.tap(_fold);
    await tester.pump();
    await _pump(tester, ListView(children: [_card(startsOpen: true)]));
    expect(_unfolded, findsNothing);

    await _pump(tester, ListView(children: [_card()]));
    expect(_unfolded, findsNothing);
    await _pump(tester, ListView(children: [_card(startsOpen: true)]));
    expect(_unfolded, findsOneWidget);
  });

  testWidgets('stays unfolded out of a lazy list and back, by its id', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    Widget list(List<String> ids) => ListView.builder(
      controller: scroll,
      itemCount: ids.length,
      itemBuilder: (context, at) => _card(
        id: ids[at],
        brief: ItemBrief(name: ids[at]),
      ),
    );
    final ids = [for (var i = 0; i < 60; i++) 'host $i'];
    await _pump(tester, list(ids));
    await tester.tap(_arrow.first);
    await tester.pump();
    expect(_unfolded, findsOneWidget);

    scroll.jumpTo(2000);
    await tester.pump();
    expect(find.text('host 0'), findsNothing);
    expect(_unfolded, findsNothing);
    scroll.jumpTo(0);
    await tester.pump();
    expect(_unfolded, findsOneWidget);

    // Another card in its place is folded, and it is unfolded where it went.
    await _pump(tester, list(['host 1', 'host 0']));
    expect(_unfolded, findsOneWidget);
    expect(
      tester.getTopLeft(_unfolded).dy,
      greaterThan(tester.getTopLeft(find.text('host 0')).dy),
    );
  });

  testWidgets('with room it is the whole card, by its own room', (
    tester,
  ) async {
    await _pump(tester, width: 1200, ListView(children: [_card()]));
    expect(_unfolded, findsOneWidget);
    expect(_arrow, findsNothing);
    expect(find.text('Disk almost full'), findsNothing);

    await _pump(
      tester,
      width: 1200,
      ListView(children: [_card(wide: const Text('The whole card'))]),
    );
    expect(find.text('The whole card'), findsOneWidget);
    expect(_unfolded, findsNothing);

    // A narrow column of a wide window.
    await _pump(
      tester,
      width: 1200,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 360, child: _card()),
      ),
    );
    expect(_arrow, findsOneWidget);

    await _pump(tester, ListView(children: [_card(briefBelow: 400)]));
    expect(_arrow, findsNothing);
  });

  group('a menu at the end', () {
    Widget more(List<String> done) => ToolButton(
      icon: Icons.more_vert,
      tooltip: 'Actions',
      onPressed: () => done.add('menu'),
    );
    final menu = find.byIcon(Icons.more_vert);
    bool focused(WidgetTester tester, Finder on) =>
        Focus.of(tester.element(on)).hasPrimaryFocus;

    testWidgets('takes its own press', (tester) async {
      final done = <String>[];
      await _pump(
        tester,
        ListView(
          children: [_card(onOpen: () => done.add('open'), menu: more(done))],
        ),
      );
      expect(
        tester.getCenter(menu).dx,
        greaterThan(tester.getCenter(_arrow).dx),
      );
      await tester.tap(menu);
      await tester.pump();
      expect(done, ['menu']);
      expect(_unfolded, findsNothing);
      await tester.tap(find.text('Borealis'));
      expect(done, ['menu', 'open']);
    });

    testWidgets('is a stop of its own for Tab and a screen reader', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final done = <String>[];
      await _pump(
        tester,
        ListView(
          children: [_card(onOpen: () => done.add('open'), menu: more(done))],
        ),
      );
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.tab);
      expect(focused(tester, _arrow), isTrue);
      await _key(tester, LogicalKeyboardKey.tab);
      expect(focused(tester, menu), isTrue);
      await _key(tester, LogicalKeyboardKey.enter);
      expect(done, ['menu']);
      expect(
        tester.getSemantics(menu),
        isSemantics(tooltip: 'Actions', isButton: true, hasTapAction: true),
      );
      tester.semantics.tap(
        find.semantics.byPredicate((node) => node.tooltip == 'Actions'),
      );
      expect(done, ['menu', 'menu']);
      semantics.dispose();
    });

    for (final direction in TextDirection.values) {
      testWidgets('a remote comes to it past the arrow to the end, '
          '${direction.name}', (tester) async {
        final done = <String>[];
        final rtl = direction == TextDirection.rtl;
        final end = rtl
            ? LogicalKeyboardKey.arrowLeft
            : LogicalKeyboardKey.arrowRight;
        final start = rtl
            ? LogicalKeyboardKey.arrowRight
            : LogicalKeyboardKey.arrowLeft;
        await _pump(
          tester,
          ListView(
            children: [
              _card(menu: more(done)),
              _card(id: 'other'),
            ],
          ),
          reach: const ShellReach(steering: Steering.arrows),
          direction: direction,
        );
        await _key(tester, LogicalKeyboardKey.arrowDown);
        await _key(tester, end);
        expect(_unfolded, findsOneWidget);
        await _key(tester, end);
        expect(focused(tester, menu), isTrue);
        await _key(tester, LogicalKeyboardKey.select);
        expect(done, ['menu']);
        await _key(tester, start);
        await _key(tester, LogicalKeyboardKey.select);
        // Back on the card: the press folds it.
        expect(_unfolded, findsNothing);
      });
    }

    testWidgets('fits from 320 to 1600 at both text sizes', (tester) async {
      for (final width in [320.0, 599.0, 600.0, 1600.0]) {
        for (final scale in [1.0, 2.0]) {
          for (final direction in TextDirection.values) {
            final said = '$width, $scale, ${direction.name}';
            await _pump(
              tester,
              MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 800),
                  textScaler: TextScaler.linear(scale),
                ),
                child: ListView(
                  children: [
                    _card(
                      startsOpen: true,
                      menu: more([]),
                      footer: TextButton(
                        onPressed: () {},
                        child: const Text('Restart'),
                      ),
                    ),
                  ],
                ),
              ),
              width: width,
              direction: direction,
            );
            expect(tester.takeException(), isNull, reason: said);
            final at = tester.getRect(find.byTooltip('Actions'));
            expect(at.left, greaterThanOrEqualTo(0), reason: said);
            expect(at.right, lessThanOrEqualTo(width), reason: said);
            // At the line's end of the card.
            expect(
              direction == TextDirection.ltr ? width - at.right : at.left,
              lessThanOrEqualTo(8),
              reason: said,
            );
          }
        }
      }
    });

    testWidgets('the app\'s own whole card has its own', (tester) async {
      await _pump(
        tester,
        width: 1200,
        ListView(
          children: [_card(menu: more([]), wide: const Text('The whole card'))],
        ),
      );
      expect(menu, findsNothing);
    });
  });

  testWidgets('a name of two lines, and the tones of what is wrong', (
    tester,
  ) async {
    const long =
        'A sentence which names what this is, and is longer than one line of a phone';
    Future<(double, Color)> drawn(ItemTone tone, int lines) async {
      await _pump(
        tester,
        ListView(
          children: [
            _card(
              brief: ItemBrief(
                name: long,
                nameLines: lines,
                wrong: 'Stopped',
                tone: tone,
              ),
            ),
          ],
        ),
      );
      return (
        tester.getSize(find.text(long)).height,
        tester.widget<Text>(find.text('Stopped')).style!.color!,
      );
    }

    final one = await drawn(ItemTone.warning, 1);
    final look = LookTokens.of(tester.element(find.text('Stopped')));
    expect(one.$2, look.warning);
    final two = await drawn(ItemTone.danger, 2);
    expect(two.$1, greaterThan(one.$1 * 1.5));
    expect(two.$2, look.danger);
    expect((await drawn(ItemTone.muted, 1)).$2, look.muted);
  });
}
