# caney_player: playing elsewhere

For a device that fetches and plays an item itself. Nothing here knows a protocol, a maker, an address or a format: the app gives states
and takes commands. There is no picture, button or list here.

A bar, a menu, keys and `NowPlaying` take `PlayerControls`, which `AppPlayer` and `ElsewherePlayer` both are (`AGENTS.md`).

## `ElsewherePlayer`

One player is one session with a device. Make another for another session.

```dart
final class ElsewherePlayer implements PlayerControls {
  ElsewherePlayer({required Stream<ElsewhereState> states, required FutureOr<bool> Function(ElsewhereCommand) take});
  ValueListenable<ElsewhereState> get reported;          // the last one given: presence, reason, inHandsOf
  Stream<ElsewhereCommandResult> get commandResults;     // one for every command asked for
  PlaybackPlace? get playhead;                           // for a hand-over; kept when away or gone
  Future<void> dispose();
}

final class ElsewhereState {
  const ElsewhereState({PlayerPhase phase = PlayerPhase.idle, Duration? position, Duration age = Duration.zero,
      Duration? length, bool isLive = false, PlayerStretch? liveRange, Duration? behind, DateTime? shownAt,
      double speed = 1, double volume = 1, bool muted = false, List<PlayerTrack> tracks = const [],
      List<PlayerSize> sizes = const [], PlayerSize? size, bool held = false,
      Set<PlayerAction> can = const {}, String? inHandsOf});
  const ElsewhereState.away(String? reason);             // it does not answer and is being tried again
  const ElsewhereState.gone(String reason);              // over for this player
  final ElsewherePresence presence;                      // present, away, gone
}

sealed class PlaybackPlace {}
final class FromBeginning extends PlaybackPlace { final Duration position; }
final class AtPictureTime extends PlaybackPlace { final DateTime time; }
final class BehindNewest extends PlaybackPlace { final Duration distance; }

sealed class ElsewhereCommand { final PlayerAction action; }
ElsewherePlay() ElsewherePause() ElsewhereSeek(Duration to) ElsewhereNewest() ElsewhereSpeed(double speed)
ElsewhereVolume(double volume) ElsewhereMute(bool muted) ElsewhereHold(PlayerSize? size)
ElsewhereTrack(TrackKind kind, String id)  ElsewhereTrack.withoutSubtitles()     // id null

final class ElsewhereCommandResult { final ElsewhereCommand command; final ElsewhereCommandOutcome outcome; }
enum ElsewhereCommandOutcome { applied, corrected, superseded, refused, timedOut, unavailable }
```

**What a state says.** Give a new one whenever something changes, with its `age` as it arrives: how long ago it was so. `position`,
`length` and `liveRange` count from the item's own beginning. Lists and sets are not changed after they are given. A photo, or anything
with no place, gives no `position`: `length` and `seekable` are then null and `position` reads zero. `can` is what has an effect now;
a command not in it is `unavailable` and is not sent. `inHandsOf` is the host's words for who has the session; the player does nothing
about it.

**The place** is counted on from a state's arrival by a steady clock: only while playing, times `speed`, and held within the length or
the live range. The live range moves on at the clock's pace, paused too. A new state under a second off does not move the place at once:
it runs a quarter slower or faster until it is right.

**A command** shows at once. `take` answers whether the device took it; deliver them in the order it is called. Of several for one
control only the last counts, and at most four a second are sent. One is over when:

- a state says what was asked, or the device already did: `applied`;
- a state made 2 s or more after it was taken says otherwise, unless the device is opening or waiting: `corrected`;
- `take` answered false or threw: `refused`;
- 5 s have passed since it was asked for: `corrected` where it was taken and a state has come since it was sent, else `timedOut`;
- the device went away or is gone, or the player was disposed: `unavailable`.

In each but the first the device's own word is shown again. A choice of a track may take the device seconds: the kind is in
`state.value.choosing` and the old one stays marked meanwhile, and only its word or the 5 s end it.

**Away**, or a stream that errs or ends: the last state stands, nothing is counted on and nothing can be asked (`can` is empty). The next
state takes it up again. **Gone**: `state.value.phase` is `ended`, `failures` has the reason as `PlayerProblem.unreachable` with no way,
and later states are ignored.

`stoodStill` counts while the device says it is waiting after it has played or stood paused. A host that says nothing is not a stall.
`buffered` is null and `subtitles` empty: the device draws its own.

## In an app's tests

`package:caney_player/testing.dart`:

```dart
final class ScriptedElsewhere {
  ScriptedElsewhere();
  late final ElsewherePlayer player;
  final List<ElsewhereCommand> asked;                    // what was sent
  FutureOr<bool> Function(ElsewhereCommand) take;        // answers true until replaced
  void show(ElsewhereState state);
  Future<void> dispose();
}
```

Drive it with a fake clock (`fakeAsync`): the player's clock and timers follow it.
