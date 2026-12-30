import 'dart:async';
import 'dart:math';

import 'package:caney_player/caney_player.dart';
import 'package:caney_player/testing.dart';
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
  bool paused = false, playsAtOnce = false, holdsIt = true, silenced = false;

  /// It was told to stop and has not said it did.
  bool unconfirmed = false;
  int _generation = 0;
  FutureOr<String?> Function()? loadAnswer, stopAnswer, goAnswer;

  MoveEndpoint<Object> get endpoint => MoveEndpoint(
    place: () => at,
    paused: () => paused,
    holds: (_) => holdsIt,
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
    stop: () async {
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
    goOn: ({required paused}) async {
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
  required Future<String?> Function(String film, PlaybackPlace? place) load,
  required Future<String?> Function() stop,
}) => PlayMove<String>(
  here: MoveEndpoint.player(
    player,
    ways: (film) => [
      PlayerWay(
        name: film,
        address: Uri.https('example.com', '/$film.m3u8'),
        packaging: Packaging.hls,
      ),
    ],
  ),
  there: MoveEndpoint.elsewhere(tv, load: load, stop: stop),
);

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
      expect(pair.result?.reason, isNull);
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
        expect(pair.result?.reason, MoveReason.stillThere);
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
      expect(pair.result?.reason, MoveReason.noAnswer);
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
      expect(pair.result?.reason, MoveReason.refused);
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
        expect(pair.result?.reason, MoveReason.noAnswer);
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
      final pair = _Pair()..there.holdsIt = false;
      pair.toHere();
      time.flushMicrotasks();
      expect(pair.result?.outcome, MoveOutcome.failed);
      expect(pair.result?.reason, MoveReason.anotherItem);
      expect(pair.events, isEmpty);

      // Taken over while here loads: it plays here, and their item is left alone.
      pair.there.holdsIt = true;
      pair.here
        ..playing = false
        ..audible = false;
      final ready = Completer<String?>();
      pair.here.loadAnswer = () => ready.future;
      pair.toHere();
      time.flushMicrotasks();
      pair.there.holdsIt = false;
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
      expect(pair.result?.reason, MoveReason.silenced);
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
        pair.move.back(Object()).then((value) => second = value);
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
            expect(result.reason, MoveReason.stillThere, reason: '$i');
          }
        }
        if (result!.outcome == MoveOutcome.moved) {
          expect(destination.audible, isTrue, reason: '$i');
          if (result.reason != MoveReason.stillThere) {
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
      final player = StandInPlayer()
        ..show(const PlayerState(phase: PlayerPhase.playing))
        ..at(const Duration(seconds: 84));
      final script = ScriptedElsewhere();
      final asked = <String>[];
      final move = example(
        player,
        script.player,
        load: (film, place) async {
          asked.add('load $film ${place?.position?.inSeconds}');
          return null;
        },
        stop: () async {
          asked.add('stop');
          return null;
        },
      );
      void show(PlayerPhase phase, {String film = 'film'}) => script.show(
        ElsewhereState(
          phase: phase,
          item: film,
          position: const Duration(seconds: 84),
          length: const Duration(seconds: 600),
          can: const {PlayerAction.play, PlayerAction.pause},
        ),
      );

      MoveResult? result;
      move.there('film', feedsBoth: true).then((value) => result = value);
      time.flushMicrotasks();
      expect(asked, ['load film 84']);
      show(PlayerPhase.paused, film: 'other');
      time.flushMicrotasks();
      expect(player.asked, isEmpty, reason: 'another item is not ours');
      show(PlayerPhase.paused);
      time.elapse(const Duration(milliseconds: 500));
      expect(player.asked, ['close']);
      expect(script.asked.single, isA<ElsewherePlay>());
      show(PlayerPhase.playing);
      time.flushMicrotasks();
      expect(result?.outcome, MoveOutcome.moved);

      player.asked.clear();
      move.back('film').then((value) => result = value);
      time.flushMicrotasks();
      expect(player.asked, ['open film start 0:01:24.000000 paused', 'play']);
      expect(asked.last, 'stop');
      expect(result?.outcome, MoveOutcome.moved);

      show(PlayerPhase.playing, film: 'other');
      move.back('film').then((value) => result = value);
      time.flushMicrotasks();
      expect(result?.reason, MoveReason.anotherItem);
      expect(asked, hasLength(2));
      script.dispose();
    });
  });

  test('a live item is as far behind here as it was there', () {
    fakeAsync((time) {
      final player = StandInPlayer()
        ..reaches(const PlayerStretch(Duration.zero, Duration(seconds: 500)));
      final script = ScriptedElsewhere();
      final move = example(
        player,
        script.player,
        load: (film, place) async => null,
        stop: () async => null,
      );
      script.show(
        ElsewhereState(
          phase: PlayerPhase.playing,
          item: 'news',
          position: const Duration(seconds: 970),
          liveRange: const PlayerStretch(
            Duration.zero,
            Duration(seconds: 1000),
          ),
          shownAt: DateTime.utc(2026),
        ),
      );
      move.back('news');
      time.flushMicrotasks();
      expect(player.asked, ['open news paused', 'seek 0:07:50.000000', 'play']);
      script.dispose();
    });
  });
}
