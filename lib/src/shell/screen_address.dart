import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../windows/page_address.dart';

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

/// Keeps a page's address and the screen saying the same: an address opened,
/// typed or come to by back and forward is shown, and what the screen shows is
/// written there.
///
/// Give [config] to `MaterialApp.router`, and dispose this with the app. Each
/// history entry knows the address under it, so going there in the app goes
/// back in the browser and forward still leads on.
class ScreenAddress extends RouterDelegate<RouteInformation>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<RouteInformation> {
  /// [home] is drawn at every address, under a navigator its dialogs open in.
  /// [changes] tells that what is shown may have changed, and [shown] gives its
  /// address, null while it is not known: nothing is written then. [show] is
  /// called with an address opened, typed, or come to by back and forward.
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

  /// The address of the history's entry shown.
  Uri _at = Uri(path: '/');

  /// The address of the entry under it, where this app knows it.
  Uri? _below;

  /// Whether the entry shown was made by [AddressStep.pass].
  bool _byPass = false;

  /// Running while such an entry has not been shown for long.
  Timer? _fresh;

  /// The next write is of the same place, said the one way the app writes it.
  bool _settling = false;

  /// The opening address is not yet taken: nothing is written.
  bool _opening = true;

  /// Where the browser was asked to go back to, until it answers.
  Uri? _expected;
  Timer? _answer;

  bool _scheduled = false;
  bool _disposed = false;

  // What a PageStack adds: it knows which change led to the address it shows.
  void Function(Uri address)? _openNow;
  void Function()? _opened;
  bool Function()? _mayGoBack;
  bool Function(Uri below)? _left;
  void Function()? _settled;
  Future<bool> Function()? _popUnder;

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
    _openNow?.call(uri);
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
    _at = _written(uri);
    final ours = _read(configuration.state);
    if (expected != null && !uri.hasScheme && _same(_at, expected)) {
      // The step asked for, not shown: what is shown is compared again.
      _later();
      return SynchronousFuture(null);
    }
    if (!ours && expected == null && !uri.hasScheme) {
      // An entry with nothing of ours was added by the browser over the one
      // shown: an address typed, a link within the page.
      _below = from;
      if (_follows) _report(replace: true);
    }
    _take(uri);
    return SynchronousFuture(null);
  }

  void _take(Uri uri) {
    _settling = true;
    _show(uri);
    _later();
  }

  /// What the entry's [state] says of it; false where it holds nothing of ours.
  bool _read(Object? state) {
    final held = state is Map && state.containsKey('below') ? state : null;
    final below = held?['below'];
    _below = below is String ? Uri.tryParse(below) : null;
    _byPass = held?['pass'] == true;
    _stopPassing();
    return held != null;
  }

  void _report({required bool replace}) {
    _information.routerReportsNewRouteInformation(
      RouteInformation(
        uri: _at,
        state: {'below': _below?.toString(), if (_byPass) 'pass': true},
      ),
      type: replace
          ? RouteInformationReportingType.neglect
          : RouteInformationReportingType.navigate,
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
    final shown = _shown();
    if (shown == null) return;
    final to = _written(shown);
    if (_same(to, _at)) {
      _settling = false;
      _settled?.call();
      return;
    }
    if (!_settling && (_mayGoBack?.call() ?? true) && _isUnder(to)) {
      _goBack();
      return;
    }
    final kind = _settling
        ? AddressStep.replace
        : _step?.call(_at, to) ??
              (_samePath(_at, to) ? AddressStep.replace : AddressStep.enter);
    var replace = true;
    switch (kind) {
      case AddressStep.replace:
        break;
      case AddressStep.enter:
        replace = false;
        _below = _at;
        _byPass = false;
        _stopPassing();
      case AddressStep.pass:
        replace = _fresh != null;
        if (!replace) _below = _at;
        _byPass = true;
        _stopPassing();
        _fresh = Timer(_passingFor, () => _fresh = null);
    }
    _settling = false;
    _at = to;
    _report(replace: replace);
    _settled?.call();
  }

  /// Whether going to [to] is going back. An entry made by passing that was
  /// shown for long is a step of its own.
  bool _isUnder(Uri to) {
    final below = _below;
    if (below == null || (_byPass && _fresh == null)) return false;
    return _same(to, below) || (_left?.call(below) ?? false);
  }

  void _goBack() {
    _expected = _below;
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
  Widget build(BuildContext context) => Navigator(
    key: navigatorKey,
    pages: [MaterialPage<void>(child: Builder(builder: _home))],
    onDidRemovePage: (_) {},
  );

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
