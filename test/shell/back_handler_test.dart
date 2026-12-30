import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// What an app shows: an address, and a view of it the address knows nothing of.
final class _Screen extends ChangeNotifier {
  Uri at = Uri(path: '/');
  bool detail = false;
  bool guarded = false;
  final backs = <String>[];

  void go(String address) {
    at = Uri.parse(address);
    notifyListeners();
  }

  void open(bool to) {
    detail = to;
    notifyListeners();
  }

  void guard(bool to) {
    guarded = to;
    notifyListeners();
  }
}

void main() {
  late TestPageAddress history;
  late _Screen screen;
  late ScreenAddress address;
  late BuildContext context;

  Widget home(BuildContext _) => ListenableBuilder(
    listenable: screen,
    builder: (built, _) {
      final channel = screen.at.path.startsWith('/channel/');
      return PopScope(
        canPop: !screen.guarded,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && screen.guarded) screen.backs.add('asked');
        },
        child: BackHandler(
          onBack: channel
              ? () {
                  screen.backs.add('list');
                  screen.go('/');
                }
              : null,
          child: BackHandler(
            onBack: screen.detail
                ? () {
                    screen.backs.add('detail');
                    screen.open(false);
                  }
                : null,
            child: Builder(
              builder: (inner) {
                context = inner;
                return EscapeLeaves(
                  child: Scaffold(
                    body: Focus(
                      autofocus: true,
                      child: Text('at ${screen.at} ${screen.detail}'),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
    },
  );

  Future<void> start(WidgetTester tester, {String route = '/'}) async {
    history = TestPageAddress(route);
    screen = _Screen()..at = Uri.parse(route);
    address = ScreenAddress(
      information: addressRouteInformationProvider(history),
      follows: true,
      changes: screen,
      shown: () => screen.at,
      show: (uri) => screen.go('$uri'),
      home: home,
    );
    final made = address;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      made.dispose();
    });
    await tester.pumpWidget(MaterialApp.router(routerConfig: address.config));
    await tester.pumpAndSettle();
  }

  Future<void> go(WidgetTester tester, String to) async {
    screen.go(to);
    await tester.pumpAndSettle();
  }

  Future<void> browserBack(WidgetTester tester, [int steps = 1]) async {
    history.personBack(steps);
    await tester.pumpAndSettle();
  }

  Future<void> systemBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  group('a BackHandler', () {
    Future<void> watched(WidgetTester tester) async {
      await start(tester);
      await go(tester, '/channel/1');
      await go(tester, '/channel/2');
      expect(history.routes, ['/', '/channel/1', '>/channel/2']);
    }

    testWidgets("lets the browser's Back go to the entry under", (
      tester,
    ) async {
      await watched(tester);
      await browserBack(tester);
      expect('${screen.at}', '/channel/1');
      expect(history.routes, ['/', '>/channel/1', '/channel/2']);
      expect(screen.backs, isEmpty);
    });

    testWidgets('takes popRoute, the system Back, Escape and a remote', (
      tester,
    ) async {
      final presses = <String, Future<void> Function()>{
        'popRoute': () => address.popRoute(),
        'system': () => tester.binding.handlePopRoute(),
        'escape': () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
        // A key as a browser names it: Android's own is the system's, above.
        'remote': () => tester.sendKeyEvent(
          LogicalKeyboardKey.browserBack,
          platform: 'web',
          physicalKey: PhysicalKeyboardKey.browserBack,
        ),
      };
      for (final MapEntry(key: name, value: press) in presses.entries) {
        await watched(tester);
        await press();
        await tester.pumpAndSettle();
        expect(screen.backs, ['list'], reason: name);
        expect('${screen.at}', '/', reason: name);
        expect(history.routes, [
          '>/',
          '/channel/1',
          '/channel/2',
        ], reason: name);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('tells the system while it takes Back, on the first page too', (
      tester,
    ) async {
      final told = <bool>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
          told.add(call.arguments as bool);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await start(tester);
      await go(tester, '/channel/1');
      expect(told.lastOrNull, true);
      await systemBack(tester);
      expect(told.last, false);
      // A browser is told nothing of it.
    }, skip: kIsWeb);

    testWidgets('inside another goes first, one a press', (tester) async {
      await watched(tester);
      screen.open(true);
      await tester.pumpAndSettle();
      await systemBack(tester);
      expect(screen.backs, ['detail']);
      await systemBack(tester);
      expect(screen.backs, ['detail', 'list']);
    });

    testWidgets('waits for a PopScope that holds', (tester) async {
      await watched(tester);
      screen.guard(true);
      await tester.pumpAndSettle();
      await systemBack(tester);
      expect(screen.backs, ['asked']);
      await browserBack(tester);
      expect(screen.backs, ['asked', 'asked']);
      expect(history.routes, ['/', '/channel/1', '>/channel/2']);
    });

    testWidgets('lets an open drawer close first', (tester) async {
      var stepped = 0;
      final scaffold = GlobalKey<ScaffoldState>();
      await tester.pumpWidget(
        MaterialApp(
          home: BackHandler(
            onBack: () => stepped++,
            child: Scaffold(key: scaffold, drawer: const Drawer()),
          ),
        ),
      );
      scaffold.currentState!.openDrawer();
      await tester.pumpAndSettle();
      await systemBack(tester);
      expect(scaffold.currentState!.isDrawerOpen, isFalse);
      expect(stepped, 0);
      await systemBack(tester);
      expect(stepped, 1);
    });

    testWidgets('leaves Navigator.pop to close what it is on', (tester) async {
      await start(tester);
      var stepped = 0;
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => BackHandler(
            onBack: () => stepped++,
            child: const Scaffold(body: Text('over')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(stepped, 1);
      expect(find.text('over'), findsOneWidget);
      Navigator.of(tester.element(find.text('over'))).pop();
      await tester.pumpAndSettle();
      expect(stepped, 1);
      expect(find.text('over'), findsNothing);
    });

    testWidgets('where it is not in front takes nothing', (tester) async {
      var stepped = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: KeptAlive(
            shown: true,
            child: KeptAlive(
              shown: false,
              child: BackHandler(
                onBack: () => stepped++,
                child: const Text('away'),
              ),
            ),
          ),
        ),
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(stepped, 0);
    });

    // Its address says nothing of it, as with a detail the app keeps to itself.
    testWidgets("whose step the address knows nothing of is what the browser's "
        'Back undoes', (tester) async {
      await start(tester);
      await go(tester, '/list');
      screen.open(true);
      await tester.pumpAndSettle();
      await browserBack(tester);
      expect(screen.backs, ['detail']);
      expect(history.routes, ['/', '>/list']);
      await browserBack(tester);
      expect('${screen.at}', '/');
      expect(history.routes, ['>/', '/list']);
    });
  });
}
