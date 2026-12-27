// The system's Back with a menu open in an app started by `WindowsHost.run`: the menu is asked before anything of the app, so
// nothing else is told of the Back, wherever the app's navigators and its `PopScope`s are.
import 'dart:async';

import 'package:caney/shell.dart';
import 'package:caney/src/shell/open_menus.dart';
import 'package:caney/windows.dart' show WindowsHost;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

Widget _menu(String tooltip, String entry) => ToolMenu(
  icon: Icons.more_horiz,
  tooltip: tooltip,
  items: () => [ShellMenuItem(label: entry, onPressed: () {})],
);

Widget _tool() => _menu('More', 'Stop');

Finder get _entry => find.text('Stop');

Future<void> _start(WidgetTester tester, Widget app) async {
  WindowsHost.run(app);
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, [String tooltip = 'More']) async {
  await tester.tap(find.byTooltip(tooltip));
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

/// How often the app asked to be left.
int Function() _leaving(WidgetTester tester) {
  var left = 0;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'SystemNavigator.pop') left++;
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return () => left;
}

void main() {
  tearDown(unwatchMenuBack);

  testWidgets('a PopScope of the app\'s is not told of a Back that closes a '
      'menu', (tester) async {
    var asked = 0;
    await _start(
      tester,
      MaterialApp(
        home: PopScope<Object?>(
          canPop: false,
          onPopInvokedWithResult: (_, _) => asked++,
          child: Scaffold(body: Center(child: _tool())),
        ),
      ),
    );
    await _open(tester);

    await _back(tester);
    expect(_entry, findsNothing);
    expect(asked, 0);
    await _back(tester);
    expect(asked, 1);
  });

  testWidgets('a menu in a Navigator of the app\'s that passes no Back on', (
    tester,
  ) async {
    final left = _leaving(tester);
    await _start(
      tester,
      MaterialApp(
        home: Navigator(
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (_) => Scaffold(body: Center(child: _tool())),
          ),
        ),
      ),
    );
    await _open(tester);

    await _back(tester);
    expect(_entry, findsNothing);
    expect(left(), 0);
    await _back(tester);
    expect(left(), 1);
  });

  testWidgets('of menus on two routes the one opened last closes first', (
    tester,
  ) async {
    final row = FocusNode(debugLabel: 'row');
    addTearDown(row.dispose);
    final layout = ShellLayout();
    addTearDown(layout.dispose);
    setSize(tester, 1000);
    await _start(
      tester,
      host(
        ShellFrame(
          layout: layout,
          topBar: Material(child: _menu('Bar', 'Quit')),
          sections: [
            AppSection(
              id: 'a',
              label: 'Section a',
              icon: Icons.circle_outlined,
              main: (_) => MenuArea(
                items: () => [ShellMenuItem(label: 'Stop', onPressed: () {})],
                child: Focus(focusNode: row, child: const Text('row')),
              ),
            ),
            section('b'),
          ],
        ),
      ),
    );
    await _open(tester, 'Bar');
    row.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.text('Quit'), findsOneWidget);
    expect(_entry, findsOneWidget);

    await _back(tester);
    expect(_entry, findsNothing);
    expect(find.text('Quit'), findsOneWidget);
    await _back(tester);
    expect(find.text('Quit'), findsNothing);
  });

  testWidgets('a menu below a dialog waits for the dialog', (tester) async {
    late BuildContext page;
    await _start(
      tester,
      MaterialApp(
        home: Builder(
          builder: (context) {
            page = context;
            return Scaffold(body: Center(child: _tool()));
          },
        ),
      ),
    );
    await _open(tester);
    unawaited(
      showDialog<void>(context: page, builder: (_) => const Text('asked')),
    );
    await tester.pumpAndSettle();

    await _back(tester);
    expect(find.text('asked'), findsNothing);
    expect(_entry, findsOneWidget);
    await _back(tester);
    expect(_entry, findsNothing);
  });

  testWidgets('a menu above the app\'s navigator, with a page to return from', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await _start(
      tester,
      MaterialApp(
        navigatorKey: navigator,
        builder: (context, child) => Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (_) => Material(
                child: Column(
                  children: [
                    _tool(),
                    Expanded(child: child!),
                  ],
                ),
              ),
            ),
          ],
        ),
        home: const Text('home'),
      ),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Text('page')),
    );
    await tester.pumpAndSettle();
    await _open(tester);

    await _back(tester);
    expect(_entry, findsNothing);
    expect(find.text('page'), findsOneWidget);
    await _back(tester);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('the focus goes back to the button the keyboard opened it from', (
    tester,
  ) async {
    await _start(
      tester,
      MaterialApp(
        home: Scaffold(body: Center(child: _tool())),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final button = FocusManager.instance.primaryFocus;
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, isNot(button));

    await _back(tester);
    expect(_entry, findsNothing);
    expect(FocusManager.instance.primaryFocus, button);
  });

  testWidgets('started twice, the menus are asked once', (tester) async {
    const app = MaterialApp(home: Scaffold());
    await _start(tester, app);
    await _start(tester, app);
    expect(tester.binding.removeObserver(menuBack), isTrue);
    expect(tester.binding.removeObserver(menuBack), isFalse);
  });
}
