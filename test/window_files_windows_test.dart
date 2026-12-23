// What a Windows app does with files dropped and pasted, through stand-ins for the Win32 calls: these run on every platform.
@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:caney/src/files/clipboard.dart';
import 'package:caney/src/files/desktop_hub.dart';
import 'package:caney/src/files/dib_png.dart';
import 'package:caney/src/files/hdrop.dart';
import 'package:caney/src/files/listen_io.dart';
import 'package:caney/window_files.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

// A DROPFILES block: its 20-byte header, then the names, each ended by a zero, and one more zero.
Uint8List _block(List<String> names, {bool wide = true}) {
  final out = BytesBuilder();
  final header = ByteData(20)
    ..setUint32(0, 20, Endian.little)
    ..setUint32(16, wide ? 1 : 0, Endian.little);
  out.add(header.buffer.asUint8List());
  for (final name in [...names, '']) {
    if (wide) {
      final units = ByteData((name.length + 1) * 2);
      for (var at = 0; at < name.length; at++) {
        units.setUint16(at * 2, name.codeUnitAt(at), Endian.little);
      }
      out.add(units.buffer.asUint8List());
    } else {
      out
        ..add(name.codeUnits)
        ..addByte(0);
    }
  }
  return out.toBytes();
}

final class _Data implements DropData {
  _Data(this.paths);
  @override
  final List<String> paths;
  @override
  bool get hasFiles => paths.isNotEmpty;
}

final class _System implements DropSystem {
  final registered = <int, DropSink>{};
  final calls = <String>[];
  final taken = <int>{};
  bool sameThread = true;

  @override
  int windowOf(int viewId) => 100 + viewId;

  @override
  bool onWindowThread(int window) => sameThread;

  @override
  int register(int window, DropSink sink) {
    calls.add('register $window');
    if (taken.contains(window)) return dragDropAlreadyRegistered;
    registered[window] = sink;
    return 0;
  }

  @override
  String failure(int result) => 'failed $result';

  @override
  void revoke(int window) {
    calls.add('revoke $window');
    registered.remove(window);
  }

  // The stand-in's screen is the view at a scale of 1.
  @override
  Offset toView(int window, int x, int y) => Offset(x.toDouble(), y.toDouble());

  // What the window procedure does as the window is destroyed: the system lets go first, then the sink is told.
  void destroy(int window) {
    final sink = registered.remove(window);
    calls.add('destroyed $window');
    sink?.closing();
  }
}

final class _Clipboard implements ClipboardReader {
  ClipContents? next;
  int reads = 0;

  @override
  ClipContents? read({required bool withText}) {
    reads++;
    final clip = next;
    if (clip == null || (clip.hasText && !withText)) {
      return clip == null
          ? null
          : (hasText: clip.hasText, hasFiles: clip.hasFiles, files: const []);
    }
    return clip;
  }
}

final class _Throwing implements ClipboardReader {
  @override
  ClipContents? read({required bool withText}) => throw StateError('clipboard');
}

final class _File implements WindowFile {
  _File(this.name);
  @override
  final String name;
  @override
  String? get mimeType => null;
  @override
  int? get size => 0;
  @override
  String? get path => null;
  @override
  Future<Uint8List> readAsBytes() async => Uint8List(0);
}

// The colours of a decoded PNG, row by row, read with filter 0 (the one the encoder writes).
({int width, int height, int channels, Uint8List pixels}) _readPng(
  Uint8List png,
) {
  final data = ByteData.sublistView(png);
  var at = 8;
  late int width, height, channels;
  final idat = BytesBuilder();
  while (at < png.length) {
    final length = data.getUint32(at);
    final type = String.fromCharCodes(png.sublist(at + 4, at + 8));
    final body = png.sublist(at + 8, at + 8 + length);
    if (type == 'IHDR') {
      width = ByteData.sublistView(body).getUint32(0);
      height = ByteData.sublistView(body).getUint32(4);
      channels = body[9] == 6 ? 4 : 3;
    } else if (type == 'IDAT') {
      idat.add(body);
    }
    at += 12 + length;
  }
  final raw = Uint8List.fromList(zlib.decode(idat.toBytes()));
  final pixels = Uint8List(width * height * channels);
  for (var row = 0; row < height; row++) {
    final start = row * (width * channels + 1);
    expect(raw[start], 0, reason: 'filter of row $row');
    pixels.setAll(
      row * width * channels,
      raw.sublist(start + 1, start + 1 + width * channels),
    );
  }
  return (width: width, height: height, channels: channels, pixels: pixels);
}

// A DIB of [width] by 2 pixels: a BITMAPINFOHEADER of 40 bytes (or [header] bytes), then [extra], then the rows as given.
Uint8List _dib({
  required int width,
  required int height,
  required int bits,
  int compression = 0,
  int header = 40,
  List<int> extra = const [],
  required List<List<int>> rows,
  List<int> masks = const [],
}) {
  final head = ByteData(header)
    ..setUint32(0, header, Endian.little)
    ..setInt32(4, width, Endian.little)
    ..setInt32(8, height, Endian.little)
    ..setUint16(12, 1, Endian.little)
    ..setUint16(14, bits, Endian.little)
    ..setUint32(16, compression, Endian.little);
  for (var at = 0; at < masks.length; at++) {
    head.setUint32(40 + at * 4, masks[at], Endian.little);
  }
  final stride = ((width * bits + 31) ~/ 32) * 4;
  final out = BytesBuilder()
    ..add(head.buffer.asUint8List())
    ..add(extra);
  for (final row in rows) {
    out.add([...row, ...List.filled(stride - row.length, 0)]);
  }
  return out.toBytes();
}

// A clipboard of [formats]; [busy] opens that fail first; what was called, in order.
final class _Calls implements ClipboardCalls {
  _Calls(this.formats, {this.busy = 0, this.text = 'words'});

  final Map<int, Uint8List> formats;
  final String text;
  int busy;
  int? throwOn;
  final log = <String>[];
  bool isOpen = false;

  @override
  int get pngFormat => 0xC100;

  @override
  bool open() {
    log.add('open');
    if (busy > 0) {
      busy--;
      return false;
    }
    return isOpen = true;
  }

  @override
  void close() {
    log.add('close');
    isOpen = false;
  }

  @override
  void wait() => log.add('wait');

  @override
  bool available(int format) =>
      formats.containsKey(format) ||
      (format == cfUnicodeText && text.isNotEmpty);

  @override
  bool textNotEmpty() {
    expect(isOpen, isTrue);
    return text.isNotEmpty;
  }

  @override
  Uint8List? data(int format) {
    expect(isOpen, isTrue);
    log.add('data $format');
    if (format == throwOn) throw StateError('broken');
    return formats[format];
  }

  @override
  String narrow(Uint8List bytes) => String.fromCharCodes(bytes);
}

void main() {
  group('the clipboard read for a paste', () {
    final dib = _dib(
      width: 1,
      height: 1,
      bits: 24,
      rows: [
        [0, 0, 255],
      ],
    );
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 9]);
    List<WindowFile> named(List<String> paths) => [
      for (final path in paths) _File(path),
    ];

    test('files come first, with their paths', () {
      final calls = _Calls({
        cfHdrop: _block([r'C:\a.txt']),
        0xC100: png,
      }, text: '');
      final clip = ClipboardFormats(
        calls,
        filesOf: named,
      ).read(withText: false)!;
      expect((clip.hasText, clip.hasFiles), (false, true));
      expect(clip.files.map((file) => file.name), [r'C:\a.txt']);
      expect(calls.log, ['open', 'data $cfHdrop', 'close']);
    });

    test('a PNG before a bitmap, as it was', () async {
      final calls = _Calls({0xC100: png, cfDib: dib}, text: '');
      final clip = ClipboardFormats(calls).read(withText: false)!;
      final picture = clip.files.single;
      expect(
        (picture.name, picture.mimeType, picture.path, picture.size),
        ('image.png', 'image/png', null, png.length),
      );
      expect(await picture.readAsBytes(), png);
    });

    test('a bitmap made into a PNG when read; an unreadable CF_DIBV5 gives way to CF_DIB', () async {
      final calls = _Calls({cfDibV5: Uint8List(12), cfDib: dib}, text: '');
      final clip = ClipboardFormats(calls).read(withText: false)!;
      expect(clip.files.single.size, isNull);
      final made = await clip.files.single.readAsBytes();
      expect(made.sublist(1, 4), 'PNG'.codeUnits);
      expect(calls.log, ['open', 'data $cfDibV5', 'data $cfDib', 'close']);
    });

    test('text alone never opens the clipboard', () {
      final calls = _Calls({});
      final clip = ClipboardFormats(calls).read(withText: true)!;
      expect(
        (clip.hasText, clip.hasFiles, clip.files.length),
        (true, false, 0),
      );
      expect(calls.log, isEmpty);
    });

    test('text and a picture: the picture is not copied unless asked for', () {
      final calls = _Calls({cfDib: dib});
      final without = ClipboardFormats(calls).read(withText: false)!;
      expect(
        (without.hasText, without.hasFiles, without.files.length),
        (true, true, 0),
      );
      expect(calls.log, ['open', 'close']);
      final withText = ClipboardFormats(calls).read(withText: true)!;
      expect(withText.files, hasLength(1));
    });

    test(
      'a clipboard another program holds is tried again briefly, then given up',
      () {
        final held = _Calls({cfDib: dib}, busy: 100);
        expect(ClipboardFormats(held).read(withText: false), isNull);
        expect(
          held.log.where((call) => call == 'open'),
          hasLength(ClipboardFormats.attempts),
        );
        expect(
          held.log.where((call) => call == 'wait'),
          hasLength(ClipboardFormats.attempts - 1),
        );
        expect(held.log, isNot(contains('close')));
        final moment = _Calls({cfDib: dib}, busy: 2, text: '');
        expect(
          ClipboardFormats(moment).read(withText: false)!.files,
          hasLength(1),
        );
      },
    );

    test('is closed when a read throws', () {
      final calls = _Calls({
        cfHdrop: _block([r'C:\a.txt']),
      }, text: '')..throwOn = cfHdrop;
      expect(
        () => ClipboardFormats(calls).read(withText: false),
        throwsStateError,
      );
      expect(calls.log.last, 'close');
      final broken = _Calls({cfHdrop: Uint8List(1)}, text: '');
      expect(ClipboardFormats(broken).read(withText: false)!.hasFiles, isFalse);
      expect(broken.log.last, 'close');
    });
  });

  group('a folder dropped or pasted', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('caney folder'));
    tearDown(() => folder.deleteSync(recursive: true));

    test(
      'is given with its path and no size; its bytes cannot be read',
      () async {
        File('${folder.path}${Platform.pathSeparator}inside.txt')
            .writeAsStringSync('x');
        final files = desktopFilesOf([folder.path]);
        expect(files, hasLength(1));
        final given = files.single;
        expect(given.path, folder.path);
        expect(given.name, folder.path.split(Platform.pathSeparator).last);
        expect(given.size, isNull);
        expect(given.mimeType, isNull);
        expect(FileSystemEntity.isDirectorySync(given.path!), isTrue);
        await expectLater(
          given.readAsBytes(),
          throwsA(isA<FileSystemException>()),
        );
      },
    );
  });

  group('a CF_HDROP block', () {
    test('gives its paths, long ones and names outside ASCII included', () {
      final long =
          'C:\\${List.filled(40, 'folder name').join('\\')}\\a file.txt';
      expect(long.length, greaterThan(260));
      final names = [
        r'C:\a.txt',
        r'D:\Ñandú\日本語 ✓.pdf',
        long,
        r'\\server\share\x 😀.png',
      ];
      expect(dropFilesOf(_block(names)), names);
    });

    test('of narrow names is read with the decoder given', () {
      expect(
        dropFilesOf(
          _block([r'C:\a.txt', r'C:\b c.txt'], wide: false),
          narrow: (bytes) => String.fromCharCodes(bytes),
        ),
        [r'C:\a.txt', r'C:\b c.txt'],
      );
    });

    test(
      'that is cut short or empty gives what it holds, never past its end',
      () {
        final whole = _block([r'C:\one.txt', r'C:\two.txt']);
        expect(dropFilesOf(whole.sublist(0, whole.length - 4)), [
          r'C:\one.txt',
          r'C:\two.txt',
        ]);
        expect(dropFilesOf(whole.sublist(0, 20 + 8)), [r'C:\o']);
        expect(dropFilesOf(_block([])), isEmpty);
        expect(dropFilesOf(Uint8List(8)), isEmpty);
        final pastEnd = Uint8List.fromList(whole)
          ..buffer.asByteData().setUint32(0, 9999, Endian.little);
        expect(dropFilesOf(pastEnd), isEmpty);
      },
    );
  });

  group('a point of the screen', () {
    test('is the view\'s logical point at the window\'s scale', () {
      expect(
        viewPointOf(x: 500, y: 300, clientX: 100, clientY: 50, dpi: 96),
        const Offset(400, 250),
      );
      expect(
        viewPointOf(x: 500, y: 300, clientX: 100, clientY: 50, dpi: 144),
        Offset(400 / 1.5, 250 / 1.5),
      );
      expect(
        viewPointOf(x: 500, y: 300, clientX: 100, clientY: 50, dpi: 192),
        const Offset(200, 125),
      );
    });

    test(
      'follows a window moved to a screen of another scale, left of the first',
      () {
        expect(
          viewPointOf(x: -1800, y: 120, clientX: -1920, clientY: 0, dpi: 120),
          const Offset(96, 96),
        );
      },
    );

    test('with no scale is read at 96', () {
      expect(
        viewPointOf(x: 10, y: 10, clientX: 0, clientY: 0, dpi: 0),
        const Offset(10, 10),
      );
    });
  });

  group('a DIB made into a PNG', () {
    test('24 bits, bottom-up: the last row in memory is the top', () {
      // Blue, green, red bytes; row 0 in memory is the bottom row.
      final dib = _dib(
        width: 2,
        height: 2,
        bits: 24,
        rows: [
          [0, 0, 255, 0, 255, 0], // bottom: red, green
          [255, 0, 0, 255, 255, 255], // top: blue, white
        ],
      );
      final png = _readPng(pngOfDib(dib)!);
      expect((png.width, png.height, png.channels), (2, 2, 3));
      expect(png.pixels, [0, 0, 255, 255, 255, 255, 255, 0, 0, 0, 255, 0]);
    });

    test('24 bits, top-down (a negative height)', () {
      final dib = _dib(
        width: 1,
        height: -2,
        bits: 24,
        rows: [
          [0, 0, 255],
          [255, 0, 0],
        ],
      );
      expect(_readPng(pngOfDib(dib)!).pixels, [255, 0, 0, 0, 0, 255]);
    });

    test('32 bits with alpha keeps it, and with every alpha 0 is opaque', () {
      final withAlpha = _dib(
        width: 2,
        height: 1,
        bits: 32,
        rows: [
          [10, 20, 30, 128, 1, 2, 3, 255],
        ],
      );
      final png = _readPng(pngOfDib(withAlpha)!);
      expect(png.channels, 4);
      expect(png.pixels, [30, 20, 10, 128, 3, 2, 1, 255]);
      final noAlpha = _dib(
        width: 1,
        height: 1,
        bits: 32,
        rows: [
          [10, 20, 30, 0],
        ],
      );
      expect(_readPng(pngOfDib(noAlpha)!).pixels, [30, 20, 10]);
    });

    test(
      '32 bits of a version 5 header with bit fields (red and blue swapped)',
      () {
        final dib = _dib(
          width: 1,
          height: 1,
          bits: 32,
          compression: 3,
          header: 124,
          masks: [0x000000FF, 0x0000FF00, 0x00FF0000, 0xFF000000],
          rows: [
            [200, 100, 50, 255],
          ],
        );
        expect(_readPng(pngOfDib(dib)!).pixels, [200, 100, 50]);
      },
    );

    test(
      '16 bits, 5-6-5 bit fields after a 40-byte header, and 5-5-5 by default',
      () {
        final masks = ByteData(12)
          ..setUint32(0, 0xF800, Endian.little)
          ..setUint32(4, 0x07E0, Endian.little)
          ..setUint32(8, 0x001F, Endian.little);
        final rgb565 = _dib(
          width: 1,
          height: 1,
          bits: 16,
          compression: 3,
          extra: masks.buffer.asUint8List(),
          rows: [
            [0x00, 0xF8], // pure red
          ],
        );
        expect(_readPng(pngOfDib(rgb565)!).pixels, [255, 0, 0]);
        final rgb555 = _dib(
          width: 1,
          height: 1,
          bits: 16,
          rows: [
            [0xE0, 0x03], // pure green
          ],
        );
        expect(_readPng(pngOfDib(rgb555)!).pixels, [0, 255, 0]);
      },
    );

    test('8, 4 and 1 bits through the palette', () {
      final palette = [
        0,
        0,
        0,
        0,
        255,
        255,
        255,
        0,
        0,
        0,
        255,
        0,
      ]; // black, white, red (B, G, R, 0)
      final eight = _dib(
        width: 3,
        height: 1,
        bits: 8,
        extra: [...palette, ...List.filled(253 * 4, 0)],
        rows: [
          [2, 1, 0],
        ],
      );
      expect(_readPng(pngOfDib(eight)!).pixels, [
        255,
        0,
        0,
        255,
        255,
        255,
        0,
        0,
        0,
      ]);
      final four = _dib(
        width: 3,
        height: 1,
        bits: 4,
        extra: [...palette, ...List.filled(13 * 4, 0)],
        rows: [
          [0x21, 0x00],
        ],
      );
      expect(_readPng(pngOfDib(four)!).pixels, [
        255,
        0,
        0,
        255,
        255,
        255,
        0,
        0,
        0,
      ]);
      final one = _dib(
        width: 3,
        height: 1,
        bits: 1,
        extra: palette.sublist(0, 8),
        rows: [
          [0xA0],
        ],
      );
      expect(_readPng(pngOfDib(one)!).pixels, [
        255,
        255,
        255,
        0,
        0,
        0,
        255,
        255,
        255,
      ]);
    });

    test('that holds a PNG gives it as it is', () {
      final inner = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);
      final head = _dib(
        width: 1,
        height: 1,
        bits: 0,
        compression: 5,
        rows: const [],
      );
      expect(pngOfDib(Uint8List.fromList([...head, ...inner])), inner);
    });

    test(
      'is null for what it cannot read: run-length, JPEG, a short block',
      () {
        expect(
          pngOfDib(
            _dib(width: 1, height: 1, bits: 8, compression: 1, rows: const []),
          ),
          isNull,
        );
        expect(
          pngOfDib(
            _dib(width: 1, height: 1, bits: 24, compression: 4, rows: const []),
          ),
          isNull,
        );
        expect(
          pngOfDib(
            _dib(
              width: 4,
              height: 4,
              bits: 24,
              rows: [
                [1, 2, 3],
              ],
            ),
          ),
          isNull,
        );
        expect(pngOfDib(Uint8List(10)), isNull);
        expect(dibReadable(Uint8List(10)), isFalse);
      },
    );

    testWidgets('is a PNG that Flutter decodes', (tester) async {
      final dib = _dib(
        width: 2,
        height: 1,
        bits: 24,
        rows: [
          [0, 0, 255, 255, 0, 0],
        ],
      );
      await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(pngOfDib(dib)!);
        final frame = await codec.getNextFrame();
        expect((frame.image.width, frame.image.height), (2, 1));
        final pixels = (await frame.image.toByteData())!.buffer.asUint8List();
        expect(pixels, [255, 0, 0, 255, 0, 0, 255, 255]);
        frame.image.dispose();
        codec.dispose();
      });
    });
  });

  group('drops', () {
    late _System system;
    late DesktopFiles files;
    final said = <String>[];

    setUp(() {
      said.clear();
      system = _System();
      files = DesktopFiles(
        drops: system,
        clipboard: _Clipboard(),
        say: said.add,
        filesOf: (paths) => [for (final path in paths) _File(path)],
      );
      desktopFilesForTesting = files;
    });
    tearDown(() => desktopFilesForTesting = null);

    Widget areas({
      required List<String> log,
      bool inner = true,
      bool outer = true,
      bool hideInner = false,
    }) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: outer
            ? FileDropArea(
                onFiles: (got) =>
                    log.add('outer ${got.map((f) => f.name).join(',')}'),
                builder: (context, over, child) {
                  log.add('outer over $over');
                  return child;
                },
                child: SizedBox(
                  width: 300,
                  height: 300,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: inner
                        ? Offstage(
                            offstage: hideInner,
                            child: FileDropArea(
                              onFiles: (got) => log.add(
                                'inner ${got.map((f) => f.name).join(',')}',
                              ),
                              builder: (context, over, child) {
                                log.add('inner over $over');
                                return child;
                              },
                              child: const SizedBox(width: 100, height: 100),
                            ),
                          )
                        : const SizedBox(),
                  ),
                ),
              )
            : const SizedBox(),
      ),
    );

    int window(WidgetTester tester) => 100 + tester.view.viewId;

    testWidgets(
      'registers once for the window, and lets go with the last area',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        expect(system.calls, ['register ${window(tester)}']);
        await tester.pumpWidget(areas(log: log, inner: false));
        expect(system.calls, ['register ${window(tester)}']);
        await tester.pumpWidget(areas(log: log, inner: false, outer: false));
        expect(system.calls, [
          'register ${window(tester)}',
          'revoke ${window(tester)}',
        ]);
        await tester.pumpWidget(areas(log: log));
        expect(system.calls.last, 'register ${window(tester)}');
      },
    );

    testWidgets(
      'the point decides: the innermost area there takes the drop, once',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        final sink = system.registered[window(tester)]!;
        log.clear();
        expect(
          sink.enter(_Data([r'C:\a.txt']), 50, 50, dropEffectCopy | 2),
          dropEffectCopy,
        );
        await tester.pump();
        expect(log, ['inner over true']);
        log.clear();
        expect(sink.over(200, 200, dropEffectCopy), dropEffectCopy);
        await tester.pump();
        expect(log, unorderedEquals(['inner over false', 'outer over true']));
        log.clear();
        expect(sink.over(50, 50, dropEffectCopy), dropEffectCopy);
        expect(
          sink.drop(_Data([r'C:\a.txt', r'C:\b.txt']), 50, 50, dropEffectCopy),
          dropEffectCopy,
        );
        await tester.pump();
        expect(log.where((line) => !line.contains('over')), [
          r'inner C:\a.txt,C:\b.txt',
        ]);
        expect(log.last, isNot(contains('true')));
      },
    );

    testWidgets(
      'outside every area, or with no files, the effect is none and nothing is told',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        final sink = system.registered[window(tester)]!;
        log.clear();
        expect(
          sink.enter(_Data([r'C:\a.txt']), 500, 500, dropEffectCopy),
          dropEffectNone,
        );
        expect(
          sink.drop(_Data([r'C:\a.txt']), 500, 500, dropEffectCopy),
          dropEffectNone,
        );
        expect(sink.enter(_Data([]), 50, 50, dropEffectCopy), dropEffectNone);
        expect(sink.over(50, 50, dropEffectCopy), dropEffectNone);
        expect(sink.drop(_Data([]), 50, 50, dropEffectCopy), dropEffectNone);
        await tester.pump();
        expect(log, isEmpty);
      },
    );

    testWidgets(
      'only what the source allows: a source that does not copy gets none',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        final sink = system.registered[window(tester)]!;
        log.clear();
        expect(sink.enter(_Data([r'C:\a.txt']), 50, 50, 2), dropEffectNone);
        expect(sink.drop(_Data([r'C:\a.txt']), 50, 50, 2 | 4), dropEffectNone);
        await tester.pump();
        expect(log, isEmpty);
      },
    );

    testWidgets('leaving tells the area it is no longer over', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(areas(log: log));
      final sink = system.registered[window(tester)]!;
      sink.enter(_Data([r'C:\a.txt']), 50, 50, dropEffectCopy);
      await tester.pump();
      log.clear();
      sink.leave();
      await tester.pump();
      expect(log, ['inner over false']);
    });

    testWidgets('a hidden area takes nothing: the one under it does', (
      tester,
    ) async {
      final log = <String>[];
      await tester.pumpWidget(areas(log: log, hideInner: true));
      final sink = system.registered[window(tester)]!;
      log.clear();
      expect(
        sink.drop(_Data([r'C:\a.txt']), 50, 50, dropEffectCopy),
        dropEffectCopy,
      );
      expect(log.where((line) => !line.contains('over')), [r'outer C:\a.txt']);
    });

    testWidgets(
      'a window that has a target already is left alone and said once',
      (tester) async {
        system.taken.add(window(tester));
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        await tester.pumpWidget(areas(log: log, inner: false, outer: false));
        await tester.pumpWidget(areas(log: log));
        expect(
          system.calls.where((call) => call.startsWith('revoke')),
          isEmpty,
        );
        expect(said, hasLength(1));
        expect(said.single, contains('another'));
      },
    );

    testWidgets(
      'a window whose thread is not Dart\'s is refused once, in a sentence',
      (tester) async {
        system.sameThread = false;
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        await tester.pumpWidget(areas(log: log, inner: false, outer: false));
        await tester.pumpWidget(areas(log: log));
        expect(system.calls, isEmpty);
        expect(said, hasLength(1));
        expect(said.single, contains('thread'));
      },
    );

    testWidgets(
      'the window closing during a drag tells the area, and nothing is revoked twice',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        final sink = system.registered[window(tester)]!;
        sink.enter(_Data([r'C:\a.txt']), 50, 50, dropEffectCopy);
        await tester.pump();
        log.clear();
        system.destroy(window(tester));
        await tester.pump();
        expect(log, ['inner over false']);
        await tester.pumpWidget(areas(log: log, inner: false, outer: false));
        expect(system.calls, [
          'register ${window(tester)}',
          'destroyed ${window(tester)}',
        ]);
      },
    );

    testWidgets(
      'an area that goes during a drag is not told, and the next drag is fine',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        final sink = system.registered[window(tester)]!;
        sink.enter(_Data([r'C:\a.txt']), 50, 50, dropEffectCopy);
        await tester.pumpWidget(areas(log: log, inner: false));
        log.clear();
        expect(
          sink.drop(_Data([r'C:\a.txt']), 50, 50, dropEffectCopy),
          dropEffectCopy,
        );
        expect(log.where((line) => !line.contains('over')), [
          r'outer C:\a.txt',
        ]);
      },
    );

    testWidgets('an area set to take nothing lets go, and its over is false', (
      tester,
    ) async {
      final log = <String>[];
      Widget one(bool enabled) => Directionality(
        textDirection: TextDirection.ltr,
        child: FileDropArea(
          enabled: enabled,
          onFiles: (got) => log.add('got'),
          builder: (context, over, child) {
            log.add('over $over');
            return child;
          },
          child: const SizedBox.expand(),
        ),
      );
      await tester.pumpWidget(one(true));
      system.registered[window(tester)]!.enter(
        _Data([r'C:\a.txt']),
        5,
        5,
        dropEffectCopy,
      );
      await tester.pump();
      log.clear();
      await tester.pumpWidget(one(false));
      expect(log, ['over false']);
      expect(system.calls.last, 'revoke ${window(tester)}');
    });

    testWidgets(
      'an app\'s error in onFiles reaches the caller, not the area\'s state',
      (tester) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: FileDropArea(
              onFiles: (_) => throw StateError('the app'),
              child: const SizedBox.expand(),
            ),
          ),
        );
        final sink = system.registered[window(tester)]!;
        expect(
          () => sink.drop(_Data([r'C:\a.txt']), 5, 5, dropEffectCopy),
          throwsStateError,
        );
        expect(
          sink.enter(_Data([r'C:\a.txt']), 5, 5, dropEffectCopy),
          dropEffectCopy,
        );
      },
    );

    testWidgets(
      'an app\'s onFiles that closes the window inside the drop: the drop is answered, the area told once, nothing after',
      (tester) async {
        final log = <String>[];
        late int id;
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: FileDropArea(
              onFiles: (files) {
                log.add('dropped ${files.length}');
                system.destroy(id);
              },
              builder: (context, over, child) {
                log.add('over $over');
                return child;
              },
              child: const SizedBox.expand(),
            ),
          ),
        );
        id = window(tester);
        final sink = system.registered[id]!;
        expect(
          sink.enter(_Data([r'C:\a.txt']), 5, 5, dropEffectCopy),
          dropEffectCopy,
        );
        await tester.pump();
        expect(
          sink.drop(_Data([r'C:\a.txt']), 5, 5, dropEffectCopy),
          dropEffectCopy,
        );
        await tester.pump();
        expect(log.where((line) => line.startsWith('dropped')), ['dropped 1']);
        expect(log.last, 'over false');
        expect(system.registered, isEmpty);
        expect(
          system.calls.where((call) => call.startsWith('revoke')),
          isEmpty,
        );
        // The area that stays in the tree after its window went registers nothing again.
        await tester.pumpWidget(const SizedBox());
        expect(system.calls.last, 'destroyed $id');
      },
    );
  });

  group('pastes', () {
    late _Clipboard clipboard;
    final calls = <MethodCall>[];

    setUp(() {
      clipboard = _Clipboard();
      calls.clear();
      desktopFilesForTesting = DesktopFiles(
        drops: _System(),
        clipboard: clipboard,
        say: (_) {},
      );
    });
    tearDown(() => desktopFilesForTesting = null);

    // A field inside one area, itself inside another; the system clipboard holds "typed" as text.
    Future<({TextEditingController text, List<String> log})> pumpField(
      WidgetTester tester, {
      bool innerAlsoWithText = false,
    }) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          calls.add(call);
          if (call.method == 'Clipboard.getData') return {'text': 'typed'};
          if (call.method == 'Clipboard.hasStrings') return {'value': true};
          return null;
        },
      );
      final text = TextEditingController();
      final focus = FocusNode();
      final log = <String>[];
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xFF000000),
          builder: (context, _) => FilePasteArea(
            onFiles: (got) =>
                log.add('outer ${got.map((f) => f.name).join(',')}'),
            child: FilePasteArea(
              alsoWithText: innerAlsoWithText,
              onFiles: (got) =>
                  log.add('inner ${got.map((f) => f.name).join(',')}'),
              child: EditableText(
                controller: text,
                focusNode: focus,
                style: const TextStyle(),
                cursorColor: const Color(0xFF000000),
                backgroundCursorColor: const Color(0xFF000000),
              ),
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      addTearDown(() {
        text.dispose();
        focus.dispose();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });
      return (text: text, log: log);
    }

    Future<void> ctrlV(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    testWidgets(
      'files alone: the innermost area gets them, and the field gets nothing',
      (tester) async {
        final field = await pumpField(tester);
        clipboard.next = (
          hasText: false,
          hasFiles: true,
          files: [_File('a.png')],
        );
        await ctrlV(tester);
        expect(field.log, ['inner a.png']);
        expect(field.text.text, isEmpty);
        expect(
          calls.where((call) => call.method == 'Clipboard.getData'),
          isEmpty,
        );
      },
    );

    testWidgets('Shift+Insert is a paste too', (tester) async {
      final field = await pumpField(tester);
      clipboard.next = (
        hasText: false,
        hasFiles: true,
        files: [_File('a.png')],
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.insert);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(field.log, ['inner a.png']);
    });

    testWidgets('text alone: the field pastes it, and no area gets anything', (
      tester,
    ) async {
      final field = await pumpField(tester);
      clipboard.next = (hasText: true, hasFiles: false, files: const []);
      await ctrlV(tester);
      expect(field.log, isEmpty);
      expect(field.text.text, 'typed');
    });

    testWidgets(
      'text and a picture: the text goes in, the picture only with alsoWithText',
      (tester) async {
        final without = await pumpField(tester);
        clipboard.next = (
          hasText: true,
          hasFiles: true,
          files: [_File('image.png')],
        );
        await ctrlV(tester);
        expect(without.log, isEmpty);
        expect(without.text.text, 'typed');

        final withText = await pumpField(tester, innerAlsoWithText: true);
        await ctrlV(tester);
        expect(withText.log, ['inner image.png']);
        expect(withText.text.text, 'typed');
      },
    );

    testWidgets(
      'a clipboard another program holds pastes no files, and the field still tries',
      (tester) async {
        final field = await pumpField(tester);
        clipboard.next = null;
        await ctrlV(tester);
        expect(field.log, isEmpty);
        expect(clipboard.reads, 1);
        expect(field.text.text, 'typed');
      },
    );

    testWidgets(
      'a clipboard that cannot be read is reported, and the field still tries',
      (tester) async {
        desktopFilesForTesting = DesktopFiles(
          drops: _System(),
          clipboard: _Throwing(),
          say: (_) {},
        );
        final field = await pumpField(tester);
        await ctrlV(tester);
        expect(tester.takeException(), isStateError);
        expect(field.text.text, 'typed');
      },
    );

    testWidgets(
      'an area\'s error in onFiles is reported, and the paste is still kept from the field',
      (tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => null,
        );
        final text = TextEditingController();
        final focus = FocusNode();
        addTearDown(text.dispose);
        addTearDown(focus.dispose);
        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xFF000000),
            builder: (context, _) => FilePasteArea(
              onFiles: (_) => throw StateError('the app'),
              child: EditableText(
                controller: text,
                focusNode: focus,
                style: const TextStyle(),
                cursorColor: const Color(0xFF000000),
                backgroundCursorColor: const Color(0xFF000000),
              ),
            ),
          ),
        );
        focus.requestFocus();
        await tester.pump();
        clipboard.next = (
          hasText: false,
          hasFiles: true,
          files: [_File('a.png')],
        );
        await ctrlV(tester);
        expect(tester.takeException(), isStateError);
        expect(text.text, isEmpty);
      },
    );

    testWidgets('V alone, or with Alt, is not a paste', (tester) async {
      final field = await pumpField(tester);
      clipboard.next = (
        hasText: false,
        hasFiles: true,
        files: [_File('a.png')],
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(field.log, isEmpty);
      expect(clipboard.reads, 0);
    });

    testWidgets('with the focus outside every area nothing is read', (
      tester,
    ) async {
      await pumpField(tester);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      clipboard.next = (
        hasText: false,
        hasFiles: true,
        files: [_File('a.png')],
      );
      await ctrlV(tester);
      expect(clipboard.reads, 0);
    });
  });
}
