// The keys of Windows with a stand-in for what is asked of it, and once with Windows itself, for keys that no keyboard here has and that are let go
// at once: none is ever pressed.
@TestOn('windows')
library;

import 'dart:ffi';
import 'dart:isolate';

import 'package:caney/shell.dart';
import 'package:caney/src/anywhere_keys/anywhere_system.dart';
import 'package:caney/src/anywhere_keys/win32_anywhere_keys.dart';
import 'package:flutter_test/flutter_test.dart';

final _post = DynamicLibrary.open('user32.dll')
    .lookupFunction<
      Int32 Function(Uint32, Uint32, UintPtr, IntPtr),
      int Function(int, int, int, int)
    >('PostThreadMessageW');

final class _Host implements AnywhereHost {
  final told = <String>[];
  @override
  void pressed(String id, {String? token}) => told.add('$id $token');
  @override
  void changed(String id, AnywhereKey key) => told.add('$id $key');
}

AnywhereWish _wish(String id, String keys) =>
    (id: id, what: id, keys: ShortcutTable.parse(keys)!);

Future<void> _until(bool Function() held) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!held() && DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(held(), isTrue);
}

Win32KeyCalls _calls(SendPort said, int refused, [int error = 1409]) => (
  register: (number, modifiers, key) {
    said.send('had $number $modifiers $key');
    return key == refused ? error : 0;
  },
  unregister: (number) => said.send('free $number'),
);

// Nothing lets them go: the isolate ends, as with the engine of an app that is ended at once.
Future<void> _askAndEnd(SendPort said) async {
  final keys = Win32AnywhereKeys(calls: _calls(said, 0));
  await keys.set([_wish('a', 'Ctrl+Shift+K')], _Host());
}

Future<void> _elsewhere(SendPort said) => Isolate.run(() => _askAndEnd(said));

void main() {
  late _Host host;
  late List<String> said;
  late ReceivePort port;

  setUp(() {
    host = _Host();
    said = [];
    port = ReceivePort()..listen((message) => said.add(message as String));
  });
  tearDown(() => port.close());

  Win32AnywhereKeys system({int refused = 0, int error = 1409}) {
    final keys = Win32AnywhereKeys(
      calls: _calls(port.sendPort, refused, error),
    );
    addTearDown(keys.stop);
    return keys;
  }

  const on = AnywhereKey(AnywhereKeyState.on);

  test('keys as Windows names them', () {
    Win32Chord? chord(String keys) => win32Chord(ShortcutTable.parse(keys)!);
    expect(chord('Ctrl+Shift+K'), (modifiers: 6, key: 0x4B));
    expect(chord('Ctrl+Alt+Shift+F24'), (modifiers: 7, key: 0x87));
    expect(chord('Alt+Space'), (modifiers: 1, key: 0x20));
    expect(chord('F13'), (modifiers: 0, key: 0x7C));
    expect(chord('Ctrl+F12'), isNull);
    expect(chord('Cmd+Alt+K'), isNull);
    expect(chord('Ctrl+Shift+`'), isNotNull);
  });

  test('only what changed is asked for, and a press is heard once', () async {
    final keys = system(refused: 0x4D);
    final first = await keys.set([
      _wish('a', 'Ctrl+Shift+K'),
      _wish('b', 'Ctrl+Shift+M'),
      _wish('c', 'Ctrl+F12'),
    ], host);
    expect(first, {
      'a': on,
      'b': const AnywhereKey(AnywhereKeyState.taken),
      'c': const AnywhereKey(AnywhereKeyState.unusable),
    });
    expect(said, ['had 1 6 75', 'had 2 6 77']);
    said.clear();

    // WM_HOTKEY, of the first, of one that was refused, and of none.
    for (final number in [1, 2, 9]) {
      _post(keys.thread!, 0x312, number, 0);
    }
    await _until(() => host.told.isNotEmpty);
    expect(
      await keys.set([
        _wish('a', 'Ctrl+Shift+K'),
        _wish('b', 'Ctrl+Shift+L'),
      ], host),
      {'a': on, 'b': on},
    );
    expect(said, ['had 3 6 76']);
    expect(host.told, ['a null']);
    said.clear();

    await keys.set([_wish('b', 'Ctrl+Shift+L')], host);
    await _until(() => said.isNotEmpty);
    expect(said, ['free 1']);
    said.clear();
    await keys.stop();
    await _until(() => said.isNotEmpty);
    expect(said, ['free 3']);
    expect(keys.thread, isNull);
  });

  test('a refusal for another reason is no other program\'s', () async {
    // ERROR_REQUIRES_INTERACTIVE_WINDOWSTATION, as in a session of ssh; an error that Windows did not name.
    for (final error in [1459, -1]) {
      final keys = system(refused: 0x4D, error: error);
      expect(
        await keys.set([
          _wish('a', 'Ctrl+Shift+K'),
          _wish('b', 'Ctrl+Shift+M'),
        ], host),
        {'a': on, 'b': const AnywhereKey(AnywhereKeyState.notHere)},
      );
      await keys.stop();
    }
  });

  test('a thread that does not start has none', () async {
    // What cannot be sent to another isolate.
    final held = ReceivePort();
    addTearDown(held.close);
    final keys = Win32AnywhereKeys(
      calls: (register: (_, _, _) => held.hashCode, unregister: (_) {}),
    );
    expect(await keys.set([_wish('a', 'Ctrl+Shift+K')], host), {
      'a': const AnywhereKey(AnywhereKeyState.notHere),
    });
    expect(keys.thread, isNull);
    await keys.stop();
  });

  test('the thread ends with the isolate that asked for the keys', () async {
    await _elsewhere(port.sendPort);
    await _until(() => said.length == 2);
    expect(said, ['had 1 6 75', 'free 1']);
  });

  test('the thread is there only while there are keys', () async {
    final keys = system();
    expect(await keys.set(const [], host), isEmpty);
    expect(keys.thread, isNull);
    await keys.set([_wish('a', 'Ctrl+Shift+K')], host);
    expect(keys.thread, isNotNull);
    await keys.set(const [], host);
    expect(keys.thread, isNull);
    expect(await keys.set([_wish('a', 'Ctrl+Shift+K')], host), {'a': on});
  });

  test('Windows itself says who has them', () async {
    final one = Win32AnywhereKeys(), other = Win32AnywhereKeys();
    addTearDown(one.stop);
    addTearDown(other.stop);
    final wish = [_wish('a', 'Ctrl+Alt+Shift+F24')];
    expect(await one.set(wish, host), {'a': on});
    expect(await other.set(wish, host), {
      'a': const AnywhereKey(AnywhereKeyState.taken),
    });
    await one.stop();
    expect(await other.set(wish, host), {'a': on});
  });
}
