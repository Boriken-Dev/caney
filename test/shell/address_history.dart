import 'dart:async';

import 'package:caney/testing.dart';
import 'package:flutter/foundation.dart';

/// A browser's history over a stand-in: entries of a route and a state, and the one shown. A step back the app asks
/// for is answered a moment later, as a browser does; with [holds] it waits for [answer], which may never be called.
final class History implements PageAddress {
  History([String route = '/', Object? state]) : entries = [(route, state)];

  final List<(String, Object?)> entries;
  int at = 0;

  /// The steps back the app asked for.
  int asked = 0;

  /// The writes the app made.
  int pushes = 0, replaces = 0;

  /// Whether the answers to the steps asked for wait for [answer].
  bool holds = false;
  int _held = 0;
  final _listeners = <VoidCallback>[];

  /// Every entry's route, the one shown marked.
  List<String> get routes => [
    for (final (index, (route, _)) in entries.indexed)
      index == at ? '>$route' : route,
  ];

  @override
  String get route => entries[at].$1;

  @override
  Object? get state => entries[at].$2;

  @override
  int get length => entries.length;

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
  void back() {
    asked++;
    if (holds) {
      _held++;
    } else {
      scheduleMicrotask(() => _go(-1));
    }
  }

  /// Answers one step that was held.
  void answer() {
    assert(_held > 0, 'no step back was asked for');
    _held--;
    _go(-1);
  }

  void _go(int delta) {
    if (at + delta < 0 || at + delta >= entries.length) return;
    at += delta;
    for (final each in [..._listeners]) {
      each();
    }
  }

  /// The person's own back and forward.
  void personBack([int steps = 1]) => _go(-steps);
  void personForward([int steps = 1]) => _go(steps);

  /// The person types another address: the browser adds an entry with no state.
  void type(String route) {
    entries
      ..removeRange(at + 1, entries.length)
      ..add((route, null));
    _go(1);
  }
}
