import 'dart:async';

import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A page is its address here: `/`, `/films`, `/item/1`, `/item/1/play`.
Uri _address(String page) => Uri.parse(page);

/// What an address names: nothing for `/no/...`; `/old/1` is `/item/1` written another way.
String? _read(Uri address) {
  final path = address.path.replaceFirst('/old/', '/item/');
  if (path.startsWith('/no/')) return null;
  return address.hasQuery ? '$path?${address.query}' : path;
}

/// Home and Films are feet; a player has its item under it.
List<String> _under(String page) => switch (Uri.parse(page).pathSegments) {
  [] || ['films'] => const [],
  ['item', final id, 'play'] => ['/', '/item/$id'],
  _ => const ['/'],
};

void main() {
  late TestPageAddress history;
  late PageStack<String> stack;
  late RouterConfig<RouteInformation> config;
  late List<String> read;
  final disposed = <PageStack<String>>{};

  List<String> pages() => [for (final page in stack.pages) page.page];

  NavigatorState navigator(WidgetTester tester) =>
      tester.state<NavigatorState>(find.byKey(const ValueKey('pages')));

  Future<void> start(
    WidgetTester tester, {
    String route = '/',
    TestPageAddress? over,
    List<String> Function(String page)? under = _under,
    bool follows = true,
    bool footInPlace = false,
    ValueListenable<String>? also,
    void Function(PageStack<String> stack)? before,
  }) async {
    history = over ?? TestPageAddress(route);
    final asked = read = <String>[];
    stack = PageStack<String>(
      foot: '/',
      address: _address,
      read: (address) {
        asked.add('$address');
        if (address.path == '/broken') throw StateError('cannot read $address');
        return _read(address);
      },
      under: under,
      footInPlace: footInPlace,
    );
    before?.call(stack);
    final navigatorKey = GlobalObjectKey(stack);
    config = stack.config(
      information: addressRouteInformationProvider(history),
      follows: follows,
      also: also,
      home: (context) => KeyedSubtree(
        key: navigatorKey,
        child: Navigator(
          key: const ValueKey('pages'),
          pages: [
            for (final page in stack.pages)
              MaterialPage<void>(
                key: page.key,
                child: PopScope(
                  canPop: page.page != '/keep',
                  child: Scaffold(
                    appBar: AppBar(title: Text(page.page)),
                    body: Text('held ${page.held} ${also?.value ?? ''}'),
                  ),
                ),
              ),
          ],
          onDidRemovePage: (page) => stack.removed(page.key!),
        ),
      ),
    );
    final made = stack;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      if (disposed.add(made)) made.dispose();
    });
    await tester.pumpWidget(MaterialApp.router(routerConfig: config));
    await tester.pumpAndSettle();
  }

  Future<void> push(WidgetTester tester, String page, {Object? held}) async {
    unawaited(stack.push(page, held: held));
    await tester.pumpAndSettle();
  }

  testWidgets('a push is an entry; a back in the app goes back in the browser '
      'and closes the page', (tester) async {
    await start(tester);
    var closed = false;
    unawaited(stack.push('/item/1').then((_) => closed = true));
    await tester.pumpAndSettle();
    expect(history.routes, ['/', '>/item/1']);
    expect(closed, isFalse);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(pages(), ['/']);
    expect(closed, isTrue);
    expect(history.routes, ['>/', '/item/1']);
    expect(history.asked, 1);
    history.personForward();
    await tester.pumpAndSettle();
    expect(pages(), ['/', '/item/1']);
  });

  testWidgets('a page opened by its address has the pages under gives, and a '
      'back replaces the entry', (tester) async {
    await start(tester, route: '/item/1/play');
    expect(pages(), ['/', '/item/1', '/item/1/play']);
    expect(history.routes, ['>/item/1/play']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(history.routes, ['>/item/1']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(history.routes, ['>/']);
    expect(history.pushes + history.asked, 0);
  });

  testWidgets('after a reload a back goes back in the browser', (tester) async {
    await start(tester);
    await push(tester, '/item/1');
    final kept = history;
    await tester.pumpWidget(const SizedBox());
    await start(tester, over: kept);
    expect(pages(), ['/', '/item/1']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(history.routes, ['>/', '/item/1']);
    expect(history.asked, 1);
  });

  /// The app loaded again on the history it had.
  Future<void> reload(
    WidgetTester tester, {
    List<String> Function(String page)? under = _under,
  }) async {
    final kept = history;
    await tester.pumpWidget(const SizedBox());
    await start(tester, over: kept, under: under);
  }

  testWidgets('after a reload the stack is as it was, so the back in the app '
      "and the browser's lead to the same place", (tester) async {
    await start(tester);
    stack.showFoot('/films');
    await tester.pumpAndSettle();
    await push(tester, '/item/1');
    await reload(tester);
    expect(pages(), ['/films', '/item/1']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(pages(), ['/films']);
    expect(history.routes, ['/', '>/films', '/item/1']);
  });

  testWidgets('a page under, changed, is as it is now after a reload', (
    tester,
  ) async {
    await start(tester);
    await push(tester, '/search');
    await push(tester, '/item/1');
    stack.replace('/search?q=no', of: stack.pages[1]);
    await tester.pumpAndSettle();
    await reload(tester);
    expect(pages(), ['/', '/search?q=no', '/item/1']);
  });

  testWidgets('a page under, changed after its entry was left, is kept by a '
      'forward', (tester) async {
    await start(tester);
    await push(tester, '/search');
    await push(tester, '/item/1');
    history.personBack();
    await tester.pumpAndSettle();
    final search = stack.top;
    stack.replace('/search?q=no');
    await tester.pumpAndSettle();
    history.personForward();
    await tester.pumpAndSettle();
    expect(pages(), ['/', '/search?q=no', '/item/1']);
    expect(stack.pages[1], same(search));
  });

  testWidgets(
    'an entry that holds no pages under it, and one holding what read '
    'cannot read, have what under gives',
    (tester) async {
      Object state(List<Object?>? pages) => {
        'id': 'one',
        'under': <Object?>[],
        'pages': ?pages,
      };
      for (final held in [
        null,
        [
          ['/no/such', null],
        ],
        ['not a pair'],
      ]) {
        await start(tester, over: TestPageAddress('/item/1', state(held)));
        expect(pages(), ['/', '/item/1'], reason: '$held');
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets('an address come to that is in the stack takes off what is over '
      'it; another is pushed', (tester) async {
    await start(tester, over: TestPageAddress()..navigation = true);
    await push(tester, '/item/1');
    await push(tester, '/item/2');
    final under = stack.pages[1];
    history.personBack();
    await tester.pumpAndSettle();
    expect(pages(), ['/', '/item/1']);
    expect(stack.top, same(under));
    history.type('/item/3');
    await tester.pumpAndSettle();
    expect(pages(), ['/', '/item/1', '/item/3']);
    history.type('/item/1');
    await tester.pumpAndSettle();
    expect(pages(), ['/', '/item/1']);
  });

  for (final (name, under) in [
    ('given by under', _under),
    ('by default', null),
  ]) {
    testWidgets('a foot $name takes the place of the whole stack', (
      tester,
    ) async {
      await start(tester, under: under);
      stack.showFoot('/films');
      await tester.pumpAndSettle();
      await push(tester, '/item/1');
      expect(history.routes, ['/', '/films', '>/item/1']);
      history.personBack();
      await tester.pumpAndSettle();
      expect(pages(), ['/films']);
      history.personBack();
      await tester.pumpAndSettle();
      expect(pages(), ['/']);
      expect(history.routes, ['>/', '/films', '/item/1']);
    });
  }

  testWidgets('without under, a page opened by its address has the foot under '
      'it', (tester) async {
    await start(tester, route: '/item/1/play', under: null);
    expect(pages(), ['/', '/item/1/play']);
  });

  testWidgets('showFoot goes back to a foot that is under, however far', (
    tester,
  ) async {
    await start(tester);
    await push(tester, '/item/1');
    await push(tester, '/item/2');
    var closed = false;
    unawaited(stack.top.closed.then((_) => closed = true));
    stack.showFoot('/');
    await tester.pumpAndSettle();
    expect(pages(), ['/']);
    expect(closed, isTrue);
    expect(history.routes, ['>/', '/item/1', '/item/2']);
    stack.showFoot('/films');
    await tester.pumpAndSettle();
    expect(history.routes, ['/', '>/films']);
    stack.showFoot('/');
    await tester.pumpAndSettle();
    expect(history.routes, ['>/', '/films']);
  });

  testWidgets(
    'with footInPlace another foot is in the same Page: nothing moves, '
    'what draws it keeps its State, and Back still finds it',
    (tester) async {
      await start(tester, footInPlace: true);
      final key = stack.top.key;
      final state = tester.state(find.byType(Scaffold));
      var closed = false;
      unawaited(stack.top.closed.then((_) => closed = true));
      stack.showFoot('/films');
      await tester.pump();
      expect(find.text('/films'), findsOneWidget);
      expect(find.byType(Scaffold), findsOneWidget);
      expect(stack.top.key, key);
      expect(tester.state(find.byType(Scaffold)), same(state));
      await tester.pumpAndSettle();
      expect(closed, isTrue);

      // Come to by the browser, not by the app.
      history.personBack();
      await tester.pumpAndSettle();
      expect(pages(), ['/']);
      expect(stack.top.key, key);
      expect(tester.state(find.byType(Scaffold)), same(state));

      // From a page over it, the foot under takes the other one's place.
      await push(tester, '/item/1');
      stack.showFoot('/films');
      await tester.pumpAndSettle();
      expect(stack.top.key, key);
      expect(tester.state(find.byType(Scaffold)), same(state));

      unawaited(
        showDialog<void>(
          context: tester.element(find.byType(Scaffold)),
          useRootNavigator: false,
          builder: (_) => const AlertDialog(title: Text('Asks')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Asks'), findsNothing);
    },
  );

  testWidgets('without footInPlace another foot is another Page', (
    tester,
  ) async {
    await start(tester);
    final key = stack.top.key;
    stack.showFoot('/films');
    await tester.pumpAndSettle();
    expect(stack.top.key, isNot(key));
  });

  testWidgets('a push never goes back, whatever is under', (tester) async {
    await start(tester);
    await push(tester, '/item/1');
    await push(tester, '/item/2');
    await push(tester, '/item/1');
    expect(history.routes, ['/', '/item/1', '/item/2', '>/item/1']);
    expect(history.asked, 0);
  });

  testWidgets('replace changes what a page shows, with no entry of its own', (
    tester,
  ) async {
    await start(tester);
    await push(tester, '/search');
    final key = stack.top.key;
    stack.replace('/search?q=n');
    await tester.pumpAndSettle();
    stack.replace('/search?q=no');
    await tester.pumpAndSettle();
    expect(history.routes, ['/', '>/search?q=no']);
    expect(history.pushes, 1);
    expect(stack.top.key, key);
    expect(find.text('/search?q=no'), findsOneWidget);

    // A page under another: nothing to write, and it is come back to as it is now.
    await push(tester, '/item/1');
    stack.replace('/search?q=nor', of: stack.pages[1]);
    await tester.pumpAndSettle();
    expect(history.routes, ['/', '/search?q=no', '>/item/1']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(history.routes.take(2), ['/', '>/search?q=nor']);
  });

  testWidgets('replace does not go back to what is under', (tester) async {
    await start(tester);
    await push(tester, '/list');
    await push(tester, '/list?n=1');
    stack.replace('/list');
    await tester.pumpAndSettle();
    expect(history.routes, ['/', '/list', '>/list']);
    expect(history.asked, 0);
  });

  group('several pages leaving', () {
    Future<void> three(WidgetTester tester) async {
      await start(tester);
      await push(tester, '/item/1');
      await push(tester, '/item/2');
      await push(tester, '/item/3');
      read.clear();
    }

    testWidgets('two at once', (tester) async {
      await three(tester);
      stack.removed(stack.pages[2].key);
      await tester.pumpAndSettle();
      expect(history.routes, ['/', '>/item/1', '/item/2', '/item/3']);
      expect(history.asked, 1);
      expect(read, isEmpty, reason: 'our own step back is not shown');
    });

    testWidgets('three at once', (tester) async {
      await three(tester);
      navigator(tester).popUntil((route) => route.isFirst);
      await tester.pumpAndSettle();
      expect(pages(), ['/']);
      expect(history.routes, ['>/', '/item/1', '/item/2', '/item/3']);
      expect(history.asked, 1);
      expect(read, isEmpty);
    });

    testWidgets('two backs within one frame', (tester) async {
      await three(tester);
      navigator(tester)
        ..pop()
        ..pop();
      await tester.pumpAndSettle();
      expect(pages(), ['/', '/item/1']);
      expect(history.routes, ['/', '>/item/1', '/item/2', '/item/3']);
      expect(read, isEmpty);
    });

    testWidgets('a browser slow to answer is asked one step at a time', (
      tester,
    ) async {
      await three(tester);
      history.holds = true;
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(history.asked, 1);
      history.answer();
      await tester.pumpAndSettle();
      expect(history.asked, 2);
      history.answer();
      await tester.pumpAndSettle();
      expect(history.routes, ['/', '>/item/1', '/item/2', '/item/3']);
      expect(read, isEmpty);
    });

    testWidgets("a person's Back in between is shown", (tester) async {
      await three(tester);
      history.holds = true;
      await tester.pageBack();
      await tester.pumpAndSettle();
      history.personBack();
      await tester.pumpAndSettle();
      history.answer();
      await tester.pumpAndSettle();
      expect(pages(), ['/', '/item/1']);
      expect(history.routes, ['/', '>/item/1', '/item/2', '/item/3']);
    });

    testWidgets('a browser that never answers has its entry replaced', (
      tester,
    ) async {
      await three(tester);
      history.holds = true;
      navigator(tester).popUntil((route) => route.isFirst);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(history.routes, ['/', '/item/1', '/item/2', '>/']);
      expect(history.asked, 1);
    });

    testWidgets('leave nothing running when the stack is disposed', (
      tester,
    ) async {
      await three(tester);
      history.holds = true;
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      disposed.add(stack);
      stack.dispose();
    });
  });

  testWidgets('what is held never reaches the history, can be set while the '
      'page is shown, and ends as the page leaves', (tester) async {
    await start(tester);
    await push(tester, '/item/1', held: 'secret');
    expect(find.text('held secret '), findsOneWidget);
    final writes = history.pushes + history.replaces;
    final page = stack.top;
    page.held = 'other';
    await tester.pumpAndSettle();
    expect(find.text('held other '), findsOneWidget);
    expect(history.pushes + history.replaces, writes);
    expect('${history.entries}', isNot(contains('secret')));
    expect('${history.entries}', isNot(contains('other')));
    stack.removed(page.key);
    await tester.pumpAndSettle();
    expect(page.held, isNull);
  });

  testWidgets('forget drops what every page holds, and they are built again', (
    tester,
  ) async {
    await start(tester);
    await push(tester, '/item/1', held: 'one');
    await push(tester, '/item/2', held: 'two');
    final before = [for (final page in stack.pages) page.key];
    final state = tester.state(find.byType(Scaffold).last);
    var closed = false;
    unawaited(stack.top.closed.then((_) => closed = true));
    stack.forget();
    await tester.pumpAndSettle();
    expect([for (final page in stack.pages) page.held], [null, null, null]);
    expect(find.text('held null '), findsOneWidget);
    expect([for (final page in stack.pages) page.key], isNot(before));
    expect(tester.state(find.byType(Scaffold).last), isNot(same(state)));
    expect(closed, isFalse);
    expect(history.routes, ['/', '/item/1', '>/item/2']);
  });

  testWidgets("the system's Back takes the top page, a page may keep it, and "
      'at the foot it is not handled', (tester) async {
    await start(tester);
    await push(tester, '/keep');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(pages(), ['/', '/keep']);
    stack.removed(stack.top.key);
    await push(tester, '/item/1');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(pages(), ['/']);
    expect(await config.routerDelegate.popRoute(), isFalse);
  });

  testWidgets('an address that names nothing leaves the stack, and is written '
      'back', (tester) async {
    await start(tester);
    await push(tester, '/item/1');
    history.type('/no/such');
    await tester.pumpAndSettle();
    expect(pages(), ['/', '/item/1']);
    expect(history.routes, ['/', '/item/1', '>/item/1']);
  });

  testWidgets('an address written another way is written the one way', (
    tester,
  ) async {
    await start(tester, route: '/old/1');
    expect(pages(), ['/', '/item/1']);
    expect(history.routes, ['>/item/1']);
  });

  testWidgets('after a reload the back in the app and in the browser take the '
      'pages off one by one, and the app never walks forward', (tester) async {
    await start(tester, under: null);
    await push(tester, '/a');
    await push(tester, '/b');
    await push(tester, '/c');
    await reload(tester, under: null);
    expect(pages(), ['/', '/a', '/b', '/c']);
    history.personBack();
    await tester.pumpAndSettle();
    expect(pages(), ['/', '/a', '/b']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(pages(), ['/', '/a']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(pages(), ['/']);
    expect(history.routes, ['>/', '/a', '/b', '/c']);
    history.personForward(2);
    await tester.pumpAndSettle();
    expect(pages(), ['/', '/a', '/b']);
  });

  testWidgets('going round in a circle, forward opens the copy it was', (
    tester,
  ) async {
    await start(tester);
    await push(tester, '/item/1');
    await push(tester, '/item/2');
    await push(tester, '/item/1');
    history.personBack();
    await tester.pumpAndSettle();
    expect(pages(), ['/', '/item/1', '/item/2']);
    history.personForward();
    await tester.pumpAndSettle();
    expect(pages(), ['/', '/item/1', '/item/2', '/item/1']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(history.routes, ['/', '/item/1', '>/item/2', '/item/1']);
  });

  testWidgets('every push has an entry, two in one turn too', (tester) async {
    await start(tester);
    unawaited(stack.push('/item/1'));
    unawaited(stack.push('/item/2'));
    await tester.pumpAndSettle();
    expect(history.routes, ['/', '/item/1', '>/item/2']);
    history.personBack();
    await tester.pumpAndSettle();
    expect(pages(), ['/', '/item/1']);
  });

  testWidgets('a push of the page shown is an entry too, gone back one at a '
      'time', (tester) async {
    await start(tester);
    await push(tester, '/item/1');
    await push(tester, '/item/1');
    expect(history.routes, ['/', '/item/1', '>/item/1']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(pages(), ['/', '/item/1']);
    expect(history.routes, ['/', '>/item/1', '/item/1']);
    expect(history.asked, 1);
  });

  testWidgets('a push taken off with the page under it in one turn adds no '
      'entry', (tester) async {
    await start(tester);
    await push(tester, '/item/1');
    final under = stack.top.key;
    unawaited(stack.push('/item/2'));
    stack.removed(under);
    await tester.pumpAndSettle();
    expect(history.routes, ['>/', '/item/1']);
  });

  testWidgets('pushes and pops while a back is awaited add no entry too many', (
    tester,
  ) async {
    await start(tester);
    await push(tester, '/item/1');
    await push(tester, '/item/2');
    history.holds = true;
    stack.removed(stack.top.key);
    await tester.pumpAndSettle();
    unawaited(stack.push('/item/3'));
    stack.removed(stack.top.key);
    stack.removed(stack.top.key);
    await tester.pumpAndSettle();
    history.holds = false;
    history.answer();
    await tester.pumpAndSettle();
    expect(history.routes, ['>/', '/item/1', '/item/2']);
  });

  testWidgets('a page taken off and another pushed in one turn: the browser\'s '
      'Back does not bring the first back', (tester) async {
    await start(tester);
    await push(tester, '/item/1');
    stack.removed(stack.top.key);
    unawaited(stack.push('/item/2'));
    await tester.pumpAndSettle();
    expect(history.routes, ['/', '>/item/2']);
    history.personBack();
    await tester.pumpAndSettle();
    expect(pages(), ['/']);
  });

  testWidgets('a push before the first frame is an entry of its own', (
    tester,
  ) async {
    await start(tester, before: (stack) => unawaited(stack.push('/item/1')));
    expect(pages(), ['/', '/item/1']);
    expect(history.routes, ['/', '>/item/1']);
  });

  testWidgets('what read or address throws is reported, the address names '
      'nothing, and the opening ends', (tester) async {
    await start(tester, route: '/broken');
    expect(tester.takeException(), isStateError);
    expect(pages(), ['/']);
    expect(history.routes, ['>/']);
    await push(tester, '/item/1');
    expect(history.routes, ['/', '>/item/1']);
  });

  testWidgets('an address that is no text reaches no read', (tester) async {
    await start(tester, route: '/item/%E9');
    expect(read, isEmpty);
    expect(history.routes, ['>/']);
  });

  testWidgets('dispose closes every page and drops what they hold', (
    tester,
  ) async {
    await start(tester);
    var closed = 0;
    unawaited(stack.push('/item/1', held: 'one').then((_) => closed++));
    await tester.pumpAndSettle();
    final [foot, top] = stack.pages;
    unawaited(foot.closed.then((_) => closed++));
    await tester.pumpWidget(const SizedBox());
    disposed.add(stack);
    stack.dispose();
    await tester.pumpAndSettle();
    expect(closed, 2);
    expect(top.held, isNull);
    top.held = 'late';
    expect(top.held, isNull);
  });

  testWidgets(
    'the system is told there is something to go back to, with no '
    'Navigator under the home and the page drawn under its key',
    (tester) async {
      final told = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
            told.add(call.arguments);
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
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final plain = PageStack<String>(
        foot: '/',
        address: _address,
        read: _read,
      );
      final router = plain.config(
        information: addressRouteInformationProvider(TestPageAddress()),
        follows: false,
        home: (context) =>
            KeyedSubtree(key: plain.top.key, child: Text(plain.top.page)),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        plain.dispose();
      });
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      unawaited(plain.push('/item/1'));
      await tester.pumpAndSettle();
      expect(told.lastOrNull, isTrue);
      // The navigator the dialog was in has nothing left, and the pages have.
      unawaited(
        showDialog<void>(
          context: tester.element(find.text('/item/1')),
          builder: (_) => const AlertDialog(title: Text('Asks')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(plain.pages.length, 2);
      expect(told.lastOrNull, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(plain.pages.length, 1);
      expect(told.lastOrNull, isFalse);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    skip: kIsWeb,
  );

  testWidgets('also is heard: the home is built again', (tester) async {
    final also = ValueNotifier('a');
    addTearDown(also.dispose);
    await start(tester, also: also);
    expect(find.text('held null a'), findsOneWidget);
    also.value = 'b';
    await tester.pumpAndSettle();
    expect(find.text('held null b'), findsOneWidget);
  });

  testWidgets('off the web the stack is in memory, and a link handed over is '
      'shown', (tester) async {
    await start(tester, follows: false);
    await push(tester, '/item/1');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await (config.routeInformationProvider! as PlatformRouteInformationProvider)
        .didPushRouteInformation(
          RouteInformation(uri: Uri.parse('myapp://host/item/5')),
        );
    await tester.pumpAndSettle();
    expect(pages(), ['/', '/item/5']);
    expect(history.pushes + history.replaces + history.asked, 0);
  });
}
