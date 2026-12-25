// Windows' cursors made of pictures, for real: made, drawn into memory and destroyed. None is ever set, so the pointer on the screen
// does not change.
@TestOn('windows')
library;

import 'dart:ffi';
import 'dart:typed_data';

import 'package:caney/src/input/pointer_picture.dart';
import 'package:caney/src/input/win32_calls.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Handle = Pointer<Void>;

final _user32 = DynamicLibrary.open('user32.dll');
final _gdi32 = DynamicLibrary.open('gdi32.dll');
final _process = DynamicLibrary.open(
  'kernel32.dll',
).lookupFunction<_Handle Function(), _Handle Function()>('GetCurrentProcess')();
final _resources = _user32
    .lookupFunction<
      Uint32 Function(_Handle, Uint32),
      int Function(_Handle, int)
    >('GetGuiResources');
final _drawIcon = _user32
    .lookupFunction<
      Int32 Function(
        _Handle,
        Int32,
        Int32,
        _Handle,
        Int32,
        Int32,
        Uint32,
        _Handle,
        Uint32,
      ),
      int Function(_Handle, int, int, _Handle, int, int, int, _Handle, int)
    >('DrawIconEx');
final _alloc = DynamicLibrary.open('ole32.dll')
    .lookupFunction<_Handle Function(IntPtr), _Handle Function(int)>(
      'CoTaskMemAlloc',
    );
final _compatible = _gdi32
    .lookupFunction<_Handle Function(_Handle), _Handle Function(_Handle)>(
      'CreateCompatibleDC',
    );
final _section = _gdi32
    .lookupFunction<
      _Handle Function(
        _Handle,
        _Handle,
        Uint32,
        Pointer<Pointer<Uint8>>,
        _Handle,
        Uint32,
      ),
      _Handle Function(
        _Handle,
        _Handle,
        int,
        Pointer<Pointer<Uint8>>,
        _Handle,
        int,
      )
    >('CreateDIBSection');
final _select = _gdi32
    .lookupFunction<
      _Handle Function(_Handle, _Handle),
      _Handle Function(_Handle, _Handle)
    >('SelectObject');

/// [cursor] over a grey of 128: its pixels, blue, green, red and a byte that means nothing.
List<int> _drawn(Win32Cursor cursor, int side) {
  final header = _alloc(40).cast<Uint32>();
  header.asTypedList(10).fillRange(0, 10, 0);
  header[0] = 40;
  header[1] = side;
  header[2] = -side;
  header[3] = 1 | 32 << 16;
  final bits = _alloc(8).cast<Pointer<Uint8>>();
  final screen = _compatible(nullptr);
  _select(screen, _section(screen, header.cast(), 0, bits, nullptr, 0));
  final pixels = bits.value.asTypedList(side * side * 4)
    ..fillRange(0, side * side * 4, 128);
  _drawIcon(screen, 0, 0, cursor.handle, side, side, 0, nullptr, 3);
  return pixels;
}

void main() {
  final calls = Win32PictureCalls();
  (int, int) objects() => (_resources(_process, 0), _resources(_process, 1));

  PointerPicture picture(List<List<int>> pixels) => PointerPicture(
    Uint8List.fromList([for (final pixel in pixels) ...pixel]),
    width: 2,
    height: 2,
    hotSpot: const Offset(1, 1),
  );

  test('a picture keeps its colours and its alpha', () {
    final cursor =
        calls.make(
              picture([
                [250, 20, 30, 255],
                [0, 0, 0, 0],
                [0, 0, 0, 255],
                [255, 255, 255, 128],
              ]),
              1,
            )!
            as Win32Cursor;
    addTearDown(() => calls.free(cursor));
    final drawn = _drawn(cursor, 2);
    expect(drawn.sublist(0, 3), [30, 20, 250]);
    expect(drawn.sublist(4, 7), [128, 128, 128]);
    expect(drawn.sublist(8, 11), [0, 0, 0]);
    expect(drawn[12], closeTo(192, 2));
  });

  test('a picture with nothing in it shows nothing', () {
    final cursor =
        calls.make(picture(List.filled(4, [0, 0, 0, 0])), 1)! as Win32Cursor;
    addTearDown(() => calls.free(cursor));
    final drawn = _drawn(cursor, 2);
    for (var at = 0; at < 16; at += 4) {
      expect(drawn.sublist(at, at + 3), [128, 128, 128]);
    }
  });

  test('nothing is left of 500 cursors that were freed', () {
    final cursors = [
      for (var each = 0; each < 5; each++)
        picture(List.filled(4, [each, 0, 0, 255])),
    ];
    for (final each in cursors) {
      calls.free(calls.make(each, 1.5)!);
    }
    final before = objects();
    for (var round = 0; round < 100; round++) {
      for (final each in cursors) {
        calls.free(calls.make(each, 1.5)!);
      }
    }
    expect(objects(), before);
  });

  test('without a window of Flutter\'s nothing is shown, held or moved', () {
    expect(calls.scaleOf(0), isNull);
    expect(Win32KeyboardCalls().windowOf(0), 0);
    expect(Win32PointerCalls().inFront(0), isFalse);
    expect(Win32PointerCalls().placeOf(0, Offset.zero), isNull);
  });
}
