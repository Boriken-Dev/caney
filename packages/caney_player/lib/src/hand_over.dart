import 'dart:async';

import 'elsewhere_state.dart';

/// What the app does at one of the two places an item of its own plays. Each answer is null for done, or why not.
final class HandOverEndpoint<T> {
  const HandOverEndpoint({
    required this.place,
    required this.startSilently,
    required this.enableSound,
    required this.stop,
  });

  /// Where it is in its item now; null where an item has no place.
  final PlaybackPlace? Function() place;

  /// Gets [item] going at [place] without being heard, muted or held paused, and answers once that is confirmed.
  /// A null place is where the item begins. Nothing but [enableSound] may make it heard, however late it comes.
  final FutureOr<String?> Function(T item, PlaybackPlace? place) startSilently;

  /// Lets what [startSilently] got going play and be heard, at the volume and mute the person had.
  final FutureOr<String?> Function() enableSound;

  /// Stops it. Null means stopped for good: nothing asked before starts it or gives it sound afterwards. A device
  /// that is gone has nothing to stop, so this answers null.
  final FutureOr<String?> Function() stop;
}

enum HandOverOutcome {
  /// The destination plays and the source is stopped.
  moved,

  /// [HandOver.cancel] took effect.
  cancelled,

  /// A step failed: [HandOverResult.failure] says which.
  failed,

  /// Another hand-over was under way; nothing was asked.
  busy,
}

enum HandOverStep {
  sourcePlace,
  sourceStop,
  destinationStart,
  destinationSound,
  destinationStop,
  sourceRestart,
  sourceSound,
}

enum HandOverProblem {
  /// The callback answered why not: [HandOverFailure.reason].
  refused,

  /// No answer within [HandOver.patience].
  timedOut,

  /// The callback threw.
  callbackFailed,
}

final class HandOverFailure {
  const HandOverFailure(this.step, this.problem, {this.reason});
  final HandOverStep step;
  final HandOverProblem problem;

  /// The app's own words.
  final String? reason;
}

final class HandOverResult {
  const HandOverResult(
    this.outcome, {
    this.failure,
    this.recoveryFailure,
    this.sourceGoesOn = false,
  });
  final HandOverOutcome outcome;

  /// What failed first.
  final HandOverFailure? failure;

  /// What failed while putting things back.
  final HandOverFailure? recoveryFailure;

  /// The source was never stopped, or is playing again. False after [HandOverOutcome.moved], and where it may be
  /// stopped: then the app says so, and the person chooses where to play.
  final bool sourceGoesOn;
}

final class _Move {
  final cancelled = Completer<void>();
  bool committed = false;
}

/// Moves one item between the player here and a player elsewhere, without sound from both: the destination is
/// given sound only after the source is confirmed stopped. [T] is the app's own choice of an item.
final class HandOver<T> {
  HandOver({
    required HandOverEndpoint<T> here,
    required HandOverEndpoint<T> there,
    this.patience = const Duration(seconds: 15),
  }) : _here = here,
       _there = there {
    if (patience <= Duration.zero) {
      throw ArgumentError.value(patience, 'patience', 'must be above zero');
    }
  }

  final HandOverEndpoint<T> _here, _there;

  /// How long each callback has to answer.
  final Duration patience;

  _Move? _active;

  /// From here to elsewhere. With [mayOverlap] the player here goes on until the device plays; without, for a host
  /// that cannot feed both, it stops first and goes on at its place if the device fails.
  Future<HandOverResult> there(T item, {required bool mayOverlap}) =>
      _transfer(item, _here, _there, mayOverlap);

  /// From elsewhere to here: here gets going, the device stops, here is heard.
  Future<HandOverResult> back(T item, {bool mayOverlap = true}) =>
      _transfer(item, _there, _here, mayOverlap);

  /// The person thought better of it. False where nothing is under way, or the destination is already being given
  /// its sound.
  bool cancel() {
    final move = _active;
    if (move == null || move.committed || move.cancelled.isCompleted) {
      return false;
    }
    move.cancelled.complete();
    return true;
  }

  Future<HandOverResult> _transfer(
    T item,
    HandOverEndpoint<T> source,
    HandOverEndpoint<T> destination,
    bool mayOverlap,
  ) async {
    if (_active != null) {
      return const HandOverResult(HandOverOutcome.busy);
    }
    final move = _active = _Move();
    try {
      return await _move(move, item, source, destination, mayOverlap);
    } finally {
      _active = null;
    }
  }

  Future<HandOverFailure?> _call(
    HandOverStep step,
    FutureOr<String?> Function() callback,
  ) async {
    try {
      final reason = await Future<String?>.sync(callback).timeout(patience);
      return reason == null
          ? null
          : HandOverFailure(step, HandOverProblem.refused, reason: reason);
    } on TimeoutException {
      return HandOverFailure(step, HandOverProblem.timedOut);
    } on Object {
      return HandOverFailure(step, HandOverProblem.callbackFailed);
    }
  }

  Future<HandOverResult> _move(
    _Move move,
    T item,
    HandOverEndpoint<T> source,
    HandOverEndpoint<T> destination,
    bool mayOverlap,
  ) async {
    PlaybackPlace? saved;
    HandOverFailure? failure;
    var sourceStopped = false;
    var destinationAsked = false;
    var soundAsked = false;
    bool goesOn() => failure == null && !move.cancelled.isCompleted;
    void look() {
      try {
        saved = source.place();
      } on Object {
        failure = const HandOverFailure(
          HandOverStep.sourcePlace,
          HandOverProblem.callbackFailed,
        );
      }
    }

    Future<void> stopSource() async {
      failure = await _call(HandOverStep.sourceStop, source.stop);
      sourceStopped = failure == null;
    }

    look();
    if (!mayOverlap && goesOn()) await stopSource();
    if (goesOn()) {
      destinationAsked = true;
      failure = await Future.any<HandOverFailure?>([
        _call(
          HandOverStep.destinationStart,
          () => destination.startSilently(item, saved),
        ),
        move.cancelled.future.then((_) => null),
      ]);
    }
    if (mayOverlap && goesOn()) {
      // The source went on meanwhile: this is the place to come back to.
      look();
      if (goesOn()) await stopSource();
    }
    if (goesOn()) {
      move.committed = true;
      soundAsked = true;
      failure = await _call(
        HandOverStep.destinationSound,
        destination.enableSound,
      );
      if (failure == null) {
        return const HandOverResult(HandOverOutcome.moved);
      }
    }

    move.committed = true;
    HandOverFailure? recovery;
    var audible = false;
    if (destinationAsked) {
      recovery = await _call(HandOverStep.destinationStop, destination.stop);
      // One that was given sound and does not confirm it stopped may still be heard.
      audible = recovery != null && soundAsked;
    }
    // A stop that did not answer may yet have happened.
    var sourceGoesOn =
        !sourceStopped &&
        !(failure?.step == HandOverStep.sourceStop &&
            failure?.problem != HandOverProblem.refused);
    if (sourceStopped && !audible) {
      final restart =
          await _call(
            HandOverStep.sourceRestart,
            () => source.startSilently(item, saved),
          ) ??
          await _call(HandOverStep.sourceSound, source.enableSound);
      sourceGoesOn = restart == null;
      recovery = restart ?? recovery;
    }
    return HandOverResult(
      failure == null ? HandOverOutcome.cancelled : HandOverOutcome.failed,
      failure: failure,
      recoveryFailure: recovery,
      sourceGoesOn: sourceGoesOn,
    );
  }
}
