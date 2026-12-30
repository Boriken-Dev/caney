import 'values.dart';

enum ElsewherePresence { present, away, gone }

/// One observation from the device. [age] is its age when the app received it.
final class ElsewhereState {
  const ElsewhereState({
    this.phase = PlayerPhase.idle,
    this.position,
    this.age = Duration.zero,
    this.length,
    this.isLive = false,
    this.liveRange,
    this.behind,
    this.shownAt,
    this.speed = 1,
    this.volume = 1,
    this.muted = false,
    this.tracks = const [],
    this.sizes = const [],
    this.size,
    this.held = false,
    this.can = const {},
    this.inHandsOf,
  }) : presence = ElsewherePresence.present,
       reason = null,
       assert(speed > 0 && speed < double.infinity),
       assert(volume >= 0 && volume <= 1);

  const ElsewhereState.away(String? reason)
    : this._absent(ElsewherePresence.away, reason);

  const ElsewhereState.gone(String reason)
    : this._absent(ElsewherePresence.gone, reason);

  const ElsewhereState._absent(this.presence, this.reason)
    : phase = PlayerPhase.idle,
      position = null,
      age = Duration.zero,
      length = null,
      isLive = false,
      liveRange = null,
      behind = null,
      shownAt = null,
      speed = 1,
      volume = 1,
      muted = false,
      tracks = const [],
      sizes = const [],
      size = null,
      held = false,
      can = const {},
      inHandsOf = null;

  final PlayerPhase phase;

  /// From the item's own beginning. Null when the device gives no place.
  final Duration? position;
  final Duration age;
  final Duration? length;
  final bool isLive;
  final PlayerStretch? liveRange;
  final Duration? behind;
  final DateTime? shownAt;
  final double speed, volume;
  final bool muted;
  final List<PlayerTrack> tracks;
  final List<PlayerSize> sizes;
  final PlayerSize? size;
  final bool held;
  final Set<PlayerAction> can;

  /// The host's label for the person or device holding the session, if given.
  final String? inHandsOf;
  final ElsewherePresence presence;
  final String? reason;
}

/// An item's place to use when starting playback on another player.
sealed class PlaybackPlace {
  const PlaybackPlace();
}

final class FromBeginning extends PlaybackPlace {
  const FromBeginning(this.position);
  final Duration position;
}

final class AtPictureTime extends PlaybackPlace {
  const AtPictureTime(this.time);
  final DateTime time;
}

final class BehindNewest extends PlaybackPlace {
  const BehindNewest(this.distance);
  final Duration distance;
}
