// What an app's own panels ask of the frame: panels of a section, kept while closed and while another section is shown; placement
// apart from the rail's widths; the app's own bar; the frame reached from above it; the app's widgets around a panel's window; limits.
import 'package:caney/caney.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

const _words = ShellWords();

ShellLayout _layout([LayoutStore? store]) {
  final layout = ShellLayout(store: store);
  addTearDown(layout.dispose);
  return layout;
}

ShellPanel _panel(
  String name, {
  bool keep = true,
  double size = 360,
  double maxShare = 1,
}) => ShellPanel(
  title: 'Panel $name',
  size: size,
  keep: keep,
  maxShare: maxShare,
  body: (_) => Counter(name),
);

AppSection _section(
  String id, {
  bool keep = true,
  ShellPanel? right,
  ShellPanel? bottom,
}) => AppSection(
  id: id,
  label: 'Section $id',
  icon: Icons.circle_outlined,
  keep: keep,
  main: (_) => Counter(id),
  right: right,
  bottom: bottom,
);

Finder _counter(String name) =>
    find.byWidgetPredicate((w) => w is Counter && w.name == name);

/// The tooltip of the package's own that says [text].
Finder _tip(String text) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == text);

/// Says the language the app gives its widgets.
class _Tongue extends InheritedWidget {
  const _Tongue(this.name, {required super.child});

  final String name;

  static String of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Tongue>()?.name ?? 'none';

  @override
  bool updateShouldNotify(_Tongue old) => name != old.name;
}

void main() {
  group('kept', () {
    testWidgets('a closed panel keeps its state and size, out of sight', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      setSize(tester, 1300);
      final layout = _layout();
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: threeSections(),
            layout: layout,
            right: _panel('right'),
            bottom: _panel('bottom', size: 200),
          ),
        ),
      );
      expect(_counter('right'), findsNothing, reason: 'built when shown');
      layout
        ..setPanelOpen(PanelSlot.right, true)
        ..setPanelOpen(PanelSlot.bottom, true);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('right button')));
      await tester.pump();
      final right = counter(tester, 'right');
      final bottom = counter(tester, 'bottom');
      final size = right.size;
      expect(right.count, 1);
      layout
        ..setPanelOpen(PanelSlot.right, false)
        ..setPanelOpen(PanelSlot.bottom, false);
      await tester.pumpAndSettle();
      expect(right.mounted && bottom.mounted, isTrue);
      expect(right.ticker.muted && bottom.ticker.muted, isTrue);
      expect(right.size.width, size.width);
      expect(KeptAlive.shownOf(right.context), isFalse);
      expect(find.text('right 1').hitTestable(), findsNothing);
      expect(find.semantics.byLabel('right 1'), findsNothing);
      handle.dispose();
      expect(tester.getSize(_counter('a')).width, greaterThan(700));
      layout.setPanelOpen(PanelSlot.right, true);
      await tester.pumpAndSettle();
      expect(counter(tester, 'right'), same(right));
      expect(find.text('right 1').hitTestable(), findsOneWidget);
      expect(KeptAlive.shownOf(right.context), isTrue);
      expect(right.ticker.muted, isFalse);
    });

    testWidgets('one that is not kept is disposed when it closes', (
      tester,
    ) async {
      setSize(tester, 1300);
      final layout = _layout()..setPanelOpen(PanelSlot.right, true);
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: threeSections(),
            layout: layout,
            right: _panel('right', keep: false),
          ),
        ),
      );
      final right = counter(tester, 'right');
      layout.setPanelOpen(PanelSlot.right, false);
      await tester.pumpAndSettle();
      expect(right.mounted, isFalse);
    });
  });

  group('of a section', () {
    testWidgets(
      "each section shows its own, else the frame's, and all are kept",
      (tester) async {
        setSize(tester, 1300);
        final layout = _layout()..setPanelOpen(PanelSlot.right, true);
        await tester.pumpWidget(
          host(
            ShellFrame(
              sections: [
                _section('a', right: _panel('of a')),
                _section('b'),
                _section('c', right: _panel('of c')),
              ],
              layout: layout,
              right: _panel('shared'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Panel of a'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('of a button')));
        await tester.pump();
        final ofA = counter(tester, 'of a');
        layout.select('b');
        await tester.pumpAndSettle();
        expect(find.text('Panel shared'), findsOneWidget);
        expect(find.text('Panel of a'), findsNothing);
        expect(ofA.mounted, isTrue);
        expect(ofA.ticker.muted, isTrue);
        layout.select('c');
        await tester.pumpAndSettle();
        expect(find.text('Panel of c'), findsOneWidget);
        layout.select('a');
        await tester.pumpAndSettle();
        expect(counter(tester, 'of a'), same(ofA));
        expect(find.text('of a 1').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('goes with a section that is not kept', (tester) async {
      setSize(tester, 1300);
      final layout = _layout()..setPanelOpen(PanelSlot.right, true);
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: [
              _section('a', keep: false, right: _panel('of a')),
              _section('b'),
            ],
            layout: layout,
          ),
        ),
      );
      final ofA = counter(tester, 'of a');
      layout.select('b');
      await tester.pumpAndSettle();
      expect(ofA.mounted, isFalse);
    });

    testWidgets('out in a window it stays there while another is shown', (
      tester,
    ) async {
      setSize(tester, 1700, 800);
      final windows = FakeWindows();
      addTearDown(windows.dispose);
      final layout = _layout()..setPanelOpen(PanelSlot.right, true);
      await tester.pumpWidget(
        hostWithWindows(
          ShellFrame(
            sections: [
              _section('a', right: _panel('of a')),
              _section('b'),
              _section('c', right: _panel('of c')),
            ],
            layout: layout,
          ),
          windows,
          1300,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(_words.panelWindow));
      await tester.pumpAndSettle();
      final ofA = counter(tester, 'of a');
      for (final id in ['b', 'c', 'a', 'b']) {
        layout.select(id);
        await tester.pumpAndSettle();
        expect(windows.windows, hasLength(1), reason: 'at $id');
        expect(counter(tester, 'of a'), same(ofA));
        expect(
          _counter('of c').hitTestable(),
          id == 'c' ? findsOneWidget : findsNothing,
        );
      }
      windows.windows.single.close();
      await tester.pumpAndSettle();
      layout.select('a');
      await tester.pumpAndSettle();
      expect(find.text('of a 0').hitTestable(), findsOneWidget);
      expect(layout.panelPlacement(PanelSlot.right), isNull);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('two sections\' panels out in windows close one by one', (
    tester,
  ) async {
    setSize(tester, 2200, 800);
    final windows = FakeWindows();
    addTearDown(windows.dispose);
    final layout = _layout()
      ..setPanelOpen(PanelSlot.right, true)
      ..setPanelPlacement(PanelSlot.right, PanelPlacement.side);
    await tester.pumpWidget(
      hostWithWindows(
        ShellFrame(
          sections: [
            _section('a', right: _panel('of a')),
            _section('b', right: _panel('of b')),
          ],
          layout: layout,
        ),
        windows,
        1300,
      ),
    );
    for (final id in ['a', 'b']) {
      layout.select(id);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(_words.panelWindow));
      await tester.pumpAndSettle();
    }
    expect(windows.windows, hasLength(2));
    windows.windows.last.close();
    await tester.pumpAndSettle();
    expect(windows.windows, hasLength(1), reason: 'the other stays');
    expect(find.text('of b 0').hitTestable(), findsOneWidget);
    windows.windows.single.close();
    await tester.pumpAndSettle();
    expect(layout.panelPlacement(PanelSlot.right), PanelPlacement.side);
  });

  group('placement by width', () {
    test('is the breakpoints\' own when they say so', () {
      const apart = ShellBreakpoints(
        phone: 0,
        compact: 730,
        wide: double.infinity,
        panelBeside: 730,
      );
      expect(apart.placementFor(729), PanelPlacement.fullScreen);
      expect(apart.placementFor(730), PanelPlacement.side);
      expect(apart.formFor(5000), ShellForm.iconRail);
      const all = ShellBreakpoints(panelSheet: 500, panelBeside: 800);
      expect(all.placementFor(499), PanelPlacement.fullScreen);
      expect(all.placementFor(500), PanelPlacement.sheet);
      expect(all.placementFor(800), PanelPlacement.side);
      const plain = ShellBreakpoints();
      expect(plain.placementFor(899), PanelPlacement.fullScreen);
      expect(plain.placementFor(900), PanelPlacement.sheet);
      expect(plain.placementFor(1200), PanelPlacement.side);
      expect(all, isNot(plain));
    });

    testWidgets('icons alone with the panel beside at 800 and at 2000', (
      tester,
    ) async {
      for (final width in <double>[800, 2000]) {
        setSize(tester, width);
        final layout = _layout()..setPanelOpen(PanelSlot.right, true);
        await tester.pumpWidget(
          host(
            ShellFrame(
              key: UniqueKey(),
              sections: threeSections(),
              layout: layout,
              breakpoints: const ShellBreakpoints(
                phone: 0,
                compact: 730,
                wide: double.infinity,
                panelBeside: 730,
              ),
              right: _panel('right', size: 200),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(formOf(tester), ShellForm.iconRail);
        final frame = ShellFrame.of(tester.element(_counter('a')));
        expect(frame.placement(PanelSlot.right), PanelPlacement.side);
      }
    });
  });

  testWidgets(
    "the app's own bar takes the title's place, there and in a window",
    (tester) async {
      setSize(tester, 1700, 800);
      final windows = FakeWindows();
      addTearDown(windows.dispose);
      final layout = _layout()..setPanelOpen(PanelSlot.right, true);
      await tester.pumpWidget(
        hostWithWindows(
          ShellFrame(
            sections: threeSections(),
            layout: layout,
            right: ShellPanel(
              title: 'Board',
              body: (_) => const Counter('right'),
              header: (_, controls) => Row(
                children: [
                  const Expanded(child: Text('Tabs')),
                  controls,
                ],
              ),
            ),
          ),
          windows,
          1300,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tabs'), findsOneWidget);
      expect(find.text('Board'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Board',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip(_words.panelWindow));
      await tester.pumpAndSettle();
      expect(find.text('Tabs'), findsOneWidget);
      await tester.tap(find.byTooltip(_words.panelBack));
      await tester.pumpAndSettle();
      expect(windows.windows, isEmpty);
      expect(find.text('Tabs'), findsOneWidget);
    },
  );

  group('from above the frame', () {
    testWidgets(
      'a shortcut reaches it, and opening a panel ends a part alone',
      (tester) async {
        setSize(tester, 1300);
        final layout = _layout();
        final controller = ShellFrameController();
        expect(controller.frame, isNull);
        await tester.pumpWidget(
          host(
            CallbackShortcuts(
              bindings: {
                const SingleActivator(
                  LogicalKeyboardKey.keyM,
                  control: true,
                ): () =>
                    controller.frame!.setFocus(PanelFocus.main),
                const SingleActivator(
                  LogicalKeyboardKey.keyB,
                  control: true,
                ): () =>
                    layout.togglePanel(PanelSlot.right),
              },
              child: ShellFrame(
                controller: controller,
                sections: threeSections(),
                layout: layout,
                right: _panel('right'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> press(LogicalKeyboardKey key) async {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(key);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pumpAndSettle();
        }

        await press(LogicalKeyboardKey.keyM);
        expect(controller.frame!.focus, PanelFocus.main);
        expect(find.byType(SidePane).hitTestable(), findsNothing);
        await press(LogicalKeyboardKey.keyB);
        expect(controller.frame!.focus, PanelFocus.none);
        expect(find.text('right 0').hitTestable(), findsOneWidget);
        await tester.pumpWidget(host(const SizedBox()));
        expect(controller.frame, isNull);
      },
    );
  });

  testWidgets("the app's own widgets are around a panel's window", (
    tester,
  ) async {
    setSize(tester, 1700, 800);
    final windows = FakeWindows();
    addTearDown(windows.dispose);
    final layout = _layout()..setPanelOpen(PanelSlot.right, true);
    final tongue = ValueNotifier('es');
    addTearDown(tongue.dispose);
    await tester.pumpWidget(
      AppWindowsScope(
        windows: windows,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              SizedBox(
                width: 1300,
                child: MaterialApp(
                  home: ValueListenableBuilder<String>(
                    valueListenable: tongue,
                    builder: (_, name, _) => _Tongue(
                      name,
                      child: ShellFrame(
                        sections: threeSections(),
                        layout: layout,
                        wrapWindow: (context, child) =>
                            _Tongue(_Tongue.of(context), child: child),
                        right: ShellPanel(
                          title: 'Board',
                          body: (context) => Text('in ${_Tongue.of(context)}'),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: MaterialApp(home: Material(child: windows.draw())),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(_words.panelWindow));
    await tester.pumpAndSettle();
    expect(windows.windows, hasLength(1));
    expect(find.text('in es'), findsOneWidget);
    tongue.value = 'en';
    await tester.pumpAndSettle();
    expect(find.text('in en'), findsOneWidget);
  });

  group('limits', () {
    testWidgets('one section with a side pane shows it, with no rail', (
      tester,
    ) async {
      setSize(tester, 1300);
      await tester.pumpWidget(
        host(
          ShellFrame(sections: [section('a', side: true)], layout: _layout()),
        ),
      );
      expect(find.byType(SidePane), findsOneWidget);
      expect(find.byType(SectionRail), findsNothing);
    });

    testWidgets('a panel stays within its share of the frame', (tester) async {
      setSize(tester, 1300, 900);
      final layout = _layout()
        ..setPanelOpen(PanelSlot.right, true)
        ..setPanelOpen(PanelSlot.bottom, true)
        ..setPanelSize(PanelSlot.right, 5000)
        ..setPanelSize(PanelSlot.bottom, 5000);
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: [_section('a')],
            layout: layout,
            right: _panel('right', maxShare: .5),
            bottom: _panel('bottom', maxShare: .6),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(_counter('right')).width, 650);
      final view = find.ancestor(
        of: _counter('bottom'),
        matching: find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == 'PanelView',
        ),
      );
      expect(tester.getSize(view).height, 540);
    });

    testWidgets('a side pane stays within the section\'s own', (tester) async {
      setSize(tester, 1300);
      final layout = _layout();
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: [
              AppSection(
                id: 'a',
                label: 'A',
                icon: Icons.list,
                main: (_) => const Counter('a'),
                side: (_) => const Counter('side'),
                sideMin: 200,
                sideMax: 480,
              ),
            ],
            layout: layout,
          ),
        ),
      );
      layout.setSideWidth('a', 50);
      await tester.pumpAndSettle();
      expect(tester.getSize(_counter('side')).width, 200);
      layout.setSideWidth('a', 900);
      await tester.pumpAndSettle();
      expect(tester.getSize(_counter('side')).width, 480);
    });
  });

  testWidgets('drawerIcons: the icon rail beside a side pane of full height', (
    tester,
  ) async {
    setSize(tester, 700);
    final layout = _layout();
    await tester.pumpWidget(
      host(
        ShellFrame(
          sections: threeSections(),
          layout: layout,
          drawerIcons: true,
        ),
      ),
    );
    ShellFrame.of(tester.element(_counter('a'))).openNavigation();
    await tester.pumpAndSettle();
    final rail = tester.getRect(find.byType(SectionRail));
    final side = tester.getRect(find.byType(SidePane));
    expect(rail.width, 56);
    expect(side.left, rail.right + 1);
    expect(side.height, 800);
    expect(side.right, 360);
    // Section b has no side pane: the labelled rail alone.
    layout.select('b');
    await tester.pumpAndSettle();
    expect(find.text('Section c').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('reset puts the arrangement back and keeps the choices', () async {
    final store = MemoryLayoutStore();
    final layout = _layout(store);
    await layout.load();
    layout
      ..select('b')
      ..setItem('a', 'one')
      ..setScroll('a', 30)
      ..setSideWidth('a', 333, keep: true)
      ..setSideCollapsed('a', true)
      ..setPanelOpen(PanelSlot.right, true)
      ..setPanelSize(PanelSlot.right, 500)
      ..setPanelPlacement(PanelSlot.right, PanelPlacement.sheet)
      ..reset();
    await layout.flush();
    final again = _layout(store);
    await again.load();
    for (final each in [layout, again]) {
      expect(each.section, 'b');
      expect(each.item('a'), 'one');
      expect(each.scroll('a'), 30);
      expect(each.sideWidth('a'), isNull);
      expect(each.sideCollapsed('a'), isFalse);
      expect(each.panelOpen(PanelSlot.right), isFalse);
      expect(each.panelSize(PanelSlot.right), isNull);
      expect(each.panelPlacement(PanelSlot.right), isNull);
    }
    // One made before the text is read holds over it too.
    layout
      ..setSideWidth('a', 333, keep: true)
      ..setPanelOpen(PanelSlot.right, true);
    await layout.flush();
    final early = _layout(store)..reset();
    await early.flush();
    expect(early.item('a'), 'one');
    expect(early.sideWidth('a'), isNull);
    expect(early.panelOpen(PanelSlot.right), isFalse);
  });

  testWidgets(
    'the rail says the tooltip, and a row takes a widget for a title',
    (tester) async {
      setSize(tester, 1000);
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: [
              AppSection(
                id: 'a',
                label: 'Settings',
                tooltip: 'Shop settings',
                icon: Icons.settings,
                main: (_) => const Counter('a'),
                side: (_) => SidePane(
                  title: 'Side',
                  titlePadding: const EdgeInsets.all(30),
                  body: ListView(
                    children: [
                      SideRow(titleWidget: const Text('Drawn'), onTap: () {}),
                    ],
                  ),
                ),
              ),
              _section('b'),
            ],
            layout: _layout(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_tip('Shop settings'), findsOneWidget);
      expect(_tip('Section b'), findsOneWidget);
      expect(find.text('Drawn'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Side')).dy,
        tester.getTopLeft(find.byType(SidePane)).dy + 30,
      );
    },
  );
}
