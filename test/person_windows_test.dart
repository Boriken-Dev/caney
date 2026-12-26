// Windows: the count of the last input, what the messages come to, and the hidden window that hears them. No key, lock or sleep is made:
// the messages are posted and sent to that window alone.
import 'dart:ffi';
import 'dart:io';

import 'package:caney/person_here.dart';
import 'package:caney/src/presence/system_person.dart';
import 'package:caney/src/presence/win32_person.dart';
import 'package:caney/src/presence/win32_session_thread.dart';
import 'package:caney/src/windows/session_lock.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _SendN = IntPtr Function(IntPtr, Uint32, UintPtr, IntPtr);
typedef _SendD = int Function(int, int, int, int);

const _session = 0x02B1, _power = 0x0218;

void main() {
  test('the count starts again after 49.7 days', () {
    expect(ticksSince(1000, 4000), const Duration(seconds: 3));
    expect(ticksSince(0xFFFFFFFF - 999, 2000), const Duration(seconds: 3));
    expect(ticksSince(0, 0x7FFFFFFF).inDays, 24);
    expect(ticksSince(0, 0xFFFF0000).inDays, 49);
    // An input that came between the two readings.
    expect(ticksSince(4016, 4000), Duration.zero);
    expect(ticksSince(5, 0xFFFFFFFF), const Duration(milliseconds: 0));
  });

  test('a session is locked while it is, or while a remote one is left', () {
    final changes = SessionChanges();
    PersonEvent? after(int reason) => changes.session(reason);
    expect(after(5), isNull);
    expect(after(7), PersonEvent.locked);
    expect(after(8), PersonEvent.unlocked);
    // Left without a lock of Windows'.
    expect(after(4), PersonEvent.locked);
    expect(after(3), PersonEvent.unlocked);
    // And with one: coming back unlocks nothing.
    expect(after(4), PersonEvent.locked);
    expect(after(7), PersonEvent.locked);
    expect(after(3), PersonEvent.locked);
    expect(after(8), PersonEvent.unlocked);
  });

  test('what the power says', () {
    expect(SessionChanges.power(4), PersonEvent.sleeping);
    for (final resumed in [6, 7, 0x12]) {
      expect(SessionChanges.power(resumed), PersonEvent.woke);
    }
    // PBT_APMPOWERSTATUSCHANGE: the plug.
    expect(SessionChanges.power(0xA), isNull);
  });

  group('on this computer', () {
    late final user32 = DynamicLibrary.open('user32.dll');
    late final post = user32.lookupFunction<_SendN, _SendD>('PostMessageW');
    late final send = user32.lookupFunction<_SendN, _SendD>('SendMessageW');
    late final isWindow = user32
        .lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsWindow');

    test(
      'the time since the last input grows, or somebody touched it',
      () async {
        final person = SystemPersonHere(Win32Person());
        final first = (await person.untouchedFor())!;
        final since = Stopwatch()..start();
        await Future<void>.delayed(const Duration(milliseconds: 400));
        final then = (await person.untouchedFor())!;
        // ignore: avoid_print
        print('since the last input: $first, then $then');
        expect(then, lessThan(const Duration(days: 50)));
        expect(
          then >= first + const Duration(milliseconds: 350) ||
              then <= since.elapsed + const Duration(milliseconds: 50),
          isTrue,
        );
        expect((await person.reach()).idle, IdleReach.computer);
      },
    );

    test('each change is told once by the hidden window, posted or sent, and none is left', () async {
      final system = Win32Person();
      final person = SystemPersonHere(system);
      final heard = <PersonEvent>[];
      final listening = person.events.listen(heard.add);
      final window = await _until(() => system.window);
      Future<void> after(int count) async {
        await _until(() => heard.length >= count ? true : null);
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }

      expect(isWindow(window), isNot(0));
      post(window, _session, 7, 0);
      send(window, _session, 7, 0);
      await after(1);
      send(window, _power, 4, 0);
      post(window, _power, 4, 0);
      await after(2);
      post(window, _power, 0x12, 0);
      post(window, _power, 7, 0);
      await after(3);
      send(window, _session, 8, 0);
      post(window, _session, 8, 0);
      await after(4);
      expect(heard, [
        PersonEvent.locked,
        PersonEvent.sleeping,
        PersonEvent.woke,
        PersonEvent.unlocked,
      ]);
      await listening.cancel();
      expect(isWindow(window), 0);
      expect(system.window, isNull);
    });

    test('what Windows refuses is asked for again, and not promised', () async {
      // This computer's own, as it is when the test runs.
      final now = WindowsSessionLock().locked;
      final heard = <PersonEvent>[];
      final thread = (await startSessionThread(
        heard.add,
        calls: (session: _refusedTwice, power: _refusedOnce, pause: _soon),
      ))!;
      expect([thread.lock, thread.sleep], [false, false]);
      await _until(() => thread.lock && thread.sleep ? true : null);
      expect(heard, [if (now) PersonEvent.locked]);
      post(thread.window, _session, now ? 8 : 7, 0);
      await _until(() => heard.length > (now ? 1 : 0) ? true : null);
      expect(heard.last, now ? PersonEvent.unlocked : PersonEvent.locked);
      await thread.end();
      expect(isWindow(thread.window), 0);
    });

    test('a window that is not given is tried again', () async {
      var starts = 0;
      final pauses = <int>[];
      final system = Win32Person(
        start: (tell) async => ++starts < 4 ? null : startSessionThread(tell),
        pause: (failures) {
          pauses.add(failures);
          return const Duration(milliseconds: 5);
        },
      );
      final person = SystemPersonHere(system);
      expect((await person.reach()).lock, isTrue);
      final listening = person.events.listen((_) {});
      await pumpEventQueue();
      final reach = await person.reach();
      expect([reach.lock, reach.sleep], [false, false]);
      final window = await _until(() => system.window);
      expect(pauses, [1, 2, 3]);
      expect((await person.reach()).lock, isTrue);
      await listening.cancel();
      expect(isWindow(window), 0);
      starts = 0;
      await person.events.listen((_) {}).cancel();
      final count = starts;
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(starts, count);
    });

    test('twenty times started and stopped leaves no window', () async {
      final windows = <int>[];
      for (var round = 0; round < 20; round++) {
        final thread = (await startSessionThread((_) {}))!;
        windows.add(thread.window);
        await thread.end();
        await thread.end();
      }
      expect(windows.where((it) => isWindow(it) != 0), isEmpty);
    });
  }, skip: Platform.isWindows ? false : 'Windows alone');
}

// In the thread, whose own copy of these counts.
int _asked = 0, _askedPower = 0;
bool _refusedTwice(int window) => ++_asked > 2 && hearSession(window);
int _refusedOnce(int window) => ++_askedPower > 1 ? hearPower(window) : 0;
Duration _soon(int failures) => Duration(milliseconds: 200 * failures);

Future<T> _until<T extends Object>(T? Function() look) async {
  final since = Stopwatch()..start();
  while (true) {
    final seen = look();
    if (seen != null) return seen;
    if (since.elapsed > const Duration(seconds: 10)) fail('It did not come.');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}
