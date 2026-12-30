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

## `HandOver`: there and back

```dart
final class HandOver<T> {                        // T: the app's own choice of an item
  HandOver({required HandOverEndpoint<T> here, required HandOverEndpoint<T> there,
      Duration patience = const Duration(seconds: 15)});      // for each callback
  Future<HandOverResult> there(T item, {required bool mayOverlap});
  Future<HandOverResult> back(T item, {bool mayOverlap = true});
  bool cancel();                                 // false once the destination is being given its sound
}
final class HandOverEndpoint<T> {
  const HandOverEndpoint({required PlaybackPlace? Function() place,
      required FutureOr<String?> Function(T item, PlaybackPlace? place) startSilently,
      required FutureOr<String?> Function() enableSound,
      required FutureOr<String?> Function() stop});           // each answers null for done, or why not
}
final class HandOverResult { final HandOverOutcome outcome; final HandOverFailure? failure, recoveryFailure; final bool sourceGoesOn; }
final class HandOverFailure { final HandOverStep step; final HandOverProblem problem; final String? reason; }
enum HandOverOutcome { moved, cancelled, failed, busy }
enum HandOverStep { sourcePlace, sourceStop, destinationStart, destinationSound, destinationStop, sourceRestart, sourceSound }
enum HandOverProblem { refused, timedOut, callbackFailed }
```

**What the callbacks promise**, on which never having sound from both rests:

- `startSilently` gets the item going without being heard, muted or held paused, and answers once that is confirmed: for a device, once
  its state says so. Nothing but `enableSound` may make it heard, however late it comes.
- `enableSound` lets it play and be heard, at the volume and mute the person had.
- `stop` answering null means stopped for good: nothing asked before starts it or gives it sound afterwards. A device that is gone has
  nothing to stop, so it answers null.

**There**, with `mayOverlap`: the device starts silently while the player here goes on; then here stops; then the device is given sound.
The device is at the place asked for as the move began, so what played here while it loaded plays again. Without `mayOverlap`, for a host
that cannot feed both: here stops first. **Back** is the same the other way round.

**When a step fails or the person cancels,** the destination is stopped and a source that had been stopped starts again at its place,
playing. `sourceGoesOn` is true where the source was never stopped or plays again. It is false where it may be stopped: a `stop` that did
not answer, a restart that failed, or a destination that was told to be heard and did not confirm it stopped. Say so then, and let the
person choose. A `recoveryFailure` with `sourceGoesOn` true is a destination that may still show the item, silently.

**The place** is the endpoint's `place`: from the item's own beginning; for a live one the time of day of the picture, else how far behind
the newest. `ElsewherePlayer.playhead` gives it for a device. A player here has its `position`, `state.value.isLive` and `seekable` to
make it from.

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
