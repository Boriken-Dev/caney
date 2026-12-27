// The system's Back with a menu open: it closes the menu and does nothing else, wherever the menu is, and the app tells the
// system that it takes Back only while there is something for it to close.
import 'dart:async';

import 'package:caney/shell.dart';
import 'package:caney/terminal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

ShellMenuItems _items() =>
    () => [
      ShellMenuItem(label: 'Stop', onPressed: () {}),
      ShellMenuItem(label: 'Rename', onPressed: () {}),
    ];

Widget _tool() =>
    ToolMenu(icon: Icons.more_horiz, tooltip: 'More', items: _items());

Finder get _entry => find.text('Stop');

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

Future<void> _openTool(WidgetTester tester, [String tooltip = 'More']) async {
  await tester.tap(find.byTooltip(tooltip));
  await tester.pumpAndSettle();
}

Future<void> _rightPress(WidgetTester tester, Finder at) async {
  await tester.tap(
    at,
    buttons: kSecondaryButton,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
}

/// What the app asks of the system: to leave it, and whether it takes Back.
class _System {
  _System(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') left++;
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
          takesBack = call.arguments as bool;
          told++;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    // The framework says nothing to the system before the app has been shown.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  int left = 0;
  int told = 0;
  bool takesBack = false;
}

/// An app whose second page holds [child].
Future<void> _onAPage(WidgetTester tester, Widget child) async {
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigator,
      home: const Scaffold(body: Text('home')),
    ),
  );
  navigator.currentState!.push(
    MaterialPageRoute<void>(builder: (_) => Scaffold(body: child)),
  );
  await tester.pumpAndSettle();
}

/// One of each piece of caney that opens a menu, how its menu is opened, and what is in it.
final _pieces =
    <String, (Widget Function(), Future<void> Function(WidgetTester), Finder)>{
      'a ToolMenu': (() => Center(child: _tool()), _openTool, _entry),
      'a MenuArea': (
        () => MenuArea(
          items: _items(),
          child: const Center(child: Text('host')),
        ),
        (tester) => _rightPress(tester, find.text('host')),
        _entry,
      ),
      'a SegmentedChoice with too little room': (
        () => Center(
          child: SizedBox(
            width: 120,
            child: SegmentedChoice<int>(
              label: 'Show',
              options: const [
                SegmentOption(value: 1, label: 'Everything'),
                SegmentOption(value: 2, label: 'What failed'),
              ],
              selected: 1,
              onChanged: (_) {},
            ),
          ),
        ),
        (tester) async {
          await tester.tap(find.text('Everything'));
          await tester.pumpAndSettle();
        },
        find.text('What failed'),
      ),
      'a tab': (
        () => Align(
          alignment: Alignment.topCenter,
          child: TabStrip(
            label: 'Hosts',
            tabs: const [ShellTab(id: 'a', label: 'Alpha')],
            selected: 'a',
            onSelect: (_) {},
            menu: (_) => _items()(),
          ),
        ),
        (tester) => _rightPress(tester, find.text('Alpha')),
        _entry,
      ),
      'the tabs that do not fit': (
        () => Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 260,
            child: TabStrip(
              label: 'Hosts',
              tabs: [
                for (var i = 0; i < 12; i++)
                  ShellTab(id: '$i', label: 'Host number $i'),
              ],
              selected: '0',
              onSelect: (_) {},
            ),
          ),
        ),
        (tester) async {
          await tester.tap(find.byIcon(Icons.expand_more));
          await tester.pumpAndSettle();
        },
        find.widgetWithText(TextButton, 'Host number 11'),
      ),
      'a row of a table': (
        () => ItemTable<int>(
          rows: const [1],
          rowId: (row) => '$row',
          rowName: (row) => 'Row $row',
          onOpen: (_) {},
          menu: (_) => _items()(),
          columns: [
            ItemColumn(
              id: 'name',
              label: 'Name',
              cell: (_, row) => const Text('host'),
            ),
          ],
        ),
        (tester) => _rightPress(tester, find.text('host')),
        _entry,
      ),
      'a row of a tree': (
        () => ItemTree<int>(
          roots: const [1],
          children: (_) => const [],
          itemId: (item) => '$item',
          name: (_) => 'host',
          menu: (_) => _items()(),
        ),
        (tester) => _rightPress(tester, find.text('host')),
        _entry,
      ),
      'a terminal': (
        () {
          final screen = TerminalScreen(onInput: (_) {});
          addTearDown(screen.dispose);
          return TerminalScreenView(screen, menu: _items());
        },
        (tester) => _rightPress(tester, find.byType(TerminalScreenView)),
        _entry,
      ),
    };

void main() {
  for (final MapEntry(key: name, value: (piece, open, inside))
      in _pieces.entries) {
    testWidgets('Back closes the menu of $name, and the next one the page', (
      tester,
    ) async {
      final system = _System(tester);
      await _onAPage(tester, piece());
      await open(tester);
      expect(inside, findsOneWidget);

      await _back(tester);
      expect(inside, findsNothing);
      expect(find.byType(Scaffold), findsOneWidget);
      expect(find.text('home'), findsNothing);
      expect(system.left, 0);

      await _back(tester);
      expect(find.text('home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the app takes Back only while a menu is open', (tester) async {
    final system = _System(tester);
    final there = ValueNotifier(true);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: there,
            builder: (context, shown, _) =>
                shown ? Center(child: _tool()) : const SizedBox(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(system.takesBack, isFalse);

    await _openTool(tester);
    expect(system.takesBack, isTrue);
    await _back(tester);
    expect(_entry, findsNothing);
    expect(system.takesBack, isFalse);
    expect(system.left, 0);

    // Closed by Escape, and gone with what opened it.
    await _openTool(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(system.takesBack, isFalse);
    await _openTool(tester);
    expect(system.takesBack, isTrue);
    there.value = false;
    await tester.pumpAndSettle();
    expect(system.takesBack, isFalse);
    await _back(tester);
    expect(system.left, 1);
    // A browser is told nothing of who takes Back: the history is its own.
  }, skip: kIsWeb);

  testWidgets('a menu tells the history of a browser\'s page nothing', (
    tester,
  ) async {
    final told = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.navigation,
      (call) async {
        told.add(call.method);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.navigation,
        null,
      ),
    );
    await _onAPage(tester, Center(child: _tool()));
    told.clear();

    await _openTool(tester);
    await _back(tester);
    await _openTool(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_entry, findsNothing);
    expect(told, isEmpty);
  });

  group('the focus goes where Escape puts it', () {
    for (final name in [
      'a ToolMenu',
      'a MenuArea',
      'a SegmentedChoice with too little room',
    ]) {
      testWidgets(name, (tester) async {
        final (piece, open, inside) = _pieces[name]!;
        final field = FocusNode(debugLabel: 'field');
        addTearDown(field.dispose);
        await _onAPage(
          tester,
          Column(
            children: [
              TextField(focusNode: field),
              Expanded(child: piece()),
            ],
          ),
        );
        Future<FocusNode?> after(Future<void> Function() close) async {
          field.requestFocus();
          await tester.pumpAndSettle();
          await open(tester);
          expect(inside, findsOneWidget);
          await close();
          expect(inside, findsNothing);
          return FocusManager.instance.primaryFocus;
        }

        final escaped = await after(() async {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        });
        expect(await after(() => _back(tester)), escaped);
      });
    }

    testWidgets('to the button that the keyboard opened it from', (
      tester,
    ) async {
      await _onAPage(tester, Center(child: _tool()));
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
  });

  testWidgets('a menu opened from an entry of another closes first', (
    tester,
  ) async {
    await _onAPage(
      tester,
      Center(
        child: ToolMenu(
          icon: Icons.add,
          tooltip: 'Outer',
          items: () => [
            ShellMenuItem(
              label: 'Outer entry',
              onPressed: () {},
              trailing: _tool(),
            ),
          ],
        ),
      ),
    );
    await _openTool(tester, 'Outer');
    await _openTool(tester);
    expect(_entry, findsOneWidget);

    await _back(tester);
    expect(_entry, findsNothing);
    expect(find.text('Outer entry'), findsOneWidget);
    await _back(tester);
    expect(find.text('Outer entry'), findsNothing);
    expect(find.text('home'), findsNothing);
    await _back(tester);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('an entry that pops the page does', (tester) async {
    await _onAPage(
      tester,
      Center(
        child: Builder(
          builder: (context) => ToolMenu(
            icon: Icons.more_horiz,
            tooltip: 'More',
            items: () => [
              ShellMenuItem(
                label: 'Leave',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
      ),
    );
    await _openTool(tester);
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('rows with a closed menu tell the system no more than plain '
      'anchors, as they scroll', (tester) async {
    final system = _System(tester);
    Future<int> scrolled(Widget Function(Widget row) wrap) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      final before = system.told;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView.builder(
              itemExtent: 40,
              itemCount: 200,
              itemBuilder: (_, row) => wrap(Text('row $row')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.fling(find.byType(ListView), const Offset(0, -600), 3000);
      await tester.pumpAndSettle();
      expect(find.text('row 0'), findsNothing);
      return system.told - before;
    }

    final plain = await scrolled(
      (row) => MenuAnchor(
        menuChildren: const [],
        builder: (_, _, child) => child!,
        child: row,
      ),
    );
    final ours = await scrolled((row) => MenuArea(items: _items(), child: row));
    expect(ours, lessThanOrEqualTo(plain));
    // A browser is told nothing of who takes Back.
  }, skip: kIsWeb);

  testWidgets('a menu moved to another route while open takes Back there', (
    tester,
  ) async {
    final menu = GlobalKey();
    final moved = ValueNotifier(false);
    final navigator = GlobalKey<NavigatorState>();
    Widget page(bool second) => Scaffold(
      body: ValueListenableBuilder(
        valueListenable: moved,
        builder: (context, there, _) => there == second
            ? Center(
                child: ToolMenu(
                  key: menu,
                  icon: Icons.more_horiz,
                  tooltip: 'More',
                  items: _items(),
                ),
              )
            : Text(second ? 'second' : 'first'),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: page(false)),
    );
    await _openTool(tester);
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => page(true)),
    );
    await tester.pumpAndSettle();
    moved.value = true;
    await tester.pumpAndSettle();
    expect(_entry, findsOneWidget);

    await _back(tester);
    expect(_entry, findsNothing);
    expect(find.byTooltip('More'), findsOneWidget);
    await _back(tester);
    expect(find.byTooltip('More'), findsNothing);
  });

  testWidgets('the app\'s own maybePop closes an open menu first, and pop '
      'leaves', (tester) async {
    await _onAPage(tester, Center(child: _tool()));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    await _openTool(tester);
    unawaited(navigator.maybePop());
    await tester.pumpAndSettle();
    expect(_entry, findsNothing);
    expect(find.text('home'), findsNothing);

    await _openTool(tester);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });

  group('in a frame', () {
    ShellLayout layout() {
      final layout = ShellLayout();
      addTearDown(layout.dispose);
      return layout;
    }

    AppSection with_(Widget Function(BuildContext) main) => AppSection(
      id: 'a',
      label: 'Section a',
      icon: Icons.circle_outlined,
      main: main,
    );

    testWidgets('a menu of a section, and of a page pushed in it', (
      tester,
    ) async {
      final system = _System(tester);
      setSize(tester, 1000);
      late BuildContext inside;
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: [
              with_(
                (_) => Builder(
                  builder: (context) {
                    inside = context;
                    return Center(child: _tool());
                  },
                ),
              ),
              section('b'),
            ],
            layout: layout(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _openTool(tester);
      await _back(tester);
      expect(_entry, findsNothing);
      expect(system.left, 0);
      expect(system.takesBack, isFalse);

      Navigator.of(inside).push(
        MaterialPageRoute<void>(
          builder: (_) => Material(
            child: Column(children: [const Text('pushed'), _tool()]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _openTool(tester);
      await _back(tester);
      expect(_entry, findsNothing);
      expect(find.text('pushed'), findsOneWidget);
      await _back(tester);
      expect(find.text('pushed'), findsNothing);
      expect(system.left, 0);
      await _back(tester);
      expect(system.left, 1);
    });

    testWidgets('the menu of a panel over the page', (tester) async {
      final system = _System(tester);
      setSize(tester, 400);
      final kept = layout()..setPanelOpen(PanelSlot.right, false);
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: [section('a'), section('b')],
            layout: kept,
            right: ShellPanel(
              title: 'Details',
              menu: _items(),
              body: (_) => const Counter('panel'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      kept.setPanelOpen(PanelSlot.right, true);
      await tester.pumpAndSettle();
      await openPanelMenu(tester);
      expect(_entry, findsOneWidget);

      await _back(tester);
      expect(_entry, findsNothing);
      expect(kept.panelOpen(PanelSlot.right), isTrue);
      await _back(tester);
      expect(kept.panelOpen(PanelSlot.right), isFalse);
      expect(system.left, 0);
    });

    testWidgets('a menu of the side pane in the drawer', (tester) async {
      setSize(tester, 700);
      final controller = ShellFrameController();
      await tester.pumpWidget(
        host(
          ShellFrame(
            controller: controller,
            sections: [
              AppSection(
                id: 'a',
                label: 'Section a',
                icon: Icons.circle_outlined,
                main: (_) => const Counter('a'),
                side: (_) => Material(child: Center(child: _tool())),
              ),
              section('b'),
            ],
            layout: layout(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      controller.frame!.openNavigation();
      await tester.pumpAndSettle();
      await _openTool(tester);

      await _back(tester);
      expect(_entry, findsNothing);
      expect(find.byTooltip('More'), findsOneWidget);
      await _back(tester);
      expect(find.byTooltip('More'), findsNothing);
    });

    testWidgets('a menu of the bar while a section has a page to return from', (
      tester,
    ) async {
      setSize(tester, 1000);
      late BuildContext inside;
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: [
              with_(
                (_) => Builder(
                  builder: (context) {
                    inside = context;
                    return const Counter('a');
                  },
                ),
              ),
              section('b'),
            ],
            layout: layout(),
            topBar: Material(child: _tool()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Navigator.of(inside).push(
        MaterialPageRoute<void>(
          builder: (_) => const Material(child: Text('pushed')),
        ),
      );
      await tester.pumpAndSettle();
      await _openTool(tester);

      await _back(tester);
      expect(_entry, findsNothing);
      expect(find.text('pushed'), findsOneWidget);
      await _back(tester);
      expect(find.text('pushed'), findsNothing);
    });
  });

  testWidgets('a menu in a dialog of caney', (tester) async {
    late BuildContext page;
    await _onAPage(
      tester,
      Builder(
        builder: (context) {
          page = context;
          return const Text('page');
        },
      ),
    );
    unawaited(
      showShellDialog<void>(page, builder: (_) => Center(child: _tool())),
    );
    await tester.pumpAndSettle();
    await _openTool(tester);

    await _back(tester);
    expect(_entry, findsNothing);
    expect(find.byTooltip('More'), findsOneWidget);
    await _back(tester);
    expect(find.byTooltip('More'), findsNothing);
    expect(find.text('page'), findsOneWidget);
  });

  testWidgets('a menu in the detail of a ListDetail shown as a page', (
    tester,
  ) async {
    setSize(tester, 400);
    var closed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListDetail(
            label: 'Resize',
            detailLabel: 'Run',
            onClose: () => closed++,
            list: const Text('list'),
            detail: Center(child: _tool()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openTool(tester);

    await _back(tester);
    expect(_entry, findsNothing);
    expect(closed, 0);
    await _back(tester);
    expect(closed, 1);
  });

  testWidgets('a menu above the app\'s navigator, on no route', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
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
    await _openTool(tester);
    expect(_entry, findsOneWidget);

    // It is on no route, so Back is not its to take: the page goes, as it did.
    await _back(tester);
    expect(find.text('home'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
