// A window as a stock runner makes, with a view in it that is destroyed first, as when `exitApplication` ends an app on Windows.
@TestOn('windows')
library;

import 'dart:ffi';

import 'package:caney/src/files/win32_files.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Procedure = IntPtr Function(IntPtr, Uint32, UintPtr, IntPtr);

void main() {
  test('a stock runner hears nothing once its view goes; another window that '
      'holds a view hears all', () {
    for (final (name, left) in [
      ('FLUTTER_RUNNER_WIN32_WINDOW', <int>{}),
      ('SOMEBODYS_OWN', {_parentNotify}),
    ]) {
      final heard = <int>{};
      final procedure = NativeCallable<_Procedure>.isolateLocal((
        int window,
        int message,
        int wParam,
        int lParam,
      ) {
        heard.add(message);
        return _default(window, message, wParam, lParam);
      }, exceptionalReturn: 0);
      final kind = _wide(name);
      _register(kind, procedure.nativeFunction);
      final runner = _window(kind, 0, 0);
      final view = _window(_wide('STATIC'), _wsChild, runner);
      final order = <String>[];
      final end = WindowEnd(view, () {
        order.add('ending ${_isWindow(view) != 0}');
        retireRunnerOf(view);
        heard.clear();
      });
      _destroy(view);
      expect(order, ['ending true']);
      expect(heard.intersection({_parentNotify}), left);
      end.stop();
      expect(_destroy(runner), isNot(0));
      _unregister(kind, 0);
      procedure.close();
    }
  });
}

const _parentNotify = 0x0210, _wsChild = 0x40000000;

final _user32 = DynamicLibrary.open('user32.dll');
final _default = _user32
    .lookupFunction<_Procedure, int Function(int, int, int, int)>(
      'DefWindowProcW',
    );
final _destroy = _user32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('DestroyWindow');
final _isWindow = _user32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsWindow');
final _unregister = _user32
    .lookupFunction<
      Int32 Function(Pointer<Uint16>, IntPtr),
      int Function(Pointer<Uint16>, int)
    >('UnregisterClassW');

// The few texts and the one structure of a test that ends: what they take is not given back.
final _alloc = DynamicLibrary.open('ole32.dll')
    .lookupFunction<
      Pointer<Void> Function(IntPtr),
      Pointer<Void> Function(int)
    >('CoTaskMemAlloc');

Pointer<Uint16> _wide(String text) {
  final made = _alloc((text.length + 1) * 2).cast<Uint16>();
  made.asTypedList(text.length + 1).setAll(0, [...text.codeUnits, 0]);
  return made;
}

// WNDCLASSW of a 64-bit system: the procedure at 8, the name at 64.
void _register(
  Pointer<Uint16> name,
  Pointer<NativeFunction<_Procedure>> procedure,
) {
  final made = _alloc(72).cast<IntPtr>();
  for (var i = 0; i < 9; i++) {
    made[i] = 0;
  }
  made[1] = procedure.address;
  made[8] = name.address;
  final atom = _user32
      .lookupFunction<
        Uint16 Function(Pointer<IntPtr>),
        int Function(Pointer<IntPtr>)
      >('RegisterClassW')(made);
  expect(atom, isNot(0));
}

int _window(Pointer<Uint16> kind, int style, int parent) {
  final made = _user32
      .lookupFunction<
        IntPtr Function(
          Uint32,
          Pointer<Uint16>,
          Pointer<Uint16>,
          Uint32,
          Int32,
          Int32,
          Int32,
          Int32,
          IntPtr,
          IntPtr,
          IntPtr,
          IntPtr,
        ),
        int Function(
          int,
          Pointer<Uint16>,
          Pointer<Uint16>,
          int,
          int,
          int,
          int,
          int,
          int,
          int,
          int,
          int,
        )
      >(
        'CreateWindowExW',
      )(0, kind, nullptr, style, 0, 0, 9, 9, parent, 0, 0, 0);
  expect(made, isNot(0));
  return made;
}
