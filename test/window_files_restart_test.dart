// What a drop target's registration does across a hot restart, through a stand-in for OLE that calls the target's vtable as OLE
// does: these run on every platform.
@TestOn('vm')
library;

import 'dart:ffi';
import 'dart:io';

import 'package:caney/src/files/win32_files.dart';
import 'package:caney/src/files/windows_hub.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Alloc = Pointer<Void> Function(IntPtr);
typedef _Free = Void Function(Pointer<Void>);

// The C heap: CoTaskMemAlloc on Windows, malloc elsewhere.
final _heap = Platform.isWindows
    ? DynamicLibrary.open('ole32.dll')
    : DynamicLibrary.process();
final _malloc = _heap.lookupFunction<_Alloc, Pointer<Void> Function(int)>(
  Platform.isWindows ? 'CoTaskMemAlloc' : 'malloc',
);
final _mfree = _heap.lookupFunction<_Free, void Function(Pointer<Void>)>(
  Platform.isWindows ? 'CoTaskMemFree' : 'free',
);

typedef _Com = Uint32 Function(Pointer<Void>);

// Calls IUnknown's AddRef (1) or Release (2) through the object's own vtable.
int _com(Pointer<Void> object, int slot) => object
    .cast<Pointer<Pointer<NativeFunction<_Com>>>>()
    .value[slot]
    .asFunction<int Function(Pointer<Void>)>()(object);

const _oleProperty = 'OleDropTargetInterface';

/// OLE and the window's properties, kept here.
final class _Ole implements OleCalls {
  final properties = <(int, String), Pointer<Void>>{};
  final calls = <String>[];
  final freed = <int>{};
  int initialized = 0;
  int hooks = 0;

  @override
  Pointer<Void> allocate(int bytes) => _malloc(bytes);

  @override
  void free(Pointer<Void> memory) {
    freed.add(memory.address);
    _mfree(memory);
  }

  @override
  int initialize() {
    initialized++;
    return 0;
  }

  @override
  void uninitialize() => initialized--;

  @override
  int register(int window, Pointer<Void> target) {
    calls.add('register $window');
    if (properties.containsKey((window, _oleProperty))) {
      return dragDropAlreadyRegistered;
    }
    properties[(window, _oleProperty)] = target;
    _com(target, 1);
    return 0;
  }

  @override
  void revoke(int window) {
    calls.add('revoke $window');
    final target = properties.remove((window, _oleProperty));
    if (target != null) _com(target, 2);
  }

  @override
  Pointer<Void> property(int window, String name) =>
      properties[(window, name)] ?? nullptr;

  @override
  void setProperty(int window, String name, Pointer<Void> value) =>
      properties[(window, name)] = value;

  @override
  void removeProperty(int window, String name) =>
      properties.remove((window, name));

  @override
  int viewWindow(int window) => window + 1000;

  @override
  Pointer<Void> hook(Pointer<NativeFunction<SentMessageHook>> procedure) {
    hooks++;
    calls.add('hook');
    return Pointer.fromAddress(0x5000 + hooks);
  }

  @override
  void unhook(Pointer<Void> hook) {
    hooks--;
    calls.add('unhook');
  }
}

final class _Sink implements DropSink {
  @override
  int enter(DropData data, int x, int y, int allowed) => 0;
  @override
  int over(int x, int y, int allowed) => 0;
  @override
  void leave() {}
  @override
  int drop(DropData data, int x, int y, int allowed) => 0;
  @override
  void closing() {}
}

// A vtable whose every entry says it was called: the code of an isolate that has ended.
final _deadCalls = <int>[];
final Pointer<Pointer<Void>> _deadVtable = () {
  final vtable = _malloc(7 * sizeOf<Pointer<Void>>()).cast<Pointer<Void>>();
  for (var slot = 0; slot < 7; slot++) {
    vtable[slot] = NativeCallable<_Com>.isolateLocal((Pointer<Void> _) {
      _deadCalls.add(slot);
      return 0;
    }, exceptionalReturn: 0).nativeFunction.cast();
  }
  return vtable;
}();

void main() {
  const window = 7;
  late _Ole ole;

  setUp(() {
    ole = _Ole();
    _deadCalls.clear();
  });

  test('a target is named by a property of its own while it is there', () {
    final system = Win32DropSystem(ole: ole);
    expect(system.register(window, _Sink()), 0);
    final target = ole.property(window, _oleProperty);
    expect(target, isNot(nullptr));
    expect(ole.property(window, caneyTargetProperty), target);
    expect(ole.calls, ['register $window', 'hook']);
    system.revoke(window);
    expect(ole.property(window, caneyTargetProperty), nullptr);
    expect(ole.freed, {target.address});
    expect(ole.initialized, 0);
    expect(ole.calls.last, 'unhook');
  });

  test('a target of an isolate that ended is taken over: its Release meets live code, it is freed, and a new one registered', () {
    // The earlier isolate registered, then ended: its object stays with OLE and its code is gone.
    expect(Win32DropSystem(ole: ole).register(window, _Sink()), 0);
    final earlier = ole.property(window, _oleProperty);
    earlier.cast<Pointer<Pointer<Void>>>().value = _deadVtable;
    ole.calls.clear();

    final system = Win32DropSystem(ole: ole);
    expect(system.register(window, _Sink()), 0);
    expect(_deadCalls, isEmpty);
    expect(ole.calls, [
      'register $window',
      'revoke $window',
      'register $window',
      'hook',
    ]);
    expect(ole.freed, contains(earlier.address));
    final now = ole.property(window, _oleProperty);
    expect(now, isNot(earlier));
    expect(ole.property(window, caneyTargetProperty), now);
    // The earlier isolate's OleInitialize is balanced: one is left, the new target's.
    expect(ole.initialized, 1);
    system.revoke(window);
    expect(ole.initialized, 0);
  });

  test('a target of another is never touched', () {
    final foreign = _malloc(16);
    // Taken now: a block the system frees below may be the next malloc's (macOS reuses it at once).
    final stray = _malloc(16);
    ole.properties[(window, _oleProperty)] = foreign;
    final system = Win32DropSystem(ole: ole);
    expect(system.register(window, _Sink()), dragDropAlreadyRegistered);
    expect(ole.calls, ['register $window']);
    expect(ole.properties[(window, _oleProperty)], foreign);
    expect(ole.initialized, 0);

    // A property of caney's own that names another object than the one registered is not ours to take either.
    ole.properties[(window, caneyTargetProperty)] = stray;
    expect(system.register(window, _Sink()), dragDropAlreadyRegistered);
    expect(ole.calls, ['register $window', 'register $window']);
    expect(ole.properties[(window, _oleProperty)], foreign);
    expect(ole.freed, isNot(contains(foreign.address)));
    expect(ole.freed, isNot(contains(stray.address)));
    expect(ole.initialized, 0);
  });

  test('a target on the view\'s own window is left alone', () {
    ole.properties[(window + 1000, _oleProperty)] = _malloc(16);
    final system = Win32DropSystem(ole: ole);
    expect(system.register(window, _Sink()), dragDropAlreadyRegistered);
    expect(ole.calls, isEmpty);
  });

  test('the hook goes with the last target', () {
    final system = Win32DropSystem(ole: ole);
    system.register(1, _Sink());
    system.register(2, _Sink());
    expect(ole.hooks, 1);
    system.revoke(1);
    expect(ole.hooks, 1);
    system.revoke(2);
    expect(ole.hooks, 0);
  });
}
