// WhenAway: the time without a touch, a jump of the clock, a lock and a sleep, each told once, and the coming back.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:caney/src/presence/person_here.dart' show personHereForTesting;
import 'package:caney/src/timers/clock_timer.dart' show timeOfDay;
import 'package:caney/testing.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const five = Duration(minutes: 5);
  late DateTime clock;
  final said = <String>[];

  setUp(() {
    said.clear();
    clock = DateTime(2026, 3, 1, 12);
    timeOfDay = () => clock;
    addTearDown(() => timeOfDay = DateTime.now);
  });

  TestPersonHere playPerson({
    IdleReach idle = IdleReach.computer,
    bool tells = true,
  }) {
    final person = TestPersonHere(
      reach: PersonHereReach(idle: idle, lock: tells, sleep: tells),
    );
    addTearDown(person.dispose);
    return person;
  }

  Widget watched({Duration? after = five}) => WhenAway(
    after: after,
    onAway: (reason) => said.add(reason.name),
    onBack: () => said.add('back'),
    child: const ColoredBox(color: Color(0xFF000000), child: SizedBox.expand()),
  );

  // The computer's time and its timers go on together.
  Future<void> pass(WidgetTester tester, Duration time) async {
    for (var left = time; left > Duration.zero;) {
      final step = left < const Duration(seconds: 1)
          ? left
          : const Duration(seconds: 1);
      clock = clock.add(step);
      await tester.pump(step);
      left -= step;
    }
  }

  // It sleeps: its timers stand still.
  void sleep(Duration time) => clock = clock.add(time);

  group('a TestPersonHere made in setUp', () {
    late TestPersonHere person;
    setUp(() => person = playPerson());

    testWidgets('tells the test of a lock', (tester) async {
      await tester.pumpWidget(watched());
      await tester.pump();
      person.tell(PersonEvent.locked);
      await tester.pump();
      expect(said, ['locked']);
    });
  });

  testWidgets(
    'away after the time without a touch, once, and back at a touch',
    (tester) async {
      final person = playPerson();
      await tester.pumpWidget(watched());
      await pass(tester, const Duration(minutes: 3));
      person.touch();
      await pass(tester, const Duration(minutes: 4, seconds: 59));
      expect(said, isEmpty);
      await pass(tester, const Duration(seconds: 2));
      expect(said, ['untouched']);
      await pass(tester, const Duration(hours: 1));
      expect(said, ['untouched']);
      // In another program: seen at the next look.
      person.touch();
      await pass(tester, const Duration(seconds: 5));
      expect(said, ['untouched', 'back']);
      await pass(tester, const Duration(minutes: 4, seconds: 50));
      expect(said, ['untouched', 'back']);
      await pass(tester, const Duration(seconds: 10));
      expect(said, ['untouched', 'back', 'untouched']);
      // In the app: at once.
      await tester.tapAt(const Offset(20, 20));
      expect(said.last, 'back');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('it asks no sooner than it could be true', (tester) async {
    final person = _Counted(PersonHereReach.nothing);
    personHereForTesting = person;
    addTearDown(() => personHereForTesting = null);
    await tester.pumpWidget(watched());
    await pass(tester, const Duration(hours: 1));
    expect(person.asked, 0, reason: 'a system that cannot tell');
    // More and more seldom, at last once in five minutes.
    expect(person.reached, lessThan(20));
    await tester.pumpWidget(const SizedBox());
    person.says = const PersonHereReach(
      idle: IdleReach.computer,
      lock: false,
      sleep: false,
    );
    person.answer = const Duration(minutes: 1);
    await tester.pumpWidget(watched());
    await pass(tester, const Duration(minutes: 39));
    // At once, then each four minutes.
    expect(person.asked, 10);
    expect(said, isEmpty);
    // It does not answer for a while: asked again soon, and not for good at that pace.
    person.answer = null;
    person.asked = 0;
    await pass(tester, const Duration(minutes: 5));
    expect(person.asked, inInclusiveRange(4, 7));
    expect(said, isEmpty);
    person.answer = five;
    await pass(tester, const Duration(minutes: 5));
    expect(said, ['untouched']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a computer that slept so long is away as it wakes', (
    tester,
  ) async {
    final person = playPerson(tells: false);
    await tester.pumpWidget(watched());
    await pass(tester, const Duration(minutes: 1));
    sleep(five);
    // The key that woke it.
    person.touch();
    await pass(tester, const Duration(seconds: 2));
    expect(said, ['untouched']);
    await pass(tester, const Duration(seconds: 3));
    person.touch();
    await pass(tester, const Duration(seconds: 2));
    expect(said, ['untouched', 'back']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    '... before anything else, should the app be told of its window first',
    (tester) async {
      playPerson(tells: false);
      await tester.pumpWidget(watched());
      await pass(tester, const Duration(minutes: 1));
      sleep(const Duration(hours: 1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(said, ['untouched']);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('... or be touched first', (tester) async {
    playPerson(tells: false);
    await tester.pumpWidget(watched());
    await pass(tester, const Duration(minutes: 1));
    sleep(const Duration(hours: 1));
    final finger = await tester.startGesture(const Offset(20, 20));
    expect(said, ['untouched', 'back']);
    await finger.up();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a clock that is set back makes it no later', (tester) async {
    playPerson();
    await tester.pumpWidget(watched());
    await pass(tester, const Duration(minutes: 1));
    clock = clock.subtract(const Duration(hours: 5));
    await pass(tester, const Duration(minutes: 4, seconds: 1));
    expect(said, ['untouched']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a lock and a sleep are away at once, together once', (
    tester,
  ) async {
    final person = playPerson();
    await tester.pumpWidget(watched(after: null));
    await tester.pump();
    expect(person.listened, isTrue);
    person
      ..tell(PersonEvent.sleeping)
      ..tell(PersonEvent.locked);
    await tester.pump();
    expect(said, ['sleeping']);
    person.tell(PersonEvent.woke);
    await pass(tester, const Duration(seconds: 1));
    // The password is typed: nobody is back before it is taken.
    person.touch();
    await tester.tapAt(const Offset(20, 20));
    await pass(tester, const Duration(minutes: 1));
    expect(said, ['sleeping']);
    person.tell(PersonEvent.unlocked);
    await tester.pump();
    expect(said, ['sleeping', 'back']);
    person.tell(PersonEvent.locked);
    await tester.pump();
    person.tell(PersonEvent.unlocked);
    await tester.pump();
    expect(said, ['sleeping', 'back', 'locked', 'back']);
    await pass(tester, const Duration(hours: 1));
    expect(said, hasLength(4), reason: 'no time was asked for');
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(person.listened, isFalse);
  });

  testWidgets('a computer that wakes with no lock is back at the next touch', (
    tester,
  ) async {
    final person = playPerson();
    await tester.pumpWidget(watched());
    await tester.pump();
    person.tell(PersonEvent.sleeping);
    await tester.pump();
    sleep(const Duration(hours: 1));
    person.tell(PersonEvent.woke);
    await pass(tester, const Duration(seconds: 20));
    expect(said, ['sleeping']);
    person.touch();
    await pass(tester, const Duration(seconds: 5));
    expect(said, ['sleeping', 'back']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an app that opens behind the lock is told', (tester) async {
    final person = playPerson();
    final other = personHere.events.listen((_) {});
    await tester.pump();
    person.tell(PersonEvent.locked);
    await tester.pumpWidget(watched());
    await tester.pump();
    expect(said, ['locked']);
    unawaited(other.cancel());
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'of the app alone: a first touch after the time tells it, though the timer was late',
    (tester) async {
      playPerson(idle: IdleReach.app, tells: false);
      await tester.pumpWidget(watched());
      await pass(tester, const Duration(minutes: 4, seconds: 50));
      // Its timers stood for a while.
      clock = clock.add(const Duration(seconds: 30));
      final finger = await tester.startGesture(const Offset(20, 20));
      expect(said, ['untouched', 'back']);
      await finger.up();
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('another time holds from the last touch on', (tester) async {
    playPerson();
    await tester.pumpWidget(watched());
    await pass(tester, const Duration(minutes: 2));
    await tester.pumpWidget(watched(after: const Duration(minutes: 1)));
    await tester.pump();
    expect(said, ['untouched']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('nothing is called once it is gone, whatever still answers', (
    tester,
  ) async {
    final person = _Counted(
      const PersonHereReach(idle: IdleReach.computer, lock: true, sleep: true),
    );
    personHereForTesting = person;
    addTearDown(() => personHereForTesting = null);
    final answer = person.held = Completer<Duration?>();
    await tester.pumpWidget(watched());
    await tester.pump();
    expect(person.asked, 1);
    await tester.pumpWidget(const SizedBox());
    answer.complete(const Duration(hours: 1));
    await tester.pump(const Duration(hours: 1));
    expect(said, isEmpty);
  });

  testWidgets('a key at the lock screen brings nobody back', (tester) async {
    final person = playPerson();
    await tester.pumpWidget(watched(after: null));
    await tester.pump();
    person.tell(PersonEvent.sleeping);
    await pass(tester, const Duration(seconds: 1));
    person.tell(PersonEvent.woke);
    await pass(tester, const Duration(seconds: 1));
    person.tell(PersonEvent.locked);
    person.touch();
    await pass(tester, const Duration(seconds: 20));
    expect(said, ['sleeping']);
    person.tell(PersonEvent.unlocked);
    await tester.pump();
    expect(said, ['sleeping', 'back']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('... nor one who touched it just before the lock', (
    tester,
  ) async {
    final person = playPerson();
    await tester.pumpWidget(watched());
    await pass(tester, const Duration(minutes: 5, seconds: 1));
    expect(said, ['untouched']);
    person.touch();
    await pass(tester, const Duration(seconds: 1));
    person.tell(PersonEvent.locked);
    await pass(tester, const Duration(seconds: 20));
    expect(said, ['untouched']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an unlocking is a touch where the app knows of its own alone', (
    tester,
  ) async {
    final person = playPerson(idle: IdleReach.app);
    await tester.pumpWidget(watched());
    await tester.pump();
    person.tell(PersonEvent.locked);
    await pass(tester, const Duration(minutes: 30));
    person.tell(PersonEvent.unlocked);
    await pass(tester, const Duration(minutes: 4, seconds: 59));
    expect(said, ['locked', 'back']);
    await pass(tester, const Duration(seconds: 2));
    expect(said, ['locked', 'back', 'untouched']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a waking nobody tells is ended by a touch, a lock is not', (
    tester,
  ) async {
    final person = playPerson();
    await tester.pumpWidget(watched());
    await tester.pump();
    // The waking is told before the sleep.
    person
      ..tell(PersonEvent.woke)
      ..tell(PersonEvent.sleeping);
    await pass(tester, const Duration(seconds: 1));
    // The lid is closing still.
    await tester.tapAt(const Offset(20, 20));
    expect(said, ['sleeping']);
    await pass(tester, const Duration(seconds: 5));
    await tester.tapAt(const Offset(20, 20));
    expect(said, ['sleeping', 'back']);
    // The next sleep is told, though the last has not ended.
    person.tell(PersonEvent.sleeping);
    await tester.pump();
    expect(said, ['sleeping', 'back', 'sleeping']);
    person.tell(PersonEvent.locked);
    await pass(tester, const Duration(minutes: 1));
    await tester.tapAt(const Offset(20, 20));
    await pass(tester, const Duration(minutes: 1));
    expect(said, ['sleeping', 'back', 'sleeping']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('one answer that fails costs seconds, not the whole time', (
    tester,
  ) async {
    for (final fault in ['reach', 'untouched']) {
      said.clear();
      final person = _Counted(
        const PersonHereReach(
          idle: IdleReach.computer,
          lock: true,
          sleep: true,
        ),
      )..answer = const Duration(minutes: 1);
      personHereForTesting = person;
      addTearDown(() => personHereForTesting = null);
      final reach = person.says;
      await tester.pumpWidget(watched());
      await pass(tester, const Duration(minutes: 3));
      // The one question of the time fails.
      fault == 'reach'
          ? person.says = PersonHereReach.nothing
          : person.answer = null;
      await pass(tester, const Duration(minutes: 1, seconds: 2));
      person
        ..says = reach
        ..answer = five;
      await pass(tester, const Duration(seconds: 7));
      expect(said, ['untouched'], reason: fault);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a system that answers slowly is waited for, not for good', (
    tester,
  ) async {
    final person = _Counted(
      const PersonHereReach(idle: IdleReach.computer, lock: true, sleep: true),
    )..answer = five;
    personHereForTesting = person;
    addTearDown(() => personHereForTesting = null);
    await tester.pumpWidget(watched());
    await tester.pump();
    expect(said, ['untouched']);
    // Longer than one look is from the next.
    person
      ..answer = Duration.zero
      ..takes = const Duration(seconds: 8);
    await pass(tester, const Duration(seconds: 20));
    expect(said, ['untouched', 'back']);
    await tester.pumpWidget(const SizedBox());

    // One answer never comes.
    said.clear();
    person
      ..answer = five
      ..takes = Duration.zero;
    await tester.pumpWidget(watched());
    await tester.pump();
    person.held = Completer();
    await pass(tester, const Duration(seconds: 6));
    final asked = person.asked;
    await pass(tester, const Duration(seconds: 20));
    expect(person.asked, asked, reason: 'one question at a time');
    person
      ..held = null
      ..answer = Duration.zero;
    await pass(tester, const Duration(seconds: 20));
    expect(said, ['untouched', 'back']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('one whose callback throws keeps nobody else from being told', (
    tester,
  ) async {
    playPerson(idle: IdleReach.app);
    await tester.pumpWidget(
      WhenAway(
        after: five,
        onAway: (_) => throw StateError('the app'),
        onBack: () => throw StateError('the app'),
        child: watched(),
      ),
    );
    await pass(tester, const Duration(minutes: 5, seconds: 1));
    expect(tester.takeException(), isStateError);
    expect(said, ['untouched']);
    await tester.tapAt(const Offset(20, 20));
    expect(tester.takeException(), isStateError);
    expect(said, ['untouched', 'back']);
    // And it goes on itself.
    await pass(tester, const Duration(minutes: 5, seconds: 1));
    expect(tester.takeException(), isStateError);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('less than five seconds is refused', (tester) async {
    playPerson();
    await tester.pumpWidget(watched(after: const Duration(seconds: 1)));
    expect(tester.takeException(), isAssertionError);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('two of them, each with its own time', (tester) async {
    playPerson();
    await tester.pumpWidget(
      WhenAway(
        after: const Duration(minutes: 1),
        onAway: (reason) => said.add('first ${reason.name}'),
        child: watched(),
      ),
    );
    await pass(tester, const Duration(minutes: 5, seconds: 1));
    expect(said, ['first untouched', 'untouched']);
    await tester.pumpWidget(const SizedBox());
  });
}

final class _Counted implements PersonHere {
  _Counted(this.says);

  PersonHereReach says;
  Duration? answer;
  Completer<Duration?>? held;
  Duration takes = Duration.zero;
  int asked = 0, reached = 0;

  @override
  Stream<PersonEvent> get events => const Stream.empty();

  @override
  Future<PersonHereReach> reach() async {
    reached++;
    return says;
  }

  @override
  Future<Duration?> untouchedFor() async {
    asked++;
    if (held case final held?) return held.future;
    if (takes > Duration.zero) await Future<void>.delayed(takes);
    return answer;
  }
}
