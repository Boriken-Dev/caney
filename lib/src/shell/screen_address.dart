import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../windows/page_address.dart';
import 'key_claims.dart';
import 'open_menus.dart';

part 'page_stack.dart';

/// What a change of the address does to the browser's history.
enum AddressStep {
  /// A new entry.
  enter,

  /// The entry shown takes the new address.
  replace,

  /// An entry of its own that the next [pass] takes the place of, unless it
  /// was shown for [ScreenAddress.passing].
  pass,
}

/// How long the browser is given to answer a step back.
const _answerWait = Duration(seconds: 2);

/// What the history is to say next: an address and, of a [PageStack], the number
/// of the entry that showed its page, what a change to it does, whether it is a
/// page just pushed, and what is to be told as the entry says it: the answer is
/// whether there is more to write.
typedef _Target = ({
  Uri at,
  int? entry,
  AddressStep? step,
  bool pushed,
  bool Function(int entry) wrote,
});

bool _nothingMore(int entry) => false;

/// Keeps a page's address and the screen saying the same: an address opened,
/// typed or come to by back and forward is shown, and what the screen shows is
/// written there.
///
/// Give [config] to `MaterialApp.router`, and dispose this with the app. Each
/// history entry has a number and knows the address under it, so going there in
/// the app goes back in the browser and forward still leads on.
class ScreenAddress extends RouterDelegate<RouteInformation>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<RouteInformation> {
  /// [home] is drawn at every address, under a navigator its dialogs open in.
  /// [changes] tells that what is shown may have changed, and [shown] gives its
  /// address, null while it is not known: nothing is written then. [show] is
  /// called with an address opened, typed, or come to by back and forward,
  /// whose parts are text: one with `%E9` in it names nothing. What these throw
  /// is reported to [FlutterError.reportError], and that address names nothing.
  ///
  /// [step] says what a change from one address to another does; without one
  /// another path enters and another query replaces. [information] is
  /// `pageRouteInformationProvider()` when null. [follows] is whether the
  /// address is written: null, in a browser.
  ScreenAddress({
    required this._home,
    required Listenable changes,
    required this._shown,
    required this._show,
    this._step,
    Duration passing = const Duration(seconds: 5),
    PlatformRouteInformationProvider? information,
    bool? follows,
  }) : _changes = changes,
       _passingFor = passing,
       _information = information ?? pageRouteInformationProvider(),
       _follows = follows ?? kIsWeb {
    changes.addListener(_later);
  }

  final WidgetBuilder _home;
  final Listenable _changes;
  final Uri? Function() _shown;
  final void Function(Uri address) _show;
  final AddressStep Function(Uri from, Uri to)? _step;
  final Duration _passingFor;
  final PlatformRouteInformationProvider _information;
  final bool _follows;

  /// For `MaterialApp.router`.
  late final RouterConfig<RouteInformation> config = RouterConfig(
    routeInformationProvider: _information,
    routeInformationParser: const _AsItComes(),
    routerDelegate: this,
    backButtonDispatcher: RootBackButtonDispatcher(),
  );

  /// The address of the history's entry shown, and its number: one more than
  /// that of the entry under it.
  Uri _at = Uri(path: '/');
  int _n = 0;

  /// The address of the entry under it, where that entry is known to be ours.
  Uri? _below;

  /// The history's length, null while what was written has not reached it.
  int? _length;

  /// Whether the entry shown was made by [AddressStep.pass].
  bool _byPass = false;

  /// Running while such an entry has not been shown for long.
  Timer? _fresh;

  /// The next write is of the same place, said the one way the app writes it.
  bool _settling = false;

  /// The opening address is not yet taken: nothing is written.
  bool _opening = true;

  /// The number of the entry the browser was asked to go back to, until it answers.
  int? _expected;
  Timer? _answer;

  bool _scheduled = false;
  bool _disposed = false;

  // What a PageStack changes: it knows its pages and the entry of each.
  late _Target? Function(int entry, Uri at) _target = (_, _) {
    final at = _shown();
    return at == null
        ? null
        : (at: at, entry: null, step: null, pushed: false, wrote: _nothingMore);
  };
  late void Function(Uri address, int? entry, bool? after) _come = (
    address,
    _,
    _,
  ) => _show(address);
  void Function(Uri address)? _openNow;
  void Function()? _opened;

  /// Where no address is written.
  void Function()? _settled;
  Future<bool> Function()? _popUnder;
  bool Function()? _canPopUnder;

  @override
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey();

  /// Nothing for the [Router] to report: the history is written here.
  @override
  RouteInformation? get currentConfiguration => null;

  @override
  Future<void> setInitialRoutePath(RouteInformation configuration) {
    final uri = configuration.uri;
    _at = _written(uri);
    _read(configuration.state);
    // A browser keeps one entry for a page until it is told more.
    if (_follows) _report(replace: true);
    if (_openNow case final open? when _isText(uri)) _guard(() => open(uri));
    // Not while the first frame is being built: what is shown may change what
    // is above the router.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Not where another address has been come to meanwhile.
      if (_disposed || !_opening) return;
      _opening = false;
      if (_opened case final opened?) {
        _settling = true;
        opened();
        _later();
      } else {
        _take(uri);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    return SynchronousFuture(null);
  }

  /// Back, forward, an address typed, or a link handed over by the system.
  @override
  Future<void> setNewRoutePath(RouteInformation configuration) {
    final uri = configuration.uri;
    final expected = _expected;
    _stopWaiting();
    _opening = false;
    final from = _at;
    final shownAt = _n;
    final length = historyLength(_information);
    // The browser added an entry, which then lies over the one shown.
    final added = _length != null && length > _length!;
    _length = length;
    _at = _written(uri);
    final entry = _read(configuration.state);
    if (expected != null && entry == expected) {
      // The step asked for, not shown: what is shown is compared again.
      _later();
      return SynchronousFuture(null);
    }
    if (entry == null) {
      // Nothing of ours: an address typed, a link within the page, an entry
      // written by another version. A link handed over has a scheme.
      _n = shownAt + 1;
      if (!uri.hasScheme) {
        if (added) _below = from;
        if (_follows) _report(replace: true);
      }
    }
    _take(uri, entry: entry, after: entry == null ? null : entry > shownAt);
    return SynchronousFuture(null);
  }

  /// Shows an address come to; [entry] and [after] are its entry's number and
  /// whether that is after the one shown before, null where it has none.
  void _take(Uri uri, {int? entry, bool? after}) {
    _settling = true;
    // What is open over a screen that is left goes with it.
    final over = _over();
    final was = over == null ? null : _guard(_shown);
    if (_isText(uri)) _guard(() => _come(uri, entry, after));
    _later();
    if (was == null) return;
    final now = _guard(_shown);
    if (now != null && _samePath(_written(was), _written(now))) return;
    // After the frame, so that an app that closes its own has done it.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => unawaited(_close(over)))
      ..ensureVisualUpdate();
  }

  /// The dialog, sheet or page on top of the home in [navigatorKey]'s navigator.
  Route<Object?>? _over() {
    final top = _top(navigatorKey.currentState);
    return top == null || top.isFirst ? null : top;
  }

  /// Closes [route] and what is under it over the home, as far as each lets itself.
  Future<void> _close(Route<Object?>? route) async {
    while (!_disposed && route != null && route == _over()) {
      await navigatorKey.currentState?.maybePop();
      if (route.isActive) return;
      route = _over();
    }
  }

  /// The number in the entry's [state]; null where it holds nothing of ours, or
  /// something of another form.
  int? _read(Object? state) {
    _stopPassing();
    if (state case {'n': final num n, 'below': final String? below}
        when n.isFinite && n >= 0 && n == n.roundToDouble()) {
      _below = below == null ? null : Uri.tryParse(below);
      _byPass = state['pass'] == true;
      return _n = n.toInt();
    }
    _below = null;
    _byPass = false;
    return null;
  }

  void _report({required bool replace}) {
    _length = null;
    _information.routerReportsNewRouteInformation(
      RouteInformation(
        uri: _at,
        state: {
          'n': _n,
          'below': _below?.toString(),
          if (_byPass) 'pass': true,
        },
      ),
      type: replace
          ? RouteInformationReportingType.neglect
          : RouteInformationReportingType.navigate,
    );
    unawaited(
      writtenHistoryLength(_information).then((length) => _length = length),
    );
  }

  /// Once, after whatever is changing has changed.
  void _later() {
    if (_scheduled || _disposed) return;
    _scheduled = true;
    scheduleMicrotask(_follow);
  }

  void _follow() {
    _scheduled = false;
    if (_disposed || _opening || _expected != null) return;
    if (!_follows) {
      _settled?.call();
      return;
    }
    _guard(_write);
  }

  void _write() {
    final target = _target(_n, _at);
    if (target == null) return;
    final to = _written(target.at);
    final entry = target.entry;
    // Only to an entry known to be ours, and never for a page just pushed.
    final mayGoBack = !target.pushed && !_settling && _below != null;
    // The page shown has an entry before this one.
    if (mayGoBack && entry != null && entry < _n) {
      _goBack();
      return;
    }
    if (!target.pushed && _same(to, _at)) {
      _settling = false;
    } else if (mayGoBack && entry != _n && _isUnder(to)) {
      _goBack();
      return;
    } else {
      final kind = target.pushed
          ? AddressStep.enter
          : _settling
          ? AddressStep.replace
          : target.step ??
                _step?.call(_at, to) ??
                (_samePath(_at, to) ? AddressStep.replace : AddressStep.enter);
      final push =
          kind == AddressStep.enter ||
          kind == AddressStep.pass && _fresh == null;
      if (push) {
        _below = _at;
        _n++;
      }
      if (kind != AddressStep.replace) {
        _byPass = kind == AddressStep.pass;
        _stopPassing();
        if (_byPass) _fresh = Timer(_passingFor, () => _fresh = null);
      }
      _settling = false;
      _at = to;
      _report(replace: !push);
    }
    if (target.wrote(_n)) _later();
  }

  /// Whether [to] is what the entry under shows. An entry made by passing that
  /// was shown for long is a step of its own against the next passed one alone.
  bool _isUnder(Uri to) =>
      _same(to, _below!) &&
      (!_byPass || _fresh != null || _step?.call(_at, to) != AddressStep.pass);

  void _goBack() {
    _expected = _n - 1;
    _stopPassing();
    _answer = Timer(_answerWait, () {
      _expected = null;
      // It never answered: the entry shown takes what is shown.
      _settling = true;
      _later();
    });
    stepBack(_information);
  }

  void _stopWaiting() {
    _answer?.cancel();
    _answer = null;
    _expected = null;
  }

  void _stopPassing() {
    _fresh?.cancel();
    _fresh = null;
  }

  @override
  Widget build(BuildContext context) => _BackKeys(
    onKey: _backKey,
    child: Builder(
      // The system is told of a Back that only what is under the home has.
      builder: (context) => NotificationListener<NavigationNotification>(
        onNotification: (notification) {
          if (notification.canHandlePop || !(_canPopUnder?.call() ?? false)) {
            return false;
          }
          const NavigationNotification(canHandlePop: true).dispatch(context);
          return true;
        },
        child: Navigator(
          key: navigatorKey,
          pages: [MaterialPage<void>(child: Builder(builder: _home))],
          onDidRemovePage: (_) {},
        ),
      ),
    ),
  );

  /// A browser's Back keys, where nothing with the focus took one. Where the
  /// app has something to go back to, the key is taken, which cancels the
  /// browser's own Back: one press is one step.
  KeyEventResult _backKey(KeyEvent event, int view) {
    final key = event.logicalKey;
    if (!(kIsWeb || _follows) ||
        event is! KeyDownEvent ||
        key != LogicalKeyboardKey.goBack &&
            key != LogicalKeyboardKey.browserBack ||
        androidBackKey(key) ||
        modifierHeld) {
      return KeyEventResult.ignored;
    }
    // A window of the app's own has pages of its own.
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus != null && focus.mounted && View.maybeOf(focus)?.viewId != view) {
      return KeyEventResult.ignored;
    }
    final menu = openMenus.reversed
        .where((each) => inFront(each.route))
        .firstOrNull;
    if (menu == null &&
        !_hasBack(navigatorKey.currentState) &&
        !(_canPopUnder?.call() ?? false)) {
      return KeyEventResult.ignored;
    }
    spendKey(event.physicalKey);
    if (menu != null) {
      menu.close();
    } else {
      unawaited(popRoute());
    }
    return KeyEventResult.handled;
  }

  @override
  Future<bool> popRoute() async =>
      await super.popRoute() || (await _popUnder?.call() ?? false);

  @override
  void dispose() {
    _disposed = true;
    _changes.removeListener(_later);
    _stopWaiting();
    _stopPassing();
    _information.dispose();
    super.dispose();
  }
}

/// Whether [navigator] has a use for a Back: a page or a dialog over another,
/// or one that asks before it goes.
bool _hasBack(NavigatorState? navigator) {
  final top = _top(navigator);
  return top != null && top.popDisposition != RoutePopDisposition.bubble;
}

Route<Object?>? _top(NavigatorState? navigator) {
  Route<Object?>? top;
  navigator?.popUntil((route) {
    top = route;
    return true;
  });
  return top;
}

/// What the app's own code throws is reported once and goes no further.
T? _guard<T>(T Function() call) {
  try {
    return call();
  } catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'caney',
        context: ErrorDescription('while following an address'),
      ),
    );
    return null;
  }
}

/// Whether [uri]'s parts can be read: [Uri.pathSegments] and the query's
/// parameters throw on an escape that is no text, as `%E9` alone.
bool _isText(Uri uri) {
  try {
    uri.pathSegments;
    uri.queryParametersAll;
    Uri.decodeComponent(uri.fragment);
    return true;
  } on ArgumentError {
    return false;
  } on FormatException {
    return false;
  }
}

/// Hears the keys that nothing with the focus took.
class _BackKeys extends StatefulWidget {
  const _BackKeys({required this.onKey, required this.child});

  final KeyEventResult Function(KeyEvent event, int view) onKey;
  final Widget child;

  @override
  State<_BackKeys> createState() => _BackKeysState();
}

class _BackKeysState extends State<_BackKeys> {
  FocusManager? _listening;
  late int _view;

  @override
  void initState() {
    super.initState();
    _listening = FocusManager.instance..addLateKeyEventHandler(_key);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _view = View.of(context).viewId;
  }

  @override
  void dispose() {
    _listening?.removeLateKeyEventHandler(_key);
    super.dispose();
  }

  KeyEventResult _key(KeyEvent event) => widget.onKey(event, _view);

  @override
  Widget build(BuildContext context) => widget.child;
}

/// [uri] as it is written in the history: its path, query and fragment.
Uri _written(Uri uri) =>
    Uri.tryParse(
      '/${uri.path.replaceFirst(RegExp('^/+'), '')}'
      '${uri.hasQuery ? '?${uri.query}' : ''}'
      '${uri.hasFragment ? '#${uri.fragment}' : ''}',
    ) ??
    Uri(path: '/');

/// [part] unescaped; as it is where it is no text.
String _plain(String part, {bool query = false}) {
  try {
    return query ? Uri.decodeQueryComponent(part) : Uri.decodeComponent(part);
  } on ArgumentError {
    return part;
  } on FormatException {
    return part;
  }
}

/// Whether [a] and [b] have one path, however each is escaped.
bool _samePath(Uri a, Uri b) => listEquals(
  [for (final part in a.path.split('/')) _plain(part)],
  [for (final part in b.path.split('/')) _plain(part)],
);

/// Whether [a] and [b] are one address: a browser escapes some characters that
/// [Uri] leaves as they are.
bool _same(Uri a, Uri b) {
  String query(Uri uri) => jsonEncode([
    for (final pair in uri.query.split('&'))
      [for (final part in pair.split('=')) _plain(part, query: true)],
  ]);
  return _samePath(a, b) &&
      query(a) == query(b) &&
      _plain(a.fragment) == _plain(b.fragment);
}

final class _AsItComes extends RouteInformationParser<RouteInformation> {
  const _AsItComes();

  @override
  Future<RouteInformation> parseRouteInformation(
    RouteInformation routeInformation,
  ) => SynchronousFuture(routeInformation);
}
