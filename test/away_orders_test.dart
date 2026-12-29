// The rule of `away_rule.dart` in every order: each short sequence of what the system and the person do is played on a fake clock to all of
// `WhenAway` but the widget, and to `personHere`'s own part, and judged by a plain account of what happened.
@Timeout(Duration(minutes: 5))
library;

import 'dart:math';

import 'package:caney/person_here.dart';
import 'package:caney/src/presence/app_touches.dart';
import 'package:caney/src/presence/away_watch.dart';
import 'package:caney/src/presence/system_person.dart';
import 'package:caney/src/timers/clock_timer.dart' show timeOfDay;
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

enum _Step {
  locked,
  unlocked,
  sleeping,
  woke,

  /// In the app.
  touch,

  /// In another program: the system alone knows.
  elsewhere,

  /// More than half of `after`, and enough to see a touch in another program.
  under,
  over,

  /// The computer sleeps for so long, and nobody tells of it.
  stands,

  /// The next question is not answered.
  fails,
}

const _after = Duration(seconds: 12);
const _under = Duration(milliseconds: 6200);
const _over = Duration(seconds: 20);
// What a system counts in is coarser than a timer.
const _late = Duration(milliseconds: 100);

final class _Touches extends AppTouches {
  @override
  void begin() {}

  @override
  void end() {}
}

final class _System implements PersonSystem {
  _System(this.idle, this.now, this.touches);

  final IdleReach idle;

  /// The system's own clock.
  final Duration Function() now;
  final _Touches touches;
  void Function(PersonEvent event)? tell;
  Duration touched = Duration.zero;
  bool fails = false;

  @override
  Future<PersonHereReach> reach() async =>
      PersonHereReach(idle: idle, lock: true, sleep: true);

  @override
  Future<Duration?> untouchedFor() async {
    if (fails) {
      fails = false;
      return null;
    }
    return idle == IdleReach.app ? touches.untouchedFor : now() - touched;
  }

  @override
  Future<void> listen(void Function(PersonEvent event) tell) async =>
      this.tell = tell;

  @override
  Future<void> stop() async => tell = null;
}

/// Plays [steps]; what is wrong, or null.
///
/// With [sleepless] the system's count leaves out how long the computer stood.
String? _play(
  List<_Step> steps, {
  required IdleReach idle,
  Duration? after,
  bool sleepless = false,
}) {
  String? wrong;
  fakeAsync((async) {
    final start = DateTime(2026, 3);
    var stood = Duration.zero;
    Duration now() => async.elapsed + stood;
    timeOfDay = () => start.add(now());
    final touches = _Touches();
    Duration counted() => sleepless ? async.elapsed : now();
    final system = _System(idle, counted, touches);
    final said = <String>[];
    // The account: the last touch the app can know of, an unlocking among them; the last word on the lock; the last thing that sent
    // the person away.
    var touched = Duration.zero, asleep = false;
    bool? lock;
    Duration? slept;
    var sent = false;

    bool locked() => lock ?? false;

    // One in another program is known at the next look.
    var unseen = false;
    // One right after the computer stood may count as before it, where a system's own count stood too.
    var maybe = false;
    // It may take until the second long pause after answers that failed: it is asked less and less.
    var failed = false, failing = false;
    void judge(String when) {
      void fault(String what) => wrong ??= '$what, $when; it said $said';
      final away = said.isNotEmpty && said.last != 'back';
      for (var at = 0; at < said.length; at++) {
        if ((said[at] == 'back') != at.isOdd) fault('not in turn');
      }
      if (locked() && !away) fault('not away behind the lock');
      if (sent && !away) fault('back without a touch');
      final idleFor = now() - touched;
      if (after != null && !failed && idleFor >= after + _late && !away) {
        fault('not away after $idleFor');
      }
      // A lock or a sleep since the last touch, or the time.
      if (away &&
          !sent &&
          !unseen &&
          !maybe &&
          (after == null || idleFor < after)) {
        fault('away for nothing');
      }
    }

    // While it stood nothing was asked; what comes next tells of it.
    var still = false;

    // A reason holds as it is told: the lock or the sleep that was told just now, else the time, which a computer that stood was longer than.
    _Step? step;
    bool holds(AwayReason reason) => switch (reason) {
      AwayReason.locked => step == _Step.locked,
      AwayReason.sleeping => step == _Step.sleeping,
      AwayReason.untouched =>
        after != null && (still || now() - touched >= after - _late),
    };

    final watch = AwayWatch(
      person: SystemPersonHere(system),
      touches: touches,
      after: after,
      onAway: (reason) {
        said.add(reason.name);
        if (!holds(reason)) wrong ??= 'the wrong reason; it said $said';
      },
      onBack: () {
        if (locked()) wrong ??= 'back behind the lock; it said $said';
        said.add('back');
      },
    );
    async.flushMicrotasks();

    // A touch that is known counts unless the screen is locked, or the computer is just going to sleep.
    void touch() {
      touched = now();
      maybe = still;
      final asleepNow = asleep && now() < slept! + const Duration(seconds: 5);
      if (!locked() && !asleepNow) sent = asleep = false;
    }

    var unlocks = false;
    for (final (at, next) in steps.indexed) {
      step = next;
      switch (next) {
        case _Step.locked:
          lock = sent = true;
          system.tell!(PersonEvent.locked);
        case _Step.unlocked:
          // A second one says nothing new.
          unlocks = lock != false;
          if (unlocks) {
            lock = sent = asleep = maybe = false;
            touched = now();
          }
          system.tell!(PersonEvent.unlocked);
        case _Step.sleeping:
          // The same sleep told twice is one.
          if (!asleep || now() - slept! >= const Duration(seconds: 5)) {
            slept = now();
            asleep = sent = true;
          }
          system.tell!(PersonEvent.sleeping);
        case _Step.woke:
          asleep = false;
          system.tell!(PersonEvent.woke);
        case _Step.touch:
          system.touched = counted();
          touch();
          maybe = false;
          touches.touched();
        case _Step.elsewhere:
          // Later than what came before it, by more than a system's count is exact.
          async.elapse(const Duration(milliseconds: 300));
          system.touched = counted();
          if (idle == IdleReach.computer) {
            touch();
            unseen = true;
          }
        case _Step.under || _Step.over:
          async.elapse(next == _Step.under ? _under : _over);
          if (next == _Step.over) {
            failed = failing;
            failing = system.fails && idle == IdleReach.computer;
          }
          unseen = unseen && failed;
        case _Step.stands:
          stood += _over;
          still = true;
          maybe = maybe || unseen;
        case _Step.fails:
          system.fails = true;
          // The app's own touches need no answer.
          failed = failing = idle == IdleReach.computer;
      }
      async.flushMicrotasks();
      final when = 'at step ${at + 1}';
      if (next case _Step.touch || _Step.under || _Step.over) still = false;
      if (still) continue;
      judge(when);
      final away = said.isNotEmpty && said.last != 'back';
      if (next == _Step.touch && !sent && away) {
        wrong ??= 'not back at a touch, $when; it said $said';
      }
      if (next == _Step.unlocked && unlocks && away) {
        wrong ??= 'not back at the unlocking, $when; it said $said';
      }
    }
    // However it went: unlocked and touched, the person is there; and left alone, away again.
    lock = sent = asleep = maybe = false;
    system.tell!(PersonEvent.unlocked);
    async.elapse(const Duration(seconds: 5));
    still = false;
    touch();
    system.touched = counted();
    touches.touched();
    async.flushMicrotasks();
    if (said.isNotEmpty && said.last != 'back') {
      wrong ??= 'not back at the end; it said $said';
    }
    judge('at the end');
    if (after != null && steps.length > 5) {
      system.fails = false;
      async.elapse(after + _late);
      if (said.isEmpty || said.last != 'untouched') {
        wrong ??= 'not away once left alone; it said $said';
      }
    }
    watch.end();
    async.flushMicrotasks();
    if (async.pendingTimers.isNotEmpty) wrong ??= 'a timer is left';
    if (system.tell != null) wrong ??= 'the system is still listened to';
  });
  return wrong;
}

void main() {
  tearDown(() => timeOfDay = DateTime.now);

  const ways = [
    (IdleReach.computer, _after),
    (IdleReach.app, _after),
    (IdleReach.computer, null),
    (IdleReach.app, null),
  ];

  void hold(
    List<_Step> steps,
    IdleReach idle,
    Duration? after, {
    bool sleepless = false,
  }) {
    final wrong = _play(steps, idle: idle, after: after, sleepless: sleepless);
    if (wrong != null) {
      fail(
        '${steps.map((step) => step.name).join(', ')} '
        '(${idle.name}, after $after): $wrong',
      );
    }
  }

  // Shorter ones are the beginnings of these, and each step is judged.
  for (final (idle, after) in ways) {
    test('every order of five, ${idle.name}, after $after', () {
      final steps = [..._Step.values.take(8)]
          .where((it) => idle == IdleReach.computer || it != _Step.elsewhere);
      final each = steps.toList();
      const length = 5;
      final count = pow(each.length, length).toInt();
      for (var number = 0; number < count; number++) {
        var rest = number;
        final order = <_Step>[];
        for (var at = 0; at < length; at++) {
          order.add(each[rest % each.length]);
          rest ~/= each.length;
        }
        hold(order, idle, after);
      }
    });
  }

  test('two sleeps the count of the system leaves out', () {
    for (final after in [null, const Duration(minutes: 30)]) {
      hold(
        const [
          _Step.touch,
          _Step.sleeping,
          _Step.stands,
          _Step.under,
          _Step.stands,
          _Step.under,
        ],
        IdleReach.computer,
        after,
        sleepless: true,
      );
    }
  });

  test(
    'long orders by chance, with sleeps nobody tells and answers that fail',
    () {
      final chance = Random(20261226);
      for (var round = 0; round < 4000; round++) {
        final (idle, after) = ways[round % ways.length];
        hold(
          [
            for (var at = 0; at < 30; at++)
              _Step.values[chance.nextInt(_Step.values.length)],
          ],
          idle,
          after,
          sleepless: chance.nextBool(),
        );
      }
    },
  );
}
