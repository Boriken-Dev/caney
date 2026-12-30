import 'dart:async';
import 'dart:math';

import 'package:caney_player/caney_player.dart';
import 'package:caney_player/testing.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

Duration ms(int value) => Duration(milliseconds: value);

void main() {
  test(
    'counts the age and speed, moves the live range, and eases corrections',
    () {
      fakeAsync((time) {
        final script = ScriptedElsewhere();
        final player = script.player;
        void show(int at, int from, int to, {int age = 0}) {
          script.show(
            ElsewhereState(
              phase: PlayerPhase.playing,
              position: ms(at),
              liveRange: PlayerStretch(ms(from), ms(to)),
              speed: 2,
              age: ms(age),
            ),
          );
        }

        show(5000, 1000, 10000, age: 500);
        expect(player.position.value, ms(6000));
        expect(player.seekable.value!.to, ms(10500));
        time.elapse(ms(500));
        expect(player.position.value, ms(7000));
        show(6500, 2000, 11000);
        expect(player.position.value, ms(7000));
        time.elapse(ms(250));
        expect(player.position.value, greaterThan(ms(7000)));
        expect(player.position.value, lessThan(ms(7500)));
        time.elapse(ms(2000));
        expect(player.position.value, ms(11000));
        script.dispose();
      });
    },
  );

  test('keeps a photo unseekable and freezes away until back or gone', () {
    fakeAsync((time) {
      final script = ScriptedElsewhere();
      final player = script.player;
      script.show(const ElsewhereState(phase: PlayerPhase.playing));
      expect(player.state.value.length, isNull);
      expect(player.seekable.value, isNull);
      expect(player.position.value, Duration.zero);
      script.show(
        ElsewhereState(
          phase: PlayerPhase.playing,
          position: ms(500),
          length: ms(8000),
        ),
      );
      time.elapse(ms(500));
      script.show(const ElsewhereState.away('Trying again'));
      expect(player.reported.value.reason, 'Trying again');
      expect(player.position.value, ms(1000));
      time.elapse(ms(10000));
      expect(player.position.value, ms(1000));
      script.show(
        ElsewhereState(
          phase: PlayerPhase.waiting,
          position: ms(1200),
          length: ms(8000),
        ),
      );
      time.elapse(ms(1000));
      expect(player.stoodStill.value, ms(1000));
      script.show(const ElsewhereState.gone('Finished there'));
      expect(player.state.value.phase, PlayerPhase.ended);
      expect(player.state.value.failures.single.way, isNull);
      expect(player.state.value.failures.single.detail, 'Finished there');
      script.show(const ElsewhereState(phase: PlayerPhase.playing));
      expect(player.state.value.phase, PlayerPhase.ended);
      script.dispose();
    });
  });

  test('coalesces commands, reports loss and waits for the track report', () {
    fakeAsync((time) {
      final script = ScriptedElsewhere();
      final player = script.player;
      final results = <ElsewhereCommandResult>[];
      player.commandResults.listen(results.add);
      const old = PlayerTrack(id: 'old', kind: TrackKind.sound, chosen: true);
      const next = PlayerTrack(id: 'next', kind: TrackKind.sound);
      const selected = PlayerTrack(
        id: 'next',
        kind: TrackKind.sound,
        chosen: true,
      );
      void show(double volume, List<PlayerTrack> tracks) {
        script.show(
          ElsewhereState(
            phase: PlayerPhase.paused,
            volume: volume,
            tracks: tracks,
            can: const {PlayerAction.volume, PlayerAction.track},
          ),
        );
      }

      show(1, [old, next]);
      player.setVolume(.1);
      player.setVolume(.2);
      player.setVolume(.3);
      expect(player.state.value.volume, .3);
      expect(script.asked.length, 1);
      time.elapse(ms(250));
      expect(script.asked.length, 2);
      expect((script.asked.last as ElsewhereVolume).volume, .3);
      show(.3, [old, next]);
      player.choose(next);
      expect(player.state.value.choosing, {TrackKind.sound});
      expect(player.state.value.tracks.first.chosen, isTrue);
      time.elapse(ms(250));
      show(.3, []);
      expect(player.state.value.choosing, {TrackKind.sound});
      expect(player.state.value.tracks.single, old);
      show(.3, [selected]);
      time.flushMicrotasks();
      expect(player.state.value.choosing, isEmpty);
      expect(player.state.value.tracks.single.chosen, isTrue);
      script.take = (_) => Completer<bool>().future;
      player.setVolume(.7);
      time.elapse(ms(5000));
      expect(player.state.value.volume, .3);
      expect(results.map((entry) => entry.outcome), [
        ElsewhereCommandOutcome.superseded,
        ElsewhereCommandOutcome.superseded,
        ElsewhereCommandOutcome.applied,
        ElsewhereCommandOutcome.applied,
        ElsewhereCommandOutcome.timedOut,
      ]);
      script.take = (_) => false;
      player.setVolume(.4);
      time.flushMicrotasks();
      expect(player.state.value.volume, .3);
      expect(results.last.outcome, ElsewhereCommandOutcome.refused);
      script.dispose();
    });
  });

  test('a report of an earlier command does not undo a later one', () {
    fakeAsync((time) {
      final script = ScriptedElsewhere();
      final player = script.player;
      void show(int at, double volume) => script.show(
        ElsewhereState(
          phase: PlayerPhase.paused,
          position: ms(at),
          length: ms(60000),
          volume: volume,
          can: const {PlayerAction.seek, PlayerAction.volume},
        ),
      );
      show(1000, 1);
      player.seek(ms(10000));
      player.setVolume(.3);
      time.elapse(ms(250));
      player.seek(ms(20000));
      player.setVolume(.7);
      time.elapse(ms(500));
      expect(script.asked, hasLength(4));
      show(10000, .3);
      expect(player.position.value, ms(20000));
      expect(player.state.value.volume, .7);
      show(20000, .7);
      expect(player.position.value, ms(20000));
      expect(player.state.value.volume, .7);
      script.dispose();
    });
  });

  test('a device that settles on something else corrects what was asked', () {
    fakeAsync((time) {
      final script = ScriptedElsewhere();
      final player = script.player;
      final outcomes = <ElsewhereCommandOutcome>[];
      player.commandResults.listen((result) => outcomes.add(result.outcome));
      void show(double volume, {Duration age = Duration.zero}) => script.show(
        ElsewhereState(
          phase: PlayerPhase.paused,
          volume: volume,
          age: age,
          can: const {PlayerAction.volume},
        ),
      );
      show(1);
      player.setVolume(.33);
      time.elapse(ms(100));
      show(.3);
      expect(player.state.value.volume, .33);
      time.elapse(ms(2500));
      show(.3, age: ms(1000));
      expect(player.state.value.volume, .33, reason: 'made too soon after');
      show(.3);
      expect(player.state.value.volume, .3);
      time.flushMicrotasks();
      expect(outcomes, [ElsewhereCommandOutcome.corrected]);

      // One report and then silence: the deadline shows it.
      player.setVolume(.66);
      time.elapse(ms(500));
      show(.6);
      time.elapse(ms(4500));
      expect(player.state.value.volume, .6);
      expect(outcomes.last, ElsewhereCommandOutcome.corrected);
      script.dispose();
    });
  });

  test('what the device already says is applied without a report', () {
    fakeAsync((time) {
      final script = ScriptedElsewhere();
      final player = script.player;
      final outcomes = <ElsewhereCommandOutcome>[];
      player.commandResults.listen((result) => outcomes.add(result.outcome));
      script.show(
        const ElsewhereState(
          phase: PlayerPhase.paused,
          can: {PlayerAction.pause, PlayerAction.mute},
        ),
      );
      player.pause();
      player.setMuted(false);
      time.elapse(ms(300));
      expect(outcomes, [
        ElsewhereCommandOutcome.applied,
        ElsewhereCommandOutcome.applied,
      ]);
      script.dispose();
    });
  });

  test('a confirmed place under a second behind does not jump back', () {
    fakeAsync((time) {
      final script = ScriptedElsewhere();
      final player = script.player;
      void show(int at) => script.show(
        ElsewhereState(
          phase: PlayerPhase.playing,
          position: ms(at),
          length: ms(60000),
          can: const {PlayerAction.seek},
        ),
      );
      show(10000);
      player.seek(ms(20000));
      time.elapse(ms(500));
      show(20200);
      expect(player.position.value, ms(20500));
      time.elapse(ms(250));
      expect(player.position.value, greaterThan(ms(20500)));
      expect(player.position.value, lessThan(ms(20750)));
      script.dispose();
    });
  });

  test('a refused seek goes back, and what is not to be had is said', () {
    fakeAsync((time) {
      final script = ScriptedElsewhere()..take = (_) => false;
      final player = script.player;
      final outcomes = <ElsewhereCommandOutcome>[];
      player.commandResults.listen((result) => outcomes.add(result.outcome));
      script.show(
        ElsewhereState(
          phase: PlayerPhase.paused,
          position: ms(1000),
          length: ms(60000),
          can: const {PlayerAction.seek},
          inHandsOf: 'another phone',
        ),
      );
      expect(player.reported.value.inHandsOf, 'another phone');
      player.seek(ms(30000));
      expect(player.position.value, ms(30000));
      time.flushMicrotasks();
      expect(player.position.value, ms(1000));
      player.setVolume(.5);
      time.flushMicrotasks();
      expect(script.asked, hasLength(1));
      expect(outcomes, [
        ElsewhereCommandOutcome.refused,
        ElsewhereCommandOutcome.unavailable,
      ]);
      expectLater(player.setSpeed(0), throwsArgumentError);
      time.flushMicrotasks();
      script.dispose();
    });
  });

  test(
    'the place to hand over goes by the picture time, else by the newest',
    () {
      fakeAsync((time) {
        final script = ScriptedElsewhere();
        final player = script.player;
        final shownAt = DateTime.utc(2026, 1, 2, 3);
        ElsewhereState live({DateTime? shown, Duration? behind}) =>
            ElsewhereState(
              phase: PlayerPhase.playing,
              position: ms(8000),
              liveRange: PlayerStretch(ms(0), ms(10000)),
              shownAt: shown,
              behind: behind,
            );
        expect(player.playhead, isNull);
        script.show(
          ElsewhereState(phase: PlayerPhase.paused, position: ms(1500)),
        );
        expect((player.playhead! as FromBeginning).position, ms(1500));
        script.show(live(shown: shownAt, behind: ms(2500)));
        time.elapse(ms(1000));
        expect((player.playhead! as AtPictureTime).time, shownAt.add(ms(1000)));
        script.show(live(behind: ms(2500)));
        time.elapse(ms(1000));
        expect((player.playhead! as BehindNewest).distance, ms(2500));
        script.show(live());
        expect((player.playhead! as BehindNewest).distance, ms(2000));
        script.show(const ElsewhereState.gone('Switched off'));
        time.elapse(ms(3000));
        expect((player.playhead! as BehindNewest).distance, ms(2000));
        script.dispose();
      });
    },
  );

  test('random states, commands, delays and losses keep what must hold', () {
    for (var seed = 0; seed < 8; seed++) {
      fakeAsync((time) {
        final rnd = Random(seed);
        final script = ScriptedElsewhere();
        final player = script.player;
        final results = <ElsewhereCommandResult>[];
        player.commandResults.listen(results.add);
        final sent = <Duration>[];
        var issued = 0;
        var gone = false;
        script.take = (_) {
          sent.add(time.elapsed);
          return switch (rnd.nextInt(3)) {
            0 => true,
            1 => Future<bool>.delayed(ms(rnd.nextInt(7000)), rnd.nextBool),
            _ => Completer<bool>().future,
          };
        };
        const track = PlayerTrack(id: 'a', kind: TrackKind.sound);
        ElsewhereState state(int at) {
          final start = ms(at);
          return ElsewhereState(
            phase: const [
              PlayerPhase.playing,
              PlayerPhase.paused,
              PlayerPhase.waiting,
              PlayerPhase.ended,
            ][rnd.nextInt(4)],
            position: start + ms(rnd.nextInt(7000) - 1000),
            liveRange: PlayerStretch(start, start + ms(5000)),
            age: ms(rnd.nextInt(1500)),
            speed: rnd.nextBool() ? .5 : 2,
            volume: rnd.nextBool() ? .2 : .8,
            muted: rnd.nextBool(),
            tracks: const [track],
            can: PlayerAction.values.toSet(),
          );
        }

        for (var i = 0; i < 400; i++) {
          time.elapse(ms(rnd.nextInt(500)));
          final act = rnd.nextInt(14);
          if (act < 3) {
            script.show(state(i * 300));
          } else if (act < 11) {
            issued++;
            switch (act) {
              case 3:
                player.seek(ms(rnd.nextInt(200000)));
              case 4:
                player.setVolume(rnd.nextDouble());
              case 5:
                player.toNewest();
              case 6:
                rnd.nextBool() ? player.play() : player.pause();
              case 7:
                player.setSpeed(rnd.nextBool() ? .5 : 2);
              case 8:
                player.setMuted(rnd.nextBool());
              case 9:
                rnd.nextBool()
                    ? player.choose(track)
                    : player.withoutSubtitles();
              default:
                player.hold(null);
            }
          } else if (act == 11) {
            script.show(const ElsewhereState.away('Trying again'));
          } else if (act == 12 && i > 380) {
            script.show(const ElsewhereState.gone('Gone'));
            gone = true;
          }
          final range = player.seekable.value;
          if (range != null) {
            final at = player.position.value;
            expect(at >= range.from && at <= range.to, isTrue, reason: '$seed');
          }
          if (gone) expect(player.state.value.phase, PlayerPhase.ended);
        }
        time.elapse(ms(8000));
        expect(results, hasLength(issued), reason: '$seed');
        expect(player.state.value.choosing, isEmpty);
        for (var i = 1; i < sent.length; i++) {
          expect(sent[i] - sent[i - 1] >= ms(250), isTrue, reason: '$seed');
        }
        if (!gone) {
          final last = state(200000);
          script.show(last);
          expect(player.state.value.volume, last.volume);
          expect(player.state.value.muted, last.muted);
          expect(player.state.value.speed, last.speed);
        }
        script.dispose();
      });
    }
  });
}
