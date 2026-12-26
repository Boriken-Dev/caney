// macOS: what comes over the plug-in's channel, played by the test. The plug-in itself needs a Mac.
import 'package:caney/person_here.dart';
import 'package:caney/src/presence/macos_person.dart';
import 'package:caney/src/presence/system_person.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('caney/presence');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late Object? idle;
  late List<String> now;
  late SystemPersonHere person;

  setUp(() {
    calls = [];
    idle = 12.5;
    now = [];
    person = SystemPersonHere(MacPerson());
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'idle' => idle,
        'listen' => now,
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });

  Future<void> told(String event, [int? round]) =>
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall('told', {
            'round':
                round ??
                calls.lastWhere((it) => it.method == 'listen').arguments,
            'event': event,
          }),
        ),
        (_) {},
      );

  test('the seconds since the last input, or cannot tell', () async {
    expect(await person.untouchedFor(), const Duration(milliseconds: 12500));
    idle = -1.0;
    expect(await person.untouchedFor(), isNull);
    idle = null;
    expect(await person.untouchedFor(), isNull);
    expect(
      await person.reach(),
      const PersonHereReach(idle: IdleReach.computer, lock: true, sleep: true),
    );
  });

  test('each change is told once, and nothing after it is stopped', () async {
    final heard = <PersonEvent>[];
    final listening = person.events.listen(heard.add);
    await pumpEventQueue();
    for (final event in [
      'locked',
      'locked',
      'sleeping',
      'woke',
      'woke',
      'unlocked',
      'something new',
    ]) {
      await told(event);
    }
    // What an earlier start of the app left in the channel.
    await told('sleeping', 1);
    await pumpEventQueue();
    expect(heard, [
      PersonEvent.locked,
      PersonEvent.sleeping,
      PersonEvent.woke,
      PersonEvent.unlocked,
    ]);
    await listening.cancel();
    expect(calls.last.method, 'stop');
    expect(calls.last.arguments, calls.first.arguments);
    await told('locked');
    expect(heard, hasLength(4));
  });

  test('another person at this Mac is a person who left', () async {
    final heard = <PersonEvent>[];
    final listening = person.events.listen(heard.add);
    await pumpEventQueue();
    await told('left');
    await told('locked');
    // Their own session is in front again, and locked still.
    await told('returned');
    await pumpEventQueue();
    expect(heard, [PersonEvent.locked]);
    await told('unlocked');
    await told('left');
    await told('returned');
    await pumpEventQueue();
    expect(heard.skip(1), [
      PersonEvent.unlocked,
      PersonEvent.locked,
      PersonEvent.unlocked,
    ]);
    await listening.cancel();
  });

  test('a screen that is locked already is told, and a session that is not in front', () async {
    for (now in [
      ['locked'],
      ['left'],
      ['locked', 'left'],
    ]) {
      final heard = <PersonEvent>[];
      final listening = person.events.listen(heard.add);
      await pumpEventQueue();
      expect(heard, [PersonEvent.locked], reason: '$now');
      // The person's own session comes to the front, locked or not.
      await told('returned');
      await pumpEventQueue();
      expect(heard, hasLength(now.contains('locked') ? 1 : 2), reason: '$now');
      await listening.cancel();
    }
  });

  test('an app built without the plug-in cannot tell', () async {
    messenger.setMockMethodCallHandler(channel, null);
    expect(await person.reach(), PersonHereReach.nothing);
    expect(await person.untouchedFor(), isNull);
    await person.events.listen((_) {}).cancel();
  });
}
