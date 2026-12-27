// The keys of X11 on a real X server: one named by CANEY_X11_DISPLAY, which is nobody's (`Xvfb :77`, or `Xwayland :77` in a compositor of its
// own, as `tool/desktop_test/tray_linux.py --tests` starts it). The presses are XTEST's; without the name nothing is run.
@TestOn('linux')
library;

import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:isolate';

import 'package:caney/shell.dart';
import 'package:caney/src/anywhere_keys/anywhere_system.dart';
import 'package:caney/src/anywhere_keys/x11_anywhere_keys.dart';
import 'package:flutter_test/flutter_test.dart';

final _display = Platform.environment['CANEY_X11_DISPLAY'];

typedef _Ptr = Pointer<Void>;
final _xcb = DynamicLibrary.open('libxcb.so.1');
final _allocate = DynamicLibrary.process()
    .lookupFunction<_Ptr Function(UintPtr, UintPtr), _Ptr Function(int, int)>(
      'calloc',
    );

/// The program in front: it has the keyboard, and presses the keys.
final class _Front {
  _Front(String display) {
    final name = _allocate(1, display.length + 1).cast<Uint8>();
    name.asTypedList(display.length).setAll(0, display.codeUnits);
    _connection = _xcb
        .lookupFunction<
          _Ptr Function(Pointer<Uint8>, _Ptr),
          _Ptr Function(Pointer<Uint8>, _Ptr)
        >('xcb_connect')(name, nullptr);
    final setup = _xcb
        .lookupFunction<
          Pointer<Uint8> Function(_Ptr),
          Pointer<Uint8> Function(_Ptr)
        >('xcb_get_setup')(_connection);
    // The first screen comes after the vendor's name and the formats, 8 bytes each.
    final vendor = Pointer<Uint16>.fromAddress(setup.address + 24).value;
    final screen = Pointer<Uint32>.fromAddress(
      setup.address + 40 + (vendor + 3) ~/ 4 * 4 + 8 * setup[29],
    );
    final window = _xcb
        .lookupFunction<Uint32 Function(_Ptr), int Function(_Ptr)>(
          'xcb_generate_id',
        )(_connection);
    // XCB_CW_OVERRIDE_REDIRECT and XCB_CW_EVENT_MASK, of key presses.
    final values = _allocate(2, 4).cast<Uint32>()
      ..[0] = 1
      ..[1] = 1;
    _xcb.lookupFunction<
      Uint32 Function(
        _Ptr,
        Uint8,
        Uint32,
        Uint32,
        Int16,
        Int16,
        Uint16,
        Uint16,
        Uint16,
        Uint16,
        Uint32,
        Uint32,
        Pointer<Uint32>,
      ),
      int Function(
        _Ptr,
        int,
        int,
        int,
        int,
        int,
        int,
        int,
        int,
        int,
        int,
        int,
        Pointer<Uint32>,
      )
    >('xcb_create_window')(
      _connection,
      0,
      window,
      screen.value,
      0,
      0,
      50,
      50,
      0,
      1,
      0,
      0x200 | 0x800,
      values,
    );
    _xcb.lookupFunction<Uint32 Function(_Ptr, Uint32), int Function(_Ptr, int)>(
      'xcb_map_window',
    )(_connection, window);
    _xcb.lookupFunction<
      Uint32 Function(_Ptr, Uint8, Uint32, Uint32),
      int Function(_Ptr, int, int, int)
    >('xcb_set_input_focus')(_connection, 1, window, 0);
    _flush();
  }

  late final _Ptr _connection;
  final _pressed = <int>[];

  void _flush() =>
      _xcb.lookupFunction<Int32 Function(_Ptr), int Function(_Ptr)>(
        'xcb_flush',
      )(_connection);

  static final _fake = DynamicLibrary.open('libxcb-xtest.so.0')
      .lookupFunction<
        Uint32 Function(
          _Ptr,
          Uint8,
          Uint8,
          Uint32,
          Uint32,
          Int16,
          Int16,
          Uint8,
        ),
        int Function(_Ptr, int, int, int, int, int, int, int)
      >('xcb_test_fake_input');

  void hold(List<int> codes) {
    for (final code in codes) {
      _fake(_connection, 2, code, 0, 0, 0, 0, 0);
    }
    _flush();
  }

  void drop(List<int> codes) {
    for (final code in codes.reversed) {
      _fake(_connection, 3, code, 0, 0, 0, 0, 0);
    }
    _flush();
  }

  /// The codes of the keys it heard pressed.
  List<int> get pressed {
    final next = _xcb
        .lookupFunction<
          Pointer<Uint8> Function(_Ptr),
          Pointer<Uint8> Function(_Ptr)
        >('xcb_poll_for_event');
    for (
      var event = next(_connection);
      event != nullptr;
      event = next(_connection)
    ) {
      if (event[0] & 0x7F == 2) _pressed.add(event[1]);
    }
    return _pressed;
  }

  void close() => _xcb.lookupFunction<Void Function(_Ptr), void Function(_Ptr)>(
    'xcb_disconnect',
  )(_connection);
}

final class _Host implements AnywhereHost {
  final pressedIds = <String>[];
  // The server tells of another keyboard at the first key of XTEST, and the keys are asked for anew.
  final states = <AnywhereKeyState>[];
  @override
  void pressed(String id, {String? token}) => pressedIds.add(id);
  @override
  void changed(String id, AnywhereKey key) => states.add(key.state);
}

Future<AnywhereKeyState> _ask(
  X11AnywhereKeys keys,
  AnywhereHost host, [
  String chord = 'Ctrl+Alt+K',
]) async {
  final wish = (id: 'a', what: 'Do a', keys: ShortcutTable.parse(chord)!);
  return (await keys.set([wish], host))['a']!.state;
}

Future<void> _pause(int milliseconds) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

/// Whether [held] comes to hold within 5 seconds.
Future<bool> _comes(Future<bool> Function() held) async {
  for (var i = 0; i < 50; i++) {
    if (await held()) return true;
    await _pause(100);
  }
  return false;
}

Future<String> _askAndEnd(String display) async =>
    (await _ask(X11AnywhereKeys(display: display), _Host())).name;

Future<String> _elsewhere(String display) =>
    Isolate.run(() => _askAndEnd(display));

// Left Ctrl, left Alt, K, J and A of a US keyboard.
const _control = 37, _alt = 64, _k = 45, _j = 44, _a = 38;
const _chord = [_control, _alt, _k];

void main() {
  X11AnywhereKeys system([String? display]) {
    final keys = X11AnywhereKeys(display: display ?? _display);
    addTearDown(keys.stop);
    return keys;
  }

  test('no server: none, and nothing to wait for', () async {
    final keys = system(':4242');
    expect(await _ask(keys, _Host()), AnywhereKeyState.notHere);
    await keys.stop();
    expect(keys.hearer, isNull);
  });

  group('a server', () {
    test('a press is heard once, and what is typed while it is held goes to the program in front', () async {
      final front = _Front(_display!);
      addTearDown(front.close);
      final host = _Host();
      expect(await _ask(system(), host), AnywhereKeyState.on);
      await _pause(200);
      for (var time = 1; time <= 3; time++) {
        front.hold(_chord);
        // Before the server repeats the held key, at 0.6 seconds: each repeat gives the app the keyboard until it has answered.
        await _pause(200);
        expect(host.pressedIds, List.filled(time, 'a'));
        front
          ..hold([_j])
          ..drop([_j])
          ..hold([_a])
          ..drop([_a]);
        await _pause(300);
        front.drop(_chord);
        await _pause(200);
        expect(host.pressedIds, List.filled(time, 'a'));
      }
      expect(host.states, everyElement(AnywhereKeyState.on));
      expect(front.pressed.where({_k, _j, _a}.contains), [
        _j,
        _a,
        _j,
        _a,
        _j,
        _a,
      ]);
      front.hold(_chord);
      await _pause(1500);
      front.drop(_chord);
      await _pause(200);
      expect(host.pressedIds, List.filled(4, 'a'), reason: 'repeated');
      expect(front.pressed, isNot(contains(_k)));
    });

    test('the letter held alone after Ctrl and Alt types nothing', () async {
      final front = _Front(_display!);
      addTearDown(front.close);
      final host = _Host(), other = system();
      expect(await _ask(system(), host), AnywhereKeyState.on);
      await _pause(200);
      front.hold(_chord);
      await _pause(200);
      front.drop([_alt]);
      await _pause(900);
      front.drop([_control]);
      await _pause(900);
      front.drop([_k]);
      await _pause(200);
      expect(host.pressedIds, ['a']);
      expect(front.pressed, isNot(contains(_k)));
      // It is the program's in front again, and Ctrl+K anybody's.
      front
        ..hold([_k])
        ..drop([_k]);
      await _pause(100);
      expect(front.pressed.where((code) => code == _k), [_k]);
      expect(await _ask(other, _Host(), 'Ctrl+K'), AnywhereKeyState.on);
    });

    test('and leaves the other keys of the app as they are', () async {
      final front = _Front(_display!);
      addTearDown(front.close);
      final host = _Host(), keys = system();
      await keys.set([
        for (final chord in ['Ctrl+Alt+K', 'Ctrl+K'])
          (id: chord, what: chord, keys: ShortcutTable.parse(chord)!),
      ], host);
      await _pause(200);
      front.hold(_chord);
      await _pause(200);
      front.drop(_chord);
      await _pause(200);
      front
        ..hold([_control, _k])
        ..drop([_control, _k]);
      await _pause(200);
      expect(host.pressedIds, ['Ctrl+Alt+K', 'Ctrl+K']);
    });

    test('two chords one after another while Ctrl and Alt are held', () async {
      final front = _Front(_display!);
      addTearDown(front.close);
      final host = _Host(), keys = system();
      await keys.set([
        for (final key in ['K', 'J'])
          (id: key, what: key, keys: ShortcutTable.parse('Ctrl+Alt+$key')!),
      ], host);
      front.hold(_chord);
      await _pause(100);
      front.hold([_j]);
      await _pause(1500);
      front.drop([..._chord, _j]);
      await _pause(100);
      expect(host.pressedIds, ['K', 'J']);
    });

    test('the keys are free as it stops', () async {
      final one = system(), other = system();
      expect(await _ask(one, _Host()), AnywhereKeyState.on);
      expect(await _ask(other, _Host()), AnywhereKeyState.taken);
      final time = Stopwatch()..start();
      await one.stop();
      expect(time.elapsedMilliseconds, lessThan(150), reason: 'it is woken');
      expect(await _ask(other, _Host()), AnywhereKeyState.on);
    });

    test('and as a hot restart ends the isolate that hears', () async {
      final one = system(), other = system(), host = _Host();
      expect(await _ask(one, host), AnywhereKeyState.on);
      one.hearer!.kill(priority: Isolate.immediate);
      expect(
        await _comes(
          () async => await _ask(other, _Host()) == AnywhereKeyState.on,
        ),
        isTrue,
      );
      expect(await _comes(() async => host.states.isNotEmpty), isTrue);
      expect(host.states, [AnywhereKeyState.notHere]);
      await one.stop();
    });

    test('and as the isolate that asked for them ends', () async {
      expect(await _elsewhere(_display!), 'on');
      final other = system();
      expect(
        await _comes(
          () async => await _ask(other, _Host()) == AnywhereKeyState.on,
        ),
        isTrue,
      );
    });
  }, skip: _display == null ? 'CANEY_X11_DISPLAY names no X server' : false);
}
