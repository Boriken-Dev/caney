import 'dart:ui' show Tristate;

import 'package:caney/look.dart';
import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

/// An app with [body] on its one page, the reach said above the Navigator as an app says it.
Widget app(
  Widget body, {
  ShellReach reach = const ShellReach(),
  TextDirection direction = TextDirection.ltr,
}) => MaterialApp(
  theme: ThemeData(colorSchemeSeed: Colors.indigo),
  builder: (context, child) => Directionality(
    textDirection: direction,
    child: ShellReachScope(reach: reach, child: child!),
  ),
  home: Material(
    child: Align(alignment: Alignment.topCenter, child: body),
  ),
);

void main() {
  const options = [
    SegmentOption(value: 1, label: 'Season one'),
    SegmentOption(value: 2, label: 'Season two', enabled: false),
    SegmentOption(value: 3, label: 'Season three'),
    SegmentOption(value: 4, label: 'Season four'),
    SegmentOption(value: 5, label: 'Season five'),
  ];

  Widget strip(
    ValueChanged<int>? choose, {
    int? selected = 1,
    double width = 220,
    List<SegmentOption<int>> items = options,
    TextDirection direction = TextDirection.ltr,
  }) => host(
    Scaffold(
      body: ShellReachScope(
        reach: const ShellReach(steering: Steering.arrows),
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: width,
            child: FirstFocus(
              child: ChoiceStrip(
                label: 'Season',
                options: items,
                selected: selected,
                onChanged: choose,
              ),
            ),
          ),
        ),
      ),
    ),
    direction: direction,
  );

  for (final direction in TextDirection.values) {
    testWidgets('arrows reveal and activate a choice in ${direction.name}', (
      tester,
    ) async {
      final chosen = <int>[];
      await tester.pumpWidget(strip(chosen.add, direction: direction));
      await tester.pumpAndSettle();
      final onward = direction == TextDirection.ltr
          ? LogicalKeyboardKey.arrowRight
          : LogicalKeyboardKey.arrowLeft;
      await tester.sendKeyEvent(onward);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(chosen, [3]);
      expect(find.text('Season three').hitTestable(), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      expect(find.text('Season five').hitTestable(), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(chosen, [3, 5]);

      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pumpAndSettle();
      expect(find.text('Season one').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('the wheel, an end button and drags scroll the choices', (
    tester,
  ) async {
    await tester.pumpWidget(strip((_) {}));
    await tester.pumpAndSettle();
    final scrollable = find.byType(Scrollable);
    final position = tester.state<ScrollableState>(scrollable).position;
    final at = tester.getCenter(scrollable);
    final beforeWheel = position.pixels;
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: at,
        kind: PointerDeviceKind.mouse,
        scrollDelta: const Offset(0, 50),
      ),
    );
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(beforeWheel));
    final afterWheel = position.pixels;
    await tester.tap(find.byTooltip('Scroll forward'));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(afterWheel));
    final afterButton = position.pixels;
    await tester.dragFrom(at, const Offset(100, 0));
    await tester.pumpAndSettle();
    expect(position.pixels, lessThan(afterButton));
    final afterTouch = position.pixels;
    await tester.dragFrom(
      at,
      const Offset(-100, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(afterTouch));
  });

  testWidgets('the wheel at an end scrolls the surrounding page', (
    tester,
  ) async {
    final outer = ScrollController();
    addTearDown(outer.dispose);
    await tester.pumpWidget(
      host(
        Scaffold(
          body: ListView(
            controller: outer,
            children: [
              const SizedBox(height: 150),
              SizedBox(
                width: 220,
                child: ChoiceStrip<int>(
                  label: 'Season',
                  options: options,
                  selected: 1,
                  onChanged: (_) {},
                ),
              ),
              const SizedBox(height: 1500),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    outer.jumpTo(100);
    await tester.pumpAndSettle();
    final at = tester.getCenter(find.byType(ChoiceStrip<int>));
    // At the start of the strip, scrolling up passes through to the outer list.
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: at,
        kind: PointerDeviceKind.mouse,
        scrollDelta: const Offset(0, -40),
      ),
    );
    await tester.pumpAndSettle();
    expect(outer.offset, lessThan(100));
  });

  testWidgets(
    'hides chevrons when choices fit and keeps disabled strip scrollable',
    (tester) async {
      const short = [
        SegmentOption(value: 1, label: 'One'),
        SegmentOption(value: 2, label: 'Two'),
        SegmentOption(value: 3, label: 'Three'),
      ];
      await tester.pumpWidget(strip((_) {}, width: 600, items: short));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Scroll back'), findsNothing);
      expect(find.byTooltip('Scroll forward'), findsNothing);

      await tester.pumpWidget(strip(null, width: 220));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Scroll back'), findsOneWidget);
      expect(find.byTooltip('Scroll forward'), findsOneWidget);
      await tester.tap(find.byTooltip('Scroll forward'));
      await tester.pumpAndSettle();
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      expect(position.pixels, greaterThan(0));
    },
  );

  testWidgets(
    'ignores pressing selected or disabled choices and supports icons and tooltips',
    (tester) async {
      final chosen = <int>[];
      const items = [
        SegmentOption(
          value: 1,
          label: 'One',
          icon: Icons.star,
          tooltip: 'First',
        ),
        SegmentOption(value: 2, label: 'Two', enabled: false, tooltip: 'Off'),
        SegmentOption(value: 3, label: 'Three'),
      ];
      await tester.pumpWidget(strip(chosen.add, width: 600, items: items));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(find.byTooltip('First'), findsOneWidget);
      await tester.tap(find.text('One'));
      await tester.tap(find.text('Two'));
      await tester.pumpAndSettle();
      expect(chosen, isEmpty);
      await tester.tap(find.text('Three'));
      await tester.pumpAndSettle();
      expect(chosen, [3]);

      // Null or absent selection marks none.
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          strip(chosen.add, selected: 99, width: 600, items: items),
        );
        await tester.pumpAndSettle();
        for (final label in ['One', 'Two', 'Three']) {
          expect(
            tester
                .getSemantics(find.text(label))
                .getSemanticsData()
                .flagsCollection
                .isSelected,
            isNot(Tristate.isTrue),
          );
        }
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets('programmatic selection reveals the chosen option', (
    tester,
  ) async {
    final selected = ValueNotifier<int?>(1);
    addTearDown(selected.dispose);
    await tester.pumpWidget(
      host(
        Scaffold(
          body: SizedBox(
            width: 220,
            child: ValueListenableBuilder(
              valueListenable: selected,
              builder: (_, value, _) => ChoiceStrip(
                label: 'Season',
                options: options,
                selected: value,
                onChanged: (next) => selected.value = next,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    selected.value = 5;
    await tester.pumpAndSettle();
    expect(find.text('Season five').hitTestable(), findsOneWidget);
  });

  testWidgets('the chosen option says its position and selection', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(strip((_) {}));
      await tester.pumpAndSettle();
      final option = tester.getSemantics(find.text('Season one'));
      final data = option.getSemanticsData();
      expect(data.value, '1 of 5');
      expect(data.flagsCollection.isSelected, Tristate.isTrue);
      expect(find.bySemanticsLabel('Season'), findsOneWidget);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('a remote walks into, along and out of the strip without traps', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        reach: const ShellReach(steering: Steering.arrows),
        Column(
          children: [
            TextButton(onPressed: () {}, child: const Text('Above')),
            SizedBox(
              width: 220,
              child: ChoiceStrip(
                label: 'Season',
                options: options,
                selected: 1,
                onChanged: (_) {},
              ),
            ),
            TextButton(onPressed: () {}, child: const Text('Below')),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final walk = await walkWithArrows((key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    });
    expect(walk.missed, isEmpty);
    expect(walk.traps, isEmpty);
    expect(walk.lost, isEmpty);
    expect(walk.reached, hasLength(6), reason: 'every enabled choice');
  });

  /// The words of the button that has the focus.
  String? at() {
    String? words;
    void look(Element element) {
      if (element.widget case Text(:final data)) words ??= data;
      element.visitChildren(look);
    }

    final node = FocusManager.instance.primaryFocus;
    if (node is! FocusScopeNode) {
      (node?.context as Element?)?.visitChildren(look);
    }
    return words;
  }

  Future<void> tab(WidgetTester tester, {bool back = false}) async {
    if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.pumpAndSettle();
  }

  List<SegmentOption<int>> seasons(int count) => [
    for (var i = 1; i <= count; i++)
      SegmentOption(value: i, label: 'Season $i'),
  ];

  Widget between(int? selected, List<SegmentOption<int>> items) => app(
    Column(
      children: [
        TextButton(
          autofocus: true,
          onPressed: () {},
          child: const Text('Above'),
        ),
        SizedBox(
          width: 220,
          child: ChoiceStrip(
            label: 'Season',
            options: items,
            selected: selected,
            onChanged: (_) {},
          ),
        ),
        TextButton(onPressed: () {}, child: const Text('Below')),
      ],
    ),
  );

  testWidgets('is one stop for Tab, at the chosen option, with arrows within', (
    tester,
  ) async {
    await tester.pumpWidget(between(20, seasons(40)));
    await tester.pumpAndSettle();
    await tab(tester);
    expect(at(), 'Season 20');
    expect(find.text('Season 20').hitTestable(), findsOneWidget);
    await tab(tester);
    expect(at(), 'Below');
    await tab(tester, back: true);
    expect(at(), 'Season 20');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(at(), 'Season 21');
    await tab(tester);
    expect(at(), 'Below', reason: 'one stop wherever the arrows are');
    await tab(tester, back: true);
    expect(at(), 'Season 20');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tab(tester, back: true);
    expect(at(), 'Above');
  });

  testWidgets('with none chosen Tab stops at the first enabled option', (
    tester,
  ) async {
    await tester.pumpWidget(between(null, options.sublist(1)));
    await tester.pumpAndSettle();
    await tab(tester);
    expect(at(), 'Season three');
    await tab(tester);
    expect(at(), 'Below');
  });

  testWidgets('a FirstFocus around it begins at the chosen option', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        reach: const ShellReach(steering: Steering.arrows),
        SizedBox(
          width: 800,
          child: FirstFocus(
            child: ChoiceStrip(
              label: 'Season',
              options: seasons(20),
              selected: 10,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(at(), 'Season 10');
  });

  testWidgets('keeps the chosen option in view as the options change', (
    tester,
  ) async {
    await tester.pumpWidget(between(3, seasons(5)));
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      between(3, [
        for (var i = 20; i < 30; i++)
          SegmentOption(value: i, label: 'Season $i'),
        ...seasons(5),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('Season 3').hitTestable(), findsOneWidget);
  });

  testWidgets('an option of value null can be chosen', (tester) async {
    final handle = tester.ensureSemantics();
    final chosen = <int?>[];
    Widget all(int? selected) => app(
      ChoiceStrip<int?>(
        label: 'Season',
        options: const [
          SegmentOption(value: null, label: 'All'),
          SegmentOption(value: 1, label: 'One'),
        ],
        selected: selected,
        onChanged: chosen.add,
      ),
    );
    await tester.pumpWidget(all(null));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.text('All')),
      isSemantics(isSelected: true),
    );
    await tester.tap(find.text('All'));
    expect(chosen, isEmpty);
    await tester.pumpWidget(all(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All'));
    expect(chosen, [null]);
    handle.dispose();
  });

  testWidgets('says that one of them is chosen, and nothing of its chevrons', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(between(1, seasons(20)));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.text('Season 1')),
      isSemantics(isSelected: true, isInMutuallyExclusiveGroup: true),
    );
    expect(find.byTooltip('Scroll forward'), findsOneWidget);
    expect(find.semantics.byLabel('Scroll forward'), findsNothing);
    expect(
      find.semantics.byPredicate((node) => node.tooltip == 'Scroll forward'),
      findsNothing,
    );
    handle.dispose();
  });

  /// The button of the option [label], as it is painted.
  Material painted(WidgetTester tester, String label) =>
      tester.widget<Material>(
        find
            .descendant(
              of: find.widgetWithText(TextButton, label),
              matching: find.byType(Material),
            )
            .first,
      );

  BorderSide side(WidgetTester tester, String label) =>
      (painted(tester, label).shape! as RoundedRectangleBorder).side;

  Color? ink(WidgetTester tester, String label) =>
      DefaultTextStyle.of(tester.element(find.text(label))).style.color;

  for (final direction in TextDirection.values) {
    testWidgets(
      'the ring of the chosen option stands apart from it, whole, and '
      'moves nothing, ${direction.name}',
      (tester) async {
        await tester.pumpWidget(
          app(
            direction: direction,
            reach: const ShellReach(steering: Steering.arrows, ring: 4),
            SizedBox(
              width: 320,
              child: ChoiceStrip(
                label: 'Season',
                options: seasons(12),
                selected: 9,
                onChanged: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final button = find.widgetWithText(TextButton, 'Season 9');
        final look = LookTokens.of(tester.element(button));
        final before = tester.getRect(button);
        expect(side(tester, 'Season 9').strokeAlign, isNot(3));

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(at(), 'Season 9');
        final ring = side(tester, 'Season 9');
        expect(ring.width, 4);
        expect(ring.strokeAlign, 3, reason: 'a gap, then the ring');
        expect(ring.color, look.focus == look.accent ? look.text : look.focus);
        expect(tester.getRect(button), before);
        // The line of choices cuts what is outside it.
        final view = tester.getRect(find.byType(SingleChildScrollView));
        for (final (key, label) in [
          (null, 'Season 9'),
          (LogicalKeyboardKey.end, 'Season 12'),
          (LogicalKeyboardKey.home, 'Season 1'),
        ]) {
          if (key != null) await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
          final around = tester
              .getRect(find.widgetWithText(TextButton, label))
              .inflate(8);
          expect(view.expandToInclude(around), view, reason: label);
        }
      },
    );
  }

  testWidgets('the chosen option has the colours of a SegmentedChoice, and '
      'what is off looks off', (tester) async {
    Widget both(ValueChanged<int>? choose) => app(
      Column(
        children: [
          ChoiceStrip(
            label: 'Season',
            options: seasons(3),
            selected: 1,
            onChanged: choose,
          ),
        ],
      ),
    );
    await tester.pumpWidget(both((_) {}));
    await tester.pumpAndSettle();
    final look = ShellLook.of(tester.element(find.text('Season 1')));
    expect(painted(tester, 'Season 1').color, look.selected);
    expect(ink(tester, 'Season 1'), look.onSelected);
    expect(painted(tester, 'Season 2').color!.a, 0);
    final on = (ink(tester, 'Season 1'), ink(tester, 'Season 2'));
    await tester.pumpWidget(both(null));
    await tester.pumpAndSettle();
    expect(ink(tester, 'Season 1'), isNot(on.$1));
    expect(ink(tester, 'Season 2'), isNot(on.$2));
    expect(ink(tester, 'Season 1')!.a, lessThan(.5));
  });

  testWidgets(
    'is 48 high for a finger and a remote, else as a SegmentedChoice',
    (tester) async {
      for (final steering in [Steering.pointer, Steering.arrows]) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          app(
            reach: ShellReach(steering: steering),
            Column(
              children: [
                ChoiceStrip(
                  label: 'Season',
                  options: seasons(2),
                  selected: 1,
                  onChanged: (_) {},
                ),
                SegmentedChoice(
                  label: 'Format',
                  options: const [SegmentOption(value: 1, label: 'List')],
                  selected: 1,
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        double height(String label) =>
            tester.getSize(find.widgetWithText(TextButton, label)).height;
        final small =
            defaultTargetPlatform == TargetPlatform.windows &&
            steering == Steering.pointer;
        expect(
          height('Season 1'),
          small ? height('List') : 48,
          reason: steering.name,
        );
        if (small) expect(height('Season 1'), lessThan(48));
      }
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );
}
