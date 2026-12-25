import 'package:flutter/foundation.dart';

final _boot = DateTime.now();
final _watch = Stopwatch()..start();
Duration _latest = Duration.zero;

/// The time since the program began, never going back: the larger of the monotonic clock (not set back by a person, but
/// stopped by sleep on some platforms) and the wall clock (which sleep does not stop).
Duration _uptime() {
  final wall = DateTime.now().difference(_boot);
  final mono = _watch.elapsed;
  final now = wall > mono ? wall : mono;
  if (now > _latest) _latest = now;
  return _latest;
}

Duration Function() _source = _uptime;

/// What a wait counts against.
Duration uptime() => _source();

/// Counts against [source] from now on, or against the real clock when null; a test moves time with it.
@visibleForTesting
void useUptime(Duration Function()? source) => _source = source ?? _uptime;

/// The seconds, rounded up, from [now] to [end]; 0 once it has passed.
int secondsUntil(Duration end, Duration now) {
  final left = end - now;
  if (left <= Duration.zero) return 0;
  return (left.inMilliseconds + 999) ~/ 1000;
}
