import 'dart:async';

import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// What an app shows: an address, and what it shows that the address may say nothing of.
final class _Screen extends ChangeNotifier {
  _Screen([String route = '/']) : at = Uri.parse(route);

  Uri at;
  bool loaded = true;
  bool detail = false;
  bool sheet = false;
  final backs = <String>[];

  void go(String address) {
    at = Uri.parse(address);
    notifyListeners();
  }

  void set({bool? loaded, bool? detail}) {
    this.loaded = loaded ?? this.loaded;
    this.detail = detail ?? this.detail;
    notifyListeners();
  }
}

/// A sheet that no `maybePop` takes: it lets the pop by to whatever is under it.
final class _LetsBy extends PopupRoute<void> {
  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => false;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  RoutePopDisposition get popDisposition => RoutePopDisposition.bubble;

  @override
  Widget buildPage(BuildContext context, _, _) => const Text('over');
}

void main() {
  late TestPageAddress history;
  late _Screen screen;
  late ScreenAddress address;
  late BuildContext context;

  AddressStep listed(Uri from, Uri to) => from.path == to.path
      ? AddressStep.replace
      : to.path == '/'
      ? AddressStep.back
      : AddressStep.enter;

  Future<void> run(
    WidgetTester tester,
    Widget Function(BuildContext context) home, {
    Uri? Function()? shown,
    AddressStep Function(Uri from, Uri to)? step,
  }) async {
    final of = screen;
    address = ScreenAddress(
      information: addressRouteInformationProvider(history),
      follows: true,
      changes: of,
      shown: shown ?? () => of.at,
      show: (uri) => of.go('$uri'),
      step: step ?? listed,
      home: (_) => ListenableBuilder(
        listenable: of,
        builder: (built, _) {
          context = built;
          return home(built);
        },
      ),
    );
    final made = address;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      made.dispose();
    });
    await tester.pumpWidget(MaterialApp.router(routerConfig: address.config));
    await tester.pumpAndSettle();
  }

  Future<void> start(
    WidgetTester tester,
    Widget Function(BuildContext context) home, {
    AddressStep Function(Uri from, Uri to)? step,
  }) {
    history = TestPageAddress();
    screen = _Screen();
    return run(tester, home, step: step);
  }

  Future<void> go(WidgetTester tester, String to) async {
    screen.go(to);
    await tester.pumpAndSettle();
  }

  Future<void> set(WidgetTester tester, {bool? loaded, bool? detail}) async {
    screen.set(loaded: loaded, detail: detail);
    await tester.pumpAndSettle();
  }

  Future<void> browserBack(WidgetTester tester) async {
    history.personBack();
    await tester.pumpAndSettle();
  }

  void narrow(WidgetTester tester, double width) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 800);
    addTearDown(tester.view.reset);
  }

  Widget detailStep({bool? hasEntry}) => BackHandler(
    hasEntry: hasEntry,
    onBack: screen.detail
        ? () {
            screen.backs.add('detail');
            screen.set(detail: false);
          }
        : null,
    child: Scaffold(body: Text('at ${screen.at} ${screen.detail}')),
  );

  group("a step deep in the app's own navigator", () {
    Widget nested(BuildContext _) => Navigator(
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        builder: (_) => ListenableBuilder(
          listenable: screen,
          builder: (_, _) => detailStep(),
        ),
      ),
    );

    testWidgets("is asked by the browser's Back that was counted as its", (
      tester,
    ) async {
      await start(tester, nested);
      await go(tester, '/a');
      await set(tester, detail: true);
      await browserBack(tester);
      expect(screen.backs, ['detail']);
      expect(history.routes, ['/', '>/a']);
      await browserBack(tester);
      expect('${screen.at}', '/');
    });
  });

  testWidgets('a Back nobody takes goes by the history', (tester) async {
    await start(tester, (_) => const Scaffold());
    await go(tester, '/a');
    unawaited(Navigator.of(context).push<void>(_LetsBy()));
    await tester.pumpAndSettle();
    await browserBack(tester);
    expect('${screen.at}', '/');
    expect(history.routes, ['>/', '/a']);
  });

  group('a step that says whether it has an entry', () {
    // The channel's BackHandler comes with its content, a moment after the address.
    Widget loading(BuildContext _, {bool? hasEntry}) {
      if (!screen.at.path.startsWith('/channel/')) {
        return const Scaffold(body: Text('list'));
      }
      if (!screen.loaded) return const Scaffold(body: Text('loading'));
      return BackHandler(
        key: ValueKey(screen.at),
        hasEntry: hasEntry,
        onBack: () {
          screen.backs.add('list');
          screen.go('/');
        },
        child: Scaffold(body: Text('at ${screen.at}')),
      );
    }

    Future<void> watched(WidgetTester tester, {bool? hasEntry}) async {
      await start(tester, (context) => loading(context, hasEntry: hasEntry));
      for (final to in ['/channel/1', '/channel/2']) {
        screen.loaded = false;
        await go(tester, to);
        await set(tester, loaded: true);
      }
    }

    testWidgets('leaves the Back to the history though it came late', (
      tester,
    ) async {
      await watched(tester, hasEntry: true);
      await browserBack(tester);
      expect('${screen.at}', '/channel/1');
      expect(screen.backs, isEmpty);
    });

    // As the app is loaded again, `shown` null until what was asked is there.
    Future<void> reloaded(WidgetTester tester, {bool? hasEntry}) async {
      await watched(tester, hasEntry: true);
      await tester.pumpWidget(const SizedBox());
      screen = _Screen('/channel/2')..loaded = false;
      final now = screen;
      await run(
        tester,
        (context) => loading(context, hasEntry: hasEntry),
        shown: () => now.loaded ? now.at : null,
      );
      await set(tester, loaded: true);
    }

    testWidgets('need not say so for what loads while shown is null', (
      tester,
    ) async {
      await reloaded(tester);
      await browserBack(tester);
      expect('${screen.at}', '/channel/1');
      expect(screen.backs, isEmpty);
    });

    testWidgets('has its Back called where it says it has none', (
      tester,
    ) async {
      await reloaded(tester, hasEntry: false);
      await browserBack(tester);
      expect(screen.backs, ['list']);
    });
  });

  group("a ListDetail's detail", () {
    Widget list(BuildContext _, {String path = '/'}) => Scaffold(
      body: ListDetail(
        list: const Text('the list'),
        detail: screen.at.path.startsWith('/item/') || screen.detail
            ? Text('at ${screen.at}')
            : null,
        empty: const Text('empty'),
        onClose: () {
          screen.backs.add('closed');
          screen.detail = false;
          screen.go(path);
        },
      ),
    );

    testWidgets('opened beside keeps its entry as the window narrows', (
      tester,
    ) async {
      narrow(tester, 1200);
      await start(tester, list);
      await go(tester, '/item/1');
      await go(tester, '/item/2');
      tester.view.physicalSize = const Size(400, 800);
      await tester.pumpAndSettle();
      await browserBack(tester);
      expect('${screen.at}', '/item/1');
      expect(screen.backs, isEmpty);
    });

    testWidgets('that the address knows nothing of has none as the window '
        'narrows', (tester) async {
      narrow(tester, 1200);
      await start(tester, (context) => list(context, path: '/a'));
      await go(tester, '/a');
      await set(tester, detail: true);
      tester.view.physicalSize = const Size(400, 800);
      await tester.pumpAndSettle();
      await browserBack(tester);
      expect(screen.backs, ['closed']);
      expect(history.routes, ['/', '>/a']);
    });
  });

  group('a step whose address replaced the one before', () {
    testWidgets('is closed by Back and the address goes back: a ListDetail', (
      tester,
    ) async {
      narrow(tester, 400);
      await start(
        tester,
        (_) => Scaffold(
          body: screen.at.path == '/mail'
              ? ListDetail(
                  list: const Text('the list'),
                  detail: screen.at.hasQuery ? const Text('the mail') : null,
                  onClose: () => screen.go('/mail'),
                )
              : const Text('start'),
        ),
      );
      await go(tester, '/mail');
      await go(tester, '/mail?item=3');
      expect(history.routes, ['/', '>/mail?item=3']);
      await browserBack(tester);
      expect('${screen.at}', '/mail');
      expect(history.routes, ['/', '>/mail']);
    });

    Future<void> asked(
      WidgetTester tester, {
      AddressStep Function(Uri from, Uri to)? step,
      bool Function(ShellDismissal cause)? dismissible,
    }) async {
      await start(tester, (_) => const Scaffold(), step: step);
      await go(tester, '/list');
      unawaited(
        showShellDialog<void>(
          context,
          dismissible: dismissible,
          builder: (_) => const ShellDialog(title: 'Asks', body: Text('body')),
        ),
      );
      await go(tester, '/list?dialog=new');
      expect(history.routes, ['/', '>/list?dialog=new']);
    }

    testWidgets('a dialog the app tells the address of', (tester) async {
      await asked(tester);
      await browserBack(tester);
      expect(find.text('Asks'), findsNothing);
      expect('${screen.at}', '/list');
      expect(history.routes, ['/', '>/list']);
    });

    testWidgets('is written back with no entry, whatever the app says of the '
        'way back', (tester) async {
      await asked(
        tester,
        step: (from, to) =>
            to.hasQuery ? AddressStep.replace : AddressStep.enter,
      );
      await browserBack(tester);
      expect('${screen.at}', '/list');
      expect(history.routes, ['/', '>/list']);
    });

    testWidgets('keeps its address while it is held', (tester) async {
      await asked(tester, dismissible: (_) => false);
      await browserBack(tester);
      expect(find.text('Asks'), findsOneWidget);
      expect('${screen.at}', '/list?dialog=new');
      expect(history.routes, ['/', '>/list?dialog=new']);
    });

    testWidgets('not one whose address changed only later', (tester) async {
      await start(tester, (_) => detailStep());
      await go(tester, '/a');
      await set(tester, detail: true);
      await go(tester, '/a?sort=age');
      await browserBack(tester);
      expect(screen.backs, ['detail']);
      expect(history.routes, ['/', '>/a?sort=age']);
    });

    testWidgets('a dialog over a PageStack', (tester) async {
      history = TestPageAddress();
      final stack = PageStack<String>(
        foot: '/',
        address: Uri.parse,
        read: (uri) => '$uri',
      );
      final config = stack.config(
        information: addressRouteInformationProvider(history),
        follows: true,
        home: (_) => Navigator(
          pages: [
            for (final entry in stack.pages)
              MaterialPage<void>(
                key: entry.key,
                child: Builder(
                  builder: (built) {
                    context = built;
                    return Scaffold(body: Text('page ${entry.page}'));
                  },
                ),
              ),
          ],
          onDidRemovePage: (page) => stack.removed(page.key!),
        ),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        stack.dispose();
      });
      await tester.pumpWidget(MaterialApp.router(routerConfig: config));
      await tester.pumpAndSettle();
      unawaited(stack.push('/list'));
      await tester.pumpAndSettle();
      unawaited(
        showDialog<void>(
          context: context,
          builder: (_) => const AlertDialog(title: Text('Asks')),
        ),
      );
      stack.replace('/list?dialog=new');
      await tester.pumpAndSettle();
      await browserBack(tester);
      expect(find.text('Asks'), findsNothing);
      expect(stack.top.page, '/list');
      expect(history.routes, ['/', '>/list']);
    });
  });

  testWidgets('an address typed closes what only a BackHandler keeps open', (
    tester,
  ) async {
    await start(tester, (_) => const Scaffold());
    await go(tester, '/a');
    unawaited(
      showDialog<void>(
        context: context,
        builder: (_) => BackHandler(
          onBack: () => screen.backs.add('step'),
          child: const AlertDialog(title: Text('Asks')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    history.type('/b');
    await tester.pumpAndSettle();
    expect(find.text('Asks'), findsNothing);
    expect(screen.backs, isEmpty);
  });

  testWidgets(
    'a dialog open as the app goes back to an address is shown at it',
    (tester) async {
      await start(tester, (_) => const Scaffold());
      await go(tester, '/a');
      await go(tester, '/a/b');
      unawaited(
        showDialog<void>(
          context: context,
          builder: (_) => const AlertDialog(title: Text('Asks')),
        ),
      );
      await tester.pumpAndSettle();
      // Up, which the browser does by a step back.
      await go(tester, '/a');
      await go(tester, '/c');
      history.type('/a');
      await tester.pumpAndSettle();
      expect('${screen.at}', '/a');
      expect(find.text('Asks'), findsOneWidget);
    },
  );

  testWidgets("a sheet in a PageStack's own navigator closes at Back", (
    tester,
  ) async {
    history = TestPageAddress();
    final stack = PageStack<String>(
      foot: '/',
      address: Uri.parse,
      read: (uri) => uri.path,
    );
    late BuildContext inner;
    final config = stack.config(
      information: addressRouteInformationProvider(history),
      follows: true,
      home: (_) => Navigator(
        pages: [
          for (final entry in stack.pages)
            MaterialPage<void>(
              key: entry.key,
              child: Builder(
                builder: (built) {
                  inner = built;
                  return Scaffold(body: Text('page ${entry.page}'));
                },
              ),
            ),
        ],
        onDidRemovePage: (page) => stack.removed(page.key!),
      ),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      stack.dispose();
    });
    await tester.pumpWidget(MaterialApp.router(routerConfig: config));
    await tester.pumpAndSettle();
    unawaited(stack.push('/1'));
    await tester.pumpAndSettle();
    unawaited(
      showModalBottomSheet<void>(
        context: inner,
        builder: (_) => const Text('over'),
      ),
    );
    await tester.pumpAndSettle();
    await browserBack(tester);
    expect(find.text('over'), findsNothing);
    expect(stack.top.page, '/1');
    expect(history.routes, ['/', '>/1']);
  });

  group('in a ShellFrame', () {
    late ShellFrameController frame;

    Future<void> framed(WidgetTester tester) async {
      frame = ShellFrameController();
      final layout = ShellLayout();
      addTearDown(layout.dispose);
      await start(
        tester,
        (_) => ShellFrame(
          controller: frame,
          layout: layout,
          sections: [
            for (final id in ['a', 'b'])
              AppSection(
                id: id,
                label: id,
                icon: Icons.play_arrow,
                main: (_) => ListenableBuilder(
                  listenable: screen,
                  builder: (_, _) => detailStep(),
                ),
              ),
          ],
        ),
      );
    }

    testWidgets("the browser's Back closes the open drawer", (tester) async {
      narrow(tester, 700);
      await framed(tester);
      await go(tester, '/a');
      frame.frame!.openNavigation();
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      await browserBack(tester);
      expect(find.byType(Drawer), findsNothing);
      expect(history.routes, ['/', '>/a']);
    });

    testWidgets("the browser's Back goes past a section's step that has an "
        'entry', (tester) async {
      await framed(tester);
      await go(tester, '/a');
      screen.detail = true;
      await go(tester, '/a/1');
      await browserBack(tester);
      expect(screen.backs, isEmpty);
      expect('${screen.at}', '/a');
    });
  });

  group("the app's own answer to a Back", () {
    AddressStep passes(Uri from, Uri to) =>
        to.path == '/' ? AddressStep.back : AddressStep.pass;

    testWidgets('stands: a filter changed while a detail is open', (
      tester,
    ) async {
      await start(tester, (_) {
        final query = {...screen.at.queryParameters};
        final open = query.remove('item') != null;
        final closed = Uri(
          path: '/mail',
          queryParameters: query.isEmpty ? null : query,
        );
        return BackHandler(
          onBack: open ? () => screen.go('$closed') : null,
          child: const Scaffold(),
        );
      });
      await go(tester, '/mail');
      await go(tester, '/mail?item=3');
      await go(tester, '/mail?item=3&sort=date');
      await browserBack(tester);
      expect('${screen.at}', '/mail?sort=date');
      expect(history.routes, ['/', '>/mail?sort=date']);
    });

    testWidgets('stands: the list, from a channel that was passed to', (
      tester,
    ) async {
      await start(
        tester,
        (_) => screen.at.path == '/'
            ? const Scaffold()
            : BackHandler(
                key: ValueKey(screen.at),
                onBack: () => screen.go('/'),
                child: const Scaffold(),
              ),
        step: passes,
      );
      await go(tester, '/channel/1');
      await go(tester, '/channel/2');
      await browserBack(tester);
      expect('${screen.at}', '/');
      expect(history.routes, ['>/', '/channel/2']);
    });

    testWidgets("to what was there before takes the entry's place", (
      tester,
    ) async {
      await start(
        tester,
        (_) => BackHandler(
          onBack: screen.at.hasQuery ? () => screen.go('/channel/1') : null,
          child: const Scaffold(),
        ),
        step: passes,
      );
      await go(tester, '/channel/1');
      await go(tester, '/channel/1?info=1');
      await browserBack(tester);
      expect(history.routes, ['/', '>/channel/1']);
      await browserBack(tester);
      expect('${screen.at}', '/');
    });
  });

  group('forget', () {
    testWidgets('has no address of before shown again', (tester) async {
      await start(tester, (_) => const Scaffold());
      await go(tester, '/mail');
      unawaited(
        showDialog<void>(
          context: context,
          builder: (_) => const AlertDialog(title: Text('of one')),
        ),
      );
      await go(tester, '/mail?dialog=new');
      address.forget();
      await go(tester, '/sign-in');
      await browserBack(tester);
      expect(find.text('of one'), findsNothing);
      expect('${screen.at}', '/sign-in');
    });

    testWidgets('has a dialog of before close at an address come to', (
      tester,
    ) async {
      await start(tester, (_) => const Scaffold());
      await go(tester, '/settings');
      unawaited(
        showDialog<void>(
          context: context,
          builder: (_) => const AlertDialog(title: Text('of one')),
        ),
      );
      await tester.pumpAndSettle();
      await go(tester, '/sign-in');
      address.forget();
      history.type('/settings');
      await tester.pumpAndSettle();
      expect(find.text('of one'), findsNothing);
    });

    testWidgets("of a PageStack is its address's too", (tester) async {
      history = TestPageAddress();
      final stack = PageStack<String>(
        foot: '/',
        address: Uri.parse,
        read: (uri) => uri.path,
      );
      final config = stack.config(
        information: addressRouteInformationProvider(history),
        follows: true,
        home: (_) => Builder(
          builder: (built) {
            context = built;
            return KeyedSubtree(key: stack.top.key, child: const Scaffold());
          },
        ),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        stack.dispose();
      });
      await tester.pumpWidget(MaterialApp.router(routerConfig: config));
      await tester.pumpAndSettle();
      unawaited(stack.push('/settings'));
      await tester.pumpAndSettle();
      unawaited(
        showDialog<void>(
          context: context,
          builder: (_) => const AlertDialog(title: Text('of one')),
        ),
      );
      await tester.pumpAndSettle();
      stack.showFoot('/sign-in');
      await tester.pumpAndSettle();
      stack.forget();
      await tester.pumpAndSettle();
      history.type('/settings');
      await tester.pumpAndSettle();
      expect(find.text('of one'), findsNothing);
    });
  });
}
