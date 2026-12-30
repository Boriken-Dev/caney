import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app_player.dart';
import '../elsewhere_player.dart';
import '../elsewhere_state.dart';
import '../play_move.dart';
import '../values.dart';
import 'devices.dart';

/// What the app's host gives for one device: the player made for it, and what a move asks.
final class DeviceLink<T> {
  const DeviceLink({
    required this.player,
    required this.load,
    required this.stop,
  });

  /// A new one for each link. [PlayElsewhere] disposes it as it lets the device go.
  final ElsewherePlayer player;

  /// As [MoveEndpoint.elsewhere]'s.
  final FutureOr<ElsewhereLoad> Function(T item, PlaybackPlace? place) load;

  /// Ends [T] there and no other; null, or why not.
  final FutureOr<String?> Function(T item) stop;
}

/// What plays on a device, or is on its way there.
final class PlayingOn<T> {
  const PlayingOn._(this.device, this.item, this.title, this.player);

  final PlayDevice device;
  final T item;
  final String? title;
  final ElsewherePlayer player;

  /// Somebody else has the device: nothing there is paused or stopped from here.
  bool get inOtherHands =>
      player.reported.value.inHandsOf != null || !player.has(item);
}

/// One device that is held, and where the item was while it was ours.
final class _Side<T> {
  _Side(this.on, this.link, this._changed)
    : endpoint = MoveEndpoint<T>.elsewhere(
        link.player,
        load: link.load,
        stop: link.stop,
      ) {
    link.player.state.addListener(_look);
    link.player.reported.addListener(_look);
    link.player.position.addListener(_keep);
  }

  final PlayingOn<T> on;
  final DeviceLink<T> link;
  final MoveEndpoint<T> endpoint;
  final VoidCallback _changed;
  PlaybackPlace? place;

  void _keep() {
    if (!on.inOtherHands) place = link.player.playhead ?? place;
  }

  void _look() {
    _keep();
    _changed();
  }

  void dispose() {
    link.player.state.removeListener(_look);
    link.player.reported.removeListener(_look);
    link.player.position.removeListener(_keep);
    unawaited(link.player.dispose());
  }
}

/// A stop that no move waits for has this long, as a move's does.
const _stopWait = Duration(seconds: 2);

/// A device that slept may take many seconds more: past this the person is told.
const _slowAfter = Duration(seconds: 10);

/// Playing on another device, for what a person sees of it: it holds the one device in use and makes the moves there
/// and back with [PlayMove]. Keep one beside the player here; both outlive the pages. It tells its listeners when
/// anything a button, a list or a bar shows has changed. [T] is the app's own id of an item, compared by `==`.
class PlayElsewhere<T extends Object> extends ChangeNotifier {
  PlayElsewhere({
    required this.search,
    required this.here,
    required this._open,
    required this._connect,
    this.listShown,
    this.onMoved,
    this.feedsBoth = true,
    this.patience = const Duration(seconds: 30),
  }) : _local = MoveEndpoint<T>.player(here, open: _open) {
    search.addListener(_changed);
    here.state.addListener(_hereChanged);
  }

  /// The devices there are, or why none can be found.
  final ValueListenable<DeviceSearch> search;

  /// The player on this device.
  final AppPlayer here;

  /// The list of devices opened or closed: an app that searches only then does it here.
  final void Function(bool shown)? listShown;

  /// What a move came to, and the device it was with: for `moveMessage`.
  final void Function(MoveResult result, PlayDevice device)? onMoved;

  /// As [PlayMove.there]'s: false for a host that cannot send to both.
  final bool feedsBoth;

  /// How long connecting, a load and a going on have to answer: a television that slept takes 20 s to load.
  final Duration patience;

  final FutureOr<PlayerWay?> Function(
    T item, {
    Duration? start,
    required bool paused,
  })
  _open;
  final FutureOr<DeviceLink<T>> Function(PlayDevice device) _connect;
  final MoveEndpoint<T> _local;

  _Side<T>? _side;
  PlayMove<T>? _move;
  bool _moveIsHere = false;
  MoveStage? _own;
  Completer<void>? _cancelled;
  PlayDevice? _to;
  // The item was on another device as this move began.
  bool _switching = false;
  Timer? _slow;
  bool _takingLong = false;
  bool _disposed = false;

  /// What plays on a device; null: nothing does.
  PlayingOn<T>? get current => _side?.on;

  /// What a move or a stop is doing now; null: nothing is under way.
  MoveStage? get stage => _own == null ? null : _move?.stage.value ?? _own;

  bool get moving => _own != null;

  /// The device the move under way takes the item to; null: none does.
  PlayDevice? get movingTo => _to;

  /// The move to [movingTo] has taken ten seconds: a device that slept is slow to start.
  bool get takingLong => _takingLong;

  /// Whether [item]'s picture is on a device and not here. One on its way there is still here until it has moved.
  bool isElsewhere(T item) {
    final on = current;
    if (on == null || on.item != item) return false;
    if (!moving) return true;
    if (_to != null) return _switching;
    // Coming back, or being stopped there: the device's place stays until there is a picture here.
    return switch (here.state.value.phase) {
      PlayerPhase.idle || PlayerPhase.opening || PlayerPhase.failed => true,
      PlayerPhase.playing ||
      PlayerPhase.paused ||
      PlayerPhase.waiting ||
      PlayerPhase.ended => false,
    };
  }

  /// Whether [cancel] may still take effect.
  bool get canCancel => switch (stage) {
    MoveStage.loading => true,
    MoveStage.stopping || MoveStage.starting => _move != null,
    MoveStage.restoring || null => false,
  };

  /// Takes [item] to [device]: from the player here, or from the device that has it. Nothing while a move is under way.
  Future<void> playOn(PlayDevice device, T item, {String? title}) async {
    final from = _side;
    if (!_begin(MoveStage.loading, to: device)) return;
    _switching = from != null && from.on.item == item;
    _slow = Timer(_slowAfter, () {
      _takingLong = true;
      _changed();
    });
    final cancelled = _cancelled = Completer<void>();
    final asked = Future<DeviceLink<T>>.sync(() => _connect(device));
    DeviceLink<T>? link;
    var failed = MoveReason.error;
    try {
      link = await Future.any<DeviceLink<T>?>([
        asked,
        cancelled.future.then((_) => null),
      ]).timeout(patience);
    } on TimeoutException {
      failed = MoveReason.noAnswer;
      cancelled.complete();
    } on Object {
      // Said by the result.
    }
    if (link == null || cancelled.isCompleted || _disposed) {
      // One that comes late, or was not wanted any more, is let go.
      unawaited(
        asked.then((late) => late.player.dispose(), onError: (_, _) {}),
      );
      final gaveUp = cancelled.isCompleted && failed != MoveReason.noAnswer;
      _end(
        MoveResult(
          gaveUp || _disposed ? MoveOutcome.cancelled : MoveOutcome.failed,
          reasons: {if (!gaveUp) failed},
          sourceGoesOn: true,
        ),
        device,
      );
      return;
    }
    _cancelled = null;

    final switching = _switching;
    final idle = switch (here.state.value.phase) {
      PlayerPhase.idle || PlayerPhase.failed => true,
      _ => false,
    };
    final to = _Side<T>(
      PlayingOn<T>._(device, item, title, link.player),
      link,
      _changed,
    );
    _side = to;
    final move = _watch(
      PlayMove<T>(
        here: switching ? from!.endpoint : (idle ? _nothing() : _local),
        there: to.endpoint,
        patience: patience,
      ),
      here: !switching,
    );
    final result = await move.there(item, feedsBoth: feedsBoth);
    if (result.outcome != MoveOutcome.moved) {
      _side = from;
      to.dispose();
    } else if (from != null) {
      // Another item on another device: one device is held at a time.
      if (!switching &&
          from.on.device.id != device.id &&
          !from.on.inOtherHands) {
        unawaited(_leave(from));
      }
      from.dispose();
    }
    _end(result, device);
  }

  /// Brings what plays elsewhere to the player here. Call it in the press itself: a browser gives sound to one.
  /// Where somebody else has the device it only plays here, from where it was, and stops nothing there.
  Future<void> playHere() async {
    final from = _side;
    if (from == null || moving) return;
    final item = from.on.item;
    if (from.on.inOtherHands) {
      final place = from.place;
      final opening = Future<void>.sync(
        () async => await _open(
          item,
          start: place?.isLive ?? false ? null : place?.position,
          paused: false,
        ),
      );
      _side = null;
      from.dispose();
      _changed();
      try {
        await opening;
      } on Object {
        onMoved?.call(
          const MoveResult(MoveOutcome.failed, reasons: {MoveReason.error}),
          from.on.device,
        );
      }
      return;
    }
    _begin(MoveStage.loading);
    final move = _watch(
      PlayMove<T>(here: _local, there: from.endpoint, patience: patience),
      here: true,
    );
    final result = await move.back(item, feedsBoth: feedsBoth);
    if (result.outcome == MoveOutcome.moved) {
      _side = null;
      from.dispose();
    }
    _end(result, from.on.device);
  }

  /// Ends it on the device and lets the device go. One that does not confirm keeps its controls, to try again.
  Future<void> stopThere() async {
    final from = _side;
    if (from == null || moving) return;
    ElsewherePresence presence() => from.link.player.reported.value.presence;
    if (from.on.inOtherHands || presence() == ElsewherePresence.gone) {
      _side = null;
      from.dispose();
      _changed();
      return;
    }
    _begin(MoveStage.stopping);
    final stopped = await _stopped(from);
    if (stopped || presence() != ElsewherePresence.present) {
      _side = null;
      from.dispose();
    }
    _end(stopped ? null : _stillThere, from.on.device);
  }

  /// The person thought better of it. False where nothing is under way, or the device may already be heard.
  bool cancel() {
    if (!canCancel) return false;
    final move = _move;
    if (move != null) return move.cancel();
    final cancelled = _cancelled;
    if (cancelled == null || cancelled.isCompleted) return false;
    cancelled.complete();
    return true;
  }

  /// Dispose it before the player here. A move to a device goes through; the device goes on as it is.
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    search.removeListener(_changed);
    here.state.removeListener(_hereChanged);
    final cancelled = _cancelled;
    if (cancelled != null && !cancelled.isCompleted) cancelled.complete();
    _slow?.cancel();
    if (_moveIsHere) _move?.dispose();
    // A move under way lets its devices go as it ends.
    if (!moving) _side?.dispose();
    super.dispose();
  }

  static const _stillThere = MoveResult(
    MoveOutcome.moved,
    reasons: {MoveReason.stillThere},
  );

  /// Nothing is open here: a move from it has nothing to stop or to put back.
  MoveEndpoint<T> _nothing() => MoveEndpoint<T>(
    place: () => null,
    load: (_, _) => const MoveLoad.paused(),
    goOn: (_, {required paused}) => null,
    stop: (_) => null,
  );

  Future<bool> _stopped(_Side<T> side) async {
    try {
      return await Future<String?>.sync(() => side.link.stop(side.on.item))
              .timeout(_stopWait) ==
          null;
    } on Object {
      return false;
    }
  }

  Future<void> _leave(_Side<T> side) async {
    if (!await _stopped(side)) onMoved?.call(_stillThere, side.on.device);
  }

  PlayMove<T> _watch(PlayMove<T> move, {required bool here}) {
    _move = move;
    _moveIsHere = here;
    move.stage.addListener(_changed);
    return move;
  }

  bool _begin(MoveStage stage, {PlayDevice? to}) {
    if (_disposed) throw StateError('PlayElsewhere is disposed');
    if (moving) return false;
    _own = stage;
    _to = to;
    _changed();
    return true;
  }

  void _end(MoveResult? result, PlayDevice device) {
    _move?.stage.removeListener(_changed);
    _move = null;
    _moveIsHere = false;
    _cancelled = null;
    _own = null;
    _to = null;
    _switching = false;
    _slow?.cancel();
    _takingLong = false;
    if (_disposed) {
      _side?.dispose();
      _side = null;
      return;
    }
    notifyListeners();
    if (result != null) onMoved?.call(result, device);
  }

  void _hereChanged() {
    if (moving) _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }
}
