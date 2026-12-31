import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:caney/appearance.dart';
import 'package:caney/pictures.dart';
import 'package:caney/shell.dart';
import 'package:caney/window_files.dart';
import 'package:flutter_test/flutter_test.dart';

import 'made_pictures.dart';

/// A PNG of [width] by [height] whose pixel at (x, y) is [at] of it, as RGBA.
Future<Uint8List> _png(
  int width,
  int height,
  (int, int, int, int) Function(int x, int y) at,
) async {
  final pixels = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final (r, g, b, a) = at(x, y);
      pixels.setAll((y * width + x) * 4, [r, g, b, a]);
    }
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    pixels,
    width,
    height,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  final image = await done.future;
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

/// What does not compress.
Future<Uint8List> _noise(int side) {
  final random = math.Random(1);
  int any() => random.nextInt(256);
  return _png(side, side, (_, _) => (any(), any(), any(), 255));
}

/// The size of the picture in [bytes] and its pixels, as RGBA.
Future<(int, int, Uint8List)> _decoded(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final image = (await codec.getNextFrame()).image;
  final data = await image.toByteData();
  final size = (image.width, image.height, data!.buffer.asUint8List());
  image.dispose();
  codec.dispose();
  return size;
}

/// A BMP of 2x2, red.
Uint8List _bmp() {
  final bytes = Uint8List(70);
  ByteData.sublistView(bytes)
    ..setUint16(0, 0x424d)
    ..setUint32(2, 70, Endian.little)
    ..setUint32(10, 54, Endian.little)
    ..setUint32(14, 40, Endian.little)
    ..setInt32(18, 2, Endian.little)
    ..setInt32(22, 2, Endian.little)
    ..setUint16(26, 1, Endian.little)
    ..setUint16(28, 24, Endian.little);
  for (final at in [54, 57, 62, 65]) {
    bytes[at + 2] = 255;
  }
  return bytes;
}

final class _File implements WindowFile {
  _File(this.name, this.bytes, {this.size});

  @override
  final String name;

  /// Null: it cannot be read.
  final Uint8List? bytes;

  @override
  final int? size;

  var reads = 0;

  @override
  String? get mimeType => 'image/png';

  @override
  String? get path => null;

  @override
  Future<Uint8List> readAsBytes() async {
    reads++;
    return bytes ?? (throw const FormatException('unreadable'));
  }
}

FittedPicture _fitted(FitAnswer answer) {
  expect(answer, isA<FittedPicture>());
  return answer as FittedPicture;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('fitPicture', () {
    test('gives the source itself where it fits', () async {
      final source = await _png(30, 20, (_, _) => (1, 2, 3, 255));
      final fitted = _fitted(
        await fitPicture(source, maxBytes: 100000, maxEdge: 30),
      );
      expect(identical(fitted.bytes, source), isTrue);
      expect((fitted.type, fitted.width, fitted.height), ('image/png', 30, 20));
    });

    test('scales to the longest edge, keeping its shape', () async {
      final source = await _png(200, 100, (_, _) => (9, 9, 9, 255));
      final fitted = _fitted(
        await fitPicture(source, maxBytes: 100000, maxEdge: 50),
      );
      expect((fitted.type, fitted.width, fitted.height), ('image/png', 50, 25));
      final (width, height, _) = await _decoded(fitted.bytes);
      expect((width, height), (50, 25));
    });

    test('scales further until the bytes fit', () async {
      final source = await _noise(500);
      expect(source.length, greaterThan(500000));
      final fitted = _fitted(
        await fitPicture(source, maxBytes: 300000, maxEdge: 4000),
      );
      expect(fitted.bytes.length, lessThanOrEqualTo(300000));
      expect(fitted.width, lessThan(500));
      expect(fitted.width, greaterThanOrEqualTo(256));
      expect(fitted.height, fitted.width);
    });

    test('says when it does not fit even scaled', () async {
      final source = await _noise(400);
      expect(
        await fitPicture(source, maxBytes: 500, maxEdge: 4000),
        PictureUnfit.tooLargeToFit,
      );
    });

    test('says what is not a picture', () async {
      for (final bytes in [
        Uint8List(0),
        Uint8List.fromList('hello there'.codeUnits),
        Uint8List.fromList('<svg xmlns="x"/>'.codeUnits),
        // Its head is a PNG's and the rest is not there.
        Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
        // A size, and nothing to draw.
        claimingPng(4000, 4000),
      ]) {
        expect(
          await fitPicture(bytes, maxBytes: 10, maxEdge: 10),
          PictureUnfit.notAPicture,
          reason: '${bytes.length} bytes',
        );
      }
    });

    test('refuses by the header what the limits refuse', () async {
      expect(
        await fitPicture(
          claimingPng(50000, 40000),
          maxBytes: 100000,
          maxEdge: 100,
        ),
        PictureUnfit.tooLargeToOpen,
      );
      final source = await _png(30, 20, (_, _) => (1, 2, 3, 255));
      for (final limits in [
        PictureLimits(maxBytes: source.length - 1),
        const PictureLimits(maxWidth: 29),
        const PictureLimits(maxPixels: 599),
      ]) {
        expect(
          await fitPicture(
            source,
            maxBytes: 100000,
            maxEdge: 100,
            limits: limits,
          ),
          PictureUnfit.tooLargeToOpen,
          reason: '$limits',
        );
      }
    });

    test('makes a bitmap a PNG', () async {
      final fitted = _fitted(
        await fitPicture(_bmp(), maxBytes: 100000, maxEdge: 100),
      );
      expect((fitted.type, fitted.width, fitted.height), ('image/png', 2, 2));
      final (_, _, pixels) = await _decoded(fitted.bytes);
      expect(pixels.sublist(0, 4), [255, 0, 0, 255]);
    });

    test('a photograph keeps the way up its EXIF says', () async {
      final source = greyJpeg(orientation: 6);
      final whole = _fitted(
        await fitPicture(source, maxBytes: 100000, maxEdge: 16),
      );
      expect(identical(whole.bytes, source), isTrue);
      expect((whole.type, whole.width, whole.height), ('image/jpeg', 8, 16));

      final small = _fitted(
        await fitPicture(source, maxBytes: 100000, maxEdge: 8),
      );
      expect((small.width, small.height), (4, 8));
      final (width, height, pixels) = await _decoded(small.bytes);
      expect((width, height), (4, 8));
      // The stored left half, dark, is on top.
      expect(pixels[0], lessThan(100));
      expect(pixels[pixels.length - 4], greaterThan(150));
    });

    test('keeps an animation that fits, and its first frame scaled', () async {
      final source = twoFrameGif();
      final whole = _fitted(
        await fitPicture(source, maxBytes: 100000, maxEdge: 2),
      );
      expect(identical(whole.bytes, source), isTrue);
      expect(whole.type, 'image/gif');

      final small = _fitted(
        await fitPicture(source, maxBytes: 100000, maxEdge: 1),
      );
      expect((small.type, small.width, small.height), ('image/png', 1, 1));
    });

    test('keeps transparency', () async {
      final source = await _png(
        40,
        40,
        (x, _) => (200, 0, 0, x < 20 ? 0 : 255),
      );
      final fitted = _fitted(
        await fitPicture(source, maxBytes: 100000, maxEdge: 10),
      );
      final (_, _, pixels) = await _decoded(fitted.bytes);
      expect(pixels[3], 0);
      expect(pixels[39], 255);
    });

    test('a limit that is none is the caller\'s fault', () {
      expect(
        () => fitPicture(Uint8List(1), maxBytes: 0, maxEdge: 1),
        throwsArgumentError,
      );
      expect(
        () => fitPicture(Uint8List(1), maxBytes: 1, maxEdge: 0),
        throwsArgumentError,
      );
    });

    test('says why in English and Spanish', () {
      for (final language in ['en', 'es']) {
        final ShellWords words = AppWords(language).shell;
        final said = [
          words.pictureNotAPicture,
          words.pictureTooLargeToOpen,
          words.pictureDoesNotFit,
        ];
        expect(said.toSet(), hasLength(3));
        if (language == 'en') {
          expect(said, [
            const ShellWords().pictureNotAPicture,
            const ShellWords().pictureTooLargeToOpen,
            const ShellWords().pictureDoesNotFit,
          ]);
        } else {
          expect(said.first, isNot(const ShellWords().pictureNotAPicture));
        }
      }
    });
  });

  group('picturesAmong', () {
    test('tells pictures by their first bytes, and names the rest', () async {
      final png = await _png(2, 2, (_, _) => (0, 0, 0, 255));
      final files = [
        _File('notes.png', Uint8List.fromList('plain words'.codeUnits)),
        _File('scan.dat', png),
        _File('gone.png', null),
        _File('note.txt', Uint8List.fromList('BM is a car'.codeUnits)),
        _File('shot', _bmp()),
        _File('moved.jpg', greyJpeg()),
      ];
      final found = await picturesAmong(files);
      expect(
        [for (final picture in found.pictures) picture.name],
        ['scan.dat', 'shot', 'moved.jpg'],
      );
      expect(identical(found.pictures.first.bytes, png), isTrue);
      expect(found.others, [
        (name: 'notes.png', why: PictureUnfit.notAPicture),
        (name: 'gone.png', why: PictureUnfit.notAPicture),
        (name: 'note.txt', why: PictureUnfit.notAPicture),
      ]);
    });

    test('reads none whose size is past the limits', () async {
      final big = _File('film.mkv', Uint8List(8), size: 100);
      final found = await picturesAmong([
        big,
      ], limits: const PictureLimits(maxBytes: 99));
      expect(big.reads, 0);
      expect(found.pictures, isEmpty);
      expect(found.others, [
        (name: 'film.mkv', why: PictureUnfit.tooLargeToOpen),
      ]);
    });
  });
}
