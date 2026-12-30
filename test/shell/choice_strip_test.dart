import 'dart:ui' show Tristate;

import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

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
      host(
        Scaffold(
          body: ShellReachScope(
            reach: const ShellReach(steering: Steering.arrows),
            child: Column(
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
  });
}
