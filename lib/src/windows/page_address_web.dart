import 'dart:ui' show PlatformDispatcher, VoidCallback;
import 'dart:ui_web' as ui_web;

import 'package:flutter/services.dart' show SystemNavigator;
import 'package:web/web.dart' as web;

import 'page_address.dart';

/// Whether Flutter's engine keeps the page's address: it does for its implicit view, which a page of views has not.
bool get engineKeepsAddress => PlatformDispatcher.instance.implicitView != null;

/// The page's address through its URL strategy; null where the app turned addresses off (a null strategy).
PageAddress? pageAddress() {
  final strategy = ui_web.urlStrategy;
  return strategy == null ? null : _StrategyAddress(strategy);
}

/// Goes one entry back where Flutter's engine keeps the address.
void stepBack() => ui_web.urlStrategy?.go(-1);

/// How many entries the page's history holds.
int historyLength() => web.window.history.length;

/// [historyLength] after what the engine was told before: it answers this call,
/// which changes nothing in a history it already keeps, in its turn.
Future<int> writtenHistoryLength() =>
    SystemNavigator.selectMultiEntryHistory().then((_) => historyLength());

/// The router's state in the entry shown, as Flutter's engine keeps it
/// (`{serialCount, state}`): it gives it on back and forward, not at the start.
Object? entryState() {
  final held = ui_web.urlStrategy?.getState();
  return held is Map && held.containsKey('serialCount') ? held['state'] : null;
}

final class _StrategyAddress implements PageAddress {
  _StrategyAddress(this._strategy);

  final ui_web.UrlStrategy _strategy;

  @override
  String get route => _strategy.getPath();

  @override
  Object? get state => _strategy.getState();

  @override
  int get length => historyLength();

  // The title is ignored by browsers; the engine passes 'flutter'.
  @override
  void push(Object? state, String route) =>
      _strategy.pushState(state, 'flutter', route);

  @override
  void replace(Object? state, String route) =>
      _strategy.replaceState(state, 'flutter', route);

  @override
  VoidCallback listen(VoidCallback popped) =>
      _strategy.addPopStateListener((_) => popped());

  @override
  void back() => _strategy.go(-1);
}
