import 'dart:async';
import 'dart:math';

import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Random walks of a person's steps and an app's over a browser's history, with what must hold after each.
///
/// A longer run: `--dart-define=CANEY_WALKS=5000`. One walk again: `--dart-define=CANEY_SEED=<the seed it printed>`.
const _walks = int.fromEnvironment('CANEY_WALKS', defaultValue: 60);
const _seed = int.fromEnvironment('CANEY_SEED', defaultValue: -1);
const _steps = 40;

const _home = ValueKey('home');

/// A page with no transition: a walk has thousands of them.
final class _Still extends Page<void> {
  const _Still({required LocalKey super.key, required this.child});

  final Widget child;

  @override
  Route<void> createRoute(BuildContext context) => PageRouteBuilder<void>(
    settings: this,
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (context, _, _) =>
        (ModalRoute.settingsOf(context)! as _Still).child,
  );
}

/// The app a walk is over.
abstract class _App {
  RouterConfig<RouteInformation> get config;

  /// The address of what is on the screen.
  String get shown;

  /// How many things lie under what is shown, which a Back takes one at a time.
  int get under;

  /// Addresses a person may type.
  List<String> get addresses;

  /// The app's own steps, by name.
  Map<String, void Function(Random random)> get steps;

  /// Whether what is shown lets itself not be left.
  bool get refuses;

  /// What must hold of the app's own after each step.
  void check();

  void dispose();

  /// Dialogs open over the home.
  int dialogs = 0;

  BuildContext get overlay;

  void ask() {
    dialogs++;
    unawaited(
      Navigator.of(overlay)
          .push(
            RawDialogRoute<void>(
              transitionDuration: Duration.zero,
              pageBuilder: (_, _, _) => const Text('Asks'),
            ),
          )
          .whenComplete(() => dialogs--),
    );
  }

  /// A pop of the app's own, with a dialog open or not.
  void pop() => Navigator.of(overlay).pop();
}

final class _Stack extends _App {
  _Stack(TestPageAddress history) {
    stack = PageStack<String>(
      foot: '/',
      address: Uri.parse,
      read: (uri) => switch (uri.pathSegments) {
        [] || ['films'] || ['music'] || ['edit'] => '$uri',
        ['item', _] || ['item', _, 'play'] => '$uri',
        _ => null,
      },
      under: (page) => switch (Uri.parse(page).pathSegments) {
        [] || ['films'] || ['music'] => const [],
        ['item', final id, 'play'] => ['/', '/item/$id'],
        _ => const ['/'],
      },
    );
    config = stack.config(
      information: addressRouteInformationProvider(history),
      follows: true,
      home: (context) {
        _context = context;
        return KeyedSubtree(
          key: _home,
          child: Navigator(
            key: _pages,
            pages: [
              for (final entry in stack.pages)
                _Still(
                  key: entry.key,
                  child: PopScope(
                    // Unsaved: the first Back saves and stays.
                    canPop: entry.held != 'unsaved',
                    onPopInvokedWithResult: (popped, _) {
                      if (!popped) entry.held = null;
                    },
                    child: Text(entry.page),
                  ),
                ),
            ],
            onDidRemovePage: (page) => stack.removed(page.key!),
          ),
        );
      },
    );
  }

  late final PageStack<String> stack;
  @override
  late final RouterConfig<RouteInformation> config;
  final _pages = GlobalKey<NavigatorState>();
  late BuildContext _context;
  final _closed = <StackPage<String>>{};
  final _seen = <StackPage<String>>{};

  @override
  BuildContext get overlay => Navigator.of(_context).overlay!.context;

  @override
  String get shown => stack.top.page;

  @override
  bool get refuses => stack.top.held == 'unsaved';

  @override
  int get under =>
      stack.pages.length -
      1 +
      stack.pages.where((page) => page.held == 'unsaved').length;

  @override
  List<String> get addresses => const [
    '/',
    '/films',
    '/music',
    '/item/1',
    '/item/2',
    '/item/1/play',
    '/edit',
    '/nothing',
  ];

  String _any(Random random, List<String> of) => of[random.nextInt(of.length)];

  @override
  late final Map<String, void Function(Random random)> steps = {
    'push': (random) => unawaited(
      stack.push(_any(random, const ['/item/1', '/item/2', '/item/3'])),
    ),
    'push two': (random) {
      unawaited(stack.push('/item/4'));
      unawaited(stack.push('/item/4/play'));
    },
    'edit': (_) => unawaited(stack.push('/edit', held: 'unsaved')),
    'foot': (random) =>
        stack.showFoot(_any(random, const ['/', '/films', '/music'])),
    'filter': (random) => stack.replace(
      '${Uri.parse(stack.top.page).path}?v=${random.nextInt(3)}',
    ),
    'take off': (random) =>
        stack.removed(stack.pages[random.nextInt(stack.pages.length)].key),
    'pop page': (_) => _pages.currentState?.maybePop(),
    'ask': (_) => ask(),
    'pop': (_) => pop(),
  };

  @override
  void check() {
    for (final page in stack.pages) {
      if (_seen.add(page)) {
        unawaited(page.closed.then((_) => _closed.add(page)));
      }
      expect(_closed, isNot(contains(page)), reason: 'a closed page came back');
    }
  }

  @override
  void dispose() => stack.dispose();
}

final class _Screens extends _App {
  _Screens(TestPageAddress history) {
    address = ScreenAddress(
      information: addressRouteInformationProvider(history),
      follows: true,
      step: (from, to) => to.path == '/'
          ? AddressStep.back
          : from.path == to.path
          ? AddressStep.replace
          : to.path.startsWith('/channel/')
          ? AddressStep.pass
          : AddressStep.enter,
      changes: screen,
      shown: () => Uri.parse(screen.value),
      show: (uri) {
        if (addresses.contains(uri.path)) screen.value = '$uri';
      },
      home: (context) {
        _context = context;
        return ValueListenableBuilder(
          key: _home,
          valueListenable: screen,
          builder: (context, at, _) => PopScope(
            // A channel's Back goes to the list.
            canPop: !at.startsWith('/channel/'),
            onPopInvokedWithResult: (popped, _) {
              if (!popped) screen.value = '/';
            },
            child: Text(at),
          ),
        );
      },
    );
  }

  final screen = ValueNotifier('/');
  late final ScreenAddress address;
  late BuildContext _context;

  @override
  RouterConfig<RouteInformation> get config => address.config;

  @override
  BuildContext get overlay => Navigator.of(_context).overlay!.context;

  @override
  String get shown => screen.value;

  @override
  bool get refuses => screen.value.startsWith('/channel/');

  @override
  int get under => screen.value.startsWith('/channel/') ? 1 : 0;

  @override
  List<String> get addresses => const [
    '/',
    '/guide',
    '/settings',
    '/channel/1',
    '/channel/2',
    '/channel/3',
  ];

  @override
  late final Map<String, void Function(Random random)> steps = {
    'go': (random) =>
        screen.value = addresses[random.nextInt(addresses.length)],
    'channel': (random) => screen.value = '/channel/${1 + random.nextInt(3)}',
    'filter': (random) =>
        screen.value = '${Uri.parse(screen.value).path}?v=${random.nextInt(3)}',
    'ask': (_) => ask(),
    'pop': (_) => pop(),
  };

  @override
  void check() {}

  @override
  void dispose() => address.dispose();
}

/// One walk: a history, the app over it, and what was done.
final class _Walk {
  _Walk(this.tester, this.make, this.seed, {required this.navigation})
    : random = Random(seed);

  final WidgetTester tester;
  final _App Function(TestPageAddress history) make;
  final int seed;
  final bool navigation;
  final Random random;
  final log = <String>[];

  late TestPageAddress history;
  late _App app;

  /// A script added an entry the app was not told of: the address is not the app's until it writes or is told.
  bool foreignShown = false;
  int _writes = 0;

  TestPageAddress _begin() {
    // Without the Navigation API a browser's limit is what the library takes it to be, so the history starts near it.
    final full = !navigation && random.nextInt(5) == 0;
    final before = full ? 40 + random.nextInt(9) : 1;
    final made = TestPageAddress('/elsewhere')
      ..entries.addAll([
        for (var i = 1; i < before; i++) ('/elsewhere', null),
        ('/', null),
      ])
      ..at = before
      ..foreign = before
      ..navigation = navigation;
    if (full) {
      made.limit = 50;
    } else if (navigation && random.nextInt(4) == 0) {
      made.limit = before + 3 + random.nextInt(6);
    }
    return made;
  }

  Future<void> _load() async {
    app = make(history);
    history.listen(() => foreignShown = false);
    await tester.pumpWidget(
      WidgetsApp.router(
        color: const Color(0xFF000000),
        routerConfig: app.config,
      ),
    );
    await tester.pumpAndSettle();
    _writes = history.pushes + history.replaces;
    foreignShown = false;
  }

  Future<void> _close() async {
    await tester.pumpWidget(const SizedBox());
    app.dispose();
    await tester.pump();
  }

  Future<void> _settle() async {
    await tester.pumpAndSettle();
    // A browser that does not answer is given up on.
    if (history.waiting == 0) {
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    }
    final writes = history.pushes + history.replaces;
    if (writes != _writes) foreignShown = false;
    _writes = writes;
  }

  Future<void> _answerAll() async {
    history.holds = false;
    while (history.waiting > 0) {
      history.answer();
      await tester.pumpAndSettle();
    }
    await _settle();
  }

  void _check({required String after}) {
    expect(tester.takeException(), isNull);
    expect(find.byKey(_home), findsOneWidget, reason: 'the home is gone');
    app.check();
    if (history.waiting == 0 && !history.left && !foreignShown) {
      expect(history.route, app.shown, reason: 'the address is not the screen');
    }
  }

  /// A step of the person's or the browser's, which without the Navigation API
  /// is not made while a step of the app's is under way: there the two cannot be
  /// told apart.
  bool get _free => navigation || history.waiting == 0;

  Future<String?> _step() async {
    final kind = random.nextInt(100);
    if (kind < 40) {
      final names = app.steps.keys.toList();
      final name = names[random.nextInt(names.length)];
      app.steps[name]!(random);
      return name;
    }
    if (kind < 55) {
      await app.config.routerDelegate.popRoute();
      await tester.pumpAndSettle();
      expect(history.left, isFalse, reason: "the app's Back left the app");
      return "the app's Back";
    }
    if (kind < 60) {
      // A browser answers within the time it is given.
      while (history.waiting > 0) {
        history.answer();
        await tester.pumpAndSettle();
      }
      await tester.pump(const Duration(seconds: 6));
      return 'time';
    }
    if (kind < 63) {
      history.holds = !history.holds;
      return 'holds ${history.holds}';
    }
    if (kind < 68) {
      if (history.waiting == 0) return null;
      history.answer();
      return 'answer';
    }
    if (!_free) return null;
    if (kind < 76) {
      final steps = random.nextInt(5) == 0 ? 2 + random.nextInt(2) : 1;
      history.personBack(steps);
      return "the browser's Back $steps";
    }
    if (kind < 82) {
      history.personForward();
      return 'Forward';
    }
    if (kind < 88) {
      final to = app.addresses[random.nextInt(app.addresses.length)];
      history.type(to);
      return 'typed $to';
    }
    if (kind < 90) {
      history.scriptPush('/script');
      foreignShown = true;
      return "a script's push";
    }
    if (kind < 92) {
      final to = random.nextBool()
          ? history.route
          : app.addresses[random.nextInt(app.addresses.length)];
      history.locationReplace(to);
      return 'replaced in place with $to';
    }
    if (kind < 94) {
      history.clearState();
      return 'state cleared';
    }
    if (kind < 97) {
      if (history.waiting > 0 || foreignShown) return null;
      await _close();
      await _load();
      return 'reload';
    }
    return _backAndForward();
  }

  /// Forward after Back shows what was there.
  Future<String?> _backAndForward() async {
    await _answerAll();
    // A screen that lets itself not be left takes the Back for its own.
    if (foreignShown || app.refuses) return null;
    final was = app.shown;
    final at = history.at;
    history.personBack();
    await _settle();
    if (history.at == at) return null;
    history.personForward();
    await _settle();
    expect(app.shown, was, reason: 'Forward shows another');
    return 'Back and Forward';
  }

  /// Pressing the app's Back leaves in the end, in no more presses than there
  /// is under what is shown.
  Future<void> _leave() async {
    await _answerAll();
    var most = app.under + app.dialogs;
    history.takeChanged();
    var presses = 0;
    log.add(
      'leaving: ${app.shown}, under ${app.under}, dialogs ${app.dialogs} '
      '${history.routes.sublist(history.foreign - 1)}',
    );
    while (await app.config.routerDelegate.popRoute()) {
      presses++;
      await _settle();
      // Under an entry another has changed lies what it now shows, and what
      // is under that.
      if (history.takeChanged()) most = presses + app.under + app.dialogs;
      log.add(
        'pressed -> ${app.shown}  '
        '${history.routes.sublist(history.foreign - 1)}',
      );
      expect(history.left, isFalse, reason: "the app's Back left the app");
      expect(presses, lessThanOrEqualTo(most), reason: 'the Back does not end');
      _check(after: "the app's Back");
    }
    expect(app.under, 0, reason: 'something is under, and Back is not taken');
  }

  Future<void> run() async {
    history = _begin();
    await _load();
    try {
      for (var i = 0; i < _steps; i++) {
        final done = await _step();
        if (done == null) continue;
        await _settle();
        log.add(
          '$done -> ${app.shown}  '
          '${history.routes.sublist(history.foreign - 1)}',
        );
        if (history.left) {
          history.personForward(history.foreign - history.at);
          await _close();
          await _load();
          log.add('came back -> ${app.shown}');
        }
        _check(after: done);
      }
      await _leave();
    } catch (error) {
      debugPrint(
        'seed $seed (--dart-define=CANEY_SEED=$seed), '
        'navigation $navigation:\n${log.join('\n')}',
      );
      rethrow;
    }
    await _close();
  }
}

void main() {
  for (final (name, make) in <(String, _App Function(TestPageAddress))>[
    ('pages', _Stack.new),
    ('screens', _Screens.new),
  ]) {
    for (final navigation in [true, false]) {
      testWidgets('random walks over $name, Navigation API: $navigation', (
        tester,
      ) async {
        if (_seed >= 0) {
          await _Walk(tester, make, _seed, navigation: navigation).run();
          return;
        }
        for (var seed = 0; seed < _walks; seed++) {
          await _Walk(tester, make, seed, navigation: navigation).run();
        }
      }, timeout: const Timeout(Duration(hours: 2)));
    }
  }
}
