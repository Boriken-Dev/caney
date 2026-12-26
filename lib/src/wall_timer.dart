import 'dart:async';

import 'package:flutter/foundation.dart';

/// The time of day a [WallTimer] goes by.
@visibleForTesting
DateTime Function() timeOfDay = DateTime.now;

/// A timer that counts the time the computer slept too, which a [Timer] does not on every system: it ends within two seconds of the
/// waking. A clock that is set back does not lengthen it.
final class WallTimer implements Timer {
  WallTimer(Duration time, this._then)
    : _left = time,
      _until = timeOfDay().add(time) {
    _wait();
  }

  static const _slice = Duration(seconds: 2);

  final void Function() _then;
  final DateTime _until;
  Duration _left;
  Timer? _timer;

  void _wait() {
    final next = _left < _slice ? _left : _slice;
    _timer = Timer(next, () {
      _left -= next;
      if (_left > Duration.zero && timeOfDay().isBefore(_until)) return _wait();
      _timer = null;
      _then();
    });
  }

  @override
  void cancel() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  bool get isActive => _timer != null;

  @override
  int get tick => isActive ? 0 : 1;
}
