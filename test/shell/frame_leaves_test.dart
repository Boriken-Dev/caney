// The frame goes (a person signs out) while a dialog or a panel's window it opened is still drawn, and both are built once more.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

/// Asks the frame all that a panel's buttons ask.
class _Asks extends StatelessWidget {
  const _Asks();

  @override
  Widget build(BuildContext context) {
    final frame = ShellFrame.of(context);
    return Text(
      'windows ${frame.canOpenWindows} ${frame.canOpenWindow(PanelSlot.right)}',
    );
  }
}

void main() {
  testWidgets('with a dialog over it', (tester) async {
    setSize(tester, 1300);
    final windows = FakeWindows();
    addTearDown(windows.dispose);
    final signedIn = ValueNotifier(true);
    addTearDown(signedIn.dispose);
    final layout = ShellLayout();
    addTearDown(layout.dispose);
    late BuildContext inside;
    Widget app() => hostWithWindows(
      ValueListenableBuilder(
        valueListenable: signedIn,
        builder: (_, there, _) => !there
            ? const Text('signed out')
            : ShellFrame(
                layout: layout,
                sections: [
                  AppSection(
                    id: 'a',
                    label: 'A',
                    icon: Icons.circle,
                    main: (context) {
                      inside = context;
                      return const Text('main');
                    },
                  ),
                ],
                right: ShellPanel(
                  title: 'Panel',
                  body: (_) => const Text('body'),
                ),
              ),
      ),
      windows,
      1300,
    );
    await tester.pumpWidget(app());
    // Deep in the dialog, since what is deeper is built later: after the frame has left.
    final themes = InheritedTheme.capture(
      from: inside,
      to: Navigator.of(inside, rootNavigator: true).context,
    );
    Widget deep(int levels, Widget child) =>
        levels == 0 ? child : Builder(builder: (_) => deep(levels - 1, child));
    unawaited(
      showDialog<void>(
        context: inside,
        builder: (_) => deep(200, themes.wrap(const _Asks())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('windows true true'), findsOneWidget);

    // Built in the frame's last turn, when it is out of the tree and not disposed yet.
    signedIn.value = false;
    layout.setPanelOpen(PanelSlot.right, true);
    tester.element(find.byType(_Asks)).markNeedsBuild();
    for (final element in find.byType(ListenableBuilder).evaluate()) {
      element.markNeedsBuild();
    }
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('signed out'), findsOneWidget);
  });

  testWidgets('with a panel out in a window', (tester) async {
    setSize(tester, 1700);
    final windows = FakeWindows();
    addTearDown(windows.dispose);
    final signedIn = ValueNotifier(true);
    addTearDown(signedIn.dispose);
    final layout = ShellLayout()..setPanelOpen(PanelSlot.right, true);
    addTearDown(layout.dispose);
    await tester.pumpWidget(
      hostWithWindows(
        ValueListenableBuilder(
          valueListenable: signedIn,
          builder: (_, there, _) => !there
              ? const Text('signed out')
              : ShellFrame(
                  layout: layout,
                  sections: threeSections(),
                  right: ShellPanel(title: 'Panel', body: (_) => const _Asks()),
                ),
        ),
        windows,
        1300,
      ),
    );
    await tester.pumpAndSettle();
    ShellFrame.of(tester.element(find.byType(_Asks)))
        .openWindow(PanelSlot.right);
    await tester.pumpAndSettle();
    expect(windows.windows, hasLength(1));

    signedIn.value = false;
    for (final element in tester.allElements.toList()) {
      if (element.widget.runtimeType.toString() == 'PanelWindow' ||
          element.widget is ListenableBuilder) {
        element.markNeedsBuild();
      }
    }
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
