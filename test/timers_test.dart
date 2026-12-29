// A wait by the time of day, which counts the time the computer slept, and one by elapsed time of any length.
import 'dart:async';

import 'package:caney/src/timers/clock_timer.dart' show timeOfDay;
import 'package:caney/timers.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs [body] and keeps the lengths of the timers made meanwhile.
List<Duration> _waits(void Function() body) {
  final made = <Duration>[];
  runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, time, run) {
        made.add(time);
        return parent.createTimer(zone, time, run);
      },
    ),
  );
  return made;
}

void main() {
  late DateTime clock;
  setUp(() {
    clock = DateTime(2026, 3, 1, 12);
    timeOfDay = () => clock;
    addTearDown(() => timeOfDay = DateTime.now);
  });

  group('by the time of day', () {
    testWidgets('it ends in its time, and not after it is called off', (
      tester,
    ) async {
      var ended = 0;
      final timer = ClockTimer(const Duration(seconds: 5), () => ended++);
      await tester.pump(const Duration(milliseconds: 4999));
      expect([ended, timer.isActive, timer.tick], [0, true, 0]);
      await tester.pump(const Duration(milliseconds: 1));
      expect([ended, timer.isActive, timer.tick], [1, false, 1]);
      final off = ClockTimer(const Duration(seconds: 5), () => ended++);
      await tester.pump(const Duration(seconds: 3));
      off.cancel();
      await tester.pump(const Duration(minutes: 1));
      expect([ended, off.isActive], [1, false]);
    });

    testWidgets('it ends soon after a sleep that was longer', (tester) async {
      var ended = 0;
      ClockTimer(const Duration(seconds: 30), () => ended++);
      await tester.pump(const Duration(seconds: 3));
      // The system's own timers stood still.
      clock = clock.add(const Duration(hours: 8));
      await tester.pump(const Duration(seconds: 2));
      expect(ended, 1);
    });

    testWidgets('a clock that is set back does not lengthen it', (
      tester,
    ) async {
      var ended = 0;
      ClockTimer(const Duration(seconds: 30), () => ended++);
      clock = clock.subtract(const Duration(hours: 1));
      await tester.pump(const Duration(seconds: 30));
      expect(ended, 1);
    });

    testWidgets('it waits until a moment, or for the clock to be past it', (
      tester,
    ) async {
      var ended = 0;
      ClockTimer.until(clock.add(const Duration(seconds: 10)), () => ended++);
      await tester.pump(const Duration(milliseconds: 9999));
      expect(ended, 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(ended, 1);
      ClockTimer.until(clock.add(const Duration(days: 30)), () => ended++);
      await tester.pump(const Duration(seconds: 1));
      clock = clock.add(const Duration(days: 31));
      await tester.pump(const Duration(seconds: 2));
      expect(ended, 2);
    });

    testWidgets('a moment that has passed ends it at once, though not in the '
        'call', (tester) async {
      var ended = 0;
      final timer = ClockTimer.until(
        clock.subtract(const Duration(days: 1)),
        () => ended++,
      );
      expect([ended, timer.isActive], [0, true]);
      await tester.pump(Duration.zero);
      expect([ended, timer.isActive], [1, false]);
    });
  });

  group('by elapsed time', () {
    testWidgets('one longer than a browser\'s timer is waited in turns', (
      tester,
    ) async {
      var ended = 0;
      late LongTimer timer;
      final waits = _waits(
        () => timer = LongTimer(const Duration(days: 50), () => ended++),
      );
      expect(waits.single, lessThan(const Duration(days: 24)));
      await tester.pump(const Duration(days: 20));
      await tester.pump(const Duration(days: 20));
      await tester.pump(const Duration(days: 10) - const Duration(seconds: 1));
      expect([ended, timer.isActive, timer.tick], [0, true, 0]);
      await tester.pump(const Duration(seconds: 1));
      expect([ended, timer.isActive, timer.tick], [1, false, 1]);
    });

    testWidgets('it is called off in any of its turns', (tester) async {
      var ended = 0;
      final timer = LongTimer(const Duration(days: 30), () => ended++);
      await tester.pump(const Duration(days: 25));
      timer.cancel();
      expect(timer.isActive, isFalse);
      await tester.pump(const Duration(days: 30));
      expect(ended, 0);
    });

    testWidgets('it takes no heed of the time of day', (tester) async {
      var ended = 0;
      final timer = LongTimer(const Duration(seconds: 30), () => ended++);
      clock = clock.add(const Duration(hours: 8));
      await tester.pump(const Duration(seconds: 29));
      expect(ended, 0);
      await tester.pump(const Duration(seconds: 1));
      expect(ended, 1);
      expect(timer.isActive, isFalse);
    });

    testWidgets('one called off has not ticked', (tester) async {
      for (final Timer Function() start in [
        () => ClockTimer(const Duration(seconds: 1), () {}),
        () => LongTimer(const Duration(seconds: 1), () {}),
      ]) {
        final timer = start()..cancel();
        expect([timer.isActive, timer.tick], [false, 0]);
        await tester.pump(const Duration(seconds: 3));
        expect(timer.tick, 0);
      }
    });

    testWidgets('when it last looked at the clock is its own affair', (
      tester,
    ) async {
      final Object timer = ClockTimer(Duration.zero, () {});
      expect(() => (timer as dynamic).ran, throwsNoSuchMethodError);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('no time, or less, ends at once, though not in the call', (
      tester,
    ) async {
      var ended = 0;
      LongTimer(Duration.zero, () => ended++);
      LongTimer(const Duration(seconds: -1), () => ended++);
      expect(ended, 0);
      await tester.pump(Duration.zero);
      expect(ended, 2);
    });
  });
}
