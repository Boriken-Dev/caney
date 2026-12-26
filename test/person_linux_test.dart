// Linux: logind, the desktop's screen saver, GNOME's compositor and the X server, over stand-ins for the two buses.
// `tool/desktop_test/check_linux.sh --only person` has the real calls.
import 'package:caney/person_here.dart';
import 'package:caney/src/presence/app_touches.dart';
import 'package:caney/src/presence/linux_person.dart';
import 'package:caney/src/presence/system_person.dart';
import 'package:flutter_test/flutter_test.dart';

const _login = 'org.freedesktop.login1';
const _session = '/org/freedesktop/login1/session/_32';
const _free = 'org.freedesktop.ScreenSaver', _gnome = 'org.gnome.ScreenSaver';
const _mutter = 'org.gnome.Mutter.IdleMonitor';

final class _Bus implements PersonBus {
  _Bus(this.answers, this.owners);

  /// By `service member`, or `service member argument`.
  final Map<String, Object?> answers;
  final Set<String> owners;
  final told = <String, void Function(String path, List<Object?> values)>{};
  final gone = <String, void Function()>{};
  bool closed = false;
  bool broken = false;

  /// Whether an answer takes a turn of the event loop, as a real bus' does.
  bool slow = false;

  @override
  Future<Object?> call(
    String service,
    String path,
    String member, {
    String? interface,
    List<String> arguments = const [],
  }) async {
    if (broken) throw StateError('the bus went');
    final key = [service, member, ...arguments.skip(1)].join(' ');
    if (!answers.containsKey(key)) throw StateError('no $key at $path');
    return answers[key];
  }

  @override
  Future<bool> owned(String service) async {
    if (slow) await Future<void>.delayed(Duration.zero);
    if (broken || closed) throw StateError('the bus went');
    return owners.contains(service);
  }

  @override
  void onSignal(
    String service,
    String member,
    void Function(String path, List<Object?> values) told, {
    String? interface,
  }) => this.told['$service $member'] = told;

  @override
  void onGone(String service, void Function() told) => gone[service] = told;

  @override
  Future<void> settled() async {
    if (broken) throw StateError('the bus went');
  }

  @override
  Future<void> close() async => closed = true;
}

final class _X11 implements X11Count {
  @override
  Duration? untouchedFor;
}

final class _Touches extends AppTouches {
  @override
  void begin() {}

  @override
  void end() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, Object?> system, session;
  late Set<String> systemOwners, sessionOwners;
  late List<_Bus> opened;
  late List<int> pauses;
  late int tries;
  late Duration pause;
  late _X11 x11;
  late SystemPersonHere person;
  bool noSession = false, noSystem = false;

  _Bus bus({required bool ofSystem}) => opened.lastWhere(
    (it) => identical(it.answers, ofSystem ? system : session) && !it.closed,
  );

  setUp(() {
    noSession = noSystem = false;
    opened = [];
    pauses = [];
    tries = 0;
    pause = const Duration(milliseconds: 5);
    systemOwners = {_login};
    sessionOwners = {_free};
    system = {
      '$_login Get Id': '2',
      '$_login GetSession': _session,
      '$_login Get LockedHint': false,
    };
    session = {'$_free GetActive': false};
    person = SystemPersonHere(
      LinuxPerson(
        open: ({required system}) async {
          tries++;
          if (system ? noSystem : noSession) throw StateError('no bus');
          final it = system
              ? _Bus(_systemOf(), systemOwners)
              : _Bus(_sessionOf(), sessionOwners);
          opened.add(it);
          return it;
        },
        x11: x11 = _X11(),
        touches: _Touches(),
        pause: (failures) {
          pauses.add(failures);
          return pause;
        },
        check: const Duration(milliseconds: 20),
      ),
    );
    _systemOf = () => system;
    _sessionOf = () => session;
  });

  void hint(bool on, {String path = _session}) =>
      bus(ofSystem: true).told['$_login PropertiesChanged']!(path, [
        '$_login.Session',
        {'LockedHint': on},
        const <Object?>[],
      ]);
  void saver(bool on, [String name = _free]) =>
      bus(ofSystem: false).told['$name ActiveChanged']!('/', [on]);
  void sleep(bool on) =>
      bus(ofSystem: true).told['$_login PrepareForSleep']!('/', [on]);

  test(
    'a lock is told once, though logind and the desktop both say it',
    () async {
      final heard = <PersonEvent>[];
      final listening = person.events.listen(heard.add);
      await pumpEventQueue();
      saver(true);
      hint(true);
      hint(true, path: '/another/session');
      await pumpEventQueue();
      expect(heard, [PersonEvent.locked]);
      hint(false);
      await pumpEventQueue();
      expect(heard, [PersonEvent.locked], reason: 'the desktop still says so');
      saver(false);
      hint(true, path: '/another/session');
      await pumpEventQueue();
      expect(heard, [PersonEvent.locked, PersonEvent.unlocked]);
      hint(true);
      hint(false);
      sleep(true);
      sleep(false);
      await pumpEventQueue();
      expect(heard.skip(2), [
        PersonEvent.locked,
        PersonEvent.unlocked,
        PersonEvent.sleeping,
        PersonEvent.woke,
      ]);
      await listening.cancel();
      expect(opened, hasLength(2));
      expect(opened.every((it) => it.closed), isTrue);
    },
  );

  test('one that is locked already is told, by either', () async {
    for (final (hinted, active) in [(true, false), (false, true)]) {
      system['$_login Get LockedHint'] = hinted;
      session['$_free GetActive'] = active;
      final heard = <PersonEvent>[];
      final listening = person.events.listen(heard.add);
      await pumpEventQueue();
      expect(heard, [PersonEvent.locked]);
      expect((await person.reach()).lock, isTrue);
      await listening.cancel();
    }
  });

  test(
    'a screen saver that ends with the screen locked locks no more',
    () async {
      final heard = <PersonEvent>[];
      final listening = person.events.listen(heard.add);
      await pumpEventQueue();
      saver(true);
      bus(ofSystem: false).gone[_free]!();
      await pumpEventQueue();
      expect(heard, [PersonEvent.locked, PersonEvent.unlocked]);
      await listening.cancel();
    },
  );

  test(
    'a bus that is not there is not connected to at each question',
    () async {
      noSystem = noSession = true;
      pause = const Duration(minutes: 1);
      final listening = person.events.listen((_) {});
      await pumpEventQueue();
      expect(tries, 2);
      for (var question = 0; question < 5; question++) {
        expect(
          await person.reach(),
          const PersonHereReach(idle: IdleReach.app, lock: false, sleep: false),
        );
        expect(await person.untouchedFor(), isNotNull);
      }
      expect(tries, 2);
      await listening.cancel();
    },
  );

  test('a question that outlives the listening leaves no connection', () async {
    for (var turns = 0; turns < 12; turns++) {
      final listening = person.events.listen((_) {});
      await pumpEventQueue();
      for (final bus in opened) {
        bus.slow = true;
      }
      final reach = person.reach();
      for (var turn = 0; turn < turns; turn++) {
        await Future<void>.delayed(Duration.zero);
      }
      await listening.cancel();
      expect((await reach).sleep, isTrue, reason: 'after $turns turns');
      await pumpEventQueue();
      expect(opened.where((it) => !it.closed), isEmpty, reason: '$turns turns');
    }
  });

  test('a bus that went is connected to again, and asked how it is', () async {
    final heard = <PersonEvent>[];
    final listening = person.events.listen(heard.add);
    await pumpEventQueue();
    hint(true);
    final gone = bus(ofSystem: true);
    noSystem = true;
    gone.broken = true;
    await _until(() => pauses.length > 3);
    expect(pauses.take(3), [1, 2, 3]);
    expect(gone.closed, isTrue);
    // What it said last holds, and nothing it would tell now is promised.
    expect(heard, [PersonEvent.locked]);
    expect((await person.reach()).sleep, isFalse);
    noSystem = false;
    await _until(() => heard.length == 2);
    expect(heard.last, PersonEvent.unlocked);
    expect((await person.reach()).sleep, isTrue);
    sleep(true);
    await pumpEventQueue();
    expect(heard.last, PersonEvent.sleeping);
    // The desktop's, too.
    bus(ofSystem: false).broken = true;
    await _until(() => !bus(ofSystem: false).broken);
    saver(true);
    await pumpEventQueue();
    expect(heard.last, PersonEvent.locked);
    await listening.cancel();
    final count = opened.length;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(opened, hasLength(count));
    expect(opened.every((it) => it.closed), isTrue);
  });

  test(
    'without logind the desktop is heard, and the other way round',
    () async {
      noSystem = true;
      final heard = <PersonEvent>[];
      var listening = person.events.listen(heard.add);
      await pumpEventQueue();
      saver(true);
      await pumpEventQueue();
      await listening.cancel();
      noSystem = false;
      noSession = true;
      listening = person.events.listen(heard.add);
      await pumpEventQueue();
      hint(true);
      await pumpEventQueue();
      await listening.cancel();
      expect(heard, [PersonEvent.locked, PersonEvent.locked]);
      // No session of logind's: a sleep is still told.
      system.remove('$_login Get Id');
      listening = person.events.listen(heard.add);
      await pumpEventQueue();
      sleep(true);
      await pumpEventQueue();
      expect(heard.last, PersonEvent.sleeping);
      await listening.cancel();
    },
  );

  test('GNOME\'s compositor says how long nobody touched it', () async {
    sessionOwners.addAll({_mutter, _gnome});
    session['$_mutter GetIdletime'] = 90000;
    expect(await person.untouchedFor(), const Duration(seconds: 90));
    expect(
      await person.reach(),
      const PersonHereReach(idle: IdleReach.computer, lock: true, sleep: true),
    );
    // One that is there and does not answer cannot tell: neither the X server nor the app's own touches stand in for it.
    session.remove('$_mutter GetIdletime');
    x11.untouchedFor = const Duration(seconds: 3);
    expect(await person.untouchedFor(), isNull);
    expect(opened.every((it) => it.closed), isTrue);
  });

  test('else the X server does, else the app\'s own windows', () async {
    x11.untouchedFor = const Duration(seconds: 40);
    expect(await person.untouchedFor(), const Duration(seconds: 40));
    expect((await person.reach()).idle, IdleReach.computer);
    x11.untouchedFor = null;
    sessionOwners.clear();
    systemOwners.clear();
    expect(await person.untouchedFor(), lessThan(const Duration(seconds: 5)));
    expect(
      await person.reach(),
      const PersonHereReach(idle: IdleReach.app, lock: false, sleep: false),
    );
  });

  test(
    'it asks over the connection it holds, or over a new one once that broke',
    () async {
      sessionOwners.add(_mutter);
      session['$_mutter GetIdletime'] = 1000;
      final listening = person.events.listen((_) {});
      await pumpEventQueue();
      expect(opened, hasLength(2));
      expect(await person.untouchedFor(), const Duration(seconds: 1));
      expect(opened, hasLength(2));
      bus(ofSystem: false).broken = true;
      expect(await person.untouchedFor(), const Duration(seconds: 1));
      await pumpEventQueue();
      // The one that broke is gone, and the listening has another.
      expect(opened.where((it) => !it.closed), hasLength(2));
      expect(bus(ofSystem: false).broken, isFalse);
      await listening.cancel();
      expect(opened.every((it) => it.closed), isTrue);
    },
  );
}

late Map<String, Object?> Function() _systemOf, _sessionOf;

Future<void> _until(bool Function() come) async {
  final since = Stopwatch()..start();
  while (!come()) {
    if (since.elapsed > const Duration(seconds: 10)) fail('It did not come.');
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}
