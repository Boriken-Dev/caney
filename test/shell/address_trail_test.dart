import 'dart:async';

import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Where a history is all that can go wrong: what lies under an entry is only what is known.
void main() {
  late TestPageAddress history;

  /// A history with another document under the app's first entry.
  TestPageAddress outside({bool navigation = false, String route = '/'}) =>
      TestPageAddress('/elsewhere')
        ..entries.add((route, null))
        ..at = 1
        ..foreign = 1
        ..navigation = navigation;

  group('a screen', () {
    late ValueNotifier<String?> screen;
    late ScreenAddress address;
    late List<String> asked;

    /// The address [screen] has; null while not known.
    Uri? shown() => switch (screen.value) {
      null => null,
      final at => Uri.parse(at),
    };

    Future<void> start(
      WidgetTester tester, {
      TestPageAddress? over,
      bool slow = false,
      bool leaves = false,
      // What a channel's Back waits for before it goes to the list.
      Duration? asks,
      void Function(BuildContext context)? shows,
    }) async {
      history = over ?? TestPageAddress();
      screen = ValueNotifier('/');
      asked = [];
      late BuildContext home;
      address = ScreenAddress(
        information: addressRouteInformationProvider(history),
        follows: true,
        // The list is gone back to; channels passed leave one entry.
        step: (from, to) => to.path == '/'
            ? AddressStep.back
            : to.path.startsWith('/channel/')
            ? AddressStep.pass
            : from.path == to.path
            ? AddressStep.replace
            : AddressStep.enter,
        changes: screen,
        shown: shown,
        show: (uri) {
          asked.add('$uri');
          screen.value = slow ? null : '$uri';
          shows?.call(home);
        },
        home: (context) {
          home = context;
          return ListenableBuilder(
            listenable: screen,
            builder: (context, _) => PopScope(
              // A channel's Back goes to the list.
              canPop:
                  !leaves || !(screen.value?.startsWith('/channel/') ?? false),
              onPopInvokedWithResult: (popped, _) {
                if (popped) return;
                if (asks == null) {
                  screen.value = '/';
                } else {
                  Future<void>.delayed(asks, () => screen.value = '/');
                }
              },
              child: Scaffold(body: Text('at ${screen.value}')),
            ),
          );
        },
      );
      final made = address;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        made.dispose();
      });
      await tester.pumpWidget(MaterialApp.router(routerConfig: address.config));
      await tester.pumpAndSettle();
    }

    Future<void> go(WidgetTester tester, String? to) async {
      screen.value = to;
      await tester.pumpAndSettle();
    }

    Future<bool> back(WidgetTester tester) async {
      final taken = await address.popRoute();
      await tester.pumpAndSettle();
      return taken;
    }

    void ask(WidgetTester tester, [String title = 'Asks']) => unawaited(
      showDialog<void>(
        context: address.navigatorKey.currentState!.overlay!.context,
        builder: (_) => AlertDialog(title: Text(title)),
      ),
    );

    for (final navigation in [false, true]) {
      final how = navigation ? 'with the Navigation API' : 'without it';

      testWidgets('two channels and a Back that goes to the list: the first '
          'press reaches it, the next is the browser\'s, $how', (tester) async {
        await start(
          tester,
          over: outside(navigation: navigation),
          leaves: true,
        );
        await go(tester, '/channel/1');
        await tester.pump(const Duration(seconds: 6));
        await go(tester, '/channel/2');
        expect(await back(tester), isTrue);
        expect(screen.value, '/');
        expect(history.at, 1);
        expect(await back(tester), isFalse);
      });

      testWidgets("a script's entry is gone past, or nothing is stepped over, "
          '$how', (tester) async {
        await start(tester, over: outside(navigation: navigation));
        await go(tester, '/a');
        history.scriptPush('/script');
        await go(tester, '/b');
        await go(tester, '/');
        expect(history.route, '/');
        expect(history.left, isFalse);
      });
    }

    for (final (name, close) in [
      ('one frame later', (WidgetTester tester) => Duration.zero),
      (
        '200 ms later',
        (WidgetTester tester) => const Duration(milliseconds: 200),
      ),
    ]) {
      testWidgets('a dialog the app closes itself $name leaves the home', (
        tester,
      ) async {
        await start(
          tester,
          shows: (home) => Future<void>.delayed(
            close(tester),
            () => Navigator.of(home, rootNavigator: true).pop(),
          ),
        );
        await go(tester, '/a');
        ask(tester);
        await tester.pumpAndSettle();
        history.personBack();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.text('Asks'), findsNothing);
        expect(find.text('at /'), findsOneWidget);
      });
    }

    testWidgets('a dialog over a screen still loading is closed once it is '
        'known, and a late pop of the app\'s leaves the home', (tester) async {
      await start(tester, slow: true);
      screen.value = '/';
      await go(tester, '/a');
      ask(tester);
      await tester.pumpAndSettle();
      history.personBack();
      await tester.pumpAndSettle();
      expect(find.text('Asks'), findsOneWidget, reason: 'nothing is known yet');
      screen.value = '/';
      // The app closes its own as what it asked for arrives.
      address.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('Asks'), findsNothing);
      expect(find.text('at /'), findsOneWidget);
    });

    testWidgets('a channel opened by its address, whose Back asks first, is '
        'left for good', (tester) async {
      await start(
        tester,
        over: outside(route: '/channel/1'),
        leaves: true,
        asks: const Duration(milliseconds: 100),
      );
      expect(await back(tester), isTrue);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(screen.value, '/');
      // The list takes the channel's entry: the browser's next Back leaves.
      expect(history.routes, ['/elsewhere', '>/']);
    });

    testWidgets('a dialog with an address, opened by it, is closed for good', (
      tester,
    ) async {
      await start(
        tester,
        over: outside(route: '/settings'),
        shows: (home) {
          if (screen.value != '/settings') return;
          unawaited(
            showDialog<void>(
              context: home,
              builder: (_) => const AlertDialog(title: Text('Settings')),
            ).then((_) => screen.value = '/'),
          );
        },
      );
      expect(find.text('Settings'), findsOneWidget);
      expect(await back(tester), isTrue);
      expect(find.text('Settings'), findsNothing);
      expect(screen.value, '/');
      expect(history.routes, ['/elsewhere', '>/']);
    });

    testWidgets('the home is never popped', (tester) async {
      await start(tester);
      address.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('at /'), findsOneWidget);
    });

    testWidgets('a dialog opened in place of the one closed stays', (
      tester,
    ) async {
      await start(tester);
      await go(tester, '/a');
      ask(tester);
      await tester.pumpAndSettle();
      history.personBack();
      // The app closes one and opens another after the frame that shows it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          address.navigatorKey.currentState!.pop();
          ask(tester, 'Other');
        });
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Other'), findsOneWidget);
    });

    testWidgets('a typed address that looks like a link is a path, and its '
        'entry is the app\'s', (tester) async {
      await start(tester);
      history.type('item:3/x');
      await tester.pumpAndSettle();
      expect(asked.last, '/item:3/x');
      expect(history.state, isNotNull);
    });
  });

  group('a stack', () {
    late PageStack<String> stack;
    late RouterConfig<RouteInformation> config;
    late ValueNotifier<bool> signedIn;
    late int refused;

    List<String> pages() => [for (final page in stack.pages) page.page];

    Future<void> start(
      WidgetTester tester, {
      TestPageAddress? over,
      bool signIn = false,
    }) async {
      history = over ?? TestPageAddress();
      refused = 0;
      signedIn = ValueNotifier(!signIn);
      stack = PageStack<String>(
        foot: '/',
        address: Uri.parse,
        read: (address) => address.path,
      );
      config = stack.config(
        information: addressRouteInformationProvider(history),
        follows: true,
        also: signedIn,
        home: (context) => !signedIn.value
            ? const Scaffold(body: Text('sign in'))
            : Navigator(
                pages: [
                  for (final page in stack.pages)
                    MaterialPage<void>(
                      key: page.key,
                      child: PopScope(
                        canPop: page.page != '/keep',
                        onPopInvokedWithResult: (popped, _) {
                          if (!popped) refused++;
                        },
                        child: Scaffold(body: Text(page.page)),
                      ),
                    ),
                ],
                onDidRemovePage: (page) => stack.removed(page.key!),
              ),
      );
      final made = stack;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        made.dispose();
      });
      await tester.pumpWidget(MaterialApp.router(routerConfig: config));
      await tester.pumpAndSettle();
    }

    Future<void> push(WidgetTester tester, String page) async {
      unawaited(stack.push(page));
      await tester.pumpAndSettle();
    }

    Future<bool> back(WidgetTester tester) async {
      final taken = await config.routerDelegate.popRoute();
      await tester.pumpAndSettle();
      return taken;
    }

    Future<void> popAll(WidgetTester tester) async {
      if (stack.pages.length > 1) stack.removed(stack.pages[1].key);
      await tester.pumpAndSettle();
    }

    Future<void> person(WidgetTester tester, void Function() step) async {
      step();
      await tester.pumpAndSettle();
    }

    for (final to in ['/1', '/9']) {
      for (final navigation in [false, true]) {
        testWidgets('an entry replaced in place (with $to, Navigation API: '
            '$navigation) takes no other entry\'s place', (tester) async {
          await start(tester, over: TestPageAddress()..navigation = navigation);
          await push(tester, '/1');
          await push(tester, '/2');
          await person(tester, history.personBack);
          await person(tester, () => history.locationReplace(to));
          await person(tester, history.personForward);
          expect(stack.top.page, '/2');
          expect(history.routes, ['/', to, '>/2']);
        });
      }
    }

    for (final navigation in [false, true]) {
      testWidgets('past 50 entries the app stays (Navigation API: '
          '$navigation)', (tester) async {
        await start(tester, over: outside(navigation: navigation)..limit = 50);
        for (var i = 0; i < 56; i++) {
          await push(tester, '/$i');
        }
        await popAll(tester);
        expect(history.left, isFalse);
        expect(history.route, '/');
        expect(pages(), ['/']);
      });
    }

    testWidgets(
      "a script's entry come back to is not taken for one just added",
      (tester) async {
        await start(tester, over: outside());
        history.scriptPush('/s');
        await push(tester, '/1');
        await push(tester, '/2');
        history.scriptPush('/s2');
        // The history has one entry more than the app wrote, as after an address
        // typed.
        await person(tester, () => history.personBack(3));
        expect(pages(), ['/', '/s']);
        await back(tester);
        expect(history.routes, ['/elsewhere', '/', '>/', '/1', '/2', '/s2']);
      },
    );

    testWidgets(
      "nothing is counted from a script's entry that left the history "
      'no longer',
      (tester) async {
        await start(tester, over: outside());
        await push(tester, '/1');
        await push(tester, '/2');
        await person(tester, history.personBack);
        // It takes the place of the entry ahead.
        history.scriptPush('/s');
        await back(tester);
        await tester.pump(const Duration(seconds: 3));
        expect(pages(), ['/']);
        expect(history.route, '/');
      },
    );

    for (final reload in [false, true]) {
      testWidgets('a history once full is not counted in after it shrinks'
          '${reload ? ', after a reload either' : ''}', (tester) async {
        final full = TestPageAddress('/elsewhere')
          ..entries.addAll([
            for (var i = 1; i < 10; i++) ('/elsewhere', null),
            ('/', null),
          ])
          ..at = 10
          ..foreign = 10
          ..limit = 50;
        await start(tester, over: full);
        for (var i = 0; i < 45; i++) {
          await push(tester, '/$i');
        }
        // To an entry written before anything was dropped from under it, and
        // once more when an address added there has cut the history short.
        await person(tester, () => history.personBack(15));
        await push(tester, '/x');
        expect(history.length, lessThan(50));
        if (reload) {
          await tester.pumpWidget(const SizedBox());
          await start(tester, over: history);
        }
        await person(tester, history.personBack);
        await popAll(tester);
        await tester.pump(const Duration(seconds: 3));
        expect(history.left, isFalse);
        expect(history.route, '/');
      });
    }

    testWidgets('entries that hold nothing of ours are not walked in reverse', (
      tester,
    ) async {
      final older = TestPageAddress()
        ..entries.addAll([('/a', null), ('/b', null), ('/c', null)])
        ..at = 3;
      await start(tester, over: older);
      await person(tester, history.personBack);
      await person(tester, history.personBack);
      expect(pages(), ['/', '/a']);
      await back(tester);
      expect(pages(), ['/']);
      expect(await back(tester), isFalse);
    });

    testWidgets(
      'after a reload at the third page one Back reaches the foot and '
      'the next leaves',
      (tester) async {
        await start(tester);
        await push(tester, '/a');
        await push(tester, '/b');
        final kept = history;
        await tester.pumpWidget(const SizedBox());
        await start(tester, over: kept);
        expect(await back(tester), isTrue);
        expect(history.routes, ['>/', '/a', '/b']);
        expect(await back(tester), isFalse);
      },
    );

    testWidgets("the app's Back while the browser's is under way is counted "
        'once', (tester) async {
      await start(tester, over: outside(navigation: true));
      await push(tester, '/1');
      history.holds = true;
      history.personBackSoon();
      stack.removed(stack.top.key);
      await tester.pumpAndSettle();
      while (history.waiting > 0) {
        history.answer();
        await tester.pumpAndSettle();
      }
      expect(history.left, isFalse);
      expect(history.at, 1);
      expect(pages(), ['/']);
    });

    for (final navigation in [false, true]) {
      testWidgets('a late answer takes no page pushed meanwhile (Navigation '
          'API: $navigation)', (tester) async {
        await start(tester, over: TestPageAddress()..navigation = navigation);
        await push(tester, '/1');
        history.holds = true;
        await back(tester);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        await push(tester, '/2');
        history.holds = false;
        history.answer();
        await tester.pumpAndSettle();
        expect(pages(), ['/', '/2']);
        expect(history.route, '/2');
        await back(tester);
        expect(pages(), ['/']);
        expect(history.route, '/');
      });
    }

    testWidgets('without the Navigation API no step is asked while one is '
        'unanswered', (tester) async {
      await start(tester, over: outside());
      await push(tester, '/1');
      await push(tester, '/2');
      history.holds = true;
      await back(tester);
      await tester.pump(const Duration(seconds: 3));
      await push(tester, '/3');
      await back(tester);
      // The two would add up: the browser does both, however late.
      expect(history.waiting, 1);
      expect(pages(), ['/', '/1']);
    });

    testWidgets("a late pop of the app's that takes the foot, its dialog gone "
        'with its page, leaves the foot there', (tester) async {
      await start(tester);
      await push(tester, '/1');
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).last,
      );
      unawaited(
        showDialog<void>(
          context: tester.element(find.text('/1')),
          useRootNavigator: false,
          builder: (_) => const AlertDialog(title: Text('Asks')),
        ),
      );
      await tester.pumpAndSettle();
      await person(tester, history.personBack);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(pages(), ['/']);
      expect(find.text('/'), findsOneWidget);
    });

    testWidgets('a pop at the foot leaves the foot there', (tester) async {
      await start(tester);
      tester.state<NavigatorState>(find.byType(Navigator).last).pop();
      await tester.pumpAndSettle();
      expect(find.text('/'), findsOneWidget);
      // And it is the foot still: a page goes over it and back.
      await push(tester, '/1');
      await back(tester);
      expect(pages(), ['/']);
      expect(find.text('/'), findsOneWidget);
      expect(history.route, '/');
    });

    testWidgets('a Back takes off no page that is not drawn', (tester) async {
      await start(tester, over: TestPageAddress('/a'), signIn: true);
      expect(pages(), ['/', '/a']);
      expect(await back(tester), isFalse);
      expect(pages(), ['/', '/a']);
      signedIn.value = true;
      await tester.pumpAndSettle();
      expect(await back(tester), isTrue);
      expect(pages(), ['/']);
    });

    testWidgets('an entry whose state a script cleared keeps its page under '
        'the next', (tester) async {
      await start(tester);
      await push(tester, '/1');
      history.clearState();
      await push(tester, '/2');
      await person(tester, history.personBack);
      await person(tester, history.personForward);
      expect(pages(), ['/', '/1', '/2']);
    });

    for (final navigation in [false, true]) {
      testWidgets(
        "the browser's Back asks a page that refuses, and the step is "
        'taken back (Navigation API: $navigation)',
        (tester) async {
          await start(tester, over: TestPageAddress()..navigation = navigation);
          await push(tester, '/keep');
          await person(tester, history.personBack);
          expect(refused, 1);
          expect(pages(), ['/', '/keep']);
          expect(history.routes, ['/', '>/keep']);
        },
      );
    }
  });
}
