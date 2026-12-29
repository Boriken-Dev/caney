// What every system's answers go through: heard while somebody listens, told once, and nothing thrown.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:caney/src/presence/app_touches.dart';
import 'package:caney/src/presence/flutter_touches.dart';
import 'package:caney/src/presence/system_person.dart';
import 'package:caney/src/timers/clock_timer.dart' show timeOfDay;
import 'package:caney/testing.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final class _System implements PersonSystem {
  final calls = <String>[];
  void Function(PersonEvent event)? tell;
  bool lockedAlready = false;
  bool fails = false;
  Completer<void>? holdListen;

  @override
  Future<PersonHereReach> reach() async =>
      fails ? throw StateError('no') : PersonHereReach.nothing;

  @override
  Future<Duration?> untouchedFor() async =>
      fails ? throw StateError('no') : const Duration(seconds: -1);

  @override
  Future<void> listen(void Function(PersonEvent event) tell) async {
    calls.add('listen');
    await holdListen?.future;
    if (fails) throw StateError('no');
    this.tell = tell;
    if (lockedAlready) tell(PersonEvent.locked);
  }

  @override
  Future<void> stop() async => calls.add('stop');
}

void main() {
  late _System system;
  late SystemPersonHere person;
  setUp(() => person = SystemPersonHere(system = _System()));

  test(
    'the system is heard while somebody listens, whoever and how many',
    () async {
      expect(person.events.isBroadcast, isTrue);
      await pumpEventQueue();
      expect(system.calls, isEmpty);
      final one = person.events.listen((_) {});
      final two = person.events.listen((_) {});
      await pumpEventQueue();
      expect(system.calls, ['listen']);
      await one.cancel();
      expect(system.calls, ['listen']);
      await two.cancel();
      expect(system.calls, ['listen', 'stop']);
      final again = person.events.listen((_) {});
      await pumpEventQueue();
      expect(system.calls, ['listen', 'stop', 'listen']);
      await again.cancel();
    },
  );

  test('a stop waits for the start, and one listened to again at once is not stopped', () async {
    system.holdListen = Completer();
    final one = person.events.listen((_) {});
    await pumpEventQueue();
    final gone = one.cancel();
    await pumpEventQueue();
    expect(system.calls, ['listen']);
    final two = person.events.listen((_) {});
    system.holdListen!.complete();
    await gone;
    expect(system.calls, ['listen']);
    await two.cancel();
    expect(system.calls, ['listen', 'stop']);
  });

  test('each change is told once, however often the system says it', () async {
    final heard = <PersonEvent>[], other = <PersonEvent>[];
    final one = person.events.listen(heard.add);
    final two = person.events.listen(other.add);
    await pumpEventQueue();
    for (final event in [
      PersonEvent.locked,
      PersonEvent.locked,
      PersonEvent.sleeping,
      PersonEvent.sleeping,
      PersonEvent.woke,
      PersonEvent.woke,
      PersonEvent.locked,
      PersonEvent.unlocked,
      PersonEvent.unlocked,
      PersonEvent.locked,
    ]) {
      system.tell!(event);
    }
    await pumpEventQueue();
    const once = [
      PersonEvent.locked,
      PersonEvent.sleeping,
      PersonEvent.woke,
      PersonEvent.unlocked,
      PersonEvent.locked,
    ];
    expect(heard, once);
    expect(other, once);
    await one.cancel();
    await two.cancel();
  });

  test('a sleep after a waking nobody told is told', () async {
    var clock = DateTime(2026, 3, 1, 12);
    timeOfDay = () => clock;
    addTearDown(() => timeOfDay = DateTime.now);
    final heard = <PersonEvent>[];
    final one = person.events.listen(heard.add);
    await pumpEventQueue();
    system.tell!(PersonEvent.sleeping);
    system.tell!(PersonEvent.sleeping);
    clock = clock.add(const Duration(hours: 8));
    system.tell!(PersonEvent.sleeping);
    await pumpEventQueue();
    expect(heard, [PersonEvent.sleeping, PersonEvent.sleeping]);
    await one.cancel();
  });

  test('one who comes while the screen is locked is told so', () async {
    system.lockedAlready = true;
    final first = <PersonEvent>[], late = <PersonEvent>[];
    final one = person.events.listen(first.add);
    await pumpEventQueue();
    final two = person.events.listen(late.add);
    await pumpEventQueue();
    expect(first, [PersonEvent.locked]);
    expect(late, [PersonEvent.locked]);
    system.tell!(PersonEvent.unlocked);
    await pumpEventQueue();
    expect(late, [PersonEvent.locked, PersonEvent.unlocked]);
    await one.cancel();
    await two.cancel();
  });

  test('what a stopped round still says is dropped', () async {
    final heard = <PersonEvent>[];
    final one = person.events.listen(heard.add);
    await pumpEventQueue();
    final old = system.tell!;
    await one.cancel();
    final two = person.events.listen(heard.add);
    await pumpEventQueue();
    old(PersonEvent.locked);
    await pumpEventQueue();
    expect(heard, isEmpty);
    await two.cancel();
  });

  test('a system that fails cannot tell, and throws nothing', () async {
    expect(await person.untouchedFor(), isNull, reason: 'less than no time');
    system.fails = true;
    expect(await person.untouchedFor(), isNull);
    expect(await person.reach(), PersonHereReach.nothing);
    final one = person.events.listen((_) {});
    await pumpEventQueue();
    await one.cancel();
    expect(system.calls, ['listen', 'stop']);
  });

  test('a test hears nothing of the computer it runs on', () async {
    expect(await personHere.reach(), PersonHereReach.nothing);
    expect(await personHere.untouchedFor(), isNull);
    await personHere.events.listen((_) {}).cancel();
  }, testOn: 'vm');

  group('the app\'s own keys and pointer', () {
    late DateTime clock;
    setUp(() {
      clock = DateTime(2026, 3, 1, 12);
      timeOfDay = () => clock;
      addTearDown(() => timeOfDay = DateTime.now);
    });

    testWidgets(
      'a press, a motion, the wheel and a key count, a pointer that rests does not',
      (tester) async {
        final touches = FlutterTouches();
        var count = 0;
        final stop = touches.listen(() => count++);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        Future<int> counted(Future<void> Function() act) async {
          count = 0;
          await act();
          return count;
        }

        expect(await counted(() => mouse.addPointer(location: Offset.zero)), 0);
        expect(await counted(() => mouse.moveTo(const Offset(9, 9))), 1);
        expect(await counted(() => mouse.moveTo(const Offset(9, 9))), 0);
        expect(await counted(() => mouse.down(const Offset(9, 9))), 1);
        expect(await counted(() => mouse.up()), 1);
        expect(
          await counted(
            () => tester.sendEventToBinding(
              const PointerScrollEvent(scrollDelta: Offset(0, 9)),
            ),
          ),
          1,
        );
        expect(
          await counted(() => tester.sendKeyEvent(LogicalKeyboardKey.keyA)),
          2,
        );
        clock = clock.add(const Duration(minutes: 3));
        expect(touches.untouchedFor, const Duration(minutes: 3));
        expect(await counted(() => mouse.moveTo(const Offset(1, 1))), 1);
        expect(touches.untouchedFor, lessThan(const Duration(seconds: 1)));
        stop();
        expect(await counted(() => mouse.moveTo(const Offset(2, 2))), 0);
      },
    );

    test('a clock that is set back does not make it less', () async {
      final touches = _ByHand()..listen(() {});
      clock = clock.subtract(const Duration(hours: 1));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(
        touches.untouchedFor,
        greaterThanOrEqualTo(const Duration(milliseconds: 20)),
      );
    });

    test('one that could not begin is tried again', () {
      final touches = _ByHand()..refuses = true;
      expect(touches.keep, throwsStateError);
      touches
        ..refuses = false
        ..keep()
        ..keep();
      expect(touches.begun, 1);
    });

    test('a callback that throws is reported, and the others are told', () {
      final reported = <Object>[];
      final before = FlutterError.onError;
      FlutterError.onError = (details) => reported.add(details.exception);
      addTearDown(() => FlutterError.onError = before);
      var told = 0;
      _ByHand()
        ..listen(() => throw StateError('the app'))
        ..listen(() => told++)
        ..touched();
      expect(told, 1);
      expect(reported.single, isStateError);
    });

    testWidgets('a pointer that is locked is heard by its motion', (
      tester,
    ) async {
      final input = TestInput();
      addTearDown(input.dispose);
      late PointerLock lock;
      await tester.pumpWidget(
        PointerLockArea(
          onMotion: (_) {},
          child: Builder(
            builder: (context) {
              lock = PointerLock.of(context);
              return const SizedBox.expand();
            },
          ),
        ),
      );
      lock.request();
      await tester.pump();
      expect(input.locked, isTrue);
      var told = 0;
      final stop = appTouches.listen(() => told++);
      input.move(const Offset(3, 0));
      expect(told, 1);
      stop();
    });

    test('they are heard while somebody listens', () {
      final touches = _ByHand();
      void told() {}
      final one = touches.listen(told), two = touches.listen(told);
      one();
      one();
      expect([touches.begun, touches.ended], [1, 0]);
      two();
      expect([touches.begun, touches.ended], [1, 1]);
    });
  });
}

final class _ByHand extends AppTouches {
  int begun = 0, ended = 0;
  bool refuses = false;

  @override
  void begin() {
    if (refuses) throw StateError('no binding');
    begun++;
  }

  @override
  void end() => ended++;
}
