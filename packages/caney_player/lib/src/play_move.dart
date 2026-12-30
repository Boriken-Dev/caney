import 'dart:async';

import 'package:flutter/foundation.dart';

import 'app_player.dart';
import 'elsewhere_player.dart';
import 'elsewhere_state.dart';
import 'values.dart';

/// How a side got an item going.
final class MoveLoad {
  /// It stands at the place, paused: nothing is heard until it is told to go on.
  const MoveLoad.paused() : plays = false, refusal = null;

  /// It could not be made to wait, and plays already.
  const MoveLoad.playing() : plays = true, refusal = null;

  /// It has nothing of it, and will not.
  const MoveLoad.refused(String reason) : plays = false, refusal = reason;

  final bool plays;
  final String? refusal;
}

/// What a move does at one of the two places an item plays. A `String?` answer is null for done, or why not.
final class MoveEndpoint<T> {
  const MoveEndpoint({
    required this.place,
    required this.load,
    required this.goOn,
    required this.stop,
    this.holds,
    this.paused,
    this.silenced,
  });

  /// The player here. It is closed to stop it, and opened again with [ways] to load.
  factory MoveEndpoint.player(
    AppPlayer player, {
    required FutureOr<List<PlayerWay>> Function(T item) ways,
  }) => MoveEndpoint(
    place: () {
      final state = player.state.value;
      if (state.phase == PlayerPhase.idle ||
          state.phase == PlayerPhase.failed) {
        return null;
      }
      final at = player.position.value;
      if (!state.isLive) return PlaybackPlace(position: at);
      final range = player.seekable.value;
      return PlaybackPlace(
        position: at,
        isLive: true,
        behind: range == null || range.to < at ? null : range.to - at,
      );
    },
    load: (item, place) async {
      final live = place?.isLive ?? false;
      final way = await player.open(
        await ways(item),
        start: live ? null : place?.position,
        paused: true,
      );
      if (way == null) {
        return MoveLoad.refused(
          player.state.value.failures.lastOrNull?.detail ?? '',
        );
      }
      // A live item opens at its newest: as far behind it as it was.
      final behind = place?.behind;
      final range = player.seekable.value;
      if (live && behind != null && range != null) {
        await player.seek(range.to - behind);
      }
      return const MoveLoad.paused();
    },
    goOn: ({required paused}) async {
      await (paused ? player.pause() : player.play());
      final state = player.state.value;
      return state.phase == PlayerPhase.failed
          ? state.failures.lastOrNull?.detail ?? ''
          : null;
    },
    stop: () async {
      await player.close();
      return null;
    },
    paused: () => player.state.value.phase == PlayerPhase.paused,
    silenced: () => player.state.value.silenced,
  );

  /// The device behind [device]. [load] asks it for the item at the place, standing paused, and [stop] ends it
  /// there; how it then stands is read from its states, which name the item.
  factory MoveEndpoint.elsewhere(
    ElsewherePlayer device, {
    required FutureOr<String?> Function(T item, PlaybackPlace? place) load,
    required FutureOr<String?> Function() stop,
  }) => MoveEndpoint(
    place: () => device.playhead,
    holds: (item) => device.item == null || device.item == item,
    load: (item, place) async {
      final stands = Completer<MoveLoad>();
      void look() {
        final report = device.reported.value;
        if (stands.isCompleted ||
            (report.item != null && report.item != item)) {
          return;
        }
        if (report.presence == ElsewherePresence.gone) {
          stands.complete(MoveLoad.refused(report.reason ?? ''));
        } else if (report.presence == ElsewherePresence.present) {
          switch (report.phase) {
            case PlayerPhase.paused:
              stands.complete(const MoveLoad.paused());
            case PlayerPhase.playing:
              stands.complete(const MoveLoad.playing());
            case PlayerPhase.failed:
              stands.complete(MoveLoad.refused(report.reason ?? ''));
            default:
          }
        }
      }

      // Only a state that comes after the load was asked for says how it went.
      device.reported.addListener(look);
      try {
        final refusal = await load(item, place);
        if (refusal != null) return MoveLoad.refused(refusal);
        return await stands.future;
      } finally {
        device.reported.removeListener(look);
      }
    },
    goOn: ({required paused}) async {
      final want = paused ? PlayerPhase.paused : PlayerPhase.playing;
      await (paused ? device.pause() : device.play());
      final phase = device.state.value.phase;
      return phase == want || phase == PlayerPhase.waiting
          ? null
          : 'the device did not ${paused ? 'pause' : 'play'}';
    },
    stop: stop,
    paused: () => device.state.value.phase == PlayerPhase.paused,
  );

  /// Where the item is now; null where it has no place.
  final PlaybackPlace? Function() place;

  /// Gets [item] going at [place], a null one being its beginning. It stands paused wherever that can be done:
  /// nothing but [goOn] may then make it heard, however late it comes. Never by muting a device.
  final FutureOr<MoveLoad> Function(T item, PlaybackPlace? place) load;

  /// Has what [load] got going play and be heard, at the volume and mute the person had; [paused]: has it stand
  /// paused, as the person left it.
  final FutureOr<String?> Function({required bool paused}) goOn;

  /// Stops it. Null means stopped for good: nothing asked before starts it afterwards. A device that is gone has
  /// nothing to stop, so this answers null.
  final FutureOr<String?> Function() stop;

  /// Whether what is there now may be [item]: false keeps a move from reading its place or stopping it. Null:
  /// always.
  final bool Function(T item)? holds;

  /// Whether the person has it paused. Null: never.
  final bool Function()? paused;

  /// Whether it plays without its sound until the person presses again. Null: never.
  final bool Function()? silenced;
}

enum MoveOutcome {
  /// It is at the destination.
  moved,

  /// [PlayMove.cancel] or [PlayMove.dispose] took effect.
  cancelled,

  /// It did not move: [MoveResult.reason] says why.
  failed,

  /// Another move was under way; nothing was asked.
  busy,
}

/// Why a move failed, or what is to be said of one that was made.
enum MoveReason {
  /// Another item is where this one was: nothing was touched.
  anotherItem,

  /// A side said no: [MoveResult.detail] has its words.
  refused,

  /// A side did not answer in time.
  noAnswer,

  /// A callback threw.
  error,

  /// Moved, or back where it was, but the other side did not confirm it stopped: it may still be playing.
  stillThere,

  /// Moved, and plays without its sound until the person presses (`AppPlayer.hear`).
  silenced,
}

/// What a move is doing.
enum MoveStage { loading, stopping, starting, restoring }

final class MoveResult {
  const MoveResult(
    this.outcome, {
    this.reason,
    this.detail,
    this.sourceGoesOn = false,
  });
  final MoveOutcome outcome;
  final MoveReason? reason;

  /// The endpoint's own words.
  final String? detail;

  /// It was not moved, and is where it was: never stopped, or going again.
  final bool sourceGoesOn;
}

/// How long a stop has to answer before the move goes on without it.
const _stopWait = Duration(seconds: 2);

final class _Stopped implements Exception {
  const _Stopped(this.reason, [this.detail]);
  final MoveReason reason;
  final String? detail;
}

/// Moves one item between the player here and a player elsewhere: the destination loads it standing paused, the
/// source stops, the destination goes on. Where a destination can only play at once, the source stops as it says
/// so. [T] is the app's own id of an item, compared by `==`.
final class PlayMove<T> {
  PlayMove({
    required MoveEndpoint<T> here,
    required MoveEndpoint<T> there,
    this.patience = const Duration(seconds: 10),
  }) : _here = here,
       _there = there {
    if (patience <= Duration.zero) {
      throw ArgumentError.value(patience, 'patience', 'must be above zero');
    }
  }

  final MoveEndpoint<T> _here, _there;

  /// How long a load and a going on have to answer. A stop has 2 s.
  final Duration patience;

  final _stage = ValueNotifier<MoveStage?>(null);
  Completer<void>? _cancel;
  bool _toHere = false;
  bool _committed = false;
  bool _disposed = false;

  /// Null while nothing is under way.
  ValueListenable<MoveStage?> get stage => _stage;

  /// From here to elsewhere. With [feedsBoth] the player here goes on while the device loads; without, for a host
  /// that cannot send to both, it stops first and takes up again if the device fails.
  Future<MoveResult> there(T item, {required bool feedsBoth}) =>
      _run(item, _here, _there, feedsBoth);

  /// From elsewhere to here. A device that does not answer keeps nobody waiting: it plays here, and the result
  /// says [MoveReason.stillThere].
  Future<MoveResult> back(T item, {bool feedsBoth = true}) =>
      _run(item, _there, _here, feedsBoth);

  /// The person thought better of it. False where nothing is under way, or the destination may already be heard.
  bool cancel() {
    final cancel = _cancel;
    if (cancel == null || _committed || cancel.isCompleted) return false;
    cancel.complete();
    return true;
  }

  /// The player here is going: call it as you dispose that. Nothing of `here` is called afterwards. A move to
  /// elsewhere goes through; a move back is given up, and the device goes on.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final cancel = _cancel;
    if (cancel != null && _toHere && !cancel.isCompleted) cancel.complete();
  }

  bool _gone(MoveEndpoint<T> side) => _disposed && identical(side, _here);

  Future<MoveResult> _run(
    T item,
    MoveEndpoint<T> source,
    MoveEndpoint<T> destination,
    bool feedsBoth,
  ) async {
    if (_disposed) throw StateError('the move is disposed');
    if (_cancel != null) return const MoveResult(MoveOutcome.busy);
    final cancel = _cancel = Completer<void>();
    _committed = false;
    _toHere = identical(destination, _here);
    try {
      return await _move(cancel, item, source, destination, feedsBoth);
    } finally {
      _cancel = null;
      _set(null);
    }
  }

  void _set(MoveStage? stage) {
    if (!_disposed) _stage.value = stage;
  }

  Future<R> _call<R>(FutureOr<R> Function() callback, Duration limit) async {
    try {
      return await Future<R>.sync(callback).timeout(limit);
    } on TimeoutException {
      throw const _Stopped(MoveReason.noAnswer);
    } on Object {
      throw const _Stopped(MoveReason.error);
    }
  }

  Future<void> _done(
    FutureOr<String?> Function() callback,
    Duration limit,
  ) async {
    final refusal = await _call(callback, limit);
    if (refusal != null) throw _Stopped(MoveReason.refused, refusal);
  }

  Future<MoveResult> _move(
    Completer<void> cancel,
    T item,
    MoveEndpoint<T> source,
    MoveEndpoint<T> destination,
    bool feedsBoth,
  ) async {
    bool holds() => source.holds?.call(item) ?? true;
    PlaybackPlace? saved;
    var paused = false;
    var sourceStopped = false;
    // It did not say it stopped, or another item is there now: not to be loaded there again.
    var sourceLeft = false;
    var stillThere = false;
    var asked = false;
    var heard = false;
    _Stopped? failure;

    Future<void> stopSource() async {
      if (_gone(source)) return;
      if (!holds()) {
        sourceLeft = true;
        return;
      }
      _set(MoveStage.stopping);
      try {
        await _done(source.stop, _stopWait);
        sourceStopped = true;
      } on _Stopped catch (stopped) {
        // One that said no goes on; one that said nothing may or may not.
        sourceLeft = stopped.reason != MoveReason.refused;
        // Playing here comes first.
        if (!_toHere) rethrow;
        stillThere = true;
      }
    }

    try {
      if (!holds()) {
        return const MoveResult(
          MoveOutcome.failed,
          reason: MoveReason.anotherItem,
        );
      }
      paused = await _call(() => source.paused?.call() ?? false, patience);
      saved = await _call(source.place, patience);
      if (!feedsBoth && !cancel.isCompleted) await stopSource();
      if (!cancel.isCompleted && !_gone(destination)) {
        _set(MoveStage.loading);
        asked = true;
        final load = await Future.any<MoveLoad?>([
          _call(() => destination.load(item, saved), patience),
          cancel.future.then((_) => null),
        ]);
        if (load?.refusal != null) {
          asked = false;
          throw _Stopped(MoveReason.refused, load!.refusal);
        }
        if (load != null && !cancel.isCompleted) {
          if (load.plays) heard = _committed = true;
          if (feedsBoth) {
            // The source went on meanwhile: this is the place to come back to.
            if (!_gone(source) && holds()) {
              saved = await _call(source.place, patience);
              paused = await _call(
                () => source.paused?.call() ?? false,
                patience,
              );
            }
            if (!cancel.isCompleted) await stopSource();
          }
          if (!cancel.isCompleted && !_gone(destination)) {
            _committed = true;
            if (!load.plays || paused) {
              _set(MoveStage.starting);
              heard = true;
              await _done(() => destination.goOn(paused: paused), patience);
            }
            final silenced =
                !paused &&
                !_gone(destination) &&
                (destination.silenced?.call() ?? false);
            return MoveResult(
              MoveOutcome.moved,
              reason: stillThere
                  ? MoveReason.stillThere
                  : silenced
                  ? MoveReason.silenced
                  : null,
            );
          }
        }
      }
    } on _Stopped catch (stopped) {
      failure = stopped;
    }

    // Put back what was changed.
    final cancelled = failure == null;
    _committed = true;
    var mayBeHeard = false;
    if (asked && !_gone(destination)) {
      if (cancelled && !heard) {
        // Nothing there can be heard: nobody waits for it.
        unawaited(_call(destination.stop, _stopWait).catchError((_) => null));
      } else {
        try {
          await _done(destination.stop, _stopWait);
        } on _Stopped {
          mayBeHeard = heard;
          stillThere = true;
        }
      }
    }
    var goesOn = !sourceStopped && !sourceLeft && !_gone(source);
    if (sourceStopped && !mayBeHeard && !_gone(source) && holds()) {
      _set(MoveStage.restoring);
      try {
        final load = await _call(() => source.load(item, saved), patience);
        if (load.refusal == null) {
          if (!load.plays || paused) {
            await _done(() => source.goOn(paused: paused), patience);
          }
          goesOn = true;
        }
      } on _Stopped {
        goesOn = false;
      }
    }
    return MoveResult(
      cancelled ? MoveOutcome.cancelled : MoveOutcome.failed,
      reason: failure?.reason ?? (stillThere ? MoveReason.stillThere : null),
      detail: failure?.detail,
      sourceGoesOn: goesOn,
    );
  }
}
