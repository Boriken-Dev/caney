// AnywhereKeys over the stand-in for the system's keys.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:caney/src/anywhere_keys/anywhere_keys.dart'
    show anywhereSystemForTesting;
import 'package:caney/src/anywhere_keys/anywhere_system.dart';
import 'package:caney/src/windows/app_life.dart';
import 'package:caney/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

const _specs = [
  ShortcutSpec(id: 'palette', what: 'Open the palette', keys: 'Mod+K'),
  ShortcutSpec.anywhere(id: 'note', what: 'Take a note', keys: 'Ctrl+Alt+N'),
  ShortcutSpec.anywhere(id: 'find', what: 'Find'),
];

ShortcutTable _table([Map<String, String> overrides = const {}]) =>
    ShortcutTable(_specs, overrides: overrides);

/// A system that answers when it is told to.
final class _Slow implements AnywhereSystem {
  final asked = <List<String>>[];
  final answers = <Completer<Map<String, AnywhereKey>>>[];
  bool stopped = false;

  @override
  Future<Map<String, AnywhereKey>> set(
    List<AnywhereWish> wishes,
    AnywhereHost host,
  ) {
    asked.add([
      for (final wish in wishes) '${wish.id} ${wish.keys.debugDescribeKeys()}',
    ]);
    answers.add(Completer());
    return answers.last.future;
  }

  @override
  Future<void> stop() async => stopped = true;
}

void main() {
  late TestAnywhereKeys system;
  late List<String> ran;
  setUp(() {
    system = TestAnywhereKeys();
    ran = [];
  });
  tearDown(() {
    system.dispose();
    appLife.stage.value = LifeStage.on;
  });

  Map<String, void Function()> actions() => {
    for (final id in ['palette', 'note', 'find']) id: () => ran.add(id),
  };

  const on = AnywhereKey(AnywhereKeyState.on);
  const taken = AnywhereKey(AnywhereKeyState.taken);

  testWidgets('only shortcuts made for it that have keys are asked for', (
    tester,
  ) async {
    await AnywhereKeys.follow(_table(), actions());
    expect(system.asked, ['note']);
    expect(AnywhereKeys.states.value, {'note': on});
    system
      ..press('Ctrl+Alt+N')
      ..press('Ctrl+K');
    expect(ran, ['note']);

    await AnywhereKeys.follow(
      _table({'find': 'Ctrl+Alt+F', 'note': 'Ctrl+Alt+M'}),
      actions(),
    );
    expect(system.asked, ['note', 'find']);
    system
      ..press('Ctrl+Alt+N')
      ..press('Ctrl+Alt+F');
    expect(ran, ['note', 'find']);

    await AnywhereKeys.clear();
    expect(system.asked, isEmpty);
    expect(AnywhereKeys.states.value, isEmpty);
  });

  testWidgets('one with no action is not asked for', (tester) async {
    await AnywhereKeys.follow(_table(), const {});
    expect(AnywhereKeys.states.value, isEmpty);
    expect(() => system.press('Ctrl+Alt+N'), returnsNormally);
  });

  testWidgets('new actions are heard without asking again', (tester) async {
    await AnywhereKeys.follow(_table(), {'note': () => ran.add('old')});
    await AnywhereKeys.follow(_table(), {'note': () => ran.add('new')});
    system.press('Ctrl+Alt+N');
    expect(ran, ['new']);
  });

  testWidgets('keys another program has are asked for again', (tester) async {
    system.answers['Ctrl+Alt+N'] = taken;
    await AnywhereKeys.follow(_table(), actions());
    expect(AnywhereKeys.states.value, {'note': taken});
    system.press('Ctrl+Alt+N');
    expect(ran, isEmpty);
    system.answers.clear();
    await tester.pump(const Duration(seconds: 29));
    expect(AnywhereKeys.states.value, {'note': taken});
    await tester.pump(const Duration(seconds: 1));
    expect(AnywhereKeys.states.value, {'note': on});
  });

  testWidgets('where there are none they are asked for once', (tester) async {
    system.answers['Ctrl+Alt+N'] = const AnywhereKey(AnywhereKeyState.notHere);
    await AnywhereKeys.follow(_table(), actions());
    system.answers.clear();
    await tester.pump(const Duration(minutes: 5));
    expect(AnywhereKeys.states.value, {
      'note': const AnywhereKey(AnywhereKeyState.notHere),
    });
  });

  testWidgets('keys that others need are not asked for', (tester) async {
    await AnywhereKeys.follow(_table({'find': 'Ctrl+C'}), actions());
    expect(system.asked, ['note']);
    expect(
      AnywhereKeys.states.value['find'],
      const AnywhereKey(AnywhereKeyState.unusable),
    );
  });

  testWidgets('what the system says later is told', (tester) async {
    system.answers['Ctrl+Alt+N'] = const AnywhereKey(AnywhereKeyState.waiting);
    await AnywhereKeys.follow(_table(), actions());
    const chosen = AnywhereKey(AnywhereKeyState.on, chosen: 'Meta+N');
    system.change('note', chosen);
    expect(AnywhereKeys.states.value, {'note': chosen});
    system.change('gone', chosen);
    expect(AnywhereKeys.states.value, {'note': chosen});
  });

  testWidgets('a press gives its token, and none is heard as the app ends', (
    tester,
  ) async {
    await AnywhereKeys.follow(_table(), actions());
    system.press('Ctrl+Alt+N', token: 'abc');
    expect(appLife.takeToken(), 'abc');
    appLife.stage.value = LifeStage.ending;
    system.press('Ctrl+Alt+N');
    expect(ran, ['note']);
  });

  testWidgets('an action that throws is reported', (tester) async {
    await AnywhereKeys.follow(_table(), {'note': () => throw 'bad'});
    system.press('Ctrl+Alt+N');
    expect(tester.takeException(), 'bad');
  });

  testWidgets('the end of the app lets them go', (tester) async {
    await AnywhereKeys.follow(_table(), actions());
    await appLife.leave();
    expect(system.asked, isEmpty);
  });

  testWidgets('of calls that wait the last alone is asked for', (tester) async {
    final slow = _Slow();
    anywhereSystemForTesting = slow;
    unawaited(AnywhereKeys.follow(_table(), actions()));
    await tester.pump();
    unawaited(AnywhereKeys.follow(_table({'note': 'Ctrl+Alt+A'}), actions()));
    final last = AnywhereKeys.follow(_table({'note': 'Ctrl+Alt+B'}), actions());
    await tester.pump();
    expect(slow.asked, hasLength(1));
    slow.answers.single.complete({'note': taken});
    await tester.pump();
    expect(slow.asked, hasLength(2));
    expect(slow.asked.last.single, startsWith('note'));
    expect(slow.asked.last.single, endsWith('Key B'));
    expect(AnywhereKeys.states.value, isEmpty, reason: 'of keys not wanted');
    slow.answers.last.complete({'note': on});
    await last;
    expect(AnywhereKeys.states.value, {'note': on});
    await AnywhereKeys.clear();
    expect(slow.stopped, isTrue);
  });

  testWidgets('without a stand-in there are none', (tester) async {
    anywhereSystemForTesting = null;
    await AnywhereKeys.follow(_table(), actions());
    expect(AnywhereKeys.states.value, {
      'note': const AnywhereKey(AnywhereKeyState.notHere),
    });
  });

  test('what may be taken from every program', () {
    bool may(String keys) => canBeAnywhere(ShortcutTable.parse(keys)!);
    for (final keys in [
      'Ctrl+Alt+K',
      'Ctrl+Shift+K',
      'Alt+Space',
      'Ctrl+`',
      'Ctrl+F5',
      'F13',
      'Shift+F24',
      'Cmd+Alt+Left',
    ]) {
      expect(may(keys), isTrue, reason: keys);
    }
    for (final keys in [
      'K',
      'Shift+K',
      'Ctrl+C',
      'Alt+F4',
      'F5',
      'Shift+F10',
      'Shift+Space',
      'Ctrl+Left',
      'Alt+Tab',
      'Ctrl+Shift+Esc',
      'Ctrl+Alt+Delete',
    ]) {
      expect(may(keys), isFalse, reason: keys);
    }
    expect(may('Alt+Shift+K'), isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final (keys, held) in const [
      // Option types with these.
      ('Alt+Shift+K', false),
      ('Alt+Shift+7', false),
      ('Alt+`', false),
      ('Alt+Shift+Left', false),
      ('Alt+Space', true),
      ('Alt+Cmd+K', true),
      ('Ctrl+Alt+K', true),
      ('Cmd+Shift+K', true),
      ('Alt+F5', true),
    ]) {
      expect(may(keys), held, reason: 'macOS: $keys');
    }
  });
}
