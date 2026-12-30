# caney_player: playing elsewhere

For a device that fetches and plays an item itself. Nothing here knows a protocol, a maker, an address or a format: the app gives states
and takes commands. There is no picture, button or list here.

A bar, a menu, keys and `NowPlaying` take `PlayerControls`, which `AppPlayer` and `ElsewherePlayer` both are (`AGENTS.md`).

## An example

A film or a channel goes to a device and back. `tv` is an `ElsewherePlayer` over the states of the app's own host.

```dart
// load: asks the host for the film at `place`, standing paused. stop: ends it there. Each answers null, or why not.
final move = PlayMove<String>(                                   // the app's own id of an item
  here: MoveEndpoint.player(
    player,
    ways: (film) => [
      PlayerWay(name: film, address: Uri.https('example.com', '/$film.m3u8'), packaging: Packaging.hls),
    ],
  ),
  there: MoveEndpoint.elsewhere(tv, load: load, stop: stop),
);

final away = await move.there(film, feedsBoth: true);            // "Play on the TV"
final home = await move.back(film);                              // "Play here"
move.dispose();                                                  // as `player` is disposed
```

## `ElsewherePlayer`

One player is one session with a device. Make another for another session.

```dart
final class ElsewherePlayer implements PlayerControls {
  ElsewherePlayer({required Stream<ElsewhereState> states, required FutureOr<bool> Function(ElsewhereCommand) take,
      Duration quiet = const Duration(minutes: 5)});
  ValueListenable<ElsewhereState> get reported;          // the last one taken: presence, reason, inHandsOf
  Object? get item;                                      // of the last state that named one
  Stream<ElsewhereCommandResult> get commandResults;     // one for every command asked for
  PlaybackPlace? get playhead;                           // for a move; kept when away or gone
  Future<void> dispose();
}

final class ElsewhereState {
  const ElsewhereState({PlayerPhase phase = PlayerPhase.idle, Object? item, Duration? position, Duration age = Duration.zero,
      Duration? length, bool isLive = false, PlayerStretch? liveRange, bool windowMoves = true, Duration? behind,
      DateTime? shownAt, double speed = 1, double volume = 1, bool muted = false, List<PlayerTrack> tracks = const [],
      List<PlayerSize> sizes = const [], PlayerSize? size, bool held = false,
      Set<PlayerAction> can = const {}, String? inHandsOf, String? reason});
  const ElsewhereState.away(String? reason);             // it does not answer and is being tried again
  const ElsewhereState.gone(String reason);              // over for this player
  final ElsewherePresence presence;                      // present, away, gone
}

final class PlaybackPlace {                              // all that is known of where an item is
  const PlaybackPlace({Duration? position, bool isLive = false, Duration? behind, DateTime? shownAt});
}

sealed class ElsewhereCommand { final PlayerAction action; }
ElsewherePlay() ElsewherePause() ElsewhereSeek(Duration to) ElsewhereNewest() ElsewhereSpeed(double speed)
ElsewhereVolume(double volume) ElsewhereMute(bool muted) ElsewhereHold(PlayerSize? size)
ElsewhereTrack(TrackKind kind, String id)  ElsewhereTrack.withoutSubtitles()     // id null

final class ElsewhereCommandResult { final ElsewhereCommand command; final ElsewhereCommandOutcome outcome; }
enum ElsewhereCommandOutcome { applied, corrected, superseded, refused, timedOut, unavailable }
```

**What a state says.** Give a new one whenever something changes, with its `age` as it arrives: how long ago it was so. `position`,
`length` and `liveRange` count from the item's own beginning. Lists and sets are not changed after they are given. A state made before
the last one taken (by 0.5 s or more, going by `age`) is passed over.

- `item` is the app's own id of what the device has, compared by `==`. Name it in every state. What someone else put on has another id.
  A state that names another item starts with no place.
- `windowMoves` is false where the beginning of `liveRange` stays: a recording still being made.
- `reason` of a `failed` state is the host's words, in `state.value.failures`.
- `can` is what has an effect now; a command not in it is `unavailable` and is not sent. Where a device plays and pauses, both `play` and
  `pause` belong in it, whatever it does now: a person may press both before the next state.
- `inHandsOf` is the host's words for who has the session; the player does nothing about it.

**The place** is counted on from a state's arrival by a steady clock: only while playing, times `speed`, and held within the length or
the live range. The live range moves on at the clock's pace, paused too. The last place a state had stays until another comes: a state
with none leaves it standing. It is not counted on while the device is away, after `quiet` with no state, or after the computer slept.
While it plays, a new state under a second off does not move the place at once: it runs a quarter slower or faster until it is right.
Anything else moves it at once, a pause by the device's own remote too. A photo, or anything with no place, gives an `item` of its own
and no `position`: `length` and `seekable` are then null and `position` reads zero.

**A command** shows at once; while a seek, a play or a pause is out the place holds. `take` answers whether the device took it; deliver
them in the order it is called. Of several for one control only the last counts, and at most four a second are sent. One is over when:

- a state made since it was sent says what was asked, or the device already did: `applied`;
- a state made 2 s or more after it was taken says otherwise, unless the device is opening or waiting: `corrected`. For `toNewest` this
  is `applied`: the device's own newest place is taken;
- `take` answered false or threw: `refused`;
- 5 s have passed since it was asked for: `timedOut` where it was not taken or no state has come since it was sent, else `corrected`.
  A choice of a track has 15 s, and so has a command the device is opening or waiting on, and a seek it has said nothing about;
- the device went away or is gone, names another item, or the player was disposed: `unavailable`.

In each but the first the device's own word is shown again. While a track is chosen its kind is in `state.value.choosing` and the old
one stays marked.

**Away**, or a stream that errs or ends: the last state stands, nothing is counted on and nothing can be asked (`can` is empty). The next
state takes it up again. **Gone**: `state.value.phase` is `ended`, `failures` has the reason as `PlayerProblem.unreachable` with no way,
and later states are ignored.

`stoodStill` counts while the device says it is waiting after it has played or stood paused. A host that says nothing is not a stall.
`buffered` is null and `subtitles` empty: the device draws its own.

## `PlayMove`: there and back

```dart
final class PlayMove<T> {                        // T: the app's own id of an item
  PlayMove({required MoveEndpoint<T> here, required MoveEndpoint<T> there,
      Duration patience = const Duration(seconds: 10)});       // for a load and a going on; a stop has 2 s
  Future<MoveResult> there(T item, {required bool feedsBoth});
  Future<MoveResult> back(T item, {bool feedsBoth = true});
  ValueListenable<MoveStage?> get stage;         // loading, stopping, starting, restoring; null: nothing under way
  bool cancel();                                 // false once the destination may be heard
  void dispose();                                // as you dispose the player here
}

final class MoveEndpoint<T> {
  const MoveEndpoint({required PlaybackPlace? Function() place,
      required FutureOr<MoveLoad> Function(T item, PlaybackPlace? place) load,
      required FutureOr<String?> Function({required bool paused}) goOn,   // null for done, or why not
      required FutureOr<String?> Function() stop,
      bool Function(T item)? holds, bool Function()? paused, bool Function()? silenced});
  factory MoveEndpoint.player(AppPlayer player, {required FutureOr<List<PlayerWay>> Function(T item) ways});
  factory MoveEndpoint.elsewhere(ElsewherePlayer device,
      {required FutureOr<String?> Function(T item, PlaybackPlace? place) load,
      required FutureOr<String?> Function() stop});
}
final class MoveLoad { const MoveLoad.paused(); const MoveLoad.playing(); const MoveLoad.refused(String reason); }

final class MoveResult { final MoveOutcome outcome; final MoveReason? reason; final String? detail; final bool sourceGoesOn; }
enum MoveOutcome { moved, cancelled, failed, busy }
enum MoveReason { anotherItem, refused, noAnswer, error, stillThere, silenced }
enum MoveStage { loading, stopping, starting, restoring }
```

**The order.** The destination loads the item, standing paused. Then the source stops. Then the destination goes on. With `feedsBoth`
the source plays while the destination loads; without it, for a host that cannot send to both, the source stops first.

**Never both, where the destination can wait.** A destination that answers `MoveLoad.paused` is not heard before the source has stopped.
One that can only play at once answers `MoveLoad.playing`: the source is stopped as it says so, and both are heard for the time that
takes. A device's own mute is never used: people in the room would see it, and a lost unmute would leave it silent.

**Play here comes first.** `back` waits 2 s for the device to stop. Then it plays here all the same, and says `stillThere`.

**The place** is where the source was at the press: a film starts there, and what played here while the device loaded plays again. A live
item goes as far behind its newest as it was. Where nothing is known but the time of day (`shownAt`), the app's own `load` uses it;
`MoveEndpoint.player` cannot, and opens at the newest. What was paused arrives paused.

**Another item.** `holds` false for the source means someone else's item is there. At the press the move fails with `anotherItem` and
nothing is touched. Found later, the source is not stopped.

**When a step fails or the person cancels,** the destination is stopped and a source that had been stopped is loaded again where it was.
`sourceGoesOn` is true where the source was never stopped or goes again. It is false where it may be stopped: a `stop` that did not
answer, a load that failed, or a destination that was told to go on and did not confirm it stopped. Say so then, and let the person
choose. A cancel while the destination only loads does not wait for its stop.

**`silenced`** means moved, and playing without sound: a browser gives sound to a press, and this one was long ago. Offer
`AppPlayer.hear`.

**The callbacks of your own endpoint** promise what the rest rests on:

- `load` answers `paused` only once it stands, and nothing but `goOn` may then make it heard, however late it comes.
- `stop` answering null means stopped for good: nothing asked before starts it afterwards. A device that is gone has nothing to stop.

`MoveEndpoint.elsewhere` reads how the device stands from the states that come after your `load` was called, so they have to name the
item. `MoveEndpoint.player` closes the player to stop it, and opens it again with `ways`.

## In an app's tests

`package:caney_player/testing.dart`:

```dart
final class ScriptedElsewhere {
  ScriptedElsewhere({Duration quiet = const Duration(minutes: 5)});
  late final ElsewherePlayer player;
  final List<ElsewhereCommand> asked;                    // what was sent
  FutureOr<bool> Function(ElsewhereCommand) take;        // answers true until replaced
  void show(ElsewhereState state);
  Future<void> dispose();
}
```

Drive it with a fake clock (`fakeAsync`): the player's clock and timers follow it.
