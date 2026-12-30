import 'dart:async';
import 'dart:math';

import 'package:caney_player/caney_player.dart';
import 'package:caney_player/testing.dart';
import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

const _limit = Duration(seconds: 3);
const _place = PlaybackPlace(position: Duration(seconds: 84));
const _later = PlaybackPlace(position: Duration(seconds: 90));

final class _Side {
  _Side(this.name, this.events, this.check, {this.playing = false})
    : audible = playing;

  final String name;
  final List<String> events;
  final void Function() check;
  PlaybackPlace? at = _place;
  PlaybackPlace? loadedAt;
  bool playing, audible;
  bool paused = false, playsAtOnce = false, hasIt = true, silenced = false;

  /// It was told to stop and has not said it did.
  bool unconfirmed = false;
  int _generation = 0;
  FutureOr<String?> Function()? loadAnswer, stopAnswer, goAnswer;

  MoveEndpoint<Object> get endpoint => MoveEndpoint(
    place: () => at,
    paused: () => paused,
    has: (_) => hasIt,
    silenced: () => silenced,
    load: (item, place) async {
      events.add('$name load');
      loadedAt = place;
      final generation = ++_generation;
      final refusal = await loadAnswer?.call();
      if (generation != _generation) {
        return const MoveLoad.refused('Superseded');
      }
      if (refusal != null) return MoveLoad.refused(refusal);
      playing = true;
      audible = playsAtOnce;
      if (!playsAtOnce) check();
      return playsAtOnce ? const MoveLoad.playing() : const MoveLoad.paused();
    },
    stop: (item) async {
      events.add('$name stop');
      unconfirmed = true;
      final refusal = await stopAnswer?.call();
      if (refusal == null) {
        unconfirmed = false;
        _generation++;
        playing = audible = false;
      }
      return refusal;
    },
    goOn: (item, {required paused}) async {
      events.add('$name ${paused ? 'pause' : 'go'}');
      final generation = _generation;
      final refusal = await goAnswer?.call();
      if (generation != _generation) return 'Superseded';
      if (refusal == null) {
        audible = !paused;
        check();
      }
      return refusal;
    },
  );
}

final class _Pair {
  _Pair() {
    void check() {
      // A side that did not confirm it stopped is said to be still there.
      if (here.stopAnswer == null && there.stopAnswer == null) {
        expect(here.audible && there.audible, isFalse, reason: '$events');
      }
    }

    here = _Side('here', events, check, playing: true);
    there = _Side('there', events, check);
    move = PlayMove(
      here: here.endpoint,
      there: there.endpoint,
      patience: _limit,
    );
  }

  final events = <String>[];
  late final _Side here, there;
  late final PlayMove<Object> move;
  MoveResult? result;

  void toThere({bool feedsBoth = true}) {
    result = null;
    move.there(Object(), feedsBoth: feedsBoth).then((value) => result = value);
  }

  void toHere({bool feedsBoth = true}) {
    result = null;
    move.back(Object(), feedsBoth: feedsBoth).then((value) => result = value);
  }
}

Future<String?> _never() => Completer<String?>().future;

/// The example of `ELSEWHERE.md`: what an app gives for a film to go to a device and back.
PlayMove<String> example(
  AppPlayer player,
  ElsewherePlayer tv, {
  required Future<ElsewhereLoad> Function(String film, PlaybackPlace? place)
  load,
  required Future<String?> Function(String film) stop,
}) => PlayMove<String>(
  here: MoveEndpoint.player(
    player,
    open: (film, {start, required paused}) => player.open(
      [
        PlayerWay(
          name: film,
          address: Uri.https('example.com', '/$film.m3u8'),
          packaging: Packaging.hls,
        ),
      ],
      start: start,
      paused: paused,
    ),
  ),
  there: MoveEndpoint.elsewhere(tv, load: load, stop: stop),
);

/// The example's "Play here".
Future<void> playHere(
  PlayMove<String> move,
  String film,
  void Function(String words) say,
) async {
  final home = await move.back(film, feedsBoth: true);
  if (home.outcome == MoveOutcome.failed) say('It did not move');
  if (home.reasons.contains(MoveReason.stillThere)) {
    say('The television may still be playing');
  }
}

/// The example's two sides over a stand-in player and a scripted device.
final class _Rig {
  _Rig() {
    move = example(
      player,
      script.player,
      load: (film, place) async {
        asked.add('load $film ${place?.position?.inSeconds ?? 0}');
        return ElsewhereLoad.taken(from: from);
      },
      stop: (film) {
        asked.add('stop $film');
        return stopAnswer ?? Future.value();
      },
    );
  }

  final player = StandInPlayer();
  final script = ScriptedElsewhere();
  final asked = <String>[];
  late final PlayMove<String> move;
  Future<String?>? stopAnswer;
  int? from;

  void show(
    PlayerPhase phase, {
    String item = 'film',
    int age = 0,
    int? order,
  }) => script.show(
    ElsewhereState(
      phase: phase,
      item: item,
      order: order,
      age: Duration(seconds: age),
      position: const Duration(seconds: 84),
      length: const Duration(seconds: 600),
      can: const {PlayerAction.pause},
    ),
  );
}

void main() {
  test('there loads paused, stops here, then goes on; back mirrors it', () {
    fakeAsync((time) {
      final pair = _Pair();
      final ready = Completer<String?>();
      pair.there.loadAnswer = () => ready.future;
      pair.toThere();
      time.flushMicrotasks();
      expect(pair.events, ['there load']);
      expect(pair.here.audible, isTrue);
      expect(pair.move.stage.value, MoveStage.loading);
      pair.here.at = _later;
      ready.complete(null);
      time.flushMicrotasks();
      expect(pair.result?.outcome, MoveOutcome.moved);
      expect(pair.result?.reasons, isEmpty);
      expect(pair.events, ['there load', 'here stop', 'there go']);
      expect(pair.there.loadedAt, same(_place), reason: 'where it was pressed');
      expect(pair.move.stage.value, isNull);

      pair.events.clear();
      pair.toHere();
      time.flushMicrotasks();
      expect(pair.result?.outcome, MoveOutcome.moved);
      expect(pair.events, ['here load', 'there stop', 'here go']);
      expect(pair.here.audible, isTrue);
      expect(pair.there.playing, isFalse);
    });
  });

  test('a device that can only play at once is stopped behind, not muted', () {
    fakeAsync((time) {
      final pair = _Pair()..there.playsAtOnce = true;
      final stopped = Completer<String?>();
      pair.here.stopAnswer = () => stopped.future;
      pair.toThere();
      time.flushMicrotasks();
      expect(pair.events, ['there load', 'here stop']);
      expect(pair.move.cancel(), isFalse, reason: 'it is heard there');
      stopped.complete(null);
      time.flushMicrotasks();
      expect(pair.result?.outcome, MoveOutcome.moved);
      expect(pair.events, ['there load', 'here stop']);
    });
  });

  test('what the person paused stays paused, moved or put back', () {
    fakeAsync((time) {
      for (final atOnce in [false, true]) {
        final pair = _Pair()
          ..here.paused = true
          ..here.audible = false
          ..there.playsAtOnce = atOnce;
        pair.toThere();
        time.flushMicrotasks();
        expect(pair.result?.outcome, MoveOutcome.moved);
        expect(pair.events, ['there load', 'here stop', 'there pause']);
        expect(pair.there.audible, isFalse);
      }
      final pair = _Pair()
        ..here.paused = true
        ..here.audible = false
        ..there.loadAnswer = () => 'No';
      pair.toThere(feedsBoth: false);
      time.flushMicrotasks();
      expect(pair.events, [
        'here stop',
        'there load',
        'here load',
        'here pause',
      ]);
      expect(pair.here.audible, isFalse);
      expect(pair.result?.sourceGoesOn, isTrue);
    });
  });

  test('play here does not wait for a device that says nothing', () {
    fakeAsync((time) {
      for (final feedsBoth in [true, false]) {
        final pair = _Pair()
          ..here.playing = false
          ..here.audible = false
          ..there.stopAnswer = _never;
        pair.toHere(feedsBoth: feedsBoth);
        time.elapse(const Duration(milliseconds: 1900));
        expect(pair.here.audible, isFalse);
        time.elapse(const Duration(milliseconds: 100));
        expect(pair.here.audible, isTrue);
        expect(pair.result?.outcome, MoveOutcome.moved);
        expect(pair.result?.reasons, {MoveReason.stillThere});
      }
    });
  });

  test('a device that answers nothing is named a step and given up', () {
    fakeAsync((time) {
      final pair = _Pair()
        ..there.loadAnswer = _never
        ..there.stopAnswer = _never;
      pair.toThere(feedsBoth: false);
      time.flushMicrotasks();
      expect(pair.move.stage.value, MoveStage.loading);
      expect(pair.here.audible, isFalse);
      time.elapse(_limit + const Duration(seconds: 2));
      expect(pair.result?.outcome, MoveOutcome.failed);
      expect(pair.result?.reasons, {
        MoveReason.noAnswer,
        MoveReason.stillThere,
      });
      expect(pair.result?.sourceGoesOn, isTrue);
      expect(pair.here.audible, isTrue);
    });
  });

  test('a cancel gives the player back at once', () {
    fakeAsync((time) {
      for (final feedsBoth in [true, false]) {
        final pair = _Pair()
          ..there.loadAnswer = _never
          ..there.stopAnswer = _never;
        pair.toThere(feedsBoth: feedsBoth);
        time.flushMicrotasks();
        expect(pair.move.cancel(), isTrue);
        time.flushMicrotasks();
        if (!feedsBoth) {
          expect(pair.result, isNull, reason: 'the host feeds one');
          expect(pair.events.last, 'there stop');
          time.elapse(const Duration(seconds: 2));
          expect(pair.result?.reasons, {MoveReason.stillThere});
        }
        expect(pair.result?.outcome, MoveOutcome.cancelled);
        expect(pair.here.audible, isTrue);
        pair.there.loadAnswer = null;
        pair.there.stopAnswer = null;
        pair.toThere();
        time.flushMicrotasks();
        expect(pair.result?.outcome, MoveOutcome.moved);
      }
    });
  });

  test('a cancel is too late once the destination is told to go on', () {
    fakeAsync((time) {
      final pair = _Pair();
      final going = Completer<String?>();
      pair.there.goAnswer = () => going.future;
      pair.toThere();
      time.flushMicrotasks();
      expect(pair.move.stage.value, MoveStage.starting);
      expect(pair.move.cancel(), isFalse);
      going.complete(null);
      time.flushMicrotasks();
      expect(pair.result?.outcome, MoveOutcome.moved);
      expect(pair.there.audible, isTrue);
    });
  });

  test('put back, it is where it got to while the other loaded', () {
    fakeAsync((time) {
      final pair = _Pair();
      final ready = Completer<String?>();
      pair.there.loadAnswer = () => ready.future;
      pair.there.goAnswer = () => 'No';
      pair.toThere();
      time.flushMicrotasks();
      pair.here.at = _later;
      ready.complete(null);
      time.flushMicrotasks();
      expect(pair.result?.outcome, MoveOutcome.failed);
      expect(pair.result?.reasons, {MoveReason.refused});
      expect(pair.result?.detail, 'No');
      expect(pair.here.loadedAt, same(_later));
      expect(pair.here.audible, isTrue);
    });
  });

  test(
    'a device told to go on that will not say it stopped keeps here off',
    () {
      fakeAsync((time) {
        final pair = _Pair()
          ..there.goAnswer = _never
          ..there.stopAnswer = _never;
        pair.toThere();
        time.elapse(const Duration(seconds: 10));
        expect(pair.result?.reasons, contains(MoveReason.noAnswer));
        expect(pair.result?.sourceGoesOn, isFalse);
        expect(pair.here.playing, isFalse);
      });
    },
  );

  test('a source that does not stop is not moved', () {
    fakeAsync((time) {
      for (final refuses in [true, false]) {
        final pair = _Pair()..here.stopAnswer = refuses ? () => 'Busy' : _never;
        pair.toThere();
        time.elapse(const Duration(seconds: 10));
        expect(pair.result?.outcome, MoveOutcome.failed);
        expect(pair.result?.sourceGoesOn, refuses);
        expect(pair.events, ['there load', 'here stop', 'there stop']);
        expect(pair.there.audible, isFalse);
      }
    });
  });

  test('nothing of another item is touched', () {
    fakeAsync((time) {
      final pair = _Pair()..there.hasIt = false;
      pair.toHere();
      time.flushMicrotasks();
      expect(pair.result?.outcome, MoveOutcome.failed);
      expect(pair.result?.reasons, {MoveReason.anotherItem});
      expect(pair.events, isEmpty);

      // Taken over while here loads: it plays here, and their item is left alone.
      pair.there.hasIt = true;
      pair.here
        ..playing = false
        ..audible = false;
      final ready = Completer<String?>();
      pair.here.loadAnswer = () => ready.future;
      pair.toHere();
      time.flushMicrotasks();
      pair.there.hasIt = false;
      ready.complete(null);
      time.flushMicrotasks();
      expect(pair.result?.outcome, MoveOutcome.moved);
      expect(pair.events, ['here load', 'here go']);
    });
  });

  test('a disposed move calls nothing here, and the film still arrives', () {
    fakeAsync((time) {
      final pair = _Pair();
      final ready = Completer<String?>();
      pair.there.loadAnswer = () => ready.future;
      pair.toThere();
      time.flushMicrotasks();
      pair.move.dispose();
      pair.here.playing = pair.here.audible = false; // disposed with its page
      ready.complete(null);
      time.flushMicrotasks();
      expect(pair.result?.outcome, MoveOutcome.moved);
      expect(pair.events, ['there load', 'there go']);
      expectLater(pair.move.there(1, feedsBoth: true), throwsStateError);
      time.flushMicrotasks();

      final back = _Pair();
      back.here.loadAnswer = _never;
      back.toHere();
      time.flushMicrotasks();
      back.move.dispose();
      time.elapse(const Duration(seconds: 10));
      expect(back.result?.outcome, MoveOutcome.cancelled);
      expect(back.result?.sourceGoesOn, isTrue);
      expect(back.events, ['here load']);
    });
  });

  test('a picture that plays without its sound is said to', () {
    fakeAsync((time) {
      final pair = _Pair()..here.silenced = true;
      pair.toHere();
      time.flushMicrotasks();
      expect(pair.result?.outcome, MoveOutcome.moved);
      expect(pair.result?.reasons, {MoveReason.silenced});
    });
  });

  test('random delays, cancels and losses never give both sides sound', () {
    fakeAsync((time) {
      final random = Random(1029);
      FutureOr<String?> vary() {
        final delay = Duration(milliseconds: random.nextInt(5000));
        return switch (random.nextInt(5)) {
          0 => _never(),
          1 => Future<String?>.delayed(delay, () => 'Refused'),
          _ => Future<String?>.delayed(delay, () => null),
        };
      }

      for (var i = 0; i < 200; i++) {
        final feedsBoth = random.nextBool();
        final pair = _Pair();
        for (final side in [pair.here, pair.there]) {
          side.loadAnswer = vary;
          side.goAnswer = vary;
          side.stopAnswer = vary;
        }
        if (i.isOdd) {
          pair.here.playing = pair.here.audible = false;
          pair.there.playing = pair.there.audible = true;
          pair.toHere(feedsBoth: feedsBoth);
        } else {
          pair.toThere(feedsBoth: feedsBoth);
        }
        MoveResult? second;
        pair.move
            .back(Object(), feedsBoth: true)
            .then((value) => second = value);
        time.elapse(Duration(milliseconds: random.nextInt(6000)));
        expect(second?.outcome, MoveOutcome.busy);
        if (random.nextBool()) pair.move.cancel();
        time.elapse(const Duration(seconds: 30));
        final result = pair.result;
        expect(result, isNotNull, reason: '$i');
        final source = i.isOdd ? pair.there : pair.here;
        final destination = i.isOdd ? pair.here : pair.there;
        if (pair.here.audible && pair.there.audible) {
          expect(
            pair.here.unconfirmed || pair.there.unconfirmed,
            isTrue,
            reason: '$i',
          );
          if (result!.outcome == MoveOutcome.moved) {
            expect(result.reasons, contains(MoveReason.stillThere));
          }
        }
        if (result!.outcome == MoveOutcome.moved) {
          expect(destination.audible, isTrue, reason: '$i');
          if (!result.reasons.contains(MoveReason.stillThere)) {
            expect(source.playing, isFalse, reason: '$i');
          }
        } else if (result.sourceGoesOn) {
          expect(source.audible, isTrue, reason: '$i');
        }
      }
    });
  });

  test('the page\'s example takes a film to a device and back', () {
    fakeAsync((time) {
      final rig = _Rig()
        ..player.show(const PlayerState(phase: PlayerPhase.playing))
        ..player.at(const Duration(seconds: 84));
      MoveResult? result;
      rig.move.there('film', feedsBoth: true).then((value) => result = value);
      time.flushMicrotasks();
      expect(rig.asked, ['load film 84']);
      rig.show(PlayerPhase.paused, item: 'other');
      time.flushMicrotasks();
      expect(rig.player.asked, isEmpty, reason: 'another item is not ours');
      rig.show(PlayerPhase.paused);
      time.elapse(const Duration(milliseconds: 500));
      expect(rig.player.asked, ['close']);
      expect(rig.script.asked.single, isA<ElsewherePlay>());
      rig.show(PlayerPhase.playing);
      time.flushMicrotasks();
      expect(result?.outcome, MoveOutcome.moved);

      rig.player.asked.clear();
      final said = <String>[];
      playHere(rig.move, 'film', said.add);
      time.flushMicrotasks();
      expect(rig.player.asked, [
        'open film start 0:01:24.000000 paused',
        'play',
      ]);
      expect(rig.asked.last, 'stop film');
      rig.player.show(const PlayerState(phase: PlayerPhase.playing));
      time.flushMicrotasks();
      expect(said, isEmpty);

      // The television answers no stop.
      rig
        ..show(PlayerPhase.playing)
        ..stopAnswer = _never();
      playHere(rig.move, 'film', said.add);
      time.elapse(const Duration(seconds: 3));
      rig.player.show(const PlayerState(phase: PlayerPhase.playing));
      time.flushMicrotasks();
      expect(said, ['The television may still be playing']);
      rig.script.dispose();
    });
  });

  test('a takeover without a name is left alone, at each step', () {
    fakeAsync((time) {
      // Before "play here": nothing of theirs is read or stopped.
      var rig = _Rig()..show(PlayerPhase.playing);
      rig.script.show(const ElsewhereState(phase: PlayerPhase.playing));
      MoveResult? result;
      rig.move.back('film', feedsBoth: true).then((value) => result = value);
      time.flushMicrotasks();
      expect(result?.reasons, {MoveReason.anotherItem});
      expect(rig.asked, isEmpty);

      // While ours loads there: theirs playing is not our load, and the stop names ours.
      rig = _Rig()..player.show(const PlayerState(phase: PlayerPhase.playing));
      rig.move.there('film', feedsBoth: true).then((value) => result = value);
      time.flushMicrotasks();
      rig.script.show(const ElsewhereState(phase: PlayerPhase.playing));
      time.flushMicrotasks();
      expect(rig.player.asked, isEmpty);
      time.elapse(const Duration(seconds: 15));
      expect(result?.reasons, {MoveReason.noAnswer});
      expect(rig.asked, ['load film 0', 'stop film']);

      // As ours is told to go on.
      rig = _Rig()..player.show(const PlayerState(phase: PlayerPhase.playing));
      rig.script.take = (_) => Completer<bool>().future;
      rig.move.there('film', feedsBoth: true).then((value) => result = value);
      time.flushMicrotasks();
      rig.show(PlayerPhase.paused);
      time.elapse(const Duration(milliseconds: 500));
      rig.script.show(const ElsewhereState(phase: PlayerPhase.playing));
      time.flushMicrotasks();
      expect(result?.outcome, MoveOutcome.failed);
      expect(result?.reasons, {MoveReason.anotherItem});
    });
  });

  test('a device that fills its buffer, or is slow to say, has moved', () {
    fakeAsync((time) {
      for (final (wait, phase) in [
        (1, PlayerPhase.waiting),
        (8, PlayerPhase.playing),
      ]) {
        final rig = _Rig()
          ..player.show(const PlayerState(phase: PlayerPhase.playing));
        MoveResult? result;
        rig.move.there('film', feedsBoth: true).then((value) => result = value);
        time.flushMicrotasks();
        rig.show(PlayerPhase.paused);
        time.elapse(Duration(seconds: wait));
        expect(result, isNull);
        rig.show(phase);
        time.flushMicrotasks();
        expect(result?.outcome, MoveOutcome.moved);
        time.elapse(const Duration(seconds: 30));
        expect(rig.asked, isNot(contains('stop film')));
        rig.script.dispose();
      }
    });
  });

  test('a state from before the load is not its answer', () {
    fakeAsync((time) {
      final rig = _Rig()
        ..player.show(const PlayerState(phase: PlayerPhase.playing))
        ..from = 7;
      MoveResult? result;
      rig.move.there('film', feedsBoth: true).then((value) => result = value);
      time.elapse(const Duration(seconds: 1));
      // One the host numbers as before the load, then one made before it was asked for.
      rig.show(PlayerPhase.paused, order: 6);
      rig.show(PlayerPhase.paused, age: 2, order: 9);
      time.flushMicrotasks();
      expect(rig.player.asked, isEmpty);
      rig.show(PlayerPhase.paused, order: 10);
      time.flushMicrotasks();
      expect(rig.player.asked, ['close']);
      rig.show(PlayerPhase.playing, order: 11);
      time.flushMicrotasks();
      expect(result?.outcome, MoveOutcome.moved);
      rig.script.dispose();
    });
  });

  test('sound and subtitles come back with the same item', () {
    fakeAsync((time) {
      const es = PlayerTrack(
        id: '2',
        kind: TrackKind.sound,
        place: 1,
        chosen: true,
      );
      const words = PlayerTrack(
        id: 's',
        kind: TrackKind.subtitles,
        language: 'es',
        chosen: true,
      );
      final rig = _Rig()
        ..player.show(
          const PlayerState(phase: PlayerPhase.playing, tracks: [es, words]),
        );
      rig.move.there('film', feedsBoth: true);
      time.flushMicrotasks();
      rig.show(PlayerPhase.paused);
      time.elapse(const Duration(milliseconds: 500));
      rig.show(PlayerPhase.playing);
      time.flushMicrotasks();
      // As a new open has them: the item's own, under new ids.
      rig.player
        ..show(
          const PlayerState(
            phase: PlayerPhase.paused,
            tracks: [
              PlayerTrack(
                id: 'a',
                kind: TrackKind.sound,
                place: 0,
                chosen: true,
              ),
              PlayerTrack(id: 'b', kind: TrackKind.sound, place: 1),
              PlayerTrack(id: 't', kind: TrackKind.subtitles, language: 'es'),
            ],
          ),
        )
        ..asked.clear();
      rig.move.back('film', feedsBoth: true);
      time.flushMicrotasks();
      expect(rig.player.asked, [
        'open film start 0:01:24.000000 paused',
        'choose b',
        'choose t',
        'play',
      ]);
      rig.script.dispose();
    });
  });

  test('a browser that refuses sound later is said to', () {
    fakeAsync((time) {
      final rig = _Rig()..show(PlayerPhase.playing);
      MoveResult? result;
      rig.move.back('film', feedsBoth: true).then((value) => result = value);
      time.flushMicrotasks();
      expect(rig.player.asked.last, 'play');
      time.elapse(const Duration(seconds: 1));
      expect(result, isNull, reason: 'neither plays nor refused yet');
      rig.player.show(
        const PlayerState(phase: PlayerPhase.playing, silenced: true),
      );
      time.flushMicrotasks();
      expect(result?.reasons, {MoveReason.silenced});
      rig.script.dispose();
    });
  });

  test('a live item is as far behind here as it was there', () {
    fakeAsync((time) {
      // By the distance, by the time of day alone, and by one the range here does not reach.
      for (final (behind, ago, seek) in [
        (30, null, 'seek 0:07:50.000000'),
        (null, 20, 'seek 0:08:00.000000'),
        (null, 900, null),
      ]) {
        final rig = _Rig()
          ..player.reaches(
            const PlayerStretch(Duration.zero, Duration(seconds: 500)),
          );
        rig.script.show(
          ElsewhereState(
            phase: PlayerPhase.playing,
            item: 'film',
            isLive: true,
            position: const Duration(seconds: 970),
            behind: behind == null ? null : Duration(seconds: behind),
            shownAt: ago == null
                ? null
                : clock.now().subtract(Duration(seconds: ago)),
          ),
        );
        MoveResult? result;
        rig.move.back('film', feedsBoth: true).then((value) => result = value);
        time.flushMicrotasks();
        rig.player.show(const PlayerState(phase: PlayerPhase.playing));
        time.flushMicrotasks();
        expect(rig.player.asked, ['open film paused', ?seek, 'play']);
        expect(result?.reasons, {if (seek == null) MoveReason.atNewest});
        rig.script.dispose();
      }
    });
  });
}
