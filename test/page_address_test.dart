import 'dart:io';

import 'package:caney/testing.dart';
import 'package:caney/windows.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A browser's history over a stand-in for its address: entries of a route and a state, the one shown, and the person's back,
/// forward and typed address, which call the listeners as `popstate` does.
final class _History implements PageAddress {
  _History(String route, {Object? state}) : entries = [(route, state)];

  final List<(String, Object?)> entries;
  int at = 0;
  int pushes = 0;
  int replaces = 0;
  final _listeners = <void Function()>[];

  int get listeners => _listeners.length;

  @override
  String get route => entries[at].$1;

  @override
  int get length => entries.length;

  @override
  Object? get state => entries[at].$2;

  @override
  void push(Object? state, String route) {
    pushes++;
    entries
      ..removeRange(at + 1, entries.length)
      ..add((route, state));
    at++;
  }

  @override
  void replace(Object? state, String route) {
    replaces++;
    entries[at] = (route, state);
  }

  @override
  VoidCallback listen(VoidCallback popped) {
    _listeners.add(popped);
    return () => _listeners.remove(popped);
  }

  @override
  List<String>? get keys => null;

  @override
  void go(int steps, {String? key}) {
    at += steps;
    for (final each in [..._listeners]) {
      each();
    }
  }

  /// The person types another address: the browser adds an entry with no state.
  void type(String route) {
    entries
      ..removeRange(at + 1, entries.length)
      ..add((route, null));
    go(1);
  }
}

/// A route the app shows, with the state its router keeps beside it.
typedef _Shown = ({String route, Object? state});

final class _Parser extends RouteInformationParser<_Shown> {
  @override
  Future<_Shown> parseRouteInformation(RouteInformation info) =>
      SynchronousFuture((route: info.uri.toString(), state: info.state));

  @override
  RouteInformation restoreRouteInformation(_Shown shown) =>
      RouteInformation(uri: Uri.parse(shown.route), state: shown.state);
}

final class _Delegate extends RouterDelegate<_Shown> with ChangeNotifier {
  _Shown? shown;
  final given = <_Shown>[];

  @override
  _Shown? get currentConfiguration => shown;

  @override
  Future<void> setNewRoutePath(_Shown configuration) {
    shown = configuration;
    given.add(configuration);
    notifyListeners();
    return SynchronousFuture(null);
  }

  @override
  Future<bool> popRoute() => SynchronousFuture(false);

  @override
  Widget build(BuildContext context) =>
      Text(shown?.route ?? '', textDirection: TextDirection.ltr);

  void show(String route, {Object? state}) {
    shown = (route: route, state: state);
    notifyListeners();
  }
}

Future<(_Delegate, PlatformRouteInformationProvider)> _app(
  WidgetTester tester,
  PageAddress? address,
) async {
  final delegate = _Delegate();
  final provider = addressRouteInformationProvider(address);
  addTearDown(provider.dispose);
  await tester.pumpWidget(
    Router(
      routeInformationProvider: provider,
      routeInformationParser: _Parser(),
      routerDelegate: delegate,
    ),
  );
  return (delegate, provider);
}

void main() {
  test(
    'off the web it is Flutter\'s own provider, at the platform\'s first route',
    () {
      TestWidgetsFlutterBinding.ensureInitialized();
      final provider = pageRouteInformationProvider();
      addTearDown(provider.dispose);
      expect(provider.runtimeType, PlatformRouteInformationProvider);
      expect(provider.value.uri.toString(), '/');
    },
  );

  testWidgets('the first route and its state come from the address', (
    tester,
  ) async {
    final history = _History(
      '/orders/7?tab=lines',
      state: {'caneyRouteState': '{"scroll":120}'},
    );
    final (delegate, _) = await _app(tester, history);
    expect(delegate.given.single.route, '/orders/7?tab=lines');
    expect(delegate.given.single.state, {'scroll': 120});
    expect(find.text('/orders/7?tab=lines'), findsOneWidget);
    expect(history.pushes, 0);
  });

  testWidgets(
    'a navigation adds one entry, a replacement and the same route none',
    (tester) async {
      final history = _History('/');
      final (delegate, _) = await _app(tester, history);
      final context = tester.element(find.byType(Text));

      delegate.show('/orders', state: 1);
      await tester.pump();
      expect(history.pushes, 1);
      expect(history.route, '/orders');
      expect(history.state, {'caneyRouteState': '1'});

      // The same route with another state: the entry is replaced.
      delegate.show('/orders', state: 2);
      await tester.pump();
      expect(history.pushes, 1);
      expect(history.state, {'caneyRouteState': '2'});

      Router.neglect(context, () => delegate.show('/orders/7'));
      await tester.pump();
      expect(history.pushes, 1);
      expect(history.route, '/orders/7');

      Router.navigate(context, () => delegate.show('/orders/7'));
      await tester.pump();
      expect(
        history.pushes,
        2,
        reason: 'navigate adds one even for the same route',
      );

      delegate.show('/runs?b=2&a=1');
      await tester.pump();
      expect(history.pushes, 3);
      delegate.show('/runs?a=1&b=2');
      await tester.pump();
      expect(
        history.pushes,
        3,
        reason: 'the same query in another order is the same route',
      );
      expect(history.entries.length, 4);
    },
  );

  testWidgets(
    'back and forward give the app the route and its state, and write nothing',
    (tester) async {
      final history = _History('/');
      final (delegate, provider) = await _app(tester, history);
      delegate.show('/a', state: {'n': 1});
      await tester.pump();
      delegate.show('/b', state: {'n': 2});
      await tester.pump();
      final (pushes, replaces) = (history.pushes, history.replaces);

      history.go(-1);
      await tester.pump();
      expect(delegate.shown?.route, '/a');
      expect(delegate.shown?.state, {'n': 1});
      expect(provider.value.uri.toString(), '/a');
      history.go(-1);
      await tester.pump();
      expect(delegate.shown?.route, '/');
      history.go(2);
      await tester.pump();
      expect(delegate.shown?.route, '/b');
      expect(delegate.shown?.state, {'n': 2});
      expect((history.pushes, history.replaces), (pushes, replaces));
      expect(history.entries.length, 3);
    },
  );

  testWidgets(
    'an address typed by the person is the app\'s route, with no state',
    (tester) async {
      final history = _History('/');
      final (delegate, _) = await _app(tester, history);
      history.type('/runs/3');
      await tester.pump();
      expect(delegate.shown, (route: '/runs/3', state: null));
      expect(history.pushes, 0);
      expect(history.entries.length, 2);
    },
  );

  testWidgets('what another script keeps in the entry\'s state stays', (
    tester,
  ) async {
    final history = _History('/', state: {'scrollY': 40});
    final (delegate, _) = await _app(tester, history);
    expect(delegate.given.single.state, isNull);
    Router.neglect(
      tester.element(find.byType(Text)),
      () => delegate.show('/', state: 'kept'),
    );
    await tester.pump();
    expect(history.state, {'scrollY': 40, 'caneyRouteState': '"kept"'});
    Router.neglect(
      tester.element(find.byType(Text)),
      () => delegate.show('/', state: null),
    );
    await tester.pump();
    expect(history.state, {'scrollY': 40});
  });

  testWidgets(
    'a state another script keeps that is not an object is left as it is',
    (tester) async {
      final history = _History('/', state: 'theirs');
      final (delegate, _) = await _app(tester, history);
      Router.neglect(
        tester.element(find.byType(Text)),
        () => delegate.show('/x', state: 'mine'),
      );
      await tester.pump();
      expect(history.route, '/x');
      expect(history.state, 'theirs');
    },
  );

  testWidgets(
    'with no address the app navigates and nothing is read or written',
    (tester) async {
      final (delegate, provider) = await _app(tester, null);
      expect(delegate.given.single.route, '/');
      delegate.show('/orders');
      await tester.pump();
      expect(provider.value.uri.toString(), '/orders');
      expect(find.text('/orders'), findsOneWidget);
    },
  );

  testWidgets('the route is written with its encoding as the router gave it', (
    tester,
  ) async {
    final history = _History('/');
    final (delegate, _) = await _app(tester, history);
    delegate.show('/files/a%2Fb?q=x%20y#part');
    await tester.pump();
    expect(history.route, '/files/a%2Fb?q=x%20y#part');
  });

  testWidgets('dispose lets go of the address\'s listener', (tester) async {
    final history = _History('/');
    final provider = addressRouteInformationProvider(history);
    expect(history.listeners, 1);
    provider.dispose();
    expect(history.listeners, 0);
  });

  test('the files every platform reaches use nothing of the web', () {
    for (final name in ['page_address', 'page_address_io']) {
      final text = File('lib/src/windows/$name.dart').readAsStringSync();
      for (final web in ['dart:js_interop', 'dart:ui_web', 'package:web']) {
        expect(text, isNot(contains(web)), reason: '$name: $web');
      }
    }
    expect(
      File('lib/src/windows/page_address.dart').readAsStringSync(),
      contains("if (dart.library.js_interop) 'page_address_web.dart'"),
    );
  });

  test('an address that is no URI starts the app at /, and one typed later does not throw', () {
    for (final bad in ['//x:y', '//[']) {
      final history = _History(bad);
      final provider = addressRouteInformationProvider(history);
      expect(provider.value.uri.toString(), '/', reason: bad);
      provider.dispose();
    }
    final history = _History('/');
    final provider = addressRouteInformationProvider(history);
    history.type('//x:y');
    expect(provider.value.uri.toString(), '/');
    provider.dispose();
  });

  test('a query that is not UTF-8 is a route like another', () {
    for (final first in ['/search?q=%E9', '/search?q=caf%C3%A9']) {
      final history = _History(first);
      final provider = addressRouteInformationProvider(history);
      provider.routerReportsNewRouteInformation(
        RouteInformation(uri: Uri.parse(first)),
      );
      expect(history.pushes + history.replaces, 0, reason: first);
      provider.routerReportsNewRouteInformation(
        RouteInformation(uri: Uri.parse('/search?q=%E8')),
      );
      expect(history.route, '/search?q=%E8');
      provider.dispose();
    }
  });
}
