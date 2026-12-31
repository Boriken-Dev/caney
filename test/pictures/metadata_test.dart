import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:caney/pictures.dart';
import 'package:caney/src/pictures/metadata.dart';
import 'package:flutter_test/flutter_test.dart';

import 'made_pictures.dart';

/// How [bytes] are drawn: each frame's size and pixels.
Future<List<List<Object>>> _drawn(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frames = <List<Object>>[];
  for (var i = 0; i < codec.frameCount; i++) {
    final image = (await codec.getNextFrame()).image;
    final data = await image.toByteData();
    frames.add([image.width, image.height, data!.buffer.asUint8List()]);
    image.dispose();
  }
  codec.dispose();
  return frames;
}

bool _says(Uint8List bytes, String text) =>
    String.fromCharCodes(bytes).contains(text);

Uint8List _stripped(Uint8List source) => withoutMetadata(source)!.bytes;

Future<FittedPicture> _fit(
  Uint8List source, {
  int maxBytes = 100000,
  int maxEdge = 100,
  bool keepMetadata = false,
  bool upright = false,
}) async {
  final answer = await fitPicture(
    source,
    maxBytes: maxBytes,
    maxEdge: maxEdge,
    keepMetadata: keepMetadata,
    upright: upright,
  );
  expect(answer, isA<FittedPicture>());
  return answer as FittedPicture;
}

void main() {
  final tagged = {
    'JPEG': taggedJpeg(),
    'PNG': taggedPng(),
    'WebP': taggedWebp(),
    'GIF': taggedGif(),
  };

  for (final MapEntry(key: kind, value: source) in tagged.entries) {
    testWidgets('$kind loses what it says beside its pixels', (tester) async {
      await tester.runAsync(() async {
        final out = _stripped(source);
        expect(_says(source, 'PLACE'), isTrue);
        expect(_says(out, 'PLACE'), isFalse);
        expect(await _drawn(out), await _drawn(source));
        // Nothing is left to take out, and the list is the same one.
        expect(_stripped(out), same(out));
      });
    });

    test('$kind cut at any length does not throw', () {
      for (var length = 0; length < source.length; length++) {
        final walked = withoutMetadata(
          Uint8List.fromList(source.sublist(0, length)),
        );
        if (walked != null) expect(_says(walked.bytes, 'PLACE'), isFalse);
      }
    });
  }

  test('a JPEG keeps its JFIF, colour profile and Adobe segments', () {
    final out = _stripped(taggedJpeg());
    for (final kept in ['JFIF', 'ICC_PROFILE', 'Adobe']) {
      expect(_says(out, kept), isTrue, reason: kept);
    }
    for (final gone in ['Exif', 'JFXX', 'MPF', 'Photoshop', 'xap']) {
      expect(_says(out, gone), isFalse, reason: gone);
    }
    expect(out.sublist(out.length - 2), [0xff, 0xd9]);
  });

  test('a GIF keeps its loop count', () {
    expect(_says(_stripped(taggedGif()), 'NETSCAPE2.0'), isTrue);
  });

  test('a WebP says in its head what is left of it', () {
    final out = _stripped(taggedWebp());
    final view = ByteData.sublistView(out);
    expect(view.getUint32(4, Endian.little), out.length - 8);
    expect(out[20] & 0x0c, 0);
  });

  for (final orientation in [3, 6]) {
    final turned = {
      'JPEG': taggedJpeg(orientation: orientation),
      'JPEG in big endian': taggedJpeg(orientation: orientation, big: true),
      'PNG': taggedPng(orientation: orientation),
      'WebP': taggedWebp(orientation: orientation),
    };
    for (final MapEntry(key: kind, value: source) in turned.entries) {
      testWidgets('$kind of orientation $orientation stays as it was drawn', (
        tester,
      ) async {
        await tester.runAsync(() async {
          final walked = withoutMetadata(source)!;
          expect(walked.orientation, orientation);
          expect(_says(walked.bytes, 'PLACE'), isFalse);
          final before = await _drawn(source);
          expect(await _drawn(walked.bytes), before);
          final fitted = await _fit(source);
          expect(
            (fitted.width, fitted.height),
            (before.first[0], before.first[1]),
          );
        });
      });
    }
  }

  test('an orientation no engine reads is not put where one would', () {
    // A WebP takes a bare TIFF, and a PNG only an eXIf ahead of its pixels.
    final webp = plainWebp(
      exif: [...'Exif'.codeUnits, 0, 0, ...exifTiff(6, 'PLACE')],
    );
    final png = greyPng(after: pngChunk('eXIf', exifTiff(6, 'PLACE')));
    for (final source in [webp, png]) {
      final walked = withoutMetadata(source)!;
      expect(walked.orientation, 1);
      expect(_says(walked.bytes, 'II'), isFalse);
    }
  });

  test('a progressive JPEG keeps its later scans', () {
    final source = Uint8List.fromList([
      0xff, 0xd8, //
      ...jpegSegment(0xda, [1, 1, 0, 0, 0, 0]), 0x11, 0xff, 0x00, 0xff, 0xd0, //
      ...jpegSegment(0xfe, 'PLACE'.codeUnits),
      ...jpegSegment(0xda, [1, 1, 0, 1, 63, 0]), 0x22, //
      0xff, 0xd9,
    ]);
    final out = _stripped(source);
    expect(out, hasLength(source.length - 9));
    expect(_says(out, 'PLACE'), isFalse);
  });

  test('what is none of the four has no answer', () {
    expect(withoutMetadata(Uint8List.fromList('BM123456'.codeUnits)), isNull);
    expect(withoutMetadata(Uint8List(0)), isNull);
  });

  testWidgets('fitPicture takes it out unless told to keep it', (tester) async {
    await tester.runAsync(() async {
      final source = taggedJpeg();
      final fitted = await _fit(source);
      expect(fitted.type, 'image/jpeg');
      expect(fitted.bytes, _stripped(source));
      expect((fitted.width, fitted.height), (16, 8));
      expect((await _fit(source, keepMetadata: true)).bytes, same(source));
      final clean = fitted.bytes;
      expect((await _fit(clean)).bytes, same(clean));
    });
  });

  testWidgets('a picture that fits without its metadata is not written anew', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final source = taggedJpeg();
      final length = _stripped(source).length;
      final fitted = await _fit(source, maxBytes: length);
      expect(fitted.type, 'image/jpeg');
      expect(fitted.bytes, hasLength(length));
    });
  });

  // Where each pixel of the upright picture stands in the stored one, by EXIF orientation.
  (int, int) stored(int orientation, int x, int y) => switch (orientation) {
    2 => (15 - x, y),
    3 => (15 - x, 7 - y),
    4 => (x, 7 - y),
    5 => (y, x),
    6 => (y, 7 - x),
    7 => (15 - y, 7 - x),
    8 => (15 - y, x),
    _ => (x, y),
  };

  testWidgets('upright writes a turned picture anew, turned', (tester) async {
    await tester.runAsync(() async {
      int value(int x, int y) => y * 16 + x;
      for (var orientation = 2; orientation <= 8; orientation++) {
        final source = greyPng(
          at: value,
          before: pngChunk('eXIf', exifTiff(orientation, 'PLACE')),
        );
        final fitted = await _fit(source, upright: true, keepMetadata: true);
        final side = orientation >= 5;
        final (width, height) = side ? (8, 16) : (16, 8);
        expect((fitted.width, fitted.height), (width, height));
        expect(withoutMetadata(fitted.bytes)!.orientation, 1);
        expect(_says(fitted.bytes, 'PLACE'), isFalse);
        final pixels = (await _drawn(fitted.bytes)).single[2] as List<int>;
        expect(
          [for (var i = 0; i < pixels.length; i += 4) pixels[i]],
          [
            for (var y = 0; y < height; y++)
              for (var x = 0; x < width; x++)
                value(
                  stored(orientation, x, y).$1,
                  stored(orientation, x, y).$2,
                ),
          ],
          reason: 'orientation $orientation',
        );
      }
    });
  });

  testWidgets('upright turns a JPEG and a WebP, within the edge asked', (
    tester,
  ) async {
    await tester.runAsync(() async {
      for (final source in [
        taggedJpeg(orientation: 6),
        taggedWebp(orientation: 6),
      ]) {
        final fitted = await _fit(source, upright: true);
        expect(fitted.type, 'image/png');
        expect((fitted.width, fitted.height), (8, 16));
        expect(withoutMetadata(fitted.bytes)!.orientation, 1);
        final small = await _fit(source, upright: true, maxEdge: 8);
        expect((small.width, small.height), (4, 8));
      }
      // Without it, a scaled WebP is turned all the same: what is written anew has no EXIF to say so.
      final scaled = await _fit(taggedPng(orientation: 6), maxEdge: 8);
      expect((scaled.width, scaled.height), (4, 8));
    });
  });

  testWidgets('upright leaves one that is not turned as without it', (
    tester,
  ) async {
    await tester.runAsync(() async {
      for (final source in tagged.values) {
        expect(
          (await _fit(source, upright: true)).bytes,
          (await _fit(source)).bytes,
        );
        expect(
          (await _fit(source, upright: true, keepMetadata: true)).bytes,
          same(source),
        );
      }
    });
  });

  testWidgets('one that cannot be walked to its end is written anew', (
    tester,
  ) async {
    await tester.runAsync(() async {
      // A GIF without its end mark.
      final whole = twoFrameGif();
      final source = Uint8List.fromList(whole.sublist(0, whole.length - 1));
      expect(withoutMetadata(source), isNull);
      expect((await _fit(source)).type, 'image/png');
      expect((await _fit(source, keepMetadata: true)).bytes, same(source));
    });
  });
}
