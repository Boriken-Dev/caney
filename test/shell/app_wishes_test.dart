// What an app asks of notices, windows and the bottom panel: a notice's own time, and the frame's times in a panel's window; a notice
// seen over a page or a dialog that covers the frame; the app's widgets under the window's overlay; a bottom panel under the main view
// alone; and a divider's reset, which forgets the size.
import 'package:caney/caney.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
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

ShellNotices _notices({
  Map<NoticeKind, Duration?> durations = ShellNotices.defaultDurations,
}) {
  final notices = ShellNotices(durations: durations);
  addTearDown(notices.dispose);
  return notices;
}

ShellPanel _panel(String name, {bool underMain = false, double size = 200}) =>
    ShellPanel(
      title: 'Panel $name',
      size: size,
      underMain: underMain,
      body: (_) => Counter(name),
    );

Rect _rectOf(WidgetTester tester, String name) => tester.getRect(
  find.byWidgetPredicate((w) => w is Counter && w.name == name),
);

void main() {
  testWidgets(
    'a panel\'s bar with a picture, a title in its own typeface and the keys of its buttons',
    (tester) async {
      setSize(tester, 1700);
      final layout = ShellLayout()..setPanelOpen(PanelSlot.right, true);
      addTearDown(layout.dispose);
      final semantics = tester.ensureSemantics();
      double barHeight() => tester
          .getSize(
            find
                .ancestor(of: find.text('Ada'), matching: find.byType(Row))
                .first,
          )
          .height;
      Widget app({Widget? leading, TextStyle? style}) => host(
        ShellFrame(
          layout: layout,
          sections: threeSections(),
          right: ShellPanel(
            title: 'Ada',
            leading: leading,
            titleStyle: style,
            shortcuts: const {
              LayoutButton.close: 'Ctrl+J',
              LayoutButton.fill: 'Ctrl+M',
            },
            body: (_) => const Text('body'),
          ),
        ),
      );
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      final plain = barHeight();
      await tester.pumpWidget(
        app(
          leading: const SizedBox.square(
            dimension: 200,
            child: Text('portrait'),
          ),
          style: const TextStyle(fontFamily: 'Display'),
        ),
      );
      await tester.pumpAndSettle();
      expect(barHeight(), plain);
      expect(find.text('portrait').hitTestable(), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('portrait')), findsNothing);
      final title = tester.widget<Text>(find.text('Ada')).style!;
      expect(title.fontFamily, 'Display');
      expect(title.color, isNotNull);
      const words = ShellWords();
      expect(
        find.byTooltip(words.withKeys(words.panelClose, 'Ctrl+J')),
        findsOneWidget,
      );
      expect(
        find.byTooltip(words.withKeys(words.panelFocus, 'Ctrl+M')),
        findsOneWidget,
      );
      semantics.dispose();
    },
  );

  group('how long a notice stays', () {
    testWidgets('its own time wins over its kind', (tester) async {
      final notices = _notices();
      notices.show('short', duration: const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 1100));
      expect(notices.current, isNull);
      notices.show(
        'an error that goes',
        kind: NoticeKind.error,
        duration: const Duration(seconds: 2),
      );
      await tester.pump(const Duration(milliseconds: 1900));
      expect(notices.current, isNotNull);
      await tester.pump(const Duration(milliseconds: 200));
      expect(notices.current, isNull);
      notices.show('it stays', duration: ShellNotices.stays);
      await tester.pump(const Duration(minutes: 10));
      expect(notices.current?.text, 'it stays');
    });

    testWidgets('a panel\'s window keeps the frame\'s times', (tester) async {
      setSize(tester, 1700, 800);
      final windows = FakeWindows();
      addTearDown(windows.dispose);
      await tester.pumpWidget(
        hostWithWindows(
          ShellFrame(
            sections: threeSections(),
            layout: _layout()..setPanelOpen(PanelSlot.right, true),
            notices: _notices(
              durations: const {NoticeKind.info: Duration(seconds: 1)},
            ),
            right: _panel('right'),
          ),
          windows,
          1300,
        ),
      );
      await tester.pumpAndSettle();
      await panelToWindow(tester);
      await tester.pumpAndSettle();
      ShellNotices.of(
        tester.element(find.byKey(const ValueKey('right button'))),
      ).show('In the window');
      await tester.pump();
      expect(find.text('In the window'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1100));
      await tester.pump();
      expect(find.text('In the window'), findsNothing);
    });
  });

  group('a notice while the frame is covered', () {
    for (final dialog in [false, true]) {
      testWidgets(
        'is seen, pressed and read out over ${dialog ? 'a dialog' : 'a page'}',
        (tester) async {
          final handle = tester.ensureSemantics();
          setSize(tester, 1400);
          final notices = _notices();
          await tester.pumpWidget(
            host(
              ShellFrame(
                sections: threeSections(),
                layout: _layout(),
                notices: notices,
              ),
            ),
          );
          notices.show('before', duration: ShellNotices.stays);
          await tester.pumpAndSettle();
          final context = tester.element(find.byType(ShellFrame));
          final navigator = Navigator.of(context);
          if (dialog) {
            showDialog<void>(
              context: context,
              builder: (_) => const AlertDialog(title: Text('The dialog')),
            );
          } else {
            navigator.push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: Text('A page')),
              ),
            );
          }
          await tester.pumpAndSettle();
          expect(find.text('before').hitTestable(), findsOneWidget);
          expect(find.semantics.byLabel('before'), findsOneWidget);
          await tester.tap(
            find.byWidgetPredicate(
              (w) => w is IconButton && w.tooltip == _words.dismissNotice,
            ),
          );
          await tester.pumpAndSettle();
          var pressed = 0;
          notices.show(
            'over it',
            action: NoticeAction(label: 'Do', onPressed: () => pressed++),
          );
          await tester.pump();
          await tester.tap(find.text('Do'));
          await tester.pumpAndSettle();
          expect(pressed, 1);
          notices.show('after', duration: ShellNotices.stays);
          navigator.pop();
          await tester.pumpAndSettle();
          expect(find.text('after').hitTestable(), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(ShellFrame),
              matching: find.text('after'),
            ),
            findsOneWidget,
            reason: 'back in the frame',
          );
          expect(tester.takeException(), isNull);
          handle.dispose();
        },
      );
    }

    testWidgets('does not move when a menu opens, and is let go of', (
      tester,
    ) async {
      setSize(tester, 1400);
      final notices = _notices();
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: threeSections(),
            layout: _layout(),
            notices: notices,
            dock: const SizedBox(height: 90, child: Text('dock')),
            statusBar: const SizedBox(height: 30, child: Text('status')),
          ),
        ),
      );
      notices.show('here');
      await tester.pumpAndSettle();
      final at = tester.getRect(find.text('here'));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: at.center);
      await mouse.moveTo(at.center + const Offset(1, 0));
      await tester.pumpAndSettle();
      expect(notices.held, isTrue);
      final context = tester.element(find.byType(ShellFrame));
      showMenu<void>(
        context: context,
        position: const RelativeRect.fromLTRB(300, 60, 300, 60),
        items: const [PopupMenuItem(child: Text('an entry'))],
      );
      await tester.pumpAndSettle();
      expect(find.text('an entry'), findsOneWidget);
      expect(tester.getRect(find.text('here')), at);
      expect(notices.held, isTrue, reason: 'the pointer is still on it');
      await mouse.moveTo(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(notices.held, isFalse);
      Navigator.of(context).pop();
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('here')), at);
      await tester.pump(const Duration(seconds: 6));
      expect(notices.current, isNull);
    });

    testWidgets('goes with a frame that goes while covered', (tester) async {
      setSize(tester, 1400);
      final notices = _notices();
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: ShellFrame(
            sections: threeSections(),
            layout: _layout(),
            notices: notices,
          ),
        ),
      );
      notices.show('one', duration: ShellNotices.stays);
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('A page')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('one'), findsOneWidget);
      navigator.currentState!.pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Signed out')),
        ),
        (_) => false,
      );
      await tester.pumpAndSettle();
      expect(find.text('one'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the app\'s widgets in a panel\'s window have its overlay', (
    tester,
  ) async {
    setSize(tester, 1700, 800);
    final windows = FakeWindows();
    addTearDown(windows.dispose);
    OverlayState? found;
    await tester.pumpWidget(
      hostWithWindows(
        ShellFrame(
          sections: threeSections(),
          layout: _layout()..setPanelOpen(PanelSlot.right, true),
          right: _panel('right'),
          wrapWindow: (_, child) => Builder(
            builder: (context) {
              found = Overlay.maybeOf(context);
              return child;
            },
          ),
        ),
        windows,
        1300,
      ),
    );
    await tester.pumpAndSettle();
    await panelToWindow(tester);
    await tester.pumpAndSettle();
    final window = find.byKey(ValueKey('window ${windows.windows.single.id}'));
    expect(
      find.descendant(of: window, matching: find.byWidget(found!.widget)),
      findsOneWidget,
    );
  });

  group('a bottom panel', () {
    for (final under in [false, true]) {
      testWidgets('lies under ${under ? 'the main view alone' : 'all'}', (
        tester,
      ) async {
        setSize(tester, 1400);
        final layout = _layout()
          ..setPanelOpen(PanelSlot.bottom, true)
          ..setPanelOpen(PanelSlot.right, true);
        await tester.pumpWidget(
          host(
            ShellFrame(
              sections: threeSections(),
              layout: layout,
              notices: _notices()..show('hello', duration: ShellNotices.stays),
              right: _panel('right', size: 300),
              bottom: _panel('bottom', underMain: under),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final side = tester.getRect(find.byType(SidePane));
        final main = _rectOf(tester, 'a');
        final bottom = _rectOf(tester, 'bottom');
        final right = _rectOf(tester, 'right');
        expect(side.bottom, under ? 800 : lessThan(bottom.top));
        expect(bottom.left, under ? main.left : side.left);
        expect(bottom.right, main.right);
        expect(right.bottom, 800);
        expect(tester.getRect(find.text('hello')).bottom, lessThan(bottom.top));
        // The state survives a change of placement and of the part that fills the work area.
        final state = counter(tester, 'bottom');
        layout.setPanelPlacement(PanelSlot.bottom, PanelPlacement.sheet);
        await tester.pumpAndSettle();
        layout.setPanelPlacement(PanelSlot.bottom, null);
        await tester.pumpAndSettle();
        ShellFrame.of(state.context).setFocus(PanelFocus.bottom);
        await tester.pumpAndSettle();
        ShellFrame.of(state.context).setFocus(PanelFocus.none);
        await tester.pumpAndSettle();
        expect(counter(tester, 'bottom'), same(state));
        expect(_rectOf(tester, 'bottom'), bottom);
        expect(find.text('hello'), findsOneWidget);
      });
    }
  });

  testWidgets('Home on a divider forgets the size, in the store too', (
    tester,
  ) async {
    setSize(tester, 1400);
    final store = CountingStore();
    final layout = _layout(store)..setPanelOpen(PanelSlot.right, true);
    await tester.pumpWidget(
      host(
        ShellFrame(
          sections: threeSections(),
          layout: layout,
          right: _panel('right', size: 300),
        ),
      ),
    );
    Future<void> press(Key divider, LogicalKeyboardKey key) async {
      tester
          .widget<Focus>(
            find
                .descendant(
                  of: find.byKey(divider),
                  matching: find.byType(Focus),
                )
                .first,
          )
          .focusNode!
          .requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    final panel = ShellFrame.panelDividerKey(PanelSlot.right);
    await press(ShellFrame.sideDividerKey, LogicalKeyboardKey.arrowRight);
    await press(panel, LogicalKeyboardKey.arrowLeft);
    expect(layout.sideWidth('a'), 296);
    expect(layout.panelSize(PanelSlot.right), 316);
    expect(store.kept, contains('296'));
    await press(ShellFrame.sideDividerKey, LogicalKeyboardKey.home);
    await press(panel, LogicalKeyboardKey.home);
    expect(layout.sideWidth('a'), isNull);
    expect(layout.panelSize(PanelSlot.right), isNull);
    expect(store.kept, isNot(contains('296')));
    expect(store.kept, isNot(contains('316')));
    expect(tester.getSize(find.byType(SidePane)).width, 280);
    expect(_rectOf(tester, 'right').width, 300);
  });
}
