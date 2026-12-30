import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import 'elsewhere_command.dart';
import 'elsewhere_state.dart';
import 'player_controls.dart';
import 'values.dart';

const _step = Duration(milliseconds: 250);
const _deadline = Duration(seconds: 5);
const _small = Duration(seconds: 1);

/// A state made this long after the device took a command is its word on it.
const _settled = Duration(seconds: 2);

Duration _nonnegative(Duration value) =>
    value < Duration.zero ? Duration.zero : value;

Duration _scaled(Duration value, double speed) =>
    Duration(microseconds: (value.inMicroseconds * speed).round());

Duration _inside(Duration at, PlayerStretch? range) {
  if (range == null) return _nonnegative(at);
  if (at < range.from) return range.from;
  return at > range.to ? range.to : at;
}

final class _Motion {
  const _Motion(this.position, this.since, this.phase, this.speed);

  final Duration? position;
  final Duration since;
  final PlayerPhase phase;
  final double speed;

  Duration? at(Duration now) {
    final start = position;
    if (start == null || phase != PlayerPhase.playing) return start;
    return start + _scaled(now - since, speed);
  }
}

final class _Pending {
  _Pending(this.command, this.oldTrack);
  final ElsewhereCommand command;
  final PlayerTrack? oldTrack;
  final done = Completer<void>();
  late final Timer deadline;

  /// When it went out, and when the app's callback said the device took it.
  Duration? sentAt, takenAt;

  /// A state from after it went out has come.
  bool answered = false;

  /// The device's latest word is what was asked.
  bool seen = false;
}

// Set all readings before telling any of their listeners.
final class _Reading<T> extends ChangeNotifier implements ValueListenable<T> {
  _Reading(this._value);
  T _value;
  @override
  T get value => _value;

  void tell() => notifyListeners();

  bool put(T next) {
    if (_value == next) return false;
    _value = next;
    return true;
  }
}

/// Playback controls for a device managed by the app.
final class ElsewherePlayer implements PlayerControls {
  ElsewherePlayer({
    required Stream<ElsewhereState> states,
    required FutureOr<bool> Function(ElsewhereCommand) take,
  }) : _take = take {
    _subscription = states.listen(
      _receive,
      onError: (Object error, StackTrace stack) => _unavailable(),
      onDone: _unavailable,
    );
  }

  final FutureOr<bool> Function(ElsewhereCommand) _take;
  late final StreamSubscription<ElsewhereState> _subscription;
  final _clock = clock.stopwatch()..start();
  final _reported = _Reading(const ElsewhereState());
  final _state = _Reading(const PlayerState());
  final _position = _Reading(Duration.zero);
  final _seekable = _Reading<PlayerStretch?>(null);
  final _stoodStill = _Reading(Duration.zero);
  final _buffered = _Reading<PlayerStretch?>(null);
  final _subtitles = _Reading<List<String>>(const []);
  final _results = StreamController<ElsewhereCommandResult>.broadcast();

  final _pending = <Object, _Pending>{};
  Timer? _ticker;
  Timer? _send;
  Duration _nextSend = Duration.zero;
  bool _disposed = false;

  ElsewhereState _observed = const ElsewhereState();
  ElsewhereState _last = const ElsewhereState();
  Duration _arrived = Duration.zero;
  Duration? _frozenAt;
  Duration? _waitingSince;
  bool _played = false;

  /// How far ahead of the device's word the place still is, as of [_biasedAt]; it eases away.
  Duration _bias = Duration.zero;
  Duration _biasedAt = Duration.zero;
  _Motion? _motion;

  /// What the app's states said last: presence, reason, whose hands.
  ValueListenable<ElsewhereState> get reported => _reported;

  /// One for every command asked for.
  Stream<ElsewhereCommandResult> get commandResults => _results.stream;

  @override
  ValueListenable<PlayerState> get state => _state;
  @override
  ValueListenable<Duration> get position => _position;
  @override
  ValueListenable<PlayerStretch?> get buffered => _buffered;
  @override
  ValueListenable<PlayerStretch?> get seekable => _seekable;
  @override
  ValueListenable<Duration> get stoodStill => _stoodStill;
  @override
  ValueListenable<List<String>> get subtitles => _subtitles;

  bool get _present => _observed.presence == ElsewherePresence.present;
  bool get _live => _last.isLive || _last.liveRange != null;
  Duration _ageAt(Duration now) =>
      _nonnegative(_last.age) + (_frozenAt ?? now) - _arrived;

  PlayerStretch? _rangeAt(Duration now) {
    if (_last.position == null) return null;
    if (!_live) {
      final length = _last.length;
      return length == null
          ? null
          : PlayerStretch(Duration.zero, _nonnegative(length));
    }
    final range = _last.liveRange;
    if (range == null || range.from > range.to) return null;
    final age = _last.phase == PlayerPhase.ended ? Duration.zero : _ageAt(now);
    return PlayerStretch(range.from + age, range.to + age);
  }

  Duration? _actualAt(Duration now) {
    final at = _last.position;
    if (at == null) return null;
    final advance = _last.phase == PlayerPhase.playing
        ? _scaled(_ageAt(now), _last.speed)
        : Duration.zero;
    return _inside(at + advance, _rangeAt(now));
  }

  Duration? _visibleAt(Duration now) {
    final motion = _motion;
    if (motion != null) {
      final at = motion.at(now);
      return at == null ? null : _inside(at, _rangeAt(now));
    }
    final actual = _actualAt(now);
    if (actual == null) return null;
    final eased = _scaled((_frozenAt ?? now) - _biasedAt, _last.speed / 4);
    final magnitude = _nonnegative(_bias.abs() - eased);
    final correction = _bias.isNegative ? -magnitude : magnitude;
    return _inside(actual + correction, _rangeAt(now));
  }

  /// The place for a hand-over, by what the device last said; kept when it is away or gone. Null: it has none.
  PlaybackPlace? get playhead {
    final now = _clock.elapsed;
    final at = _actualAt(now);
    if (!_live) return at == null ? null : FromBeginning(at);
    final advanced = at == null ? Duration.zero : at - _last.position!;
    final shown = _last.shownAt;
    if (shown != null) return AtPictureTime(shown.add(advanced));
    final behind = _behindAt(now);
    return behind == null ? null : BehindNewest(behind);
  }

  Duration? _behindAt(Duration now) {
    final at = _actualAt(now);
    final behind = _last.behind;
    if (behind != null) {
      final advanced = at == null ? Duration.zero : at - _last.position!;
      return _nonnegative(behind + _ageAt(now) - advanced);
    }
    final range = _rangeAt(now);
    return range == null || at == null ? null : range.to - at;
  }

  void _unavailable() {
    if (_present) _receive(const ElsewhereState.away(null));
  }

  void _receive(ElsewhereState report) {
    if (_disposed || _observed.presence == ElsewherePresence.gone) return;
    final now = _clock.elapsed;
    final before = _visibleAt(now);
    final wasPresent = _present;
    _observed = report;
    if (!_present) {
      _frozenAt ??= now;
      _waitingSince = null;
      _motion = null;
      for (final item in _pending.entries.toList()) {
        _finish(item.key, item.value, ElsewhereCommandOutcome.unavailable);
      }
    } else {
      _frozenAt = null;
      _last = report;
      _arrived = now;
      _bias = Duration.zero;
      if (report.phase == PlayerPhase.playing ||
          report.phase == PlayerPhase.paused) {
        _played = true;
      } else if (report.phase != PlayerPhase.waiting) {
        _played = false;
      }
      _waitingSince = _played && report.phase == PlayerPhase.waiting
          ? _waitingSince ?? now
          : null;
      var from = before;
      for (final item in _pending.entries.toList()) {
        final outcome = _word(item.value, report, now);
        if (outcome == null) continue;
        _finish(item.key, item.value, outcome);
        if (item.key == _seekLane &&
            outcome != ElsewhereCommandOutcome.applied) {
          from = _actualAt(now);
        }
      }
      _rebaseMotion(now, from);
      _ease(now, wasPresent ? from : null);
    }
    _publish(now);
    _scheduleSend();
  }

  /// What a new state settles about [pending]; null: it waits on.
  ElsewhereCommandOutcome? _word(
    _Pending pending,
    ElsewhereState report,
    Duration now,
  ) {
    final sentAt = pending.sentAt;
    if (sentAt == null) {
      pending.seen = pending.seen && _matches(pending.command, now);
      return _canSend(pending.command, now)
          ? null
          : ElsewhereCommandOutcome.unavailable;
    }
    final madeAt = now - _nonnegative(report.age);
    if (madeAt >= sentAt) pending.answered = true;
    pending.seen = _matches(pending.command, now);
    final takenAt = pending.takenAt;
    if (takenAt == null) return null;
    if (pending.seen) return ElsewhereCommandOutcome.applied;
    // A track may take the device a while to load: it waits for its word or the deadline.
    final busy =
        pending.command is ElsewhereTrack ||
        report.phase == PlayerPhase.waiting ||
        report.phase == PlayerPhase.opening;
    return !busy && madeAt - takenAt >= _settled
        ? ElsewhereCommandOutcome.corrected
        : null;
  }

  /// Lets a place under a second from the device's word run slower or faster until it is right, in place of a jump.
  void _ease(Duration now, Duration? from) {
    _bias = Duration.zero;
    final actual = _actualAt(now);
    if (_motion != null ||
        _last.phase != PlayerPhase.playing ||
        from == null ||
        actual == null) {
      return;
    }
    final difference = from - actual;
    if (difference.abs() >= _small) return;
    _bias = difference;
    _biasedAt = now;
  }

  static const _phaseLane = PlayerAction.play;
  static const _seekLane = PlayerAction.seek;

  Object _lane(ElsewhereCommand command) => switch (command) {
    ElsewherePlay() || ElsewherePause() => _phaseLane,
    ElsewhereSeek() || ElsewhereNewest() => _seekLane,
    ElsewhereTrack(:final kind) => kind,
    _ => command.action,
  };

  ElsewhereCommand? _request(Object lane) => _pending[lane]?.command;

  PlayerPhase get _phase => switch (_request(_phaseLane)) {
    ElsewherePlay() => PlayerPhase.playing,
    ElsewherePause() => PlayerPhase.paused,
    _ => _last.phase,
  };

  double get _speed => switch (_request(PlayerAction.speed)) {
    ElsewhereSpeed(:final speed) => speed,
    _ => _last.speed,
  };

  void _rebaseMotion(Duration now, Duration? at) {
    _motion =
        _pending.containsKey(_phaseLane) ||
            _pending.containsKey(_seekLane) ||
            _pending.containsKey(PlayerAction.speed)
        ? _Motion(at ?? _actualAt(now), now, _phase, _speed)
        : null;
  }

  Set<PlayerAction> _actions(Duration now) => {
    if (_present)
      for (final action in _last.can)
        if ((action != PlayerAction.seek || _rangeAt(now) != null) &&
            (action != PlayerAction.toNewest || _live))
          action,
  };

  bool _canSend(ElsewhereCommand command, Duration now) =>
      _actions(now).contains(command.action) &&
      (command is! ElsewhereTrack ||
          command.id == null ||
          _last.tracks.any(
            (track) => track.kind == command.kind && track.id == command.id,
          ));

  bool _matches(ElsewhereCommand command, Duration now) => switch (command) {
    ElsewherePlay() => _last.phase == PlayerPhase.playing,
    ElsewherePause() => _last.phase == PlayerPhase.paused,
    ElsewhereSpeed(:final speed) => (speed - _last.speed).abs() < .001,
    ElsewhereVolume(:final volume) => (volume - _last.volume).abs() < .005,
    ElsewhereMute(:final muted) => _last.muted == muted,
    ElsewhereTrack(:final kind, :final id) =>
      _last.tracks
              .where((track) => track.kind == kind && track.chosen)
              .firstOrNull
              ?.id ==
          id,
    ElsewhereHold(:final size) =>
      size == null ? !_last.held : _last.held && _last.size?.id == size.id,
    ElsewhereSeek(:final to) => switch (_actualAt(now)) {
      final at? => (at - (_motion?.at(now) ?? to)).abs() < _small,
      null => false,
    },
    ElsewhereNewest() => (_behindAt(now) ?? Duration.zero) < _small,
  };

  List<PlayerTrack> _shownTracks() {
    final choices = <TrackKind, PlayerTrack?>{
      for (final item in _pending.entries)
        if (item.key case final TrackKind kind) kind: item.value.oldTrack,
    };
    return [
      for (final track in _last.tracks)
        if (!choices.containsKey(track.kind) ||
            track.chosen == (choices[track.kind]?.id == track.id))
          track
        else
          PlayerTrack(
            id: track.id,
            kind: track.kind,
            place: track.place,
            language: track.language,
            title: track.title,
            chosen: choices[track.kind]?.id == track.id,
          ),
      for (final track in choices.values.nonNulls)
        if (!_last.tracks.any(
          (item) => item.kind == track.kind && item.id == track.id,
        ))
          track,
    ];
  }

  Future<void> _ask(ElsewhereCommand command) {
    if (_disposed) throw StateError('the player is disposed');
    final now = _clock.elapsed;
    if (!_canSend(command, now)) {
      _results.add(
        ElsewhereCommandResult(command, ElsewhereCommandOutcome.unavailable),
      );
      return Future.value();
    }
    final lane = _lane(command);
    final visible = _visibleAt(now);
    final oldTrack = lane is TrackKind
        ? _shownTracks()
              .where((track) => track.kind == lane && track.chosen)
              .firstOrNull
        : null;
    final old = _pending[lane];
    // A device that already says what is asked may have nothing to report.
    final already = old == null && lane != _seekLane && _matches(command, now);
    if (old != null) _finish(lane, old, ElsewhereCommandOutcome.superseded);
    final pending = _pending[lane] = _Pending(command, oldTrack)
      ..seen = already;
    pending.deadline = Timer(
      _deadline,
      () => _settle(
        lane,
        pending,
        pending.takenAt != null && pending.answered
            ? ElsewhereCommandOutcome.corrected
            : ElsewhereCommandOutcome.timedOut,
      ),
    );
    final place = switch (command) {
      ElsewhereSeek(:final to) => to,
      ElsewhereNewest() => _rangeAt(now)?.to,
      _ => visible,
    };
    _rebaseMotion(now, place);
    _publish(now);
    _scheduleSend();
    return pending.done.future;
  }

  void _finish(Object lane, _Pending pending, ElsewhereCommandOutcome outcome) {
    _pending.remove(lane);
    pending.deadline.cancel();
    _results.add(ElsewhereCommandResult(pending.command, outcome));
    pending.done.complete();
  }

  void _settle(Object lane, _Pending pending, ElsewhereCommandOutcome outcome) {
    if (_pending[lane] != pending) return;
    final now = _clock.elapsed;
    final back =
        lane == _seekLane && outcome != ElsewhereCommandOutcome.applied;
    final from = back ? _actualAt(now) : _visibleAt(now);
    _finish(lane, pending, outcome);
    _rebaseMotion(now, from);
    _ease(now, back ? null : from);
    _publish(now);
    _scheduleSend();
  }

  void _scheduleSend() {
    if (_disposed || !_present || _send != null) return;
    final waiting = _pending.entries
        .where((item) => item.value.sentAt == null)
        .firstOrNull;
    if (waiting == null) return;
    final left = _nextSend - _clock.elapsed;
    if (left > Duration.zero) {
      _send = Timer(left, () {
        _send = null;
        _scheduleSend();
      });
      return;
    }
    final pending = waiting.value;
    pending.sentAt = _clock.elapsed;
    _nextSend = _clock.elapsed + _step;
    unawaited(_deliver(waiting.key, pending));
    _scheduleSend();
  }

  Future<void> _deliver(Object lane, _Pending pending) async {
    bool taken;
    try {
      taken = await _take(pending.command);
    } on Object {
      taken = false;
    }
    if (_pending[lane] != pending) return;
    if (!taken) {
      _settle(lane, pending, ElsewhereCommandOutcome.refused);
    } else {
      pending.takenAt = _clock.elapsed;
      if (pending.seen) _settle(lane, pending, ElsewhereCommandOutcome.applied);
    }
  }

  void _publish(Duration now) {
    final phase = _observed.presence == ElsewherePresence.gone
        ? PlayerPhase.ended
        : _phase;
    final reason = _observed.reason;
    final waiting = _waitingSince;
    final place = _visibleAt(now);
    final range = _rangeAt(now);
    final next = PlayerState(
      phase: phase,
      length: _live || _last.position == null ? null : _last.length,
      isLive: _live,
      speed: _speed,
      volume: switch (_request(PlayerAction.volume)) {
        ElsewhereVolume(:final volume) => volume,
        _ => _last.volume,
      },
      muted: switch (_request(PlayerAction.mute)) {
        ElsewhereMute(:final muted) => muted,
        _ => _last.muted,
      },
      can: Set.unmodifiable(_actions(now)),
      tracks: List.unmodifiable(_shownTracks()),
      choosing: Set.unmodifiable(_pending.keys.whereType<TrackKind>()),
      sizes: List.unmodifiable(_last.sizes),
      size: switch (_request(PlayerAction.hold)) {
        ElsewhereHold(:final size) => size ?? _last.size,
        _ => _last.size,
      },
      held: switch (_request(PlayerAction.hold)) {
        ElsewhereHold(:final size) => size != null,
        _ => _last.held,
      },
      failures: phase == PlayerPhase.ended && reason != null
          ? [PlayerFailure(problem: PlayerProblem.unreachable, detail: reason)]
          : const [],
    );

    final tick =
        _present &&
        ((place != null && phase == PlayerPhase.playing) ||
            (_live && range != null && _last.phase != PlayerPhase.ended) ||
            waiting != null);
    if (tick) {
      _ticker ??= Timer.periodic(_step, (_) => _publish(_clock.elapsed));
    } else {
      _ticker?.cancel();
      _ticker = null;
    }

    final changed = [
      if (_reported.put(_observed)) _reported,
      if (_state.put(next)) _state,
      if (_seekable.put(range)) _seekable,
      if (_position.put(place ?? Duration.zero)) _position,
      if (_stoodStill.put(
        waiting == null || phase != PlayerPhase.waiting
            ? Duration.zero
            : now - waiting,
      ))
        _stoodStill,
    ];
    for (final reading in changed) {
      if (_disposed) break;
      reading.tell();
    }
  }

  @override
  Future<void> play() => _ask(const ElsewherePlay());
  @override
  Future<void> pause() => _ask(const ElsewherePause());
  @override
  Future<void> seek(Duration to) =>
      _ask(ElsewhereSeek(_inside(to, _rangeAt(_clock.elapsed))));
  @override
  Future<void> toNewest() => _ask(const ElsewhereNewest());
  @override
  Future<void> setSpeed(double speed) async {
    if (!speed.isFinite || speed <= 0) {
      throw ArgumentError.value(speed, 'speed', 'must be above 0');
    }
    return _ask(ElsewhereSpeed(speed));
  }

  @override
  Future<void> setVolume(double volume) async {
    if (!volume.isFinite) throw ArgumentError.value(volume, 'volume');
    return _ask(ElsewhereVolume(volume.clamp(0, 1).toDouble()));
  }

  @override
  Future<void> setMuted(bool muted) => _ask(ElsewhereMute(muted));
  @override
  Future<void> choose(PlayerTrack track) =>
      _ask(ElsewhereTrack(track.kind, track.id));
  @override
  Future<void> withoutSubtitles() =>
      _ask(const ElsewhereTrack.withoutSubtitles());
  @override
  Future<void> hold(PlayerSize? size) => _ask(ElsewhereHold(size));

  /// Releases the subscription and resolves commands still waiting.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _ticker?.cancel();
    _send?.cancel();
    for (final item in _pending.entries.toList()) {
      _finish(item.key, item.value, ElsewhereCommandOutcome.unavailable);
    }
    final cancel = _subscription.cancel();
    unawaited(_results.close());
    await cancel;
    for (final reading in [
      _reported,
      _state,
      _position,
      _buffered,
      _seekable,
      _stoodStill,
      _subtitles,
    ]) {
      reading.dispose();
    }
  }
}
