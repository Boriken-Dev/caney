import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// An app's screen: what it shows as an address, and what it was asked to show.
final class _Screen extends ChangeNotifier {
  Uri? at = Uri(path: '/');
  final asked = <String>[];

  /// Addresses the app writes another way, old to new.
  final other = <String, String>{};

  /// What was asked is not on the screen until [arrive]: nothing is known meanwhile.
  bool slow = false;
  Uri? _coming;

  void go(String address) {
    at = Uri.parse(address);
    notifyListeners();
  }

  /// Whether a channel's Back goes to the list.
  bool leaves = false;

  /// Addresses [show] throws at, after it has noted them.
  final bad = <String>{};

  /// Whether asking what is shown throws.
  bool broken = false;

  void show(Uri address) {
    asked.add('$address');
    if (bad.contains('$address')) throw StateError('cannot show $address');
    final taken = Uri.parse(other['$address'] ?? '$address');
    if (slow) {
      _coming = taken;
      at = null;
    } else {
      at = taken;
    }
    notifyListeners();
  }

  void arrive() {
    at = _coming;
    notifyListeners();
  }
}

/// Channels passed one after the other take each other's place; the same channel asked for another way is the same
/// place; the rest is as the class does it.
AddressStep _channels(Uri from, Uri to) {
  if (!to.path.startsWith('/channel/')) {
    return from.path == to.path ? AddressStep.replace : AddressStep.enter;
  }
  return from.path == to.path ? AddressStep.replace : AddressStep.pass;
}

void main() {
  late TestPageAddress history;
  late _Screen screen;
  late ScreenAddress address;
  final disposed = <ScreenAddress>{};

  Future<void> start(
    WidgetTester tester, {
    TestPageAddress? over,
    String route = '/',
    AddressStep Function(Uri from, Uri to)? step,
    bool follows = true,
    void Function(_Screen screen)? before,
  }) async {
    history = over ?? TestPageAddress(route);
    screen = _Screen();
    before?.call(screen);
    address = ScreenAddress(
      information: addressRouteInformationProvider(history),
      follows: follows,
      step: step,
      changes: screen,
      shown: () => screen.broken ? throw StateError('no address') : screen.at,
      show: screen.show,
      home: (context) => Scaffold(
        body: ListenableBuilder(
          listenable: screen,
          builder: (context, _) => PopScope(
            canPop:
                !screen.leaves ||
                !(screen.at?.path.startsWith('/channel/') ?? false),
            onPopInvokedWithResult: (popped, _) {
              if (!popped) screen.go('/');
            },
            child: Column(
              children: [
                Text('at ${screen.at}'),
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AlertDialog(title: Text('Asks')),
                  ),
                  child: const Text('ask'),
                ),
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const PopScope(
                      canPop: false,
                      child: AlertDialog(title: Text('Holds')),
                    ),
                  ),
                  child: const Text('hold'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final made = address;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      if (disposed.add(made)) made.dispose();
    });
    await tester.pumpWidget(MaterialApp.router(routerConfig: address.config));
    await tester.pumpAndSettle();
  }

  Future<void> go(WidgetTester tester, String to) async {
    screen.go(to);
    await tester.pumpAndSettle();
  }

  testWidgets('the address a page is opened at is shown, and nothing added', (
    tester,
  ) async {
    await start(tester, route: '/orders/3?sort=age');
    expect(screen.asked, ['/orders/3?sort=age']);
    expect(history.routes, ['>/orders/3?sort=age']);
    expect(find.text('at /orders/3?sort=age'), findsOneWidget);
  });

  testWidgets('a change enters where the path differs and replaces where only '
      'the query does', (tester) async {
    await start(tester);
    await go(tester, '/list');
    expect(history.routes, ['/', '>/list']);
    await go(tester, '/list?sort=age');
    expect(history.routes, ['/', '>/list?sort=age']);
    await go(tester, '/list/2');
    expect(history.routes, ['/', '/list?sort=age', '>/list/2']);
  });

  // Else its Back adds the list over the screen it left, and the browser's goes to that screen again, for ever.
  testWidgets(
    'a path above goes back to it, or takes the entry where it is not '
    'under',
    (tester) async {
      await start(tester, route: '/films/7/cast');
      await go(tester, '/films/7');
      expect(history.routes, ['>/films/7']);
      await go(tester, '/');
      expect(history.routes, ['>/']);
      await go(tester, '/films');
      await go(tester, '/films/7');
      expect(history.routes, ['/', '/films', '>/films/7']);
      await go(tester, '/');
      expect(history.routes, ['>/', '/films', '/films/7']);
      // Beside it, however alike, is no way back.
      await go(tester, '/film');
      await go(tester, '/fil');
      expect(history.routes, ['/', '/film', '>/fil']);
    },
  );

  testWidgets('several changes in one turn are written once, and none that '
      'leaves the address as it was', (tester) async {
    await start(tester);
    screen.go('/a');
    screen.go('/b');
    await tester.pumpAndSettle();
    expect(history.routes, ['/', '>/b']);
    final writes = history.pushes + history.replaces;
    screen.go('/c');
    screen.go('/b');
    await tester.pumpAndSettle();
    expect(history.pushes + history.replaces, writes);
  });

  testWidgets('what is under goes back instead of being written, and forward '
      'still leads on', (tester) async {
    await start(tester);
    await go(tester, '/a');
    await go(tester, '/b');
    await go(tester, '/a');
    expect(history.asked, 1);
    expect(history.routes, ['/', '>/a', '/b']);
    expect(screen.asked, ['/'], reason: 'our own step back is not shown');
    await go(tester, '/');
    expect(history.routes, ['>/', '/a', '/b']);
    history.personForward(2);
    await tester.pumpAndSettle();
    expect(screen.asked, ['/', '/b']);
    expect(history.routes, ['/', '/a', '>/b']);
  });

  testWidgets('the address under each entry is kept in it, over a reload', (
    tester,
  ) async {
    await start(tester);
    await go(tester, '/a');
    await go(tester, '/b');
    final kept = history;
    await tester.pumpWidget(const SizedBox());
    // The page is loaded again over the same history.
    await start(tester, over: kept);
    expect(screen.asked, ['/b']);
    await go(tester, '/a');
    expect(history.routes, ['/', '>/a', '/b']);
    expect(history.asked, 1);
  });

  testWidgets("the browser's back and forward are shown, and write nothing", (
    tester,
  ) async {
    await start(tester);
    await go(tester, '/a');
    await go(tester, '/b');
    final writes = history.pushes + history.replaces;
    history.personBack();
    await tester.pumpAndSettle();
    history.personBack();
    await tester.pumpAndSettle();
    history.personForward();
    await tester.pumpAndSettle();
    expect(screen.asked, ['/', '/a', '/', '/a']);
    expect(history.routes, ['/', '>/a', '/b']);
    expect(history.pushes + history.replaces, writes);
  });

  testWidgets('an address written another way is replaced by the one way, '
      'whatever step says', (tester) async {
    await start(
      tester,
      route: '/old',
      step: (from, to) => AddressStep.enter,
      before: (screen) => screen.other['/old'] = '/new',
    );
    expect(history.routes, ['>/new']);
    history.type('/old');
    await tester.pumpAndSettle();
    expect(history.routes, ['/new', '>/new']);
    expect(history.pushes, 0);
  });

  testWidgets('the first write after an address waits until what is shown is '
      'known, and replaces', (tester) async {
    await start(tester, route: '/x', before: (screen) => screen.slow = true);
    expect(history.routes, ['>/x']);
    expect(screen.at, isNull);
    screen.arrive();
    await tester.pumpAndSettle();
    expect(history.routes, ['>/x']);

    screen.other['/y'] = '/y/1';
    history.type('/y');
    await tester.pumpAndSettle();
    expect(history.routes, ['/x', '>/y']);
    screen.arrive();
    await tester.pumpAndSettle();
    expect(history.routes, ['/x', '>/y/1']);
  });

  testWidgets('what is under a typed address is where the person was', (
    tester,
  ) async {
    await start(tester);
    await go(tester, '/a');
    history.type('/b');
    await tester.pumpAndSettle();
    expect(screen.asked.last, '/b');
    await go(tester, '/a');
    expect(history.routes, ['/', '>/a', '/b']);
    expect(history.asked, 1);
  });

  testWidgets('off the web nothing is written and nothing asked, and a link '
      'handed over is shown', (tester) async {
    await start(tester, follows: false);
    await go(tester, '/a');
    await go(tester, '/');
    expect(history.pushes + history.replaces + history.asked, 0);
    final provider =
        address.config.routeInformationProvider!
            as PlatformRouteInformationProvider;
    await provider.didPushRouteInformation(
      RouteInformation(uri: Uri.parse('myapp://host/orders/5')),
    );
    await tester.pumpAndSettle();
    expect(screen.asked.last, 'myapp://host/orders/5');
    expect(history.pushes + history.replaces + history.asked, 0);
  });

  testWidgets('a back closes a dialog first and leaves the address', (
    tester,
  ) async {
    await start(tester);
    await go(tester, '/a');
    await tester.tap(find.text('ask'));
    await tester.pumpAndSettle();
    expect(find.text('Asks'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Asks'), findsNothing);
    expect(history.routes, ['/', '>/a']);
  });

  testWidgets('an address the browser writes its own way is the same one', (
    tester,
  ) async {
    await start(tester);
    await go(tester, "/search?q=it's%20{here}");
    await go(tester, '/item');
    // As a browser gives it back: the apostrophe escaped too.
    history.entries[1] = (
      '/search?q=it%27s%20%7Bhere%7D',
      history.entries[1].$2,
    );
    await go(tester, "/search?q=it's%20{here}");
    expect(history.asked, 1);
    expect(screen.asked, ['/'], reason: 'our own step back is not shown');
    expect(history.pushes, 2);
  });

  group('passing', () {
    testWidgets('what is passed quickly takes each other\'s place; what was '
        'watched is a step of its own', (tester) async {
      await start(tester, step: _channels);
      await go(tester, '/channel/1');
      expect(history.routes, ['/', '>/channel/1']);
      await tester.pump(const Duration(seconds: 6));
      await go(tester, '/channel/2');
      await go(tester, '/channel/3');
      await go(tester, '/channel/4');
      expect(history.routes, ['/', '/channel/1', '>/channel/4']);
      await tester.pump(const Duration(seconds: 6));
      await go(tester, '/channel/5');
      expect(history.routes, ['/', '/channel/1', '/channel/4', '>/channel/5']);
      expect(history.asked, 0);
    });

    testWidgets('turning to what is under goes back when passed quickly', (
      tester,
    ) async {
      await start(tester, step: _channels);
      await go(tester, '/channel/1');
      await tester.pump(const Duration(seconds: 6));
      await go(tester, '/channel/2');
      await go(tester, '/channel/1');
      expect(history.routes, ['/', '>/channel/1', '/channel/2']);
      expect(history.asked, 1);
    });

    testWidgets('and enters a new entry after it was watched', (tester) async {
      await start(tester, step: _channels);
      await go(tester, '/channel/1');
      await tester.pump(const Duration(seconds: 6));
      await go(tester, '/channel/2');
      await tester.pump(const Duration(seconds: 6));
      await go(tester, '/channel/1');
      expect(history.routes, ['/', '/channel/1', '/channel/2', '>/channel/1']);
      expect(history.asked, 0);
    });

    testWidgets('an entry made by enter goes back however long it was shown', (
      tester,
    ) async {
      await start(tester, step: _channels);
      await go(tester, '/channel/1');
      await go(tester, '/guide');
      await tester.pump(const Duration(seconds: 6));
      await go(tester, '/channel/1');
      expect(history.routes, ['/', '>/channel/1', '/guide']);
      expect(history.asked, 1);
    });

    testWidgets('replaced by what is the same place, it is still passing', (
      tester,
    ) async {
      await start(tester, step: _channels);
      await go(tester, '/channel/1');
      await go(tester, '/channel/1?format=hls');
      await go(tester, '/channel/2');
      expect(history.routes, ['/', '>/channel/2']);
    });

    testWidgets('come to by history it is not a passed one', (tester) async {
      await start(tester, step: _channels);
      await go(tester, '/channel/1');
      await tester.pump(const Duration(seconds: 6));
      await go(tester, '/channel/2');
      await go(tester, '/guide');
      history.personBack();
      await tester.pumpAndSettle();
      expect(screen.asked.last, '/channel/2');
      // Turning to another leaves it in the history, and so does turning to the one under it.
      await go(tester, '/channel/3');
      expect(history.routes, ['/', '/channel/1', '/channel/2', '>/channel/3']);
      history.personBack();
      await tester.pumpAndSettle();
      await go(tester, '/channel/1');
      expect(history.routes, ['/', '/channel/1', '/channel/2', '>/channel/1']);
      expect(history.asked, 0);
    });

    testWidgets('come to by history, an entry made by enter goes back', (
      tester,
    ) async {
      await start(tester, step: _channels);
      await go(tester, '/channel/1');
      await go(tester, '/guide');
      history.personBack();
      await tester.pumpAndSettle();
      history.personForward();
      await tester.pumpAndSettle();
      await go(tester, '/channel/1');
      expect(history.routes, ['/', '>/channel/1', '/guide']);
      expect(history.asked, 1);
    });

    testWidgets('how long it was watched is asked for', (tester) async {
      history = TestPageAddress();
      screen = _Screen();
      address = ScreenAddress(
        information: addressRouteInformationProvider(history),
        follows: true,
        step: _channels,
        passing: const Duration(minutes: 1),
        changes: screen,
        shown: () => screen.at,
        show: screen.show,
        home: (context) => const SizedBox(),
      );
      final made = address;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        made.dispose();
      });
      await tester.pumpWidget(MaterialApp.router(routerConfig: address.config));
      await tester.pumpAndSettle();
      await go(tester, '/channel/1');
      await tester.pump(const Duration(seconds: 59));
      await go(tester, '/channel/2');
      expect(history.routes, ['/', '>/channel/2']);
    });
  });

  Future<void> watch(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 6));

  group('a watched channel', () {
    testWidgets('is gone back from by the app, to what is under it', (
      tester,
    ) async {
      await start(tester, step: _channels);
      await go(tester, '/channel/1');
      await watch(tester);
      await go(tester, '/');
      expect(history.routes, ['>/', '/channel/1']);
      expect(history.asked, 1);
    });

    testWidgets(
      "with a PopScope, the remote's Back reaches what is under once, and the "
      'next press is the browser\'s',
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
      (tester) async {
        await start(
          tester,
          step: _channels,
          before: (screen) => screen.leaves = true,
        );
        await go(tester, '/channel/1');
        await watch(tester);
        Future<bool> back() async {
          final taken = await tester.sendKeyDownEvent(
            LogicalKeyboardKey.browserBack,
            platform: 'web',
            physicalKey: PhysicalKeyboardKey.browserBack,
          );
          await tester.pumpAndSettle();
          await tester.sendKeyUpEvent(
            LogicalKeyboardKey.browserBack,
            platform: 'web',
            physicalKey: PhysicalKeyboardKey.browserBack,
          );
          await tester.pumpAndSettle();
          return taken;
        }

        expect(await back(), isTrue);
        expect(history.routes, ['>/', '/channel/1']);
        expect(await back(), isFalse);
      },
    );
  });

  group('an entry under that is not known to be ours is not gone back to', () {
    /// Another site's entry and two an older version of the app wrote nothing
    /// of ours in.
    TestPageAddress older([Object? state]) => TestPageAddress('/other')
      ..entries.addAll([('/a', state), ('/b', state)])
      ..at = 2;

    for (final (name, state) in [
      ('with no state', null),
      ('with state of another form', {'below': '/a'}),
    ]) {
      testWidgets(name, (tester) async {
        await start(tester, over: older(state));
        history.personBack();
        await tester.pumpAndSettle();
        await go(tester, '/b');
        expect(history.asked, 0);
        expect(history.routes, ['/other', '/a', '>/b']);
      });
    }

    testWidgets('nor one typed with entries after it, which the browser may '
        'have added or not', (tester) async {
      await start(tester);
      await go(tester, '/a');
      history.personBack();
      await tester.pumpAndSettle();
      history.type('/c');
      await tester.pumpAndSettle();
      await go(tester, '/');
      expect(history.asked, 0);
      expect(history.routes, ['/', '>/']);
    });

    testWidgets('one typed while a back is awaited is known to be added', (
      tester,
    ) async {
      await start(tester);
      await go(tester, '/a');
      await go(tester, '/b');
      history.holds = true;
      await go(tester, '/a');
      history.type('/y');
      await tester.pumpAndSettle();
      expect(screen.asked.last, '/y');
      await go(tester, '/b');
      expect(history.asked, 2);
    });
  });

  group('what throws is reported and names nothing:', () {
    testWidgets('show, once, and what is shown takes the entry', (
      tester,
    ) async {
      await start(tester, before: (screen) => screen.bad.add('/x'));
      history.type('/x');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isStateError);
      expect(history.routes, ['/', '>/']);
      await go(tester, '/a');
      expect(history.routes, ['/', '/', '>/a']);
    });

    testWidgets('show at the opening, which still ends', (tester) async {
      await start(
        tester,
        route: '/x',
        before: (screen) => screen.bad.add('/x'),
      );
      expect(tester.takeException(), isStateError);
      expect(history.routes, ['>/']);
      await go(tester, '/a');
      expect(history.routes, ['/', '>/a']);
    });

    testWidgets('shown, and the next change is written', (tester) async {
      await start(tester);
      screen.broken = true;
      await go(tester, '/a');
      expect(tester.takeException(), isStateError);
      expect(history.routes, ['>/']);
      screen.broken = false;
      await go(tester, '/b');
      expect(history.routes, ['/', '>/b']);
    });

    for (final route in ['/film/%E9', '/films?q=%E9']) {
      testWidgets('an address that is no text ($route) reaches no show', (
        tester,
      ) async {
        await start(tester, route: route);
        expect(screen.asked, isEmpty);
        expect(history.routes, ['>/']);
        history.type(route);
        await tester.pumpAndSettle();
        expect(screen.asked, isEmpty);
        expect(history.routes, ['/', '>/']);
      });
    }
  });

  group('a dialog over the screen', () {
    testWidgets('goes with it as another address is come to', (tester) async {
      await start(tester);
      await go(tester, '/a');
      await tester.tap(find.text('ask'));
      await tester.pumpAndSettle();
      history.personBack();
      await tester.pumpAndSettle();
      expect(screen.asked.last, '/');
      expect(find.text('Asks'), findsNothing);
      expect(find.text('at /'), findsOneWidget);
    });

    testWidgets('stays where only the query changes', (tester) async {
      await start(tester);
      await go(tester, '/a');
      await go(tester, '/a?sort=age');
      await tester.tap(find.text('ask'));
      await tester.pumpAndSettle();
      history.type('/a?sort=name');
      await tester.pumpAndSettle();
      expect(find.text('Asks'), findsOneWidget);
    });

    testWidgets('that holds with a PopScope has its say', (tester) async {
      await start(tester);
      await go(tester, '/a');
      await tester.tap(find.text('hold'));
      await tester.pumpAndSettle();
      history.personBack();
      await tester.pumpAndSettle();
      expect(find.text('Holds'), findsOneWidget);
    });
  });

  testWidgets('what shown gives is written as a path, whatever it names', (
    tester,
  ) async {
    await start(tester);
    screen.at = Uri.parse('a/..//evil.test');
    screen.notifyListeners();
    await tester.pumpAndSettle();
    expect(history.route, '//evil.test');
  });

  testWidgets('a typed address with a scheme is a path like any other', (
    tester,
  ) async {
    await start(tester);
    history.type('javascript:alert(1)');
    await tester.pumpAndSettle();
    expect(screen.asked.last, '/javascript:alert(1)');
    expect(history.routes, ['/', '>/javascript:alert(1)']);
    expect(history.state, isNotNull);
  });

  group('a browser that has not answered', () {
    Future<void> three(WidgetTester tester) async {
      await start(tester);
      await go(tester, '/a');
      await go(tester, '/b');
      history.holds = true;
    }

    testWidgets('is written nothing and asked nothing, then one more step '
        'follows if what is shown is under', (tester) async {
      await three(tester);
      await go(tester, '/a');
      await go(tester, '/');
      expect(history.asked, 1);
      expect(history.routes, ['/', '/a', '>/b']);
      history.answer();
      await tester.pumpAndSettle();
      expect(history.asked, 2);
      history.answer();
      await tester.pumpAndSettle();
      expect(history.routes, ['>/', '/a', '/b']);
      expect(screen.asked, ['/'], reason: 'our own steps are not shown');
    });

    testWidgets('and what was shown meanwhile is written after', (
      tester,
    ) async {
      await three(tester);
      await go(tester, '/a');
      await go(tester, '/c');
      history.answer();
      await tester.pumpAndSettle();
      expect(history.routes, ['/', '/a', '>/c']);
    });

    testWidgets('that answers with another address was moved by the person', (
      tester,
    ) async {
      await three(tester);
      await go(tester, '/a');
      history.personBack(2);
      await tester.pumpAndSettle();
      expect(screen.asked.last, '/');
      expect(screen.at, Uri.parse('/'));
      expect(history.routes, ['>/', '/a', '/b']);
    });

    testWidgets("lands the person's own back and the step asked for on one "
        'place', (tester) async {
      await three(tester);
      await go(tester, '/a');
      // The person's Back comes first and reaches the address expected.
      history.personBack();
      await tester.pumpAndSettle();
      expect(history.routes, ['/', '>/a', '/b']);
      history.answer();
      await tester.pumpAndSettle();
      expect(history.routes, ['>/', '/a', '/b']);
      expect(screen.at, Uri.parse('/'));
    });

    testWidgets('at all has its entry replaced after 2 seconds', (
      tester,
    ) async {
      await three(tester);
      await go(tester, '/a');
      await tester.pump(const Duration(milliseconds: 1500));
      expect(history.routes, ['/', '/a', '>/b']);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(history.routes, ['/', '/a', '>/a']);
      // And is written again from there.
      await go(tester, '/d');
      expect(history.routes, ['/', '/a', '/a', '>/d']);
    });

    testWidgets('in time shows what it answers', (tester) async {
      await three(tester);
      await go(tester, '/a');
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      history.answer();
      await tester.pumpAndSettle();
      expect(screen.asked.last, '/a');
      expect(history.routes, ['/', '>/a', '/a']);
    });

    testWidgets('leaves nothing running when it is disposed', (tester) async {
      await three(tester);
      await go(tester, '/a');
      await tester.pumpWidget(const SizedBox());
      disposed.add(address);
      address.dispose();
      // The test binding fails a test that ends with a timer pending.
    });
  });
}
