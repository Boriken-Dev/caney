// The frame's panels: placement by width unless the person pinned one, the layout controls, a part that takes the work area and gives
// it back to the pixel, the body kept between side, sheet and full screen, and a window opened in the click that, refused, leaves
// the panel where it was and says so, gives the room back, has its own notices and comes back as it was.
import 'package:caney/caney.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

ShellLayout _layout([LayoutStore? store]) {
  final layout = ShellLayout(store: store);
  addTearDown(layout.dispose);
  return layout;
}

ShellPanel _panel(String name, {double size = 360}) => ShellPanel(
  title: 'Panel $name',
  size: size,
  windowTitle: 'The $name window',
  windowSize: const Size(500, 600),
  body: (_) => Counter(name),
);

Widget _frame(ShellLayout layout) => ShellFrame(
  sections: threeSections(),
  layout: layout,
  right: _panel('right'),
  bottom: _panel('bottom', size: 200),
  dock: const SizedBox(height: 40, child: Text('dock')),
);

Rect _rectOf(WidgetTester tester, String name) => tester.getRect(
  find.byWidgetPredicate((w) => w is Counter && w.name == name),
);

Finder _barrier() => find.byWidgetPredicate(
  (w) => w is ModalBarrier && w.color != null && w.dismissible,
);

const _words = ShellWords();

/// The panel as the frame draws it: its header and body.
final _panelView = find.byWidgetPredicate(
  (w) => w.runtimeType.toString() == 'PanelView',
);

void main() {
  group('placement', () {
    testWidgets('a screen reader\'s increase makes either panel larger', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      setSize(tester, 1300, 900);
      final layout = _layout()
        ..setPanelOpen(PanelSlot.right, true)
        ..setPanelOpen(PanelSlot.bottom, true)
        ..setPanelSize(PanelSlot.bottom, 300);
      await tester.pumpWidget(host(_frame(layout)));
      await tester.pumpAndSettle();
      for (final (name, slot) in [
        ('right', PanelSlot.right),
        ('bottom', PanelSlot.bottom),
      ]) {
        final divider = find.semantics.byLabel(
          _words.resizePanel('Panel $name'),
        );
        final data = divider.evaluate().single.getSemanticsData();
        int pixels(String text) => int.parse(RegExp(r'\d+').stringMatch(text)!);
        expect(pixels(data.increasedValue), pixels(data.value) + 16);
        expect(pixels(data.decreasedValue), pixels(data.value) - 16);
        tester.semantics.performAction(divider, SemanticsAction.increase);
        await tester.pump();
        expect(layout.panelSize(slot), pixels(data.value) + 16);
      }
      handle.dispose();
    });

    testWidgets('a sheet in a sliver of a window throws nothing', (
      tester,
    ) async {
      setSize(tester, 40);
      final layout = _layout()
        ..setPanelOpen(PanelSlot.right, true)
        ..setPanelPlacement(PanelSlot.right, PanelPlacement.sheet);
      final overflow = FlutterError.onError;
      final thrown = <Object>[];
      FlutterError.onError = (details) {
        if (!'${details.exception}'.contains('overflowed')) {
          thrown.add(details.exception);
        }
      };
      await tester.pumpWidget(host(_frame(layout)));
      FlutterError.onError = overflow;
      expect(thrown, isEmpty);
    });

    for (final direction in TextDirection.values) {
      testWidgets(
        'at the start: between the rail and the section, ${direction.name}',
        (tester) async {
          setSize(tester, 1300);
          final layout = _layout()..setPanelOpen(PanelSlot.right, true);
          Widget frame({required bool atStart}) => host(
            ShellFrame(
              sections: threeSections(),
              layout: layout,
              right: ShellPanel(
                title: 'Chat',
                atStart: atStart,
                body: (_) => const Counter('chat'),
              ),
            ),
            direction: direction,
          );
          await tester.pumpWidget(frame(atStart: false));
          await tester.pumpAndSettle();
          final body = counter(tester, 'chat');
          final main = counter(tester, 'a');
          final mainWidth = _rectOf(tester, 'a').width;
          await tester.pumpWidget(frame(atStart: true));
          await tester.pumpAndSettle();
          expect(counter(tester, 'chat'), same(body));
          expect(counter(tester, 'a'), same(main));
          expect(_rectOf(tester, 'a').width, mainWidth);
          // From the start edge: the rail, the panel, the side pane, the main view.
          final centers = [
            tester.getCenter(find.byType(SectionRail)).dx,
            _rectOf(tester, 'chat').center.dx,
            tester.getCenter(find.byType(SidePane)).dx,
            _rectOf(tester, 'a').center.dx,
          ];
          final sorted = [...centers]..sort();
          expect(
            centers,
            direction == TextDirection.ltr ? sorted : sorted.reversed.toList(),
          );
          // A drag of its divider toward the end makes it wider.
          final width = _rectOf(tester, 'chat').width;
          await tester.drag(
            find.byWidgetPredicate(
              (w) =>
                  w is ResizeDivider && w.label == _words.resizePanel('Chat'),
            ),
            Offset(direction == TextDirection.ltr ? 80 : -80, 0),
          );
          await tester.pumpAndSettle();
          expect(_rectOf(tester, 'chat').width, greaterThan(width + 40));

          setSize(tester, 1000);
          await tester.pumpAndSettle();
          expect(_barrier(), findsOneWidget);
          final sheet = _rectOf(tester, 'chat');
          expect(
            direction == TextDirection.ltr ? sheet.left : 1000 - sheet.right,
            0,
          );
        },
      );
    }

    testWidgets('a notice lies above a bottom panel beside the main view', (
      tester,
    ) async {
      setSize(tester, 1300);
      final layout = _layout()
        ..setPanelOpen(PanelSlot.bottom, true)
        ..setPanelPlacement(PanelSlot.bottom, PanelPlacement.side);
      await tester.pumpWidget(host(_frame(layout)));
      ShellNotices.of(tester.element(find.byKey(const ValueKey('a button'))))
          .show('It failed', kind: NoticeKind.error);
      await tester.pumpAndSettle();
      Rect notice() => tester.getRect(find.byType(NoticeView));
      expect(
        notice().bottom,
        lessThanOrEqualTo(tester.getRect(_panelView).top),
      );
      layout.setPanelOpen(PanelSlot.bottom, false);
      await tester.pumpAndSettle();
      expect(find.text('It failed'), findsOneWidget);
      expect(notice().bottom, tester.getRect(find.text('dock')).top);
      expect(tester.takeException(), isNull);
    });

    testWidgets('by width: side at 1300, sheet at 1000, full screen at 800', (
      tester,
    ) async {
      for (final width in <double>[1300.0, 1000, 800]) {
        setSize(tester, width);
        final layout = _layout()..setPanelOpen(PanelSlot.right, true);
        await tester.pumpWidget(host(_frame(layout)));
        await tester.pumpAndSettle();
        final main = _rectOf(tester, 'a');
        final panel = tester.getRect(
          find.ancestor(of: find.text('Panel right'), matching: _panelView),
        );
        switch (width) {
          case 1300:
            expect(panel.left, greaterThan(main.right));
            expect(panel.width, 360);
            expect(_barrier(), findsNothing);
          case 1000:
            expect(panel.overlaps(main), isTrue, reason: 'over the main view');
            expect(panel.right, 1000);
            expect(panel.width, 360);
            expect(_barrier(), findsOneWidget);
          default:
            expect(panel, const Rect.fromLTWH(0, 0, 800, 800));
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the bottom panel lies under the main view', (tester) async {
      setSize(tester, 1300);
      final layout = _layout()..setPanelOpen(PanelSlot.bottom, true);
      await tester.pumpWidget(host(_frame(layout)));
      final main = _rectOf(tester, 'a');
      final bottom = _rectOf(tester, 'bottom');
      expect(bottom.top, greaterThan(main.bottom));
      expect(bottom.bottom, lessThanOrEqualTo(800 - 40));
    });

    testWidgets('a pinned placement goes over the width, and is remembered', (
      tester,
    ) async {
      setSize(tester, 1300);
      final store = MemoryLayoutStore();
      final layout = _layout(store)..setPanelOpen(PanelSlot.right, true);
      await tester.pumpWidget(host(_frame(layout)));
      await tester.tap(find.byTooltip(_words.panelPlace));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_words.panelPlacement(PanelPlacement.sheet)));
      await tester.pumpAndSettle();
      expect(layout.panelPlacement(PanelSlot.right), PanelPlacement.sheet);
      expect(_barrier(), findsOneWidget);
      await layout.flush();
      expect(store.kept, contains('sheet'));
      await tester.tap(find.byTooltip(_words.panelPlace));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_words.panelPlacement(null)));
      await tester.pumpAndSettle();
      expect(layout.panelPlacement(PanelSlot.right), isNull);
      expect(_barrier(), findsNothing);
    });

    testWidgets('the close control closes the panel', (tester) async {
      setSize(tester, 1300);
      final layout = _layout()..setPanelOpen(PanelSlot.right, true);
      await tester.pumpWidget(host(_frame(layout)));
      final handle = tester.ensureSemantics();
      expect(
        tester.getSemantics(find.byTooltip(_words.panelClose)),
        isSemantics(
          tooltip: _words.panelClose,
          isButton: true,
          hasTapAction: true,
          isFocusable: true,
          hasEnabledState: true,
          isEnabled: true,
        ),
      );
      handle.dispose();
      await tester.tap(find.byTooltip(_words.panelClose));
      await tester.pumpAndSettle();
      expect(layout.panelOpen(PanelSlot.right), isFalse);
      expect(find.text('Panel right'), findsNothing);
    });

    testWidgets(
      'the body keeps its state between side, sheet and full screen',
      (tester) async {
        setSize(tester, 1300);
        final layout = _layout()..setPanelOpen(PanelSlot.right, true);
        await tester.pumpWidget(host(_frame(layout)));
        await tester.tap(find.byKey(const ValueKey('right button')));
        await tester.pump();
        final state = counter(tester, 'right');
        for (final placement in [
          PanelPlacement.sheet,
          PanelPlacement.fullScreen,
          PanelPlacement.side,
          null,
        ]) {
          layout.setPanelPlacement(PanelSlot.right, placement);
          await tester.pumpAndSettle();
          expect(counter(tester, 'right'), same(state), reason: '$placement');
        }
        for (final width in <double>[1000.0, 800, 1300]) {
          setSize(tester, width);
          await tester.pumpAndSettle();
          expect(counter(tester, 'right'), same(state), reason: 'at $width');
        }
        expect(state.count, 1);
      },
    );

    testWidgets(
      'Tab stays in a sheet and in a full-screen panel, and what is under it is not drawn there',
      (tester) async {
        for (final width in <double>[1000.0, 800]) {
          setSize(tester, width);
          final layout = _layout();
          await tester.pumpWidget(host(_frame(layout)));
          layout.setPanelOpen(PanelSlot.right, true);
          await tester.pumpAndSettle();
          final panel = find.ancestor(
            of: find.text('Panel right'),
            matching: _panelView,
          );
          final outside = <String>[];
          for (var i = 0; i < 20; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
            final focused = FocusManager.instance.primaryFocus?.context;
            if (focused == null) continue;
            final inside = find
                .ancestor(
                  of: find.byElementPredicate((e) => e == focused),
                  matching: panel,
                )
                .evaluate()
                .isNotEmpty;
            if (!inside) outside.add('${FocusManager.instance.primaryFocus}');
          }
          expect(outside, isEmpty, reason: 'at $width');
          final main = counter(tester, 'a');
          expect(
            main.ticker.muted,
            width == 800,
            reason: 'under a full-screen panel, at $width',
          );
          await tester.pumpWidget(const SizedBox());
        }
      },
    );
  });

  group('PanelFocus', () {
    testWidgets('a sheet takes the work area and gives it back', (
      tester,
    ) async {
      setSize(tester, 1000);
      final layout = _layout()..setPanelOpen(PanelSlot.right, true);
      await tester.pumpWidget(host(_frame(layout)));
      await tester.pumpAndSettle();
      final body = counter(tester, 'right');
      expect(_barrier(), findsOneWidget);
      await tester.tap(find.byTooltip(_words.panelFocus));
      await tester.pumpAndSettle();
      expect(_barrier(), findsNothing);
      expect(find.byType(SectionRail), findsOneWidget);
      final rail = tester.getRect(find.byType(SectionRail));
      final taken = _rectOf(tester, 'right');
      expect(taken.left, closeTo(rail.right, 2));
      expect(taken.right, 1000);
      expect(taken.bottom, tester.getRect(find.text('dock')).top);
      expect(counter(tester, 'right'), same(body));
      await tester.tap(find.byTooltip(_words.panelRestore));
      await tester.pumpAndSettle();
      expect(_barrier(), findsOneWidget);
      expect(counter(tester, 'right'), same(body));
    });

    testWidgets('a panel that is not shown does not take it later', (
      tester,
    ) async {
      setSize(tester, 1300);
      final layout = _layout();
      await tester.pumpWidget(host(_frame(layout)));
      ShellFrame.of(tester.element(find.byKey(const ValueKey('a button'))))
          .setFocus(PanelFocus.right);
      layout.setPanelOpen(PanelSlot.right, true);
      await tester.pumpAndSettle();
      expect(find.byTooltip(_words.panelFocus), findsOneWidget);
    });

    testWidgets('a panel closed while it had the work area opens beside', (
      tester,
    ) async {
      setSize(tester, 1300);
      final layout = _layout()..setPanelOpen(PanelSlot.right, true);
      await tester.pumpWidget(host(_frame(layout)));
      await tester.tap(find.byTooltip(_words.panelFocus));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(_words.panelClose));
      await tester.pumpAndSettle();
      layout.setPanelOpen(PanelSlot.right, true);
      await tester.pumpAndSettle();
      expect(
        _rectOf(tester, 'a').right,
        lessThan(_rectOf(tester, 'right').left),
      );
      expect(find.byTooltip(_words.panelFocus), findsOneWidget);
    });

    testWidgets(
      'one part takes the work area and leaving gives back the sizes to the pixel; not remembered',
      (tester) async {
        setSize(tester, 1400, 900);
        final store = MemoryLayoutStore();
        final layout = _layout(store)
          ..setPanelOpen(PanelSlot.right, true)
          ..setPanelOpen(PanelSlot.bottom, true);
        await tester.pumpWidget(host(_frame(layout)));
        await tester.pumpAndSettle();
        final divider = find.byWidgetPredicate(
          (w) =>
              w is ResizeDivider &&
              w.label == _words.resizePanel('Panel right'),
        );
        await tester.drag(divider, const Offset(-37.5, 0));
        await tester.pumpAndSettle();
        Map<String, Rect> rects() => {
          'side': tester.getRect(find.byType(SidePane)),
          'main': _rectOf(tester, 'a'),
          'right': _rectOf(tester, 'right'),
          'bottom': _rectOf(tester, 'bottom'),
        };
        final before = rects();
        expect(before['right']!.width, isNot(360));

        final work = Rect.fromLTRB(
          before['side']!.left,
          before['side']!.top,
          before['right']!.right,
          before['bottom']!.bottom,
        );
        await tester.tap(
          find.descendant(
            of: find.ancestor(
              of: find.text('Panel right'),
              matching: _panelView,
            ),
            matching: find.byTooltip(_words.panelFocus),
          ),
        );
        await tester.pumpAndSettle();
        final frame = ShellFrame.of(tester.element(find.byType(SidePane)));
        expect(frame.focus, PanelFocus.right);
        final panel = tester.getRect(
          find.ancestor(of: find.text('Panel right'), matching: _panelView),
        );
        expect(panel, work);
        expect(
          find.byKey(const ValueKey('a button')).hitTestable(),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('bottom button')).hitTestable(),
          findsNothing,
        );
        final main = counter(tester, 'a');
        await tester.tap(find.byTooltip(_words.panelRestore));
        await tester.pumpAndSettle();
        expect(frame.focus, PanelFocus.none);
        expect(rects(), before);
        expect(counter(tester, 'a'), same(main));

        for (final part in [PanelFocus.main, PanelFocus.bottom]) {
          ShellFrame.of(tester.element(find.byType(SidePane))).setFocus(part);
          await tester.pumpAndSettle();
          final name = part == PanelFocus.main ? 'a' : 'bottom';
          final rect = part == PanelFocus.main
              ? _rectOf(tester, 'a')
              : tester.getRect(
                  find.ancestor(
                    of: find.text('Panel bottom'),
                    matching: _panelView,
                  ),
                );
          expect(rect, work, reason: name);
          ShellFrame.of(tester.element(find.byType(Counter).first))
              .setFocus(PanelFocus.none);
          await tester.pumpAndSettle();
          expect(rects(), before, reason: 'after $name');
        }
        await layout.flush();
        expect(store.kept, isNot(contains('focus')));
      },
    );
  });

  group('a notice while the frame has something over it', () {
    for (final (name, width, open) in [
      ('a sheet', 1000.0, true),
      ('a full-screen panel', 500.0, true),
      ('the drawer', 700.0, false),
    ]) {
      testWidgets(
        'is above $name, pressed there, and back in its place after',
        (tester) async {
          setSize(tester, width);
          final layout = _layout()..setPanelOpen(PanelSlot.right, open);
          await tester.pumpWidget(host(_frame(layout)));
          await tester.pumpAndSettle();
          final frame = ShellFrame.of(
            tester.element(find.byType(Counter).first),
          );
          if (!open) {
            frame.openNavigation();
            await tester.pumpAndSettle();
          }
          final notices = ShellNotices.of(
            tester.element(find.byType(Counter).first),
          );
          var pressed = 0;
          notices.show(
            'Something happened',
            duration: ShellNotices.stays,
            action: NoticeAction(label: 'Do it', onPressed: () => pressed++),
          );
          await tester.pumpAndSettle();
          expect(find.text('Do it').hitTestable(), findsOneWidget);
          await tester.tap(find.text('Do it'));
          await tester.pumpAndSettle();
          expect(pressed, 1);

          notices.show('Another', duration: ShellNotices.stays);
          await tester.pumpAndSettle();
          if (open) {
            frame.closePanel(PanelSlot.right);
          } else {
            tester
                .state<ScaffoldState>(find.byType(Scaffold).first)
                .closeDrawer();
          }
          await tester.pumpAndSettle();
          expect(find.text('Another').hitTestable(), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(ShellFrame),
              matching: find.text('Another'),
            ),
            findsOneWidget,
          );
        },
      );
    }
  });

  group('a window', () {
    testWidgets(
      'one that refuses: the panel stays where it was, and a notice says it each time',
      (tester) async {
        setSize(tester, 1000);
        final windows = FakeWindows(refusing: true);
        addTearDown(windows.dispose);
        final layout = _layout()..setPanelOpen(PanelSlot.right, true);
        await tester.pumpWidget(host(_frame(layout), windows: windows));
        await tester.pumpAndSettle();
        final before = _rectOf(tester, 'right');
        await tester.tap(find.byTooltip(_words.panelWindow));
        await tester.pumpAndSettle();
        expect(windows.asked, 1);
        expect(layout.panelPlacement(PanelSlot.right), isNull);
        expect(_barrier(), findsOneWidget, reason: 'the sheet it was');
        expect(_rectOf(tester, 'right'), before);
        final said = find.text(_words.windowRefused(WindowRefusal.blocked));
        expect(said, findsOneWidget);

        await tester.tap(find.text(_words.tryAgain));
        expect(windows.asked, 2, reason: 'asked in the click');
        await tester.pumpAndSettle();
        expect(said, findsOneWidget, reason: 'refused again, said again');

        windows.refusing = false;
        await tester.tap(find.text(_words.tryAgain));
        await tester.pumpAndSettle();
        expect(windows.windows, hasLength(1));
        expect(said, findsNothing);
        expect(layout.panelPlacement(PanelSlot.right), PanelPlacement.window);
      },
    );

    testWidgets(
      'one that refuses a closed panel: it opens as the width decides',
      (tester) async {
        setSize(tester, 1300);
        final windows = FakeWindows(refusing: true);
        addTearDown(windows.dispose);
        final layout = _layout();
        await tester.pumpWidget(host(_frame(layout), windows: windows));
        await tester.pumpAndSettle();
        ShellFrame.of(tester.element(find.byType(Counter).first))
            .openWindow(PanelSlot.right);
        await tester.pumpAndSettle();
        expect(layout.panelOpen(PanelSlot.right), isTrue);
        expect(layout.panelPlacement(PanelSlot.right), isNull);
        expect(
          _rectOf(tester, 'right').left,
          greaterThan(_rectOf(tester, 'a').right),
        );
      },
    );

    testWidgets(
      'one that no platform here has: said, with nothing to press again',
      (tester) async {
        setSize(tester, 1300);
        final windows = FakeWindows(
          refusing: true,
          why: WindowRefusal.unavailable,
        );
        addTearDown(windows.dispose);
        final layout = _layout()..setPanelOpen(PanelSlot.right, true);
        await tester.pumpWidget(host(_frame(layout), windows: windows));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(_words.panelWindow));
        await tester.pumpAndSettle();
        expect(
          find.text(_words.windowRefused(WindowRefusal.unavailable)),
          findsOneWidget,
        );
        expect(find.text(_words.tryAgain), findsNothing);
      },
    );

    testWidgets(
      'one that opens, in the click: the panel is drawn there, the room comes back, and it comes back as it was',
      (tester) async {
        setSize(tester, 1700, 800);
        final windows = FakeWindows();
        addTearDown(windows.dispose);
        final layout = _layout()..setPanelOpen(PanelSlot.right, true);
        await tester.pumpWidget(hostWithWindows(_frame(layout), windows, 1300));
        await tester.pumpAndSettle();
        final mainBefore = _rectOf(tester, 'a');
        final inFrame = counter(tester, 'right');
        await tester.tap(find.byTooltip(_words.panelWindow));
        expect(windows.asked, 1, reason: 'opened in the click, before a frame');
        await tester.pumpAndSettle();
        final window = windows.windows.single;
        expect(window.request.title, 'The right window');
        expect(window.request.size, const Size(500, 600));
        expect(layout.panelPlacement(PanelSlot.right), PanelPlacement.window);
        final inWindow = find.descendant(
          of: find.byKey(ValueKey('window ${window.id}')),
          matching: find.byType(Counter),
        );
        expect(inWindow, findsOneWidget);
        expect(
          tester.state(inWindow),
          same(inFrame),
          reason: 'the body goes out with its state',
        );
        expect(
          find.text('Panel right'),
          findsOneWidget,
          reason: 'the window only',
        );
        expect(
          _rectOf(tester, 'a').right,
          greaterThan(mainBefore.right + 300),
          reason: 'the room is given back',
        );

        final windowNotices = ShellNotices.of(tester.element(inWindow));
        final mainNotices = ShellNotices.of(
          tester.element(find.byKey(const ValueKey('a button'))),
        );
        expect(windowNotices, isNot(same(mainNotices)));
        windowNotices.show('In the window');
        await tester.pump();
        expect(
          find.descendant(
            of: find.byKey(ValueKey('window ${window.id}')),
            matching: find.text('In the window'),
          ),
          findsOneWidget,
        );

        window.close();
        await tester.pumpAndSettle();
        expect(layout.panelPlacement(PanelSlot.right), isNull);
        expect(layout.panelOpen(PanelSlot.right), isTrue);
        expect(counter(tester, 'right'), same(inFrame));
        expect(_rectOf(tester, 'a'), mainBefore);

        await tester.tap(find.byTooltip(_words.panelWindow));
        await tester.pumpAndSettle();
        final again = windows.windows.single;
        await tester.tap(
          find.descendant(
            of: find.byKey(ValueKey('window ${again.id}')),
            matching: find.byTooltip(_words.panelBack),
          ),
        );
        await tester.pumpAndSettle();
        expect(again.isClosed, isTrue);
        expect(layout.panelPlacement(PanelSlot.right), isNull);

        await tester.tap(find.byTooltip(_words.panelWindow));
        await tester.pumpAndSettle();
        final third = windows.windows.single;
        layout.setPanelOpen(PanelSlot.right, false);
        await tester.pumpAndSettle();
        expect(third.isClosed, isTrue, reason: 'closing the panel closes it');
        expect(find.text('Panel right'), findsNothing);
      },
    );

    testWidgets('the window follows the app\'s theme and panel', (
      tester,
    ) async {
      setSize(tester, 1700, 800);
      final windows = FakeWindows();
      addTearDown(windows.dispose);
      final layout = _layout()..setPanelOpen(PanelSlot.right, true);
      final dark = ValueNotifier(false);
      addTearDown(dark.dispose);
      await tester.pumpWidget(
        ValueListenableBuilder<bool>(
          valueListenable: dark,
          builder: (context, isDark, _) => hostWithWindows(
            ShellFrame(
              sections: threeSections(),
              layout: layout,
              right: ShellPanel(
                title: isDark ? 'Night' : 'Day',
                body: (_) => const Counter('right'),
              ),
            ),
            windows,
            1300,
            theme: ThemeData(
              colorSchemeSeed: Colors.indigo,
              brightness: isDark ? Brightness.dark : Brightness.light,
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip(_words.panelWindow));
      await tester.pumpAndSettle();
      final inWindow = find.descendant(
        of: find.byKey(ValueKey('window ${windows.windows.single.id}')),
        matching: find.byType(Counter),
      );
      expect(Theme.of(tester.element(inWindow)).brightness, Brightness.light);
      dark.value = true;
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(inWindow)).brightness, Brightness.dark);
      expect(find.text('Night'), findsOneWidget);
    });

    testWidgets('a panel remembered as a window opens none at start', (
      tester,
    ) async {
      setSize(tester, 1300);
      final windows = FakeWindows();
      addTearDown(windows.dispose);
      final store = MemoryLayoutStore()
        ..kept = '{"panels":{"right":{"open":true,"placement":"window"}}}';
      final layout = _layout(store);
      await layout.load();
      await tester.pumpWidget(host(_frame(layout), windows: windows));
      await tester.pumpAndSettle();
      expect(windows.asked, 0);
      expect(
        _rectOf(tester, 'right').left,
        greaterThan(_rectOf(tester, 'a').right),
      );
      expect(find.byTooltip(_words.panelWindow), findsOneWidget);
      expect(layout.panelPlacement(PanelSlot.right), PanelPlacement.window);
      setSize(tester, 1000);
      await tester.pumpAndSettle();
      expect(_barrier(), findsOneWidget, reason: 'as the width decides');
      expect(layout.panelPlacement(PanelSlot.right), PanelPlacement.window);
      await tester.tap(find.byTooltip(_words.panelPlace));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_words.panelPlacement(PanelPlacement.side)));
      await tester.pumpAndSettle();
      expect(layout.panelPlacement(PanelSlot.right), PanelPlacement.side);
    });

    testWidgets('a closed panel can be sent straight out to a window', (
      tester,
    ) async {
      setSize(tester, 1700, 800);
      final windows = FakeWindows();
      addTearDown(windows.dispose);
      final layout = _layout()
        ..setPanelPlacement(PanelSlot.right, PanelPlacement.sheet);
      await tester.pumpWidget(hostWithWindows(_frame(layout), windows, 1300));
      await tester.pumpAndSettle();
      ShellFrame.of(tester.element(find.byKey(const ValueKey('a button'))))
          .openWindow(PanelSlot.right);
      await tester.pumpAndSettle();
      expect(windows.windows, hasLength(1));
      expect(layout.panelOpen(PanelSlot.right), isTrue);
      expect(layout.panelPlacement(PanelSlot.right), PanelPlacement.window);
      windows.windows.single.close();
      await tester.pumpAndSettle();
      expect(layout.panelPlacement(PanelSlot.right), PanelPlacement.sheet);
    });

    testWidgets('a panel the app takes away closes its window', (tester) async {
      setSize(tester, 1700, 800);
      final windows = FakeWindows();
      addTearDown(windows.dispose);
      final layout = _layout()..setPanelOpen(PanelSlot.right, true);
      Widget frame({required bool panel}) => hostWithWindows(
        ShellFrame(
          sections: threeSections(),
          layout: layout,
          right: panel ? _panel('right') : null,
        ),
        windows,
        1300,
      );
      await tester.pumpWidget(frame(panel: true));
      await tester.tap(find.byTooltip(_words.panelWindow));
      await tester.pumpAndSettle();
      expect(windows.windows, hasLength(1));
      await tester.pumpWidget(frame(panel: false));
      await tester.pumpAndSettle();
      expect(windows.windows, isEmpty, reason: 'nothing is left to show in it');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a frame that goes closes its windows', (tester) async {
      setSize(tester, 1700, 800);
      final windows = FakeWindows();
      addTearDown(windows.dispose);
      final layout = _layout()..setPanelOpen(PanelSlot.right, true);
      await tester.pumpWidget(hostWithWindows(_frame(layout), windows, 1300));
      await tester.tap(find.byTooltip(_words.panelWindow));
      await tester.pumpAndSettle();
      await tester.pumpWidget(hostWithWindows(const SizedBox(), windows, 1300));
      await tester.pumpAndSettle();
      expect(windows.windows, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no AppWindows: no window control', (tester) async {
      setSize(tester, 1300);
      final layout = _layout()..setPanelOpen(PanelSlot.right, true);
      await tester.pumpWidget(host(_frame(layout)));
      expect(find.byTooltip(_words.panelWindow), findsNothing);
      expect(find.byTooltip(_words.panelPlace), findsOneWidget);
    });
  });
}
