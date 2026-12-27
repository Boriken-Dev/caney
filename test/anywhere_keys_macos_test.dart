// The keys of macOS over a stand-in for caney's plug-in: runs anywhere.
import 'package:caney/shell.dart';
import 'package:caney/src/anywhere_keys/anywhere_system.dart';
import 'package:caney/src/anywhere_keys/macos_anywhere_keys.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Host implements AnywhereHost {
  final told = <String>[];
  @override
  void pressed(String id, {String? token}) => told.add('$id $token');
  @override
  void changed(String id, AnywhereKey key) => told.add('$id ${key.state.name}');
}

void main() {
  const channel = MethodChannel('caney/keys');
  final wishes = [
    (id: 'a', what: 'A', keys: ShortcutTable.parse('Cmd+Alt+K')!),
    (id: 'b', what: 'B', keys: ShortcutTable.parse('Ctrl+Space')!),
    (id: 'c', what: 'C', keys: ShortcutTable.parse('F13')!),
  ];

  testWidgets('keys go to the plug-in and presses come from it', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return {'a': 'on', 'b': 'taken'};
      });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final host = _Host();
    final keys = MacAnywhereKeys();
    expect(await keys.set(wishes, host), {
      'a': const AnywhereKey(AnywhereKeyState.on),
      'b': const AnywhereKey(AnywhereKeyState.taken),
      'c': const AnywhereKey(AnywhereKeyState.unusable),
    });
    expect((calls.single.arguments as List<Object?>).take(2), [
      {
        'id': 'a',
        'key': 'K',
        'control': false,
        'option': true,
        'shift': false,
        'command': true,
      },
      {
        'id': 'b',
        'key': 'Space',
        'control': true,
        'option': false,
        'shift': false,
        'command': false,
      },
    ]);
    Future<void> say(String method, Object? what) =>
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, what)),
          (_) {},
        );
    await say('pressed', 'a');
    await say('changed', {'id': 'b', 'said': 'on'});
    expect(host.told, ['a null', 'b on']);
    await keys.stop();
    expect(calls.last.arguments, isEmpty);
  });

  testWidgets('an app built without the plug-in has none', (tester) async {
    // The engine of the test answers, which is no fake time.
    await tester.runAsync(() async {
      final keys = MacAnywhereKeys();
      expect(await keys.set(wishes, _Host()), isEmpty);
      await keys.stop();
    });
  });
}
