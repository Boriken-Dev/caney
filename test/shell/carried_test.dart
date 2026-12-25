// What the frame and the words give the widgets below them reaches what the app's navigator draws too: dialogs, sheets, menus, the palette, the
// phone's More, and a panel's window.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

class _Words extends ShellWords {
  const _Words();

  @override
  String get paletteLabel => 'Órdenes';

  @override
  String get menuEmpty => 'Nada';
}

/// Says the section the frame shows, and follows it.
class _Says extends StatelessWidget {
  const _Says();

  @override
  Widget build(BuildContext context) {
    final frame = ShellFrame.of(context);
    return TextButton(
      onPressed: () => frame.select('b'),
      child: Text('at ${frame.section}'),
    );
  }
}

void main() {
  testWidgets('the words and the notices, under the app\'s navigator', (
    tester,
  ) async {
    late BuildContext inside;
    final notices = ShellNotices();
    addTearDown(notices.dispose);
    await tester.pumpWidget(
      host(
        ShellWordsScope(
          words: const _Words(),
          child: ShellNoticesScope(
            notices: notices,
            child: Scaffold(
              body: Column(
                children: [
                  Builder(
                    builder: (context) {
                      inside = context;
                      return const Text('page');
                    },
                  ),
                  ToolMenu(
                    icon: Icons.add,
                    tooltip: 'New',
                    items: () => const [],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    unawaited(showCommandPalette(inside, items: const []));
    await tester.pumpAndSettle();
    final palette = tester.element(find.byType(CommandPalette));
    expect(ShellWords.of(palette), isA<_Words>());
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    unawaited(
      showShellDialog<void>(
        inside,
        builder: (_) => const ShellDialog(title: 'One', body: Text('body')),
      ),
    );
    await tester.pumpAndSettle();
    final body = tester.element(find.text('body'));
    expect(ShellWords.of(body), isA<_Words>());
    expect(ShellNotices.of(body), notices);
    Navigator.of(body).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New'));
    await tester.pumpAndSettle();
    expect(find.text('Nada'), findsOneWidget);
  });

  testWidgets(
    'the frame, in the phone\'s More and in a dialog, and they follow '
    'it',
    (tester) async {
      setSize(tester, 400);
      late BuildContext inside;
      final layout = ShellLayout();
      await tester.pumpWidget(
        host(
          ShellFrame(
            layout: layout,
            phoneBarCount: 1,
            railFoot: const _Says(),
            sections: [
              for (final id in ['a', 'b', 'c'])
                AppSection(
                  id: id,
                  label: id.toUpperCase(),
                  icon: Icons.circle,
                  main: (context) {
                    if (id == 'a') inside = context;
                    return Text('main $id');
                  },
                ),
            ],
          ),
        ),
      );
      await tester.tap(find.text(const ShellWords().more));
      await tester.pumpAndSettle();
      expect(find.text('at a'), findsOneWidget);
      layout.select('c');
      await tester.pumpAndSettle();
      expect(find.text('at c'), findsOneWidget);
      await tester.tap(find.text('at c'));
      await tester.pumpAndSettle();
      expect(layout.section, 'b');
      expect(find.text('at b'), findsOneWidget);
      Navigator.of(tester.element(find.text('at b'))).pop();
      layout.select('a');
      await tester.pumpAndSettle();

      unawaited(
        showDialog<void>(context: inside, builder: (_) => const _Says()),
      );
      await tester.pumpAndSettle();
      expect(find.text('at a'), findsOneWidget);
      layout.select('b');
      await tester.pumpAndSettle();
      expect(find.text('at b'), findsOneWidget);
    },
  );

  testWidgets('the frame, in a panel\'s window, which has its own notices', (
    tester,
  ) async {
    setSize(tester, 1700);
    final windows = FakeWindows();
    addTearDown(windows.dispose);
    final layout = ShellLayout()..setPanelOpen(PanelSlot.right, true);
    late ShellNotices there;
    final app = ShellNotices();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      hostWithWindows(
        ShellNoticesScope(
          notices: app,
          child: ShellFrame(
            layout: layout,
            sections: threeSections(),
            right: ShellPanel(
              title: 'Panel',
              body: (context) {
                there = ShellNotices.of(context);
                return const _Says();
              },
            ),
          ),
        ),
        windows,
        1300,
      ),
    );
    await tester.pumpAndSettle();
    final inFrame = there;
    await panelToWindow(tester);
    await tester.pumpAndSettle();
    expect(windows.windows, hasLength(1));
    expect(find.text('at a'), findsOneWidget);
    expect(there, isNot(inFrame));
    expect(there, isNot(app));
    await tester.tap(find.text('at a'));
    await tester.pumpAndSettle();
    expect(find.text('at b'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
