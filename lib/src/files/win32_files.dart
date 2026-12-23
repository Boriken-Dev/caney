import 'dart:ffi';
import 'dart:ui' show Offset, PlatformDispatcher;

import 'package:flutter/foundation.dart';

import 'clipboard.dart';
import 'hdrop.dart';
import 'windows_hub.dart';

// Drops and pastes on Windows through dart:ffi, with no plug-in. OLE calls a drop target on the thread that registered it, from the
// window's message loop; where Flutter runs Dart on that thread (its default on Windows), the target's functions are Dart callables
// of this isolate. The hub refuses a window of another thread before anything is registered.

final _ole32 = DynamicLibrary.open('ole32.dll');
final _user32 = DynamicLibrary.open('user32.dll');
final _kernel32 = DynamicLibrary.open('kernel32.dll');

typedef _Handle = Pointer<Void>;

final _alloc = _ole32
    .lookupFunction<_Handle Function(IntPtr), _Handle Function(int)>(
      'CoTaskMemAlloc',
    );
final _free = _ole32
    .lookupFunction<Void Function(_Handle), void Function(_Handle)>(
      'CoTaskMemFree',
    );
final _oleInitialize = _ole32
    .lookupFunction<Int32 Function(_Handle), int Function(_Handle)>(
      'OleInitialize',
    );
final _oleUninitialize = _ole32
    .lookupFunction<Void Function(), void Function()>('OleUninitialize');
final _registerDragDrop = _ole32
    .lookupFunction<
      Int32 Function(_Handle, _Handle),
      int Function(_Handle, _Handle)
    >('RegisterDragDrop');
final _revokeDragDrop = _ole32
    .lookupFunction<Int32 Function(_Handle), int Function(_Handle)>(
      'RevokeDragDrop',
    );
final _releaseStgMedium = _ole32
    .lookupFunction<
      Void Function(Pointer<_StgMedium>),
      void Function(Pointer<_StgMedium>)
    >('ReleaseStgMedium');

final _currentThread = _kernel32
    .lookupFunction<Uint32 Function(), int Function()>('GetCurrentThreadId');
final _globalLock = _kernel32
    .lookupFunction<
      Pointer<Uint8> Function(_Handle),
      Pointer<Uint8> Function(_Handle)
    >('GlobalLock');
final _globalUnlock = _kernel32
    .lookupFunction<Int32 Function(_Handle), int Function(_Handle)>(
      'GlobalUnlock',
    );
final _globalSize = _kernel32
    .lookupFunction<IntPtr Function(_Handle), int Function(_Handle)>(
      'GlobalSize',
    );
final _sleep = _kernel32
    .lookupFunction<Void Function(Uint32), void Function(int)>('Sleep');
final _multiByteToWide = _kernel32
    .lookupFunction<
      Int32 Function(
        Uint32,
        Uint32,
        Pointer<Uint8>,
        Int32,
        Pointer<Uint16>,
        Int32,
      ),
      int Function(int, int, Pointer<Uint8>, int, Pointer<Uint16>, int)
    >('MultiByteToWideChar');

final _windowThread = _user32
    .lookupFunction<
      Uint32 Function(_Handle, Pointer<Uint32>),
      int Function(_Handle, Pointer<Uint32>)
    >('GetWindowThreadProcessId');
final _findWindowEx = _user32
    .lookupFunction<
      _Handle Function(_Handle, _Handle, Pointer<Uint16>, Pointer<Uint16>),
      _Handle Function(_Handle, _Handle, Pointer<Uint16>, Pointer<Uint16>)
    >('FindWindowExW');
final _getProp = _user32
    .lookupFunction<
      _Handle Function(_Handle, Pointer<Uint16>),
      _Handle Function(_Handle, Pointer<Uint16>)
    >('GetPropW');
final _clientToScreen = _user32
    .lookupFunction<
      Int32 Function(_Handle, Pointer<_PointL>),
      int Function(_Handle, Pointer<_PointL>)
    >('ClientToScreen');
final _dpiForWindow = _user32
    .lookupFunction<Uint32 Function(_Handle), int Function(_Handle)>(
      'GetDpiForWindow',
    );
final _openClipboard = _user32
    .lookupFunction<Int32 Function(_Handle), int Function(_Handle)>(
      'OpenClipboard',
    );
final _closeClipboard = _user32
    .lookupFunction<Int32 Function(), int Function()>('CloseClipboard');
final _clipboardData = _user32
    .lookupFunction<_Handle Function(Uint32), _Handle Function(int)>(
      'GetClipboardData',
    );
final _formatAvailable = _user32
    .lookupFunction<Int32 Function(Uint32), int Function(int)>(
      'IsClipboardFormatAvailable',
    );
final _registerFormat = _user32
    .lookupFunction<
      Uint32 Function(Pointer<Uint16>),
      int Function(Pointer<Uint16>)
    >('RegisterClipboardFormatW');

typedef _HookProc = IntPtr Function(Int32, UintPtr, Pointer<_CallMessage>);
final _setHook = _user32
    .lookupFunction<
      _Handle Function(
        Int32,
        Pointer<NativeFunction<_HookProc>>,
        _Handle,
        Uint32,
      ),
      _Handle Function(int, Pointer<NativeFunction<_HookProc>>, _Handle, int)
    >('SetWindowsHookExW');
final _unhook = _user32
    .lookupFunction<Int32 Function(_Handle), int Function(_Handle)>(
      'UnhookWindowsHookEx',
    );
final _nextHook = _user32
    .lookupFunction<
      IntPtr Function(_Handle, Int32, UintPtr, Pointer<_CallMessage>),
      int Function(_Handle, int, int, Pointer<_CallMessage>)
    >('CallNextHookEx');

// The engine's own export that Flutter's windowing uses: the top-level window of a view. Absent in a test host or another embedder.
final _HandleOfView? _topLevelOf = () {
  try {
    return DynamicLibrary.open('flutter_windows.dll')
        .lookupFunction<_Handle Function(Int64, Int64), _HandleOfView>(
          'InternalFlutterWindows_WindowManager_GetTopLevelWindowHandle',
        );
  } on ArgumentError {
    return null;
  }
}();
typedef _HandleOfView = _Handle Function(int engine, int view);

const _sOk = 0;
const _eNoInterface = 0x80004002 - 0x100000000;
const _eUnexpected = 0x8000FFFF - 0x100000000;
const _wmDestroy = 0x0002;
const _whCallWndProc = 4;
const _tymedHglobal = 1;
const _dvaspectContent = 1;

final class _PointL extends Struct {
  @Int32()
  external int x;
  @Int32()
  external int y;
}

final class _FormatEtc extends Struct {
  @Uint16()
  external int format;
  external _Handle device;
  @Uint32()
  external int aspect;
  @Int32()
  external int index;
  @Uint32()
  external int tymed;
}

// CWPSTRUCT: a message sent to a window of the thread, as a WH_CALLWNDPROC hook sees it.
final class _CallMessage extends Struct {
  @IntPtr()
  external int lParam;
  @UintPtr()
  external int wParam;
  @Uint32()
  external int message;
  external _Handle window;
}

final class _StgMedium extends Struct {
  @Uint32()
  external int tymed;
  external _Handle handle;
  external _Handle release;
}

// A COM object of this file: its vtable, and the key of its Dart side in [_targets].
final class _Object extends Struct {
  external Pointer<_Handle> vtable;
  @Int64()
  external int key;
}

T _withMemory<T>(int bytes, T Function(Pointer<Uint8> memory) use) {
  final memory = _alloc(bytes).cast<Uint8>();
  if (memory == nullptr) throw StateError('Out of memory.');
  try {
    memory.asTypedList(bytes).fillRange(0, bytes, 0);
    return use(memory);
  } finally {
    _free(memory.cast());
  }
}

T _withWide<T>(String text, T Function(Pointer<Uint16> wide) use) =>
    _withMemory((text.length + 1) * 2, (memory) {
      memory.cast<Uint16>().asTypedList(text.length).setAll(0, text.codeUnits);
      return use(memory.cast());
    });

// The bytes of a global memory handle, copied.
Uint8List? _globalBytes(_Handle handle) {
  if (handle == nullptr) return null;
  final size = _globalSize(handle);
  final at = _globalLock(handle);
  if (at == nullptr) return null;
  try {
    return Uint8List.fromList(at.asTypedList(size));
  } finally {
    _globalUnlock(handle);
  }
}

// Narrow names of a CF_HDROP block, in the system's code page.
String _narrow(Uint8List bytes) => _withMemory(bytes.length + 1, (input) {
  input.asTypedList(bytes.length).setAll(0, bytes);
  return _withMemory((bytes.length + 1) * 2, (output) {
    final count = _multiByteToWide(
      0,
      0,
      input,
      bytes.length,
      output.cast(),
      bytes.length + 1,
    );
    return String.fromCharCodes(output.cast<Uint16>().asTypedList(count));
  });
});

const _iidUnknown = [0, 0, 0, 0, 0, 0, 0, 0, 0xC0, 0, 0, 0, 0, 0, 0, 0x46];
const _iidDropTarget = [
  0x22,
  0x01,
  0,
  0,
  0,
  0,
  0,
  0,
  0xC0,
  0,
  0,
  0,
  0,
  0,
  0,
  0x46,
];

bool _isIid(Pointer<Uint8> iid, List<int> expected) {
  for (var at = 0; at < 16; at++) {
    if (iid[at] != expected[at]) return false;
  }
  return true;
}

void _report(Object error, StackTrace stack, String what) {
  FlutterError.reportError(
    FlutterErrorDetails(
      exception: error,
      stack: stack,
      library: 'caney',
      context: ErrorDescription(what),
    ),
  );
}

/// A drag's `IDataObject`, valid while OLE's call lasts.
final class _ComData implements DropData {
  _ComData(this._object);

  final _Handle _object;

  T _call<T>(int slot, T Function(Pointer<Void> function) use) {
    final vtable = _object.cast<Pointer<Pointer<Void>>>().value;
    return use(vtable[slot]);
  }

  void _format(Pointer<_FormatEtc> format) => format.ref
    ..format = cfHdrop
    ..device = nullptr
    ..aspect = _dvaspectContent
    ..index = -1
    ..tymed = _tymedHglobal;

  @override
  late final bool hasFiles =
      _object != nullptr &&
      _withMemory(sizeOf<_FormatEtc>(), (memory) {
        final format = memory.cast<_FormatEtc>();
        _format(format);
        final query = _call(
          5,
          (f) => f
              .cast<
                NativeFunction<Int32 Function(_Handle, Pointer<_FormatEtc>)>
              >()
              .asFunction<int Function(_Handle, Pointer<_FormatEtc>)>(),
        );
        return query(_object, format) == _sOk;
      });

  @override
  late final List<String> paths = !hasFiles
      ? const []
      : _withMemory(sizeOf<_FormatEtc>() + sizeOf<_StgMedium>(), (memory) {
          final format = memory.cast<_FormatEtc>();
          final medium = Pointer<_StgMedium>.fromAddress(
            memory.address + sizeOf<_FormatEtc>(),
          );
          _format(format);
          final get = _call(
            3,
            (f) => f
                .cast<
                  NativeFunction<
                    Int32 Function(
                      _Handle,
                      Pointer<_FormatEtc>,
                      Pointer<_StgMedium>,
                    )
                  >
                >()
                .asFunction<
                  int Function(
                    _Handle,
                    Pointer<_FormatEtc>,
                    Pointer<_StgMedium>,
                  )
                >(),
          );
          if (get(_object, format, medium) != _sOk) return const <String>[];
          try {
            if (medium.ref.tymed != _tymedHglobal) return const <String>[];
            final block = _globalBytes(medium.ref.handle);
            return block == null
                ? const <String>[]
                : dropFilesOf(block, narrow: _narrow);
          } finally {
            _releaseStgMedium(medium);
          }
        });
}

final class _Target {
  _Target(this.sink, this.object);

  final DropSink sink;
  final Pointer<_Object> object;
  int refs = 1;
}

final _targets = <int, _Target>{};
var _nextKey = 1;

int _addRef(Pointer<_Object> self) {
  final target = _targets[self.ref.key];
  if (target == null) return 0;
  return ++target.refs;
}

// The object is freed with its last reference: OLE does not call it after that.
int _release(Pointer<_Object> self) {
  final key = self.ref.key;
  final target = _targets[key];
  if (target == null) return 0;
  final refs = --target.refs;
  if (refs == 0) {
    _targets.remove(key);
    _free(target.object.cast());
  }
  return refs;
}

int _queryInterface(
  Pointer<_Object> self,
  Pointer<Uint8> iid,
  Pointer<_Handle> out,
) {
  if (_isIid(iid, _iidUnknown) || _isIid(iid, _iidDropTarget)) {
    out.value = self.cast();
    _addRef(self);
    return _sOk;
  }
  out.value = nullptr;
  return _eNoInterface;
}

// One of the drag methods: the effect it chose, within what the source allows, or an error code for an exception.
int _drag(
  Pointer<_Object> self,
  Pointer<Uint32> effect,
  int Function(DropSink sink, int allowed) call,
) {
  final allowed = effect.value;
  effect.value = dropEffectNone;
  final target = _targets[self.ref.key];
  if (target == null) return _sOk;
  try {
    effect.value = call(target.sink, allowed) & allowed;
    return _sOk;
  } catch (error, stack) {
    _report(error, stack, 'while answering a drag of files');
    return _eUnexpected;
  }
}

int _dragEnter(
  Pointer<_Object> self,
  _Handle data,
  int keys,
  _PointL point,
  Pointer<Uint32> effect,
) => _drag(
  self,
  effect,
  (sink, allowed) => sink.enter(_ComData(data), point.x, point.y, allowed),
);

int _dragOver(
  Pointer<_Object> self,
  int keys,
  _PointL point,
  Pointer<Uint32> effect,
) => _drag(
  self,
  effect,
  (sink, allowed) => sink.over(point.x, point.y, allowed),
);

int _dragLeave(Pointer<_Object> self) {
  try {
    _targets[self.ref.key]?.sink.leave();
    return _sOk;
  } catch (error, stack) {
    _report(error, stack, 'while answering a drag of files');
    return _eUnexpected;
  }
}

int _drop(
  Pointer<_Object> self,
  _Handle data,
  int keys,
  _PointL point,
  Pointer<Uint32> effect,
) => _drag(
  self,
  effect,
  (sink, allowed) => sink.drop(_ComData(data), point.x, point.y, allowed),
);

typedef _DragN = Int32 Function(
  Pointer<_Object>,
  _Handle,
  Uint32,
  _PointL,
  Pointer<Uint32>,
);

// One vtable for every target, made once and kept for the isolate's life: its callables are never closed under a call.
final Pointer<_Handle> _vtable = () {
  final callables = <NativeCallable<Function>>[
    NativeCallable<
      Int32 Function(Pointer<_Object>, Pointer<Uint8>, Pointer<_Handle>)
    >.isolateLocal(_queryInterface, exceptionalReturn: _eUnexpected),
    NativeCallable<Uint32 Function(Pointer<_Object>)>.isolateLocal(
      _addRef,
      exceptionalReturn: 0,
    ),
    NativeCallable<Uint32 Function(Pointer<_Object>)>.isolateLocal(
      _release,
      exceptionalReturn: 0,
    ),
    NativeCallable<_DragN>.isolateLocal(
      _dragEnter,
      exceptionalReturn: _eUnexpected,
    ),
    NativeCallable<
      Int32 Function(Pointer<_Object>, Uint32, _PointL, Pointer<Uint32>)
    >.isolateLocal(_dragOver, exceptionalReturn: _eUnexpected),
    NativeCallable<Int32 Function(Pointer<_Object>)>.isolateLocal(
      _dragLeave,
      exceptionalReturn: _eUnexpected,
    ),
    NativeCallable<_DragN>.isolateLocal(_drop, exceptionalReturn: _eUnexpected),
  ];
  final vtable = _alloc(callables.length * sizeOf<_Handle>()).cast<_Handle>();
  for (var at = 0; at < callables.length; at++) {
    vtable[at] = callables[at].nativeFunction.cast();
  }
  return vtable;
}();

/// The drop targets of the windows, over OLE.
final class Win32DropSystem implements DropSystem {
  final _registered = <int, _Target>{};

  // A hook on this thread's sent messages sees WM_DESTROY before the window's procedure does, and returns before it runs: the
  // runner's own window shuts the engine down in that procedure, which must not happen under a Dart call. It is there while a
  // target is.
  late final _hookProc = NativeCallable<_HookProc>.isolateLocal(
    _sent,
    exceptionalReturn: 0,
  );
  _Handle _hook = nullptr;

  // A window going: its target is let go before the window is, and the hub told.
  int _sent(int code, int wParam, Pointer<_CallMessage> sent) {
    if (code >= 0 && sent.ref.message == _wmDestroy) {
      final window = sent.ref.window.address;
      final target = _registered[window];
      if (target != null) {
        try {
          revoke(window);
          target.sink.closing();
        } catch (error, stack) {
          _report(
            error,
            stack,
            'while a window with a drop target was destroyed',
          );
        }
      }
    }
    return _nextHook(nullptr, code, wParam, sent);
  }

  @override
  int windowOf(int viewId) {
    final engine = PlatformDispatcher.instance.engineId;
    final topLevelOf = _topLevelOf;
    if (engine == null || topLevelOf == null) return 0;
    return topLevelOf(engine, viewId).address;
  }

  @override
  bool onWindowThread(int window) =>
      _windowThread(Pointer.fromAddress(window), nullptr) == _currentThread();

  // The view's own window, under the top-level one; the top-level one where there is none.
  _Handle _viewWindow(int window) {
    final top = Pointer<Void>.fromAddress(window);
    final child = _withWide(
      'FLUTTERVIEW',
      (name) => _findWindowEx(top, nullptr, name, nullptr),
    );
    return child == nullptr ? top : child;
  }

  @override
  int register(int window, DropSink sink) {
    final handle = Pointer<Void>.fromAddress(window);
    // A target on the view's own window (a plug-in's) is what OLE would find first.
    final view = _viewWindow(window);
    if (view != handle &&
        _withWide('OleDropTargetInterface', (name) => _getProp(view, name)) !=
            nullptr) {
      return dragDropAlreadyRegistered;
    }
    final initialized = _oleInitialize(nullptr);
    if (initialized < 0) return initialized;
    final object = _alloc(sizeOf<_Object>()).cast<_Object>();
    if (object == nullptr) {
      _oleUninitialize();
      throw StateError('Out of memory.');
    }
    final key = _nextKey++;
    object.ref
      ..vtable = _vtable
      ..key = key;
    final target = _Target(sink, object);
    _targets[key] = target;
    final result = _registerDragDrop(handle, object.cast());
    if (result < 0) {
      _release(object);
      _oleUninitialize();
      return result;
    }
    _registered[window] = target;
    if (_hook == nullptr) {
      _hook = _setHook(
        _whCallWndProc,
        _hookProc.nativeFunction,
        nullptr,
        _currentThread(),
      );
    }
    return result;
  }

  @override
  void revoke(int window) {
    final target = _registered.remove(window);
    if (target == null) return;
    _revokeDragDrop(Pointer.fromAddress(window));
    _release(target.object);
    _oleUninitialize();
    if (_registered.isEmpty && _hook != nullptr) {
      _unhook(_hook);
      _hook = nullptr;
    }
  }

  @override
  Offset toView(int window, int x, int y) {
    final view = _viewWindow(window);
    return _withMemory(sizeOf<_PointL>(), (memory) {
      final origin = memory.cast<_PointL>();
      _clientToScreen(view, origin);
      return viewPointOf(
        x: x,
        y: y,
        clientX: origin.ref.x,
        clientY: origin.ref.y,
        dpi: _dpiForWindow(view),
      );
    });
  }
}

/// The clipboard's own calls.
final class Win32ClipboardCalls implements ClipboardCalls {
  @override
  late final int pngFormat = _withWide('PNG', _registerFormat);

  @override
  bool open() => _openClipboard(nullptr) != 0;

  @override
  void close() => _closeClipboard();

  @override
  void wait() => _sleep(10);

  @override
  bool available(int format) => format != 0 && _formatAvailable(format) != 0;

  @override
  bool textNotEmpty() {
    final text = _clipboardData(cfUnicodeText);
    if (text == nullptr) return false;
    final at = _globalLock(text);
    if (at == nullptr) return false;
    try {
      return _globalSize(text) >= 2 && at.cast<Uint16>().value != 0;
    } finally {
      _globalUnlock(text);
    }
  }

  @override
  Uint8List? data(int format) => _globalBytes(_clipboardData(format));

  @override
  String narrow(Uint8List bytes) => _narrow(bytes);
}
