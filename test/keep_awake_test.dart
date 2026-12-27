// KeepAwake off the web: the rule of the holds over a stand-in for the system, what each system is asked over stand-ins for its
// calls, and on Windows the real calls, checked by what Windows itself says is asked of it. A browser's half is in
// keep_awake_web_test.dart.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:caney/playback.dart';
import 'package:caney/src/playback/keep_awake_system.dart';
import 'package:caney/src/playback/linux_awake.dart';
import 'package:caney/src/playback/macos_awake.dart';
import 'package:caney/src/playback/win32_awake.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

final class _System implements AwakeSystem {
  @override
  bool available = true;

  final asked = <String>[];
  final tells = <ValueChanged<bool>>[];
  var released = 0;

  @override
  AwakeGrip grip(String why, ValueChanged<bool> tell) {
    asked.add(why);
    tells.add(tell);
    return _Grip(this);
  }
}

final class _Grip implements AwakeGrip {
  _Grip(this.system);

  final _System system;

  @override
  void release() => system.released++;
}

final class _Power implements PowerCalls {
  final log = <String>[];
  var refuseCreate = false;
  int? refuseSet;
  var _next = 0;

  @override
  int create(String why) {
    log.add('create $why');
    return refuseCreate ? 0 : ++_next;
  }

  @override
  bool set(int request, int type) {
    log.add('set $request $type');
    return type != refuseSet;
  }

  @override
  void clear(int request, int type) => log.add('clear $request $type');

  @override
  void close(int request) => log.add('close $request');
}

final class _Saver implements ScreenSaverBus {
  final log = <String>[];
  final answers = <Completer<int>>[];

  @override
  Future<int> inhibit(String application, String why) {
    log.add('inhibit $why');
    final answer = Completer<int>();
    answers.add(answer);
    return answer.future;
  }

  @override
  Future<void> unInhibit(int cookie) async => log.add('uninhibit $cookie');

  final leaves = StreamController<void>.broadcast();

  @override
  Stream<void> get gone => leaves.stream;

  @override
  Future<void> close() async => log.add('close');
}

/// `org.freedesktop.ScreenSaver` on a bus of the test's own.
final class _SaverService extends DBusObject {
  _SaverService() : super(DBusObjectPath('/org/freedesktop/ScreenSaver'));

  static const name = 'org.freedesktop.ScreenSaver';

  final log = <String>[];
  var delay = Duration.zero;
  var _next = 0;

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (call.name == 'Inhibit') {
      await Future<void>.delayed(delay);
      final cookie = ++_next;
      log.add('inhibit ${call.values[1].asString()} $cookie');
      return DBusMethodSuccessResponse([DBusUint32(cookie)]);
    }
    log.add('uninhibit ${call.values.single.asUint32()}');
    return DBusMethodSuccessResponse();
  }
}

/// A port of this computer's loopback that nothing listens on.
Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

String _busAt(int port) => 'tcp:host=127.0.0.1,port=$port';

/// Waits for [done], for five seconds at most.
Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 250 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

final class _Assertions implements AssertionCalls {
  final log = <String>[];
  var refuse = false;

  @override
  int? create(String why) {
    log.add('create $why');
    return refuse ? null : 7;
  }

  @override
  void release(int assertion) => log.add('release $assertion');
}

Future<void> _turn() => Future<void>.delayed(Duration.zero);

void main() {
  tearDown(() => debugAwakeSystem = null);

  group('a hold', () {
    late _System system;
    setUp(() => debugAwakeSystem = system = _System());

    test('asks the system with its reason, and says what the system says', () {
      final hold = KeepAwake.hold(why: 'A film plays');
      expect(system.asked, ['A film plays']);
      expect(hold.active.value, isFalse);
      system.tells.single(true);
      expect(hold.active.value, isTrue);
      system.tells.single(false);
      expect(hold.active.value, isFalse);
    });

    test('is released once, and says no more', () {
      final hold = KeepAwake.hold(why: 'A film plays');
      system.tells.single(true);
      hold.release();
      hold.release();
      expect(system.released, 1);
      expect(hold.active.value, isFalse);
      // An answer that was on its way.
      system.tells.single(true);
      expect(hold.active.value, isFalse);
    });

    test('of several is released on its own', () {
      final first = KeepAwake.hold(why: 'one');
      final second = KeepAwake.hold(why: 'two');
      system.tells[0](true);
      system.tells[1](true);
      first.release();
      expect((first.active.value, second.active.value), (false, true));
      expect(system.released, 1);
    });

    test('with no reason is the caller\'s mistake, and asks nothing', () {
      expect(() => KeepAwake.hold(why: ''), throwsArgumentError);
      expect(system.asked, isEmpty);
      system.available = false;
      expect(() => KeepAwake.hold(why: ''), throwsArgumentError);
    });

    test('where there is no way asks nothing and is never active', () {
      system.available = false;
      expect(KeepAwake.available, isFalse);
      final hold = KeepAwake.hold(why: 'A film plays');
      expect(system.asked, isEmpty);
      expect(hold.active.value, isFalse);
      hold.release();
      expect(system.released, 0);
    });
  });

  group('Windows', () {
    late _Power power;
    setUp(() {
      power = _Power();
      debugAwakeSystem = Win32Awake(power);
    });

    test('a request with the reason, for the display and the system', () {
      final hold = KeepAwake.hold(why: 'A film plays');
      expect(power.log, ['create A film plays', 'set 1 0', 'set 1 1']);
      expect(hold.active.value, isTrue);
      power.log.clear();
      hold.release();
      hold.release();
      expect(power.log, ['clear 1 0', 'clear 1 1', 'close 1']);
      expect(hold.active.value, isFalse);
    });

    test('a reason too long for Windows is cut, between characters', () {
      KeepAwake.hold(why: 'a' * 40000).release();
      expect(power.log.first, 'create ${'a' * 32766}');
      power.log.clear();
      // The pair of the last character stands across the limit.
      KeepAwake.hold(why: '${'a' * 32765}\u{1F600}').release();
      expect(power.log.first, 'create ${'a' * 32765}');
    });

    test('each hold has a request of its own', () {
      final first = KeepAwake.hold(why: 'one');
      KeepAwake.hold(why: 'two');
      power.log.clear();
      first.release();
      expect(power.log, ['clear 1 0', 'clear 1 1', 'close 1']);
    });

    test('a refused request leaves nothing behind and is not active', () {
      power.refuseCreate = true;
      final hold = KeepAwake.hold(why: 'one');
      expect(hold.active.value, isFalse);
      hold.release();
      expect(power.log, ['create one']);
    });

    test('one half refused is undone', () {
      power.refuseSet = 1;
      final hold = KeepAwake.hold(why: 'one');
      expect(hold.active.value, isFalse);
      expect(power.log, [
        'create one',
        'set 1 0',
        'set 1 1',
        'clear 1 0',
        'close 1',
      ]);
      hold.release();
      expect(power.log, hasLength(5));
    });
  });

  group('Linux', () {
    late _Saver saver;
    var opened = 0;
    setUp(() {
      saver = _Saver();
      opened = 0;
      debugAwakeSystem = LinuxAwake(() async {
        opened++;
        return saver;
      });
    });

    test('inhibits with the reason, and is active once answered', () async {
      final hold = KeepAwake.hold(why: 'A film plays');
      await _turn();
      expect(saver.log, ['inhibit A film plays']);
      expect(hold.active.value, isFalse);
      saver.answers.single.complete(42);
      await _turn();
      expect(hold.active.value, isTrue);
      hold.release();
      await _turn();
      expect(saver.log, ['inhibit A film plays', 'uninhibit 42', 'close']);
    });

    test('several holds use one connection, closed with the last', () async {
      final first = KeepAwake.hold(why: 'one');
      final second = KeepAwake.hold(why: 'two');
      await _turn();
      saver.answers[0].complete(1);
      saver.answers[1].complete(2);
      await _turn();
      expect(opened, 1);
      first.release();
      await _turn();
      expect(saver.log.last, 'uninhibit 1');
      expect(second.active.value, isTrue);
      second.release();
      await _turn();
      expect(saver.log.sublist(3), ['uninhibit 2', 'close']);
    });

    test('released before the answer, it holds nothing afterwards', () async {
      final hold = KeepAwake.hold(why: 'one');
      var was = false;
      hold.active.addListener(() => was = was || hold.active.value);
      await _turn();
      hold.release();
      saver.answers.single.complete(3);
      await _turn();
      expect(saver.log, ['inhibit one', 'uninhibit 3', 'close']);
      expect(was, isFalse);
    });

    test('a refusal is not active, and no error', () async {
      final hold = KeepAwake.hold(why: 'one');
      await _turn();
      saver.answers.single.completeError(Exception('no such service'));
      await _turn();
      expect(hold.active.value, isFalse);
      hold.release();
      await _turn();
      expect(saver.log, ['inhibit one', 'close']);
    });

    test('a bus that cannot be reached is not active, and no error', () async {
      debugAwakeSystem = LinuxAwake(() async => throw Exception('no bus'));
      final hold = KeepAwake.hold(why: 'one');
      await _turn();
      expect(hold.active.value, isFalse);
      hold.release();
      await _turn();
    });

    test('a cookie that comes too late is given back', () async {
      debugAwakeSystem = LinuxAwake(() async => saver)
        ..patience = const Duration(milliseconds: 50);
      // The hold keeps the connection, whose end would give the cookie back too.
      final hold = KeepAwake.hold(why: 'one');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      saver.answers.single.complete(9);
      await _turn();
      expect(saver.log, ['inhibit one', 'uninhibit 9']);
      expect(hold.active.value, isFalse);
      hold.release();
      await _turn();
      expect(saver.log, ['inhibit one', 'uninhibit 9', 'close']);
    });

    test(
      'the service gone, no hold is active and no cookie goes back',
      () async {
        final first = KeepAwake.hold(why: 'one');
        final second = KeepAwake.hold(why: 'two');
        await _turn();
        saver.answers[0].complete(1);
        await _turn();
        expect(first.active.value, isTrue);
        saver.leaves.add(null);
        await _turn();
        expect(first.active.value, isFalse);
        // The answer of a service that is gone, on its way.
        saver.answers[1].complete(2);
        await _turn();
        expect(second.active.value, isFalse);
        first.release();
        second.release();
        await _turn();
        expect(saver.log, ['inhibit one', 'inhibit two', 'close']);
      },
    );

    test('the session bus is found as for notices', () {
      bool there(Map<String, String> environment, {bool socket = true}) =>
          LinuxAwake(null, environment, (_) => socket).available;
      expect(there({'DBUS_SESSION_BUS_ADDRESS': 'unix:path=/a'}), isTrue);
      expect(there({'XDG_RUNTIME_DIR': '/run/a'}), isTrue);
      expect(there({'XDG_RUNTIME_DIR': '/run/a'}, socket: false), isFalse);
      expect(
        there({'DBUS_SESSION_BUS_ADDRESS': '', 'XDG_RUNTIME_DIR': '/run/a'}),
        isTrue,
      );
      expect(there({}), isFalse);
    });
  });

  // The real connection, to this computer's loopback.
  group('Linux over a connection', () {
    late int port;
    setUp(() async {
      port = await _freePort();
      debugAwakeSystem = LinuxAwake(
        () => openScreenSaverBus(
          _busAt(port),
          patience: const Duration(milliseconds: 500),
        ),
      );
    });

    test('a hold after one that found no bus connects again', () async {
      final first = KeepAwake.hold(why: 'one');
      addTearDown(first.release);
      // Long enough for the refused connection to be heard of.
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(first.active.value, isFalse);
      var connections = 0;
      final server = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        port,
      );
      addTearDown(server.close);
      server.listen((socket) {
        connections++;
        socket.destroy();
      });
      final second = KeepAwake.hold(why: 'two');
      addTearDown(second.release);
      await _until(() => connections > 0);
      expect(connections, 1);
    });
  });

  group(
    'Linux over a bus of the test\'s own',
    () {
      late int port;
      late _SaverService service;
      late DBusClient owner;
      setUp(() async {
        port = await _freePort();
        final server = DBusServer();
        addTearDown(server.close);
        await server.listenAddress(DBusAddress(_busAt(port)));
        owner = DBusClient(DBusAddress(_busAt(port)));
        addTearDown(owner.close);
        await owner.registerObject(service = _SaverService());
        await owner.requestName(_SaverService.name);
        debugAwakeSystem = LinuxAwake(() => openScreenSaverBus(_busAt(port)))
          ..patience = const Duration(milliseconds: 500);
      });

      test('a hold is inhibited and given back', () async {
        final hold = KeepAwake.hold(why: 'one');
        addTearDown(hold.release);
        await _until(() => hold.active.value);
        expect(service.log, ['inhibit one 1']);
        hold.release();
        await _until(() => service.log.length > 1);
        expect(service.log.last, 'uninhibit 1');
      });

      test('a cookie that comes too late is given back', () async {
        service.delay = const Duration(seconds: 1);
        // The hold keeps the connection, whose end would give the cookie back too.
        final hold = KeepAwake.hold(why: 'one');
        addTearDown(hold.release);
        await _until(() => service.log.length > 1);
        expect(service.log, ['inhibit one 1', 'uninhibit 1']);
        expect(hold.active.value, isFalse);
      });

      test('a screen saver that leaves the bus ends the hold', () async {
        final hold = KeepAwake.hold(why: 'one');
        addTearDown(hold.release);
        await _until(() => hold.active.value);
        expect(hold.active.value, isTrue);
        await owner.releaseName(_SaverService.name);
        await _until(() => !hold.active.value);
        expect(hold.active.value, isFalse);
      });
    },
    // `DBusServer` reads its sockets with a call that Windows does not have.
    skip: Platform.isWindows,
  );

  group('macOS', () {
    late _Assertions assertions;
    setUp(() => debugAwakeSystem = MacAwake(assertions = _Assertions()));

    test('an assertion with the reason, released once', () {
      final hold = KeepAwake.hold(why: 'A film plays');
      expect(hold.active.value, isTrue);
      hold.release();
      hold.release();
      expect(assertions.log, ['create A film plays', 'release 7']);
    });

    test('a reason too long for a name is cut, between characters', () {
      KeepAwake.hold(why: 'a' * 200).release();
      expect(assertions.log.first, 'create ${'a' * 128}');
      assertions.log.clear();
      KeepAwake.hold(why: '${'a' * 127}\u{1F600}').release();
      expect(assertions.log.first, 'create ${'a' * 127}');
    });

    test('a refusal is not active and releases nothing', () {
      assertions.refuse = true;
      final hold = KeepAwake.hold(why: 'one');
      expect(hold.active.value, isFalse);
      hold.release();
      expect(assertions.log, ['create one']);
    });
  });

  group('the real calls of Windows', () {
    test('Windows is asked to keep the display and the system on', () async {
      expect(KeepAwake.available, isTrue);
      if (_executionState() & 3 == 3) {
        markTestSkipped('Something else already asks for both.');
        return;
      }
      final hold = KeepAwake.hold(why: 'caney test');
      addTearDown(hold.release);
      expect(hold.active.value, isTrue);
      // What `powercfg /requests` shows an administrator, anybody may read as the sum of it: ES_SYSTEM_REQUIRED (1) and
      // ES_DISPLAY_REQUIRED (2). Others may ask for the same, so nothing is said of the time after the release.
      var state = 0;
      for (var i = 0; i < 100 && state & 3 != 3; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        state = _executionState();
      }
      expect(state & 3, 3, reason: 'the execution state is $state');
      hold.release();
      expect(hold.active.value, isFalse);
    });

    test('a reason longer than Windows takes still holds', () {
      final hold = KeepAwake.hold(why: 'caney test ' * 4000);
      addTearDown(hold.release);
      expect(hold.active.value, isTrue);
    });
  }, skip: !Platform.isWindows);
}

/// `CallNtPowerInformation(SystemExecutionState)`.
int _executionState() {
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  final allocate = kernel32
      .lookupFunction<
        Pointer<Uint32> Function(Uint32, IntPtr),
        Pointer<Uint32> Function(int, int)
      >('GlobalAlloc');
  final free = kernel32
      .lookupFunction<
        Pointer<Void> Function(Pointer<Uint32>),
        Pointer<Void> Function(Pointer<Uint32>)
      >('GlobalFree');
  final read = DynamicLibrary.open('powrprof.dll')
      .lookupFunction<
        Int32 Function(Int32, Pointer<Void>, Uint32, Pointer<Uint32>, Uint32),
        int Function(int, Pointer<Void>, int, Pointer<Uint32>, int)
      >('CallNtPowerInformation');
  final out = allocate(0x40, sizeOf<Uint32>());
  try {
    expect(read(16, nullptr, 0, out, sizeOf<Uint32>()), 0);
    return out.value;
  } finally {
    free(out);
  }
}
