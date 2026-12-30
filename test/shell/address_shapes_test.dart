import 'dart:async';
import 'dart:math';

import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Apps of random shapes, and a person who presses the browser's Back now and then: each press changes something on the
/// screen, asks somebody, or goes by the history.
///
/// A longer run: `--dart-define=CANEY_WALKS=2000`. One walk again: `--dart-define=CANEY_SEED=<the seed it printed>`.
const _walks = int.fromEnvironment('CANEY_WALKS', defaultValue: 60);
const _seed = int.fromEnvironment('CANEY_SEED', defaultValue: -1);
const _steps = 40;

const _addresses = ['/', '/a', '/a/b', '/a?x=1', '/b'];

/// A sheet that lets a pop by.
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
  Widget buildPage(BuildContext context, _, _) => const SizedBox();
}

/// What is around and in one navigator of the app: a `BackHandler` with a `PopScope` inside it and one around it.
final class _Level {
  _Level(Random random)
    : handler = random.nextInt(4) > 0,
      forwards = random.nextBool(),
      hasEntry = [null, null, true, false][random.nextInt(4)];

  final bool handler;

  /// Whether a `NavigatorPopHandler` is around the navigator under this level.
  final bool forwards;
  final bool? hasEntry;

  bool step = false;
  bool inside = false;
  bool around = false;
}

/// The key of what is at the bottom.
const _bottom = ValueKey('bottom');

/// One level, with a navigator of its own, so that each page of a stack has its own.
class _LevelView extends StatefulWidget {
  const _LevelView(this.app, this.depth);

  final _Walk app;
  final int depth;

  @override
  State<_LevelView> createState() => _LevelViewState();
}

class _LevelViewState extends State<_LevelView> {
  final _navigator = GlobalKey<NavigatorState>();

  Widget _guard(String name, bool Function() holds, Widget child) => PopScope(
    canPop: !holds(),
    onPopInvokedWithResult: (popped, _) {
      if (!popped && holds()) widget.app.asked.add(name);
    },
    child: child,
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final app = widget.app;
      final depth = widget.depth;
      if (depth == app.levels.length) return app._leaf();
      final each = app.levels[depth];
      Widget child = Navigator(
        key: _navigator,
        onGenerateRoute: (_) =>
            MaterialPageRoute<void>(builder: (_) => _LevelView(app, depth + 1)),
      );
      if (each.forwards) {
        child = NavigatorPopHandler<Object?>(
          onPopWithResult: (_) =>
              unawaited(_navigator.currentState!.maybePop()),
          child: child,
        );
      }
      child = _guard('inside $depth', () => each.inside, child);
      if (each.handler) {
        child = BackHandler(
          hasEntry: each.hasEntry,
          onBack: each.step
              ? () {
                  app.asked.add('step $depth');
                  each.step = false;
                  app.changed();
                }
              : null,
          child: child,
        );
      }
      return _guard('around $depth', () => each.around, child);
    },
  );
}

class _Walk extends ChangeNotifier {
  _Walk(this.random)
    : stacked = random.nextInt(3) == 0,
      listed = random.nextInt(3) == 0 {
    framed = !stacked && random.nextInt(3) == 0;
    levels = [for (var i = 0; i <= random.nextInt(3); i++) _Level(random)];
  }

  final Random random;

  /// Over a [PageStack], in a [ShellFrame], with a [ListDetail] at the bottom.
  final bool stacked, listed;
  late final bool framed;
  late final List<_Level> levels;

  Uri at = Uri(path: '/');
  bool detail = false;
  int dialogs = 0;
  final asked = <String>[];
  late BuildContext Function() leaf;
  final layout = ShellLayout();
  final frame = ShellFrameController();
  PageStack<String>? stack;

  String get shape =>
      '${stacked ? 'stack ' : ''}${framed ? 'frame ' : ''}'
      '${listed ? 'list ' : ''}${[for (final each in levels) '${each.handler ? 'handler(${each.hasEntry})' : ''}'
            '${each.forwards ? '>forwards' : '>'}'].join(' ')}';

  /// What a person sees.
  String get seen =>
      '${stack?.pages.map((each) => each.page).join(' ') ?? at} '
      '${levels.map((each) => each.step ? 1 : 0).join()} $detail $dialogs '
      '${find.byType(Drawer).evaluate().length} '
      '${find.text('sheet').evaluate().length}';

  void changed() => notifyListeners();

  Widget _leaf() => Scaffold(
    drawer: const Drawer(),
    body: Builder(
      key: _bottom,
      builder: (_) {
        if (!listed) return const Text('leaf');
        return ListDetail(
          list: const Text('list'),
          detail: detail ? const Text('detail') : null,
          onClose: () {
            asked.add('detail');
            detail = false;
            changed();
          },
        );
      },
    ),
  );

  Widget get home => !framed
      ? _LevelView(this, 0)
      : ShellFrame(
          controller: frame,
          layout: layout,
          sections: [
            for (final id in ['one', 'two'])
              AppSection(
                id: id,
                label: id,
                icon: Icons.play_arrow,
                main: (_) =>
                    id == 'one' ? _LevelView(this, 0) : const Text('two'),
              ),
          ],
        );

  // The person's and the app's steps.

  void go(String address) {
    final stack = this.stack;
    if (stack == null) {
      at = Uri.parse(address);
      changed();
    } else if (random.nextBool()) {
      unawaited(stack.push(address));
    } else if (random.nextBool()) {
      stack.showFoot(address);
    } else {
      stack.replace(address);
    }
  }

  void _dialog(Future<void> open) {
    dialogs++;
    changed();
    unawaited(
      open.whenComplete(() {
        dialogs--;
        changed();
      }),
    );
  }

  void ask(int kind) {
    final root = random.nextBool();
    switch (kind) {
      case 0:
        _dialog(
          showDialog<void>(
            context: leaf(),
            useRootNavigator: root,
            builder: (_) => const AlertDialog(title: Text('plain')),
          ),
        );
      case 1:
        final lets = random.nextBool();
        final holds = random.nextBool();
        _dialog(
          showShellDialog<void>(
            leaf(),
            dismissible: holds
                ? (_) {
                    asked.add('dismissible');
                    return lets;
                  }
                : null,
            builder: (_) =>
                const ShellDialog(title: 'shell', body: Text('body')),
          ),
        );
      case 2:
        var step = true;
        _dialog(
          showShellDialog<void>(
            leaf(),
            dismissible: random.nextBool()
                ? (_) {
                    asked.add('dismissible');
                    return true;
                  }
                : null,
            builder: (_) => StatefulBuilder(
              builder: (context, set) => BackHandler(
                onBack: step
                    ? () => set(() {
                        asked.add('wizard');
                        step = false;
                      })
                    : null,
                child: const ShellDialog(title: 'wizard', body: Text('body')),
              ),
            ),
          ),
        );
      case 3:
        _dialog(
          showModalBottomSheet<void>(
            context: leaf(),
            useRootNavigator: root,
            builder: (_) => const Text('sheet'),
          ),
        );
      default:
        _dialog(Navigator.of(leaf(), rootNavigator: true).push(_LetsBy()));
    }
  }
}

void main() {
  testWidgets('a browser Back always changes something, asks somebody or goes '
      'by the history', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (var walk = 0; walk < (_seed < 0 ? _walks : 1); walk++) {
      final seed = _seed < 0 ? walk : _seed;
      final random = Random(seed);
      final app = _Walk(random);
      final history = TestPageAddress()..navigation = random.nextBool();
      app.leaf = () => tester.element(find.byKey(_bottom).last);
      tester.view.physicalSize = Size(random.nextBool() ? 700 : 1200, 800);
      final done = <String>[];
      late final ScreenAddress address;
      final RouterConfig<RouteInformation> config;
      if (app.stacked) {
        final stack = app.stack = PageStack<String>(
          foot: '/',
          address: Uri.parse,
          read: (uri) => '$uri',
        );
        config = stack.config(
          information: addressRouteInformationProvider(history),
          follows: true,
          also: app,
          home: (_) => Navigator(
            pages: [
              for (final entry in stack.pages)
                MaterialPage<void>(key: entry.key, child: app.home),
            ],
            onDidRemovePage: (page) => stack.removed(page.key!),
          ),
        );
      } else {
        address = ScreenAddress(
          information: addressRouteInformationProvider(history),
          follows: true,
          changes: app,
          shown: () => app.at,
          show: (uri) {
            app.at = uri;
            app.changed();
          },
          step: random.nextBool()
              ? null
              : (from, to) => to.path == '/'
                    ? AddressStep.back
                    : AddressStep.values[from.path.length % 3],
          home: (_) => app.home,
        );
        config = address.config;
      }
      await tester.pumpWidget(MaterialApp.router(routerConfig: config));
      await tester.pumpAndSettle();
      for (var step = 0; step < _steps; step++) {
        final what = random.nextInt(9);
        final level = app.levels[random.nextInt(app.levels.length)];
        final quiet = app.dialogs == 0;
        final bottom = find.byKey(_bottom).evaluate().isNotEmpty;
        switch (what) {
          case 0 when quiet && !app.stacked:
            final to = _addresses[random.nextInt(_addresses.length)];
            done.add('go $to');
            app.go(to);
          case 1 when quiet && level.handler:
            done.add('step');
            level.step = !level.step;
            // With the address, in the same turn, half the time.
            if (!app.stacked && random.nextBool()) {
              final to = _addresses[random.nextInt(_addresses.length)];
              done.add('with $to');
              app.at = Uri.parse(to);
            }
            app.changed();
          case 2:
            done.add('guard');
            random.nextBool()
                ? level.inside = !level.inside
                : level.around = !level.around;
            app.changed();
          case 3 when app.dialogs < 2 && bottom:
            final kind = random.nextInt(5);
            done.add('ask $kind');
            app.ask(kind);
          case 4 when quiet && app.listed:
            done.add('detail');
            app.detail = !app.detail;
            app.changed();
          case 5 when quiet:
            done.add('drawer');
            random.nextBool() && app.framed
                ? app.frame.frame?.openNavigation()
                : bottom
                ? Scaffold.of(app.leaf()).openDrawer()
                : null;
          case _ when history.at > 0:
            final before = (history.at, app.seen, app.asked.length);
            done.add('BACK at ${history.routes} seeing ${app.seen}');
            history.personBack();
            await tester.pumpAndSettle();
            expect(
              history.at < before.$1 ||
                  app.seen != before.$2 ||
                  app.asked.length > before.$3,
              isTrue,
              reason:
                  'seed $seed, ${app.shape}: a Back that did nothing, at '
                  '${history.routes}\n${done.join('\n')}',
            );
          default:
            break;
        }
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'seed $seed, ${app.shape}\n${done.join('\n')}',
        );
      }
      await tester.pumpWidget(const SizedBox());
      app.stack?.dispose();
      if (!app.stacked) address.dispose();
      app.layout.dispose();
      app.dispose();
    }
  });
}
