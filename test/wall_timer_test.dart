// A timer that counts the time the computer slept.
import 'package:caney/src/wall_timer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DateTime clock;
  setUp(() {
    clock = DateTime(2026, 3, 1, 12);
    timeOfDay = () => clock;
    addTearDown(() => timeOfDay = DateTime.now);
  });

  testWidgets('it ends in its time, and not after it is called off', (
    tester,
  ) async {
    var ended = 0;
    final timer = WallTimer(const Duration(seconds: 5), () => ended++);
    await tester.pump(const Duration(milliseconds: 4999));
    expect([ended, timer.isActive], [0, true]);
    await tester.pump(const Duration(milliseconds: 1));
    expect([ended, timer.isActive], [1, false]);
    final off = WallTimer(const Duration(seconds: 5), () => ended++);
    await tester.pump(const Duration(seconds: 3));
    off.cancel();
    await tester.pump(const Duration(minutes: 1));
    expect([ended, off.isActive], [1, false]);
  });

  testWidgets('it ends soon after a sleep that was longer', (tester) async {
    var ended = 0;
    WallTimer(const Duration(seconds: 30), () => ended++);
    await tester.pump(const Duration(seconds: 3));
    // The system's own timers stood still.
    clock = clock.add(const Duration(hours: 8));
    await tester.pump(const Duration(seconds: 2));
    expect(ended, 1);
  });

  testWidgets('a clock that is set back does not lengthen it', (tester) async {
    var ended = 0;
    WallTimer(const Duration(seconds: 30), () => ended++);
    clock = clock.subtract(const Duration(hours: 1));
    await tester.pump(const Duration(seconds: 30));
    expect(ended, 1);
  });
}
