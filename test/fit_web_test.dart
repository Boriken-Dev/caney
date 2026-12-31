@TestOn('browser')
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:caney/pictures.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pictures/made_pictures.dart';

/// A PNG of noise, opaque but for its left half where [clear].
Future<Uint8List> _noise(int side, {bool clear = false}) async {
  final random = math.Random(1);
  final pixels = Uint8List(side * side * 4);
  for (var i = 0; i < pixels.length; i += 4) {
    if (clear && (i ~/ 4) % side < side ~/ 2) continue;
    pixels.setAll(i, [
      random.nextInt(256),
      random.nextInt(256),
      random.nextInt(256),
      255,
    ]);
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    pixels,
    side,
    side,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  final image = await done.future;
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

void main() {
  test('a photograph that is scaled stays a JPEG, the way up it was', () async {
    final answer = await fitPicture(
      greyJpeg(orientation: 6),
      maxBytes: 100000,
      maxEdge: 8,
    );
    final fitted = answer as FittedPicture;
    expect((fitted.type, fitted.width, fitted.height), ('image/jpeg', 4, 8));
    expect(fitted.bytes.sublist(0, 3), [0xff, 0xd8, 0xff]);
    final codec = await ui.instantiateImageCodec(fitted.bytes);
    final image = (await codec.getNextFrame()).image;
    final pixels = (await image.toByteData())!.buffer.asUint8List();
    expect((image.width, image.height), (4, 8));
    expect(pixels[0], lessThan(100));
    expect(pixels[pixels.length - 4], greaterThan(150));
    image.dispose();
  });

  test('a picture without its metadata is drawn as it was', () async {
    Future<(int, int, List<int>)> drawn(Uint8List bytes) async {
      final codec = await ui.instantiateImageCodec(bytes);
      final image = (await codec.getNextFrame()).image;
      final data = await image.toByteData();
      return (image.width, image.height, data!.buffer.asUint8List());
    }

    // A browser turns a PNG by its EXIF and not a WebP: each keeps what says so.
    for (final source in [
      taggedJpeg(orientation: 6),
      taggedPng(orientation: 6),
      taggedWebp(orientation: 6),
    ]) {
      final fitted = await fitPicture(
        source,
        maxBytes: 100000,
        maxEdge: 100,
      ) as FittedPicture;
      expect(String.fromCharCodes(fitted.bytes), isNot(contains('PLACE')));
      final before = await drawn(source);
      final after = await drawn(fitted.bytes);
      expect((fitted.width, fitted.height), (before.$1, before.$2));
      expect((after.$1, after.$2), (before.$1, before.$2));
      expect(after.$3, before.$3);
    }
  });

  test('upright turns every kind, whether the browser would or not', () async {
    for (final source in [
      taggedJpeg(orientation: 6),
      taggedPng(orientation: 6),
      taggedWebp(orientation: 6),
    ]) {
      final fitted = await fitPicture(
        source,
        maxBytes: 100000,
        maxEdge: 100,
        upright: true,
      ) as FittedPicture;
      expect((fitted.width, fitted.height), (8, 16));
      final codec = await ui.instantiateImageCodec(fitted.bytes);
      final image = (await codec.getNextFrame()).image;
      expect((image.width, image.height), (8, 16));
      image.dispose();
    }
  });

  test('a PNG too large as one is written as a JPEG', () async {
    final source = await _noise(300);
    final answer = await fitPicture(source, maxBytes: 150000, maxEdge: 300);
    final fitted = answer as FittedPicture;
    expect(
      (fitted.type, fitted.width, fitted.height),
      ('image/jpeg', 300, 300),
    );
    expect(fitted.bytes.length, lessThanOrEqualTo(150000));
  });

  test('a picture with transparency stays a PNG', () async {
    final source = await _noise(300, clear: true);
    final answer = await fitPicture(source, maxBytes: 150000, maxEdge: 300);
    final fitted = answer as FittedPicture;
    expect(fitted.type, 'image/png');
    expect(fitted.width, lessThan(300));
  });
}
