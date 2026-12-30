import 'package:flutter/foundation.dart';

import 'values.dart';

/// The state and commands used by playback controls.
abstract interface class PlayerControls {
  ValueListenable<PlayerState> get state;
  ValueListenable<Duration> get position;
  ValueListenable<PlayerStretch?> get buffered;
  ValueListenable<PlayerStretch?> get seekable;
  ValueListenable<Duration> get stoodStill;
  ValueListenable<List<String>> get subtitles;

  Future<void> play();
  Future<void> pause();

  /// Held within [seekable].
  Future<void> seek(Duration to);

  /// Goes to the newest playable place in a live item.
  Future<void> toNewest();

  Future<void> setSpeed(double speed);
  Future<void> setVolume(double volume);
  Future<void> setMuted(bool muted);
  Future<void> choose(PlayerTrack track);
  Future<void> withoutSubtitles();

  /// One size, or automatic when [size] is null.
  Future<void> hold(PlayerSize? size);
}
