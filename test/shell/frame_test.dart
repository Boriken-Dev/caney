// ShellFrame: the form each width gives, sections kept alive, the side pane remembered by section, the dock that keeps its state and
// stays under routes pushed in the frame, the top bar over the sections, safe areas counted once, an app that owns the section, sections
// that arrive late, the back key, the Tab order, right to left, twice the text size and a window dragged down and back.
import 'package:caney/caney.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

List<AppSection> _seven() => [
  section('a', side: true),
  section('b'),
  section('c'),
  section('d'),
  section('e', group: runsGroup),
  section('f', group: runsGroup),
  section('g', atFoot: true),
];

ShellLayout _layout([LayoutStore? store]) {
  final layout = ShellLayout(store: store);
  addTearDown(layout.dispose);
  return layout;
}

Widget _bar() => KeyedSubtree(
  key: const ValueKey('bar'),
  child: SizedBox(
    height: 56,
    child: Row(
      children: [
        Builder(
          builder: (context) => TextButton(
            key: const ValueKey('bar button'),
            onPressed: () => ShellFrame.of(context).openNavigation(),
            child: const Text('Menu'),
          ),
        ),
      ],
    ),
  ),
);

Widget _dock() => const SizedBox(height: 64, child: Counter('dock'));

Widget _status() =>
    const SizedBox(key: ValueKey('status'), height: 24, child: Text('Ready'));

ShellPanel _panel(String name) =>
    ShellPanel(title: 'Panel $name', body: (_) => Counter(name));

Rect _rectOf(WidgetTester tester, String name) => tester.getRect(
  find.byWidgetPredicate((w) => w is Counter && w.name == name),
);

Future<void> _pop(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  group('the form by width', () {
    Future<void> at(
      WidgetTester tester,
      double width, {
      ShellBreakpoints breakpoints = const ShellBreakpoints(),
    }) async {
      setSize(tester, width);
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: _seven(),
            layout: _layout(),
            breakpoints: breakpoints,
            topBar: _bar(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('1400: the labelled rail', (tester) async {
      await at(tester, 1400);
      expect(formOf(tester), ShellForm.labelledRail);
      expect(tester.getSize(find.byType(SectionRail)).width, 226);
      expect(find.text('Section a'), findsWidgets);
      expect(find.text('Side a'), findsOneWidget);
    });

    testWidgets('1000: the icon rail', (tester) async {
      await at(tester, 1000);
      expect(formOf(tester), ShellForm.iconRail);
      expect(tester.getSize(find.byType(SectionRail)).width, 56);
      expect(find.text('Side a'), findsOneWidget);
    });

    testWidgets('700: a drawer that holds the rail and, under it, the side', (
      tester,
    ) async {
      await at(tester, 700);
      expect(formOf(tester), ShellForm.drawer);
      expect(find.byType(SectionRail), findsNothing);
      expect(find.text('Side a'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('bar button')));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      final rail = tester.getRect(find.byType(SectionRail));
      final side = tester.getRect(find.byType(SidePane));
      expect(side.top, greaterThanOrEqualTo(rail.bottom));
      expect(find.text('Section b'), findsOneWidget, reason: 'labelled');
    });

    testWidgets('390: the phone bar with More', (tester) async {
      await at(tester, 390);
      expect(formOf(tester), ShellForm.phone);
      expect(find.byType(SectionRail), findsNothing);
      for (final id in ['a', 'b', 'c', 'd']) {
        expect(find.text('Section $id'), findsOneWidget);
      }
      expect(find.text('Section e'), findsNothing);
      expect(find.text('More'), findsOneWidget);
    });

    testWidgets('the phone bar is found by its key, its entry by semantics', (
      tester,
    ) async {
      await at(tester, 700);
      expect(find.byKey(ShellFrame.phoneBarKey), findsNothing);
      await at(tester, 390);
      final bar = find.byKey(ShellFrame.phoneBarKey);
      expect(bar, findsOneWidget);
      void expectSelected(String selected) {
        for (final label in ['Section a', 'Section b', 'More']) {
          expect(
            tester.getSemantics(
              find.descendant(of: bar, matching: find.text(label)),
            ),
            isSemantics(label: label, isSelected: label == selected),
            reason: label,
          );
        }
      }

      expectSelected('Section a');
      await tester.tap(
        find.descendant(of: bar, matching: find.text('Section b')),
      );
      await tester.pumpAndSettle();
      expectSelected('Section b');
      ShellFrame.of(tester.element(find.byType(Counter).first)).select('e');
      await tester.pumpAndSettle();
      expectSelected('More');
    });

    testWidgets(
      '600, 600, 840: phone bar, icon rail, labelled rail, never a drawer',
      (tester) async {
        const breakpoints = ShellBreakpoints(
          phone: 600,
          compact: 600,
          wide: 840,
        );
        final seen = <double, ShellForm>{};
        for (final width in <double>[390.0, 599, 600, 700, 839, 840, 900]) {
          await at(tester, width, breakpoints: breakpoints);
          seen[width] = formOf(tester);
        }
        expect(seen[390], ShellForm.phone);
        expect(seen[700], ShellForm.iconRail);
        expect(seen[900], ShellForm.labelledRail);
        expect(seen.values, isNot(contains(ShellForm.drawer)));
      },
    );

    testWidgets('phone 0, compact 730 at 700: a drawer', (tester) async {
      await at(
        tester,
        700,
        breakpoints: const ShellBreakpoints(phone: 0, compact: 730),
      );
      expect(formOf(tester), ShellForm.drawer);
      await at(
        tester,
        320,
        breakpoints: const ShellBreakpoints(phone: 0, compact: 730),
      );
      expect(formOf(tester), ShellForm.drawer, reason: 'no phone bar at all');
    });
  });

  group('sections', () {
    testWidgets('one that is not kept is disposed when another is chosen', (
      tester,
    ) async {
      setSize(tester, 1400);
      final layout = _layout();
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: [
              AppSection(
                id: 'a',
                label: 'A',
                icon: Icons.key,
                keep: false,
                main: (_) => const Counter('a'),
              ),
              section('b'),
            ],
            layout: layout,
          ),
        ),
      );
      final secret = counter(tester, 'a');
      await tester.tap(find.byKey(const ValueKey('a button')));
      await tester.pump();
      expect(find.text('a 1'), findsOneWidget);
      layout.select('b');
      await tester.pumpAndSettle();
      expect(secret.mounted, isFalse);
      final kept = counter(tester, 'b');
      layout.select('a');
      await tester.pumpAndSettle();
      expect(find.text('a 0'), findsOneWidget);
      layout.select('b');
      await tester.pumpAndSettle();
      expect(counter(tester, 'b'), same(kept));
    });

    testWidgets(
      'choosing one shows its main; the one left keeps its state and size with its ticker off',
      (tester) async {
        setSize(tester, 1400);
        final layout = _layout();
        await tester.pumpWidget(
          host(ShellFrame(sections: threeSections(), layout: layout)),
        );
        await tester.tap(find.byKey(const ValueKey('a button')));
        await tester.pump();
        final before = counter(tester, 'a').size;
        expect(counter(tester, 'a').ticker.muted, isFalse);
        await tester.tap(find.byKey(SectionRail.entryKey('b')));
        await tester.pumpAndSettle();
        expect(layout.section, 'b');
        expect(find.text('b 0'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('b button')).hitTestable(),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('a button')).hitTestable(),
          findsNothing,
        );
        final a = counter(tester, 'a');
        expect(a.count, 1);
        expect(a.ticker.muted, isTrue);
        expect(
          a.size.height,
          before.height,
          reason: 'laid out at its size while hidden',
        );
        await tester.tap(find.byKey(SectionRail.entryKey('a')));
        await tester.pumpAndSettle();
        expect(counter(tester, 'a'), same(a));
        expect(a.ticker.muted, isFalse);
      },
    );

    testWidgets(
      'a side width dragged is kept, and there again in a new frame',
      (tester) async {
        setSize(tester, 1400);
        final store = MemoryLayoutStore();
        final layout = _layout(store);
        await layout.load();
        await tester.pumpWidget(
          host(ShellFrame(sections: threeSections(), layout: layout)),
        );
        expect(tester.getSize(find.byType(SidePane)).width, 280);
        await tester.drag(
          find.byType(ResizeDivider).first,
          const Offset(40, 0),
        );
        await tester.pumpAndSettle();
        expect(tester.getSize(find.byType(SidePane)).width, 320);
        expect(layout.sideWidth('a'), 320);
        await layout.flush();
        expect(store.kept, contains('320'));

        final again = _layout(store);
        await again.load();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          host(ShellFrame(sections: threeSections(), layout: again)),
        );
        expect(tester.getSize(find.byType(SidePane)).width, 320);

        again.setSideCollapsed('a', true);
        await tester.pump();
        expect(find.byType(SidePane), findsNothing);
        expect(_rectOf(tester, 'a').left, 226 + 1);
        again.toggleSide('a');
        await tester.pump();
        expect(tester.getSize(find.byType(SidePane)).width, 320);
      },
    );

    testWidgets(
      'sections that arrive after the first frame, and fifty, in every form',
      (tester) async {
        for (final width in <double>[1400.0, 1000, 700, 390]) {
          setSize(tester, width);
          var sections = <AppSection>[];
          late StateSetter set;
          final layout = _layout();
          await tester.pumpWidget(
            host(
              StatefulBuilder(
                builder: (context, setState) {
                  set = setState;
                  return ShellFrame(
                    sections: sections,
                    layout: layout,
                    topBar: _bar(),
                    railFoot: const Icon(Icons.person),
                  );
                },
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          set(() => sections = threeSections());
          await tester.pumpAndSettle();
          expect(find.text('a 0'), findsOneWidget, reason: 'at $width');
          set(
            () => sections = [
              for (var i = 0; i < 50; i++)
                section(
                  's$i',
                  side: i.isEven,
                  group: i > 30 ? runsGroup : null,
                ),
            ],
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'at $width');
          expect(find.text('s0 0'), findsOneWidget);
          if (width == 390) {
            await tester.tap(find.text('More'));
            await tester.pumpAndSettle();
            await tester.scrollUntilVisible(
              find.byKey(SectionRail.entryKey('s49')),
              200,
              scrollable: find.descendant(
                of: find.byType(BottomSheet),
                matching: find.byType(Scrollable),
              ),
            );
            await tester.tap(find.byKey(SectionRail.entryKey('s49')));
            await tester.pumpAndSettle();
            expect(find.text('s49 0'), findsOneWidget);
          } else if (width == 700) {
            ShellFrame.of(tester.element(find.byType(Counter).first))
                .openNavigation();
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
          await tester.pumpWidget(const SizedBox());
        }
      },
    );

    testWidgets(
      'fewer than two sections: no rail and no phone bar, unless the rail has a head or a foot',
      (tester) async {
        for (final width in <double>[1400.0, 390]) {
          setSize(tester, width);
          await tester.pumpWidget(
            host(ShellFrame(sections: [section('a')], layout: _layout())),
          );
          expect(find.byType(SectionRail), findsNothing);
          expect(find.text('More'), findsNothing);
          expect(_rectOf(tester, 'a').left, 0);
          await tester.pumpWidget(
            host(
              ShellFrame(
                sections: [section('a')],
                layout: _layout(),
                railFoot: const Icon(Icons.person, key: ValueKey('foot')),
              ),
            ),
          );
          if (width == 1400) {
            expect(find.byType(SectionRail), findsOneWidget);
            expect(find.byKey(const ValueKey('foot')), findsOneWidget);
          } else {
            expect(find.text('More'), findsOneWidget);
            await tester.tap(find.text('More'));
            await tester.pumpAndSettle();
            expect(find.byKey(const ValueKey('foot')), findsOneWidget);
          }
        }
      },
    );
  });

  group('the phone bar', () {
    testWidgets(
      'four sections and More, which opens the rest in a sheet with groups and the foot',
      (tester) async {
        setSize(tester, 390);
        final layout = _layout();
        await tester.pumpWidget(
          host(
            ShellFrame(
              sections: _seven(),
              layout: layout,
              railHead: const Text('Head'),
            ),
          ),
        );
        await tester.tap(find.text('Section c'));
        await tester.pumpAndSettle();
        expect(layout.section, 'c');
        expect(find.text('c 0'), findsOneWidget);
        await tester.tap(find.text('More'));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(find.text('Head'), findsOneWidget);
        expect(find.text('WORK'), findsOneWidget, reason: 'the heading');
        expect(find.byKey(SectionRail.entryKey('g')), findsOneWidget);
        expect(find.byKey(SectionRail.entryKey('a')), findsNothing);
        await tester.tap(find.byKey(SectionRail.entryKey('f')));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        expect(layout.section, 'f');
        expect(find.text('f 0'), findsOneWidget);
        expect(
          tester.getSemantics(find.text('More')),
          isSemantics(isSelected: true, hasSelectedState: true, isButton: true),
          reason: 'More stands for a section not in the bar',
        );
      },
    );

    testWidgets('five sections all fit: no More', (tester) async {
      setSize(tester, 390);
      await tester.pumpWidget(
        host(
          ShellFrame(sections: _seven().take(5).toList(), layout: _layout()),
        ),
      );
      expect(find.text('More'), findsNothing);
      expect(find.text('Section e'), findsOneWidget);
    });

    testWidgets(
      'five sections and a rail foot: four and More, which holds the fifth and the foot',
      (tester) async {
        setSize(tester, 390);
        await tester.pumpWidget(
          host(
            ShellFrame(
              sections: _seven().take(5).toList(),
              layout: _layout(),
              railFoot: const Icon(Icons.person, key: ValueKey('foot')),
            ),
          ),
        );
        expect(find.text('Section d'), findsOneWidget);
        expect(find.text('Section e'), findsNothing);
        await tester.tap(find.text('More'));
        await tester.pumpAndSettle();
        expect(find.byKey(SectionRail.entryKey('e')), findsOneWidget);
        expect(find.byKey(const ValueKey('foot')), findsOneWidget);
      },
    );

    testWidgets('the number in the bar is the app\'s', (tester) async {
      setSize(tester, 390);
      await tester.pumpWidget(
        host(
          ShellFrame(sections: _seven(), layout: _layout(), phoneBarCount: 2),
        ),
      );
      expect(find.text('Section b'), findsOneWidget);
      expect(find.text('Section c'), findsNothing);
      expect(find.text('More'), findsOneWidget);
    });

    testWidgets('on a phone the side is in the drawer', (tester) async {
      setSize(tester, 390);
      await tester.pumpWidget(
        host(ShellFrame(sections: _seven(), layout: _layout(), topBar: _bar())),
      );
      expect(find.text('Side a'), findsNothing);
      expect(
        ShellFrame.of(tester.element(find.byType(Counter))).hasNavigation,
        isTrue,
      );
      await tester.tap(find.byKey(const ValueKey('bar button')));
      await tester.pumpAndSettle();
      expect(find.text('Side a'), findsOneWidget);
      expect(find.byType(SectionRail), findsNothing, reason: 'in the bar');
      await tester.tapAt(const Offset(380, 400));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Section b'));
      await tester.pumpAndSettle();
      expect(
        ShellFrame.of(tester.element(find.text('b 0'))).hasNavigation,
        isFalse,
        reason: 'b has no side',
      );
    });
  });

  group('the dock', () {
    testWidgets(
      'keeps its state through a change of section, width and form, and takes no room when null',
      (tester) async {
        setSize(tester, 1400);
        await tester.pumpWidget(
          host(
            ShellFrame(
              sections: _seven(),
              layout: _layout(),
              dock: _dock(),
              statusBar: _status(),
              topBar: _bar(),
              topBarOver: const {ShellForm.phone},
            ),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('dock button')));
        await tester.pump();
        final dock = counter(tester, 'dock');
        expect(dock.count, 1);
        expect(
          tester.getRect(find.byKey(const ValueKey('status'))).top,
          greaterThanOrEqualTo(_rectOf(tester, 'dock').bottom),
        );
        await tester.tap(find.byKey(SectionRail.entryKey('b')));
        await tester.pumpAndSettle();
        for (final width in <double>[1000.0, 700, 390, 1400]) {
          setSize(tester, width);
          await tester.pumpAndSettle();
          expect(counter(tester, 'dock'), same(dock), reason: 'at $width');
        }
        setSize(tester, 390);
        await tester.pumpAndSettle();
        expect(
          _rectOf(tester, 'dock').bottom,
          lessThanOrEqualTo(tester.getRect(find.text('More')).top),
          reason: 'above the phone bar',
        );
        final withDock = _rectOf(tester, 'a').bottom;

        await tester.pumpWidget(
          host(
            ShellFrame(
              sections: _seven(),
              layout: _layout(),
              statusBar: _status(),
            ),
          ),
        );
        expect(_rectOf(tester, 'a').bottom, withDock + 64);
      },
    );

    testWidgets('one that draws nothing takes no room, at the edge too', (
      tester,
    ) async {
      setSize(tester, 390);
      tester.view.padding = const FakeViewPadding(bottom: 34);
      addTearDown(tester.view.resetPadding);
      final shown = ValueNotifier(false);
      double? under;
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: [
              AppSection(
                id: 'a',
                label: 'A',
                icon: Icons.home,
                main: (context) {
                  under = MediaQuery.paddingOf(context).bottom;
                  return const SizedBox.expand(key: ValueKey('whole'));
                },
              ),
            ],
            layout: _layout(),
            // One that keeps clear of the edge itself is not to flip between the two.
            dock: ValueListenableBuilder(
              valueListenable: shown,
              builder: (_, on, _) =>
                  SafeArea(child: on ? _dock() : const SizedBox.shrink()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final height =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      double bottom() =>
          tester.getRect(find.byKey(const ValueKey('whole'))).bottom;
      expect(bottom(), height);
      expect(under, 34 / tester.view.devicePixelRatio);
      shown.value = true;
      await tester.pumpAndSettle();
      final edge = 34 / tester.view.devicePixelRatio;
      expect(_rectOf(tester, 'dock').bottom, height - edge);
      expect(bottom(), height - edge - 64);
      expect(under, 0);
      shown.value = false;
      await tester.pumpAndSettle();
      expect(bottom(), height);
      expect(under, edge);
    });

    testWidgets(
      'stays and works under a route pushed in the frame; a route on the root navigator covers it',
      (tester) async {
        setSize(tester, 1400);
        await tester.pumpWidget(
          host(
            ShellFrame(sections: _seven(), layout: _layout(), dock: _dock()),
          ),
        );
        final main = tester.element(find.byKey(const ValueKey('a button')));
        Navigator.of(main).push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('pushed')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('pushed'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('a button')).hitTestable(),
          findsNothing,
        );
        await tester.tap(find.byKey(const ValueKey('dock button')));
        await tester.pump();
        expect(counter(tester, 'dock').count, 1);
        expect(find.byType(SectionRail).hitTestable(), findsOneWidget);

        await _pop(tester);
        expect(find.text('pushed'), findsNothing);
        expect(counter(tester, 'dock').count, 1);

        Navigator.of(main, rootNavigator: true).push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('over everything')),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('dock button')).hitTestable(),
          findsNothing,
        );
      },
    );

    testWidgets(
      'choosing a section takes the routes pushed in the frame away',
      (tester) async {
        setSize(tester, 1400);
        await tester.pumpWidget(
          host(ShellFrame(sections: _seven(), layout: _layout())),
        );
        Navigator.of(
          tester.element(find.byKey(const ValueKey('a button'))),
        ).push(MaterialPageRoute<void>(builder: (_) => const Text('pushed')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(SectionRail.entryKey('b')));
        await tester.pumpAndSettle();
        expect(find.text('pushed'), findsNothing);
        expect(find.text('b 0').hitTestable(), findsOneWidget);
      },
    );
  });

  group('the bars, the notices and safe areas', () {
    testWidgets('a bar and a strip that grow on their own are measured again', (
      tester,
    ) async {
      setSize(tester, 1400);
      final barHeight = ValueNotifier(56.0), stripHeight = ValueNotifier(0.0);
      addTearDown(barHeight.dispose);
      addTearDown(stripHeight.dispose);
      Widget sized(ValueNotifier<double> height) =>
          ValueListenableBuilder<double>(
            valueListenable: height,
            builder: (_, value, _) => SizedBox(height: value),
          );
      double? padding;
      Rect? area;
      Widget frame(Set<ShellForm> barOver) => host(
        ShellFrame(
          sections: [
            AppSection(
              id: 'a',
              label: 'A',
              icon: Icons.circle_outlined,
              main: (_) => Builder(
                builder: (context) {
                  padding = MediaQuery.paddingOf(context).top;
                  return const SizedBox.expand();
                },
              ),
            ),
          ],
          layout: _layout(),
          topBar: sized(barHeight),
          topBarOver: barOver,
          strips: [sized(stripHeight)],
          over: Builder(
            builder: (context) {
              area = ShellFrame.areaOf(context);
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpWidget(frame(ShellForm.values.toSet()));
      await tester.pumpAndSettle();
      expect(padding, 56);
      barHeight.value = 90;
      stripHeight.value = 30;
      await tester.pumpAndSettle();
      expect(padding, 120, reason: 'the height of what lies over it');

      await tester.pumpWidget(frame(const {}));
      await tester.pumpAndSettle();
      expect(area!.top, 120);
      stripHeight.value = 0;
      await tester.pumpAndSettle();
      expect(area!.top, 90);
    });

    testWidgets(
      'notices of the main window show above the dock and the status bar',
      (tester) async {
        for (final width in <double>[1400.0, 390]) {
          setSize(tester, width);
          await tester.pumpWidget(
            host(
              ShellFrame(
                sections: _seven(),
                layout: _layout(),
                dock: _dock(),
                statusBar: _status(),
              ),
            ),
          );
          final notices = ShellNotices.of(
            tester.element(find.byKey(const ValueKey('a button'))),
          );
          notices.show('Saved');
          await tester.pump();
          final card = tester.getRect(
            find
                .ancestor(
                  of: find.text('Saved'),
                  matching: find.byType(Material),
                )
                .first,
          );
          expect(card.bottom, lessThanOrEqualTo(_rectOf(tester, 'dock').top));
          notices.dismiss();
        }
      },
    );

    testWidgets('the app\'s own queue is the one shown', (tester) async {
      setSize(tester, 1400);
      final notices = ShellNotices();
      addTearDown(notices.dispose);
      await tester.pumpWidget(
        host(
          ShellFrame(sections: _seven(), layout: _layout(), notices: notices),
        ),
      );
      expect(
        ShellNotices.of(tester.element(find.byKey(const ValueKey('a button')))),
        same(notices),
      );
      notices.show('Hello');
      await tester.pump();
      expect(find.text('Hello'), findsOneWidget);
    });

    testWidgets('strips lie full width under the bar', (tester) async {
      setSize(tester, 1400);
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: _seven(),
            layout: _layout(),
            topBar: _bar(),
            strips: const [
              SizedBox(
                key: ValueKey('strip'),
                height: 30,
                child: Text('Offline'),
              ),
            ],
          ),
        ),
      );
      final strip = tester.getRect(find.byKey(const ValueKey('strip')));
      expect(strip.width, 1400);
      expect(
        strip.top,
        tester.getRect(find.byKey(const ValueKey('bar'))).bottom,
      );
      expect(
        tester.getRect(find.byType(SectionRail)).top,
        greaterThanOrEqualTo(strip.bottom),
      );
    });

    for (final width in <double>[1400.0, 1000, 700, 390]) {
      testWidgets('safe areas are counted once at $width', (tester) async {
        setSize(tester, width);
        tester.view.padding = const FakeViewPadding(top: 40, bottom: 30);
        await tester.pumpWidget(
          host(
            ShellFrame(
              sections: _seven(),
              layout: _layout(),
              topBar: _bar(),
              statusBar: _status(),
            ),
          ),
        );
        final bar = tester.getRect(find.byKey(const ValueKey('bar')));
        expect(bar.top, 40);
        expect(
          MediaQuery.paddingOf(
            tester.element(find.byKey(const ValueKey('bar button'))),
          ).top,
          0,
        );
        final main = tester.element(find.byKey(const ValueKey('a button')));
        expect(MediaQuery.paddingOf(main).top, 0);
        expect(MediaQuery.paddingOf(main).bottom, 0);
        expect(_rectOf(tester, 'a').top, bar.bottom);
        final status = tester.getRect(find.byKey(const ValueKey('status')));
        final last = width == 390
            ? tester.getRect(
                find
                    .ancestor(
                      of: find.text('More'),
                      matching: find.byType(Material),
                    )
                    .first,
              )
            : status;
        expect(last.bottom, 800 - 30, reason: 'the last bar takes it');
        expect(status.bottom, lessThanOrEqualTo(800 - 30));

        await tester.pumpWidget(
          host(ShellFrame(sections: [section('a')], layout: _layout())),
        );
        final alone = tester.element(find.byKey(const ValueKey('a button')));
        expect(MediaQuery.paddingOf(alone).top, 40);
        expect(MediaQuery.paddingOf(alone).bottom, 30);
        expect(_rectOf(tester, 'a'), Offset.zero & Size(width, 800));
      });
    }

    testWidgets(
      'a top bar over the sections: they draw from the top with its height in their padding',
      (tester) async {
        setSize(tester, 390);
        tester.view.padding = const FakeViewPadding(top: 40, bottom: 30);
        await tester.pumpWidget(
          host(
            ShellFrame(
              sections: _seven(),
              layout: _layout(),
              topBar: _bar(),
              topBarOver: const {ShellForm.phone},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(_rectOf(tester, 'a').top, 0);
        final main = tester.element(find.byKey(const ValueKey('a button')));
        expect(MediaQuery.paddingOf(main).top, 40 + 56);
        expect(
          MediaQuery.paddingOf(main).bottom,
          0,
          reason: 'the phone bar has it',
        );
        expect(tester.getRect(find.byKey(const ValueKey('bar'))).top, 40);
        expect(
          find.byKey(const ValueKey('bar button')).hitTestable(),
          findsOneWidget,
          reason: 'the bar is on top',
        );

        setSize(tester, 1400);
        tester.view.padding = const FakeViewPadding(top: 40, bottom: 30);
        await tester.pumpAndSettle();
        expect(
          _rectOf(tester, 'a').top,
          40 + 56,
          reason: 'over on a phone only',
        );
      },
    );
  });

  group('the app owns the section', () {
    testWidgets('one that changes from outside takes the routes away too', (
      tester,
    ) async {
      setSize(tester, 1400);
      final address = ValueNotifier('a');
      addTearDown(address.dispose);
      final layout = _layout();
      await tester.pumpWidget(
        host(
          ValueListenableBuilder<String>(
            valueListenable: address,
            builder: (_, id, _) => ShellFrame(
              sections: _seven(),
              layout: layout,
              section: id,
              onSection: (id) => address.value = id,
            ),
          ),
        ),
      );
      Navigator.of(tester.element(find.byKey(const ValueKey('a button'))))
          .push(MaterialPageRoute<void>(builder: (_) => const Text('pushed')));
      await tester.pumpAndSettle();
      expect(find.text('pushed'), findsOneWidget);
      address.value = 'b';
      await tester.pumpAndSettle();
      expect(find.text('pushed'), findsNothing);
      expect(find.text('b 0'), findsOneWidget);
    });

    testWidgets(
      'the frame shows the one given, tells a choice, and neither reads nor writes it',
      (tester) async {
        setSize(tester, 1400);
        final store = CountingStore();
        final layout = _layout(store);
        final chosen = <String>[];
        Widget frame(String section) => host(
          ShellFrame(
            sections: threeSections(),
            layout: layout,
            section: section,
            onSection: chosen.add,
          ),
        );
        await tester.pumpWidget(frame('b'));
        expect(store.reads, 0, reason: 'the frame never loads');
        layout.select('c');
        await tester.pumpAndSettle();
        expect(find.text('b 0').hitTestable(), findsOneWidget);
        await tester.tap(find.byKey(SectionRail.entryKey('a')));
        await tester.pumpAndSettle();
        expect(chosen, ['a']);
        expect(find.text('b 0').hitTestable(), findsOneWidget);
        expect(layout.section, 'c', reason: 'not written');
        await tester.pumpWidget(frame('a'));
        expect(find.text('a 0').hitTestable(), findsOneWidget);
      },
    );

    testWidgets('an app that takes it from the address', (tester) async {
      setSize(tester, 1400);
      final address = ValueNotifier(Uri.parse('/c'));
      addTearDown(address.dispose);
      final layout = _layout();
      await tester.pumpWidget(
        host(
          ValueListenableBuilder<Uri>(
            valueListenable: address,
            builder: (context, uri, _) => ShellFrame(
              sections: threeSections(),
              layout: layout,
              section: uri.pathSegments.firstOrNull ?? 'a',
              onSection: (id) => address.value = Uri.parse('/$id'),
            ),
          ),
        ),
      );
      expect(find.text('c 0').hitTestable(), findsOneWidget);
      await tester.tap(find.byKey(SectionRail.entryKey('a')));
      await tester.pumpAndSettle();
      expect(address.value.path, '/a');
      expect(find.text('a 0').hitTestable(), findsOneWidget);
      await tester.drag(find.byType(ResizeDivider).first, const Offset(24, 0));
      await tester.pumpAndSettle();
      expect(layout.sideWidth('a'), 304, reason: 'the rest goes on by section');
      address.value = Uri.parse('/nowhere');
      await tester.pumpAndSettle();
      expect(
        find.text('a 0').hitTestable(),
        findsOneWidget,
        reason: 'an unknown section shows the first',
      );
      expect(layout.section, isNull);
    });

    testWidgets('a section without onSection is an assertion', (tester) async {
      expect(
        () =>
            ShellFrame(sections: const [], layout: ShellLayout(), section: 'a'),
        throwsAssertionError,
      );
    });

    testWidgets(
      'the frame never loads the layout and draws before it is read',
      (tester) async {
        setSize(tester, 1400);
        final store = CountingStore('{"section":"b"}');
        final layout = _layout(store);
        await tester.pumpWidget(
          host(ShellFrame(sections: threeSections(), layout: layout)),
        );
        expect(store.reads, 0);
        expect(find.text('a 0').hitTestable(), findsOneWidget);
        await layout.load();
        await tester.pump();
        expect(find.text('b 0').hitTestable(), findsOneWidget);
      },
    );
  });

  group('back', () {
    testWidgets('a drawer open when the window grows leaves back to the app', (
      tester,
    ) async {
      setSize(tester, 700);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const Text('home')),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) =>
              ShellFrame(sections: _seven(), layout: _layout(), topBar: _bar()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('bar button')));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      setSize(tester, 1400);
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
      await _pop(tester);
      expect(find.text('home'), findsOneWidget);
      expect(find.byType(ShellFrame), findsNothing);
    });

    testWidgets('a route in the frame may refuse to go', (tester) async {
      setSize(tester, 1400);
      await tester.pumpWidget(
        host(ShellFrame(sections: _seven(), layout: _layout())),
      );
      var asked = 0;
      Navigator.of(tester.element(find.byKey(const ValueKey('a button')))).push(
        MaterialPageRoute<void>(
          builder: (_) => PopScope<Object?>(
            canPop: false,
            onPopInvokedWithResult: (_, _) => asked++,
            child: const Text('not saved'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _pop(tester);
      expect(asked, 1);
      expect(find.text('not saved'), findsOneWidget);
    });

    testWidgets('closes the drawer before anything else', (tester) async {
      setSize(tester, 700);
      await tester.pumpWidget(
        host(ShellFrame(sections: _seven(), layout: _layout(), topBar: _bar())),
      );
      Navigator.of(tester.element(find.byKey(const ValueKey('a button'))))
          .push(MaterialPageRoute<void>(builder: (_) => const Text('pushed')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('bar button')));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      await _pop(tester);
      expect(find.byType(Drawer), findsNothing);
      expect(find.text('pushed'), findsOneWidget);
      await _pop(tester);
      expect(find.text('pushed'), findsNothing);
      expect(find.text('a 0'), findsOneWidget);
    });

    testWidgets(
      'closes a sheet and a full-screen panel before a route in the frame',
      (tester) async {
        for (final width in <double>[1000.0, 800]) {
          setSize(tester, width);
          final layout = _layout();
          await tester.pumpWidget(
            host(
              ShellFrame(
                sections: _seven(),
                layout: layout,
                right: _panel('right'),
              ),
            ),
          );
          Navigator.of(
            tester.element(find.byKey(const ValueKey('a button'))),
          ).push(MaterialPageRoute<void>(builder: (_) => const Text('pushed')));
          await tester.pumpAndSettle();
          layout.setPanelOpen(PanelSlot.right, true);
          await tester.pumpAndSettle();
          expect(find.text('Panel right'), findsOneWidget);
          await _pop(tester);
          expect(find.text('Panel right'), findsNothing, reason: 'at $width');
          expect(layout.panelOpen(PanelSlot.right), isFalse);
          expect(find.text('pushed'), findsOneWidget);
          await tester.pumpWidget(const SizedBox());
        }
      },
    );

    testWidgets('closes the More sheet', (tester) async {
      setSize(tester, 390);
      await tester.pumpWidget(
        host(ShellFrame(sections: _seven(), layout: _layout())),
      );
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      await _pop(tester);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('a 0'), findsOneWidget);
    });
  });

  group('keyboard, direction, text size and resizing', () {
    testWidgets('a shortcut bound above the frame works before any click', (
      tester,
    ) async {
      setSize(tester, 1400);
      var fired = 0;
      await tester.pumpWidget(
        host(
          CallbackShortcuts(
            bindings: {
              const SingleActivator(
                LogicalKeyboardKey.keyN,
                control: true,
              ): () =>
                  fired++,
            },
            child: ShellFrame(
              sections: _seven(),
              layout: _layout(),
              topBar: _bar(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(fired, 1);
    });

    Widget everything(ShellLayout layout, {Widget? over}) => ShellFrame(
      sections: threeSections(),
      layout: layout,
      topBar: _bar(),
      strips: const [SizedBox(height: 28, child: Text('A strip of news'))],
      railHead: const SizedBox(height: 48, child: Icon(Icons.apps)),
      railFoot: const SizedBox(height: 48, child: Icon(Icons.person)),
      right: _panel('right'),
      bottom: _panel('bottom'),
      dock: _dock(),
      statusBar: _status(),
      over: over,
    );

    testWidgets('Tab runs bar, rail, side, main, right, bottom, dock', (
      tester,
    ) async {
      setSize(tester, 1400, 900);
      final layout = _layout()
        ..setPanelOpen(PanelSlot.right, true)
        ..setPanelOpen(PanelSlot.bottom, true);
      await tester.pumpWidget(host(everything(layout)));
      await tester.pumpAndSettle();
      final marks = {
        'bar': find.byKey(const ValueKey('bar button')),
        'rail': find.byKey(SectionRail.entryKey('a')),
        'side': find.byKey(const ValueKey('side a 0')),
        'main': find.byKey(const ValueKey('a button')),
        'right': find.byKey(const ValueKey('right button')),
        'bottom': find.byKey(const ValueKey('bottom button')),
        'dock': find.byKey(const ValueKey('dock button')),
      };
      final order = <String>[];
      for (var i = 0; i < 80 && order.length < marks.length; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final focused = FocusManager.instance.primaryFocus?.context;
        if (focused == null) continue;
        for (final MapEntry(:key, :value) in marks.entries) {
          if (order.contains(key)) continue;
          final element = value.evaluate().firstOrNull;
          if (element == null) continue;
          var inside = false;
          focused.visitAncestorElements((ancestor) {
            if (ancestor == element) inside = true;
            return !inside;
          });
          if (focused == element || inside) order.add(key);
        }
      }
      expect(order, ['bar', 'rail', 'side', 'main', 'right', 'bottom', 'dock']);
    });

    testWidgets('right to left mirrors the frame', (tester) async {
      setSize(tester, 1400, 900);
      final layout = _layout()..setPanelOpen(PanelSlot.right, true);
      await tester.pumpWidget(
        host(everything(layout), direction: TextDirection.rtl),
      );
      await tester.pumpAndSettle();
      final rail = tester.getRect(find.byType(SectionRail));
      final main = _rectOf(tester, 'a');
      final right = _rectOf(tester, 'right');
      expect(rail.right, 1400);
      expect(main.right, lessThan(rail.left));
      expect(right.right, lessThan(main.left));
      expect(
        tester.getRect(find.byType(SidePane)).left,
        greaterThan(main.right - 1),
      );
    });

    for (final width in <double>[1400.0, 1000, 700, 390]) {
      testWidgets('twice the text size overflows nowhere at $width', (
        tester,
      ) async {
        setSize(tester, width);
        final layout = _layout()
          ..setPanelOpen(PanelSlot.right, true)
          ..setPanelOpen(PanelSlot.bottom, true);
        await tester.pumpWidget(host(everything(layout), textScale: 2));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        layout
          ..setPanelOpen(PanelSlot.right, false)
          ..setPanelOpen(PanelSlot.bottom, false);
        await tester.pumpAndSettle();
        if (width == 700 || width == 390) {
          await tester.tap(find.byKey(const ValueKey('bar button')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await _pop(tester);
        }
        if (width == 390) {
          await tester.pumpWidget(
            host(
              ShellFrame(sections: _seven(), layout: _layout(), dock: _dock()),
              textScale: 2,
            ),
          );
          await tester.tap(find.text('More'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      });
    }

    testWidgets('a window dragged from 1400 to 320 and back in steps of 40', (
      tester,
    ) async {
      setSize(tester, 1400, 900);
      final layout = _layout()
        ..setPanelOpen(PanelSlot.right, true)
        ..setPanelOpen(PanelSlot.bottom, true);
      await tester.pumpWidget(host(everything(layout)));
      await tester.pumpAndSettle();
      Map<String, Rect> rects() => {
        'rail': tester.getRect(find.byType(SectionRail)),
        'main': _rectOf(tester, 'a'),
        'right': _rectOf(tester, 'right'),
        'bottom': _rectOf(tester, 'bottom'),
        'dock': _rectOf(tester, 'dock'),
      };
      final start = rects();
      final dock = counter(tester, 'dock');
      for (var width = 1400.0; width >= 320; width -= 40) {
        setSize(tester, width, 900);
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'at $width');
      }
      for (var width = 320.0; width <= 1400; width += 40) {
        setSize(tester, width, 900);
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'at $width');
      }
      await tester.pumpAndSettle();
      expect(rects(), start);
      expect(counter(tester, 'dock'), same(dock));
      expect(layout.panelOpen(PanelSlot.right), isTrue);
    });

    testWidgets('over: a Positioned given itself is placed in the frame', (
      tester,
    ) async {
      setSize(tester, 1400, 900);
      await tester.pumpWidget(
        host(
          everything(
            _layout(),
            over: const Positioned(
              right: 20,
              bottom: 30,
              width: 100,
              height: 50,
              child: ColoredBox(key: ValueKey('placed'), color: Colors.purple),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.byKey(const ValueKey('placed'))),
        const Rect.fromLTWH(1280, 820, 100, 50),
      );
      await tester.tap(find.byKey(const ValueKey('a button')));
      await tester.pump();
      expect(counter(tester, 'a').count, 1, reason: 'through what is empty');
    });

    testWidgets(
      'over: drawn over the frame, under its sheets, taking only its own pointers, told the work area',
      (tester) async {
        setSize(tester, 1400, 900);
        Rect? area;
        var floaterTaps = 0;
        final layout = _layout();
        await tester.pumpWidget(
          host(
            everything(
              layout,
              over: Builder(
                builder: (context) {
                  area = ShellFrame.areaOf(context);
                  final at = area ?? Rect.zero;
                  return Stack(
                    children: [
                      Positioned(
                        left: at.right - 120,
                        top: at.top + 200,
                        child: GestureDetector(
                          onTap: () => floaterTaps++,
                          child: const SizedBox(
                            key: ValueKey('floater'),
                            width: 100,
                            height: 100,
                            child: ColoredBox(color: Colors.purple),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final rail = tester.getRect(find.byType(SectionRail));
        final strip = tester.getRect(find.text('A strip of news'));
        final dock = _rectOf(tester, 'dock');
        expect(area, isNotNull);
        expect(area!.left, greaterThanOrEqualTo(rail.right));
        expect(area!.top, greaterThanOrEqualTo(strip.bottom));
        expect(area!.bottom, lessThanOrEqualTo(dock.top));
        expect(area!.right, 1400);
        await tester.tap(find.byKey(const ValueKey('a button')));
        await tester.pump();
        expect(counter(tester, 'a').count, 1, reason: 'through the empty over');
        await tester.tap(find.byKey(const ValueKey('floater')));
        expect(floaterTaps, 1);

        setSize(tester, 1000, 900);
        layout.setPanelOpen(PanelSlot.right, true);
        await tester.pumpAndSettle();
        final floater = tester.getCenter(find.byKey(const ValueKey('floater')));
        await tester.tapAt(floater);
        await tester.pumpAndSettle();
        expect(floaterTaps, 1, reason: 'the sheet is over it');

        layout.setPanelOpen(PanelSlot.right, false);
        setSize(tester, 700, 900);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('floater')));
        expect(floaterTaps, 2);
        ShellFrame.of(tester.element(find.byKey(const ValueKey('floater'))))
            .openNavigation();
        await tester.pumpAndSettle();
        expect(find.byType(Drawer), findsOneWidget);
        await tester.tapAt(
          tester.getCenter(find.byKey(const ValueKey('floater'))),
        );
        await tester.pumpAndSettle();
        expect(floaterTaps, 2, reason: 'the drawer is over it');
      },
    );
  });

  testWidgets('a choice in the side pane closes the drawer it is in, and '
      'nothing where the pane is beside the main view', (tester) async {
    Widget frame() => host(
      ShellFrame(
        layout: _layout(),
        sections: [
          AppSection(
            id: 'a',
            label: 'Runs',
            icon: Icons.circle_outlined,
            main: (_) => const Counter('a'),
            side: (context) => TextButton(
              onPressed: () => ShellFrame.of(context).closeNavigation(),
              child: const Text('choose'),
            ),
          ),
          section('b'),
        ],
      ),
    );
    for (final width in [390.0, 700.0, 1400.0]) {
      setSize(tester, width);
      await tester.pumpWidget(frame());
      final control = ShellFrame.of(tester.element(find.byType(Counter).first));
      control.closeNavigation();
      if (control.hasNavigation) {
        expect(find.text('choose').hitTestable(), findsNothing);
        control.openNavigation();
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('choose'));
      await tester.pumpAndSettle();
      expect(
        find.text('choose').hitTestable(),
        width == 1400 ? findsOneWidget : findsNothing,
      );
      expect(find.byType(Counter).first.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('More on a phone has the count of what waits under it', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    setSize(tester, 390);
    final counts = [for (var i = 0; i < 4; i++) ValueNotifier(0)];
    addTearDown(() {
      for (final each in counts) {
        each.dispose();
      }
    });
    final layout = ShellLayout();
    addTearDown(layout.dispose);
    await tester.pumpWidget(
      host(
        ShellFrame(
          layout: layout,
          phoneBarCount: 2,
          sections: [
            section('a', badge: counts[0]),
            section('b'),
            section('c', badge: counts[1]),
            section('d', badge: counts[2]),
            section('e'),
            AppSection(
              id: 'unlisted',
              label: 'Unlisted',
              icon: Icons.circle_outlined,
              listed: false,
              badge: counts[3],
              main: (_) => const SizedBox(),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final bar = find.byKey(ShellFrame.phoneBarKey);
    Finder inBar(String text) =>
        find.descendant(of: bar, matching: find.text(text));
    String moreSays() => tester.getSemantics(inBar('More')).label;

    counts[0].value = 7;
    counts[3].value = 5;
    await tester.pump();
    expect(moreSays(), 'More', reason: 'neither is under More');
    counts[1].value = 2;
    await tester.pump();
    expect(moreSays(), 'More, 2 new');
    counts[2].value = 3;
    await tester.pump();
    expect(inBar('5'), findsOneWidget);
    expect(moreSays(), 'More, 5 new');
    counts[1].value = 0;
    counts[2].value = 0;
    await tester.pump();
    expect(moreSays(), 'More');
    handle.dispose();
  });

  testWidgets('a window that has no size yet builds no section, and then the '
      'right form at once', (tester) async {
    setSize(tester, 1, 1);
    final built = <double>[];
    final frame = host(
      ShellFrame(
        layout: _layout(),
        topBar: _bar(),
        statusBar: _status(),
        dock: _dock(),
        sections: [
          AppSection(
            id: 'a',
            label: 'A',
            icon: Icons.circle_outlined,
            main: (context) {
              built.add(MediaQuery.sizeOf(context).width);
              return const Counter('a');
            },
          ),
          section('b'),
        ],
      ),
    );
    await tester.pumpWidget(frame);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(built, isEmpty);

    setSize(tester, 1400);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(built.toSet(), {1400.0});
    counter(tester, 'a').count = 3;

    // A window that had a size keeps what it built.
    final kept = counter(tester, 'a');
    setSize(tester, 1400, 300);
    await tester.pumpAndSettle();
    expect(counter(tester, 'a'), same(kept));
    expect(kept.count, 3);
  });
}
