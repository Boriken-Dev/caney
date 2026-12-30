import 'dart:async';
import 'dart:math';

import 'package:caney_player/caney_player.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

const _limit = Duration(seconds: 3);
const _place = FromBeginning(Duration(seconds: 84));

final class _Side {
  _Side(this.name, this.events, this.check, {this.playing = false})
    : audible = playing;

  final String name;
  final List<String> events;
  final void Function() check;
  PlaybackPlace? at = _place;
  PlaybackPlace? startedAt;
  bool playing, audible;
  bool stopFailed = false;
  int _generation = 0;
  FutureOr<String?> Function()? startAnswer, stopAnswer, soundAnswer;

  HandOverEndpoint<Object> get endpoint => HandOverEndpoint(
    place: () => at,
    startSilently: (item, place) async {
      events.add('$name start');
      startedAt = place;
      final generation = ++_generation;
      final reason = await startAnswer?.call();
      if (generation != _generation) return 'Superseded';
      if (reason == null) {
        playing = true;
        audible = false;
        check();
      }
      return reason;
    },
    stop: () async {
      events.add('$name stop');
      final reason = await stopAnswer?.call();
      if (reason == null) {
        _generation++;
        playing = audible = false;
        check();
      } else {
        stopFailed = true;
      }
      return reason;
    },
    enableSound: () async {
      events.add('$name sound');
      final generation = _generation;
      final reason = await soundAnswer?.call();
      if (generation != _generation) return 'Superseded';
      if (reason == null) {
        expect(playing, isTrue);
        audible = true;
        check();
      }
      return reason;
    },
  );
}

final class _Pair {
  _Pair({bool overlap = true}) {
    void check() {
      expect(here.audible && there.audible, isFalse);
      if (!overlap && !here.stopFailed && !there.stopFailed) {
        expect(here.playing && there.playing, isFalse);
      }
    }

    here = _Side('here', events, check, playing: true);
    there = _Side('there', events, check);
    hand = HandOver(
      here: here.endpoint,
      there: there.endpoint,
      patience: _limit,
    );
  }

  final events = <String>[];
  late final _Side here, there;
  late final HandOver<Object> hand;
}

void main() {
  test('there waits for confirmed playback, then gives up sound, and back mirrors it', () {
    fakeAsync((time) {
      final pair = _Pair();
      final ready = Completer<String?>();
      pair.there.startAnswer = () => ready.future;
      HandOverResult? answer;
      final item = Object();
      pair.hand.there(item, mayOverlap: true).then((result) => answer = result);
      time.flushMicrotasks();
      expect(pair.events, ['there start']);
      expect(pair.here.audible, isTrue);
      ready.complete(null);
      time.flushMicrotasks();
      expect(answer?.outcome, HandOverOutcome.moved);
      expect(pair.events, ['there start', 'here stop', 'there sound']);
      expect(pair.there.startedAt, same(_place));

      final live = AtPictureTime(DateTime.utc(2026, 10, 2, 10));
      pair.there.at = live;
      pair.hand.back(item).then((result) => answer = result);
      time.flushMicrotasks();
      expect(answer?.outcome, HandOverOutcome.moved);
      expect(pair.events.skip(3), ['here start', 'there stop', 'here sound']);
      expect(pair.here.startedAt, same(live));
      expect(pair.here.audible, isTrue);
      expect(pair.there.playing, isFalse);
    });
  });

  test('exclusive start failure fences the destination and resumes the saved place', () {
    fakeAsync((time) {
      final pair = _Pair(overlap: false);
      pair.here.at = const BehindNewest(Duration(seconds: 12));
      pair.there.startAnswer = () => 'Device refused';
      HandOverResult? answer;
      pair.hand
          .there(Object(), mayOverlap: false)
          .then((result) => answer = result);
      time.flushMicrotasks();
      expect(answer?.outcome, HandOverOutcome.failed);
      expect(answer?.failure?.reason, 'Device refused');
      expect(answer?.failure?.step, HandOverStep.destinationStart);
      expect(answer?.recoveryFailure, isNull);
      expect(pair.events, [
        'here stop',
        'there start',
        'there stop',
        'here start',
        'here sound',
      ]);
      expect(pair.here.startedAt, same(pair.here.at));
      expect(pair.here.audible, isTrue);
    });
  });

  test('cancel and timeout fence a late start, even in exclusive mode', () {
    fakeAsync((time) {
      for (final cancel in [true, false]) {
        final pair = _Pair(overlap: false);
        final ready = Completer<String?>();
        pair.there.startAnswer = () => ready.future;
        HandOverResult? answer;
        pair.hand
            .there(Object(), mayOverlap: false)
            .then((result) => answer = result);
        time.flushMicrotasks();
        if (cancel) {
          expect(pair.hand.cancel(), isTrue);
        } else {
          time.elapse(_limit);
        }
        time.flushMicrotasks();
        expect(
          answer?.outcome,
          cancel ? HandOverOutcome.cancelled : HandOverOutcome.failed,
        );
        if (!cancel) expect(answer?.failure?.problem, HandOverProblem.timedOut);
        expect(pair.here.audible, isTrue);
        ready.complete(null);
        time.flushMicrotasks();
        expect(pair.there.playing, isFalse);
        expect(pair.hand.cancel(), isFalse);
      }
    });
  });

  test('lost sound acknowledgement keeps the source off until the destination is fenced', () {
    fakeAsync((time) {
      final pair = _Pair();
      pair.there.soundAnswer = () => Completer<String?>().future;
      pair.there.stopAnswer = () => 'No longer reachable';
      HandOverResult? answer;
      pair.hand
          .there(Object(), mayOverlap: true)
          .then((result) => answer = result);
      time.elapse(_limit);
      expect(answer?.failure?.step, HandOverStep.destinationSound);
      expect(answer?.recoveryFailure?.step, HandOverStep.destinationStop);
      expect(answer?.sourceGoesOn, isFalse);
      expect(pair.here.playing, isFalse);
      expect(pair.events, [
        'there start',
        'here stop',
        'there sound',
        'there stop',
      ]);
    });
  });

  test('a device that fails and does not answer stop leaves here to go on', () {
    fakeAsync((time) {
      for (final overlap in [true, false]) {
        final pair = _Pair(overlap: overlap);
        pair.there.startAnswer = () => 'No answer from the device';
        pair.there.stopAnswer = () => Completer<String?>().future;
        HandOverResult? answer;
        pair.hand
            .there(Object(), mayOverlap: overlap)
            .then((result) => answer = result);
        time.elapse(_limit);
        expect(answer?.outcome, HandOverOutcome.failed);
        expect(answer?.failure?.step, HandOverStep.destinationStart);
        expect(answer?.recoveryFailure?.problem, HandOverProblem.timedOut);
        expect(answer?.sourceGoesOn, isTrue);
        expect(pair.here.audible, isTrue);
        // With overlap nothing changed here: it was not touched.
        expect(
          pair.events.where((event) => event.startsWith('here')),
          overlap ? isEmpty : ['here stop', 'here start', 'here sound'],
        );
      }
    });
  });

  test('a source that does not answer stop is not said to go on', () {
    fakeAsync((time) {
      final pair = _Pair();
      pair.here.stopAnswer = () => Completer<String?>().future;
      HandOverResult? answer;
      pair.hand
          .there(Object(), mayOverlap: true)
          .then((result) => answer = result);
      time.elapse(_limit);
      expect(answer?.failure?.step, HandOverStep.sourceStop);
      expect(answer?.sourceGoesOn, isFalse);
      expect(pair.there.audible, isFalse);
      expect(pair.events, ['there start', 'here stop', 'there stop']);
    });
  });

  test(
    'random delays, cancellation and losses never give both sides sound',
    () {
      fakeAsync((time) {
        final random = Random(1029);
        FutureOr<String?> vary() {
          final delay = Duration(milliseconds: random.nextInt(5000));
          return switch (random.nextInt(5)) {
            0 => Completer<String?>().future,
            1 => Future<String?>.delayed(delay, () => 'Refused'),
            _ => Future<String?>.delayed(delay, () => null),
          };
        }

        for (var i = 0; i < 120; i++) {
          final overlap = random.nextBool();
          final pair = _Pair(overlap: overlap);
          for (final side in [pair.here, pair.there]) {
            side.startAnswer = vary;
            side.soundAnswer = vary;
            side.stopAnswer = vary;
          }
          if (i.isOdd) {
            pair.here.playing = pair.here.audible = false;
            pair.there.playing = pair.there.audible = true;
          }
          final hand = pair.hand;
          final attempt = i.isOdd
              ? hand.back(Object(), mayOverlap: overlap)
              : hand.there(Object(), mayOverlap: overlap);
          HandOverResult? result;
          attempt.then((value) => result = value);
          HandOverResult? concurrent;
          hand.back(Object()).then((value) => concurrent = value);
          time.elapse(Duration(milliseconds: random.nextInt(6000)));
          expect(concurrent?.outcome, HandOverOutcome.busy);
          if (random.nextBool()) hand.cancel();
          time.elapse(const Duration(seconds: 30));
          expect(result, isNotNull, reason: '$i');
          expect(
            pair.here.audible && pair.there.audible,
            isFalse,
            reason: '$i',
          );
          final source = i.isOdd ? pair.there : pair.here;
          final destination = i.isOdd ? pair.here : pair.there;
          if (result!.outcome == HandOverOutcome.moved) {
            expect(destination.audible, isTrue, reason: '$i');
            expect(source.playing, isFalse, reason: '$i');
          } else if (result!.sourceGoesOn) {
            expect(source.audible, isTrue, reason: '$i');
          }
        }
      });
    },
  );
}
