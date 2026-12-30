import 'dart:async';
import 'dart:ui' as ui;

import 'package:caney/pictures.dart';
import 'package:caney/src/pictures/budget.dart';
import 'package:caney/src/pictures/provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'made_pictures.dart';

/// An engine that says which frames it is decoding, and finishes one when the test says.
class _Engine {
  final decoding = <Completer<ui.FrameInfo>>[];

  Future<ui.Codec> open(
    Uint8List bytes, {
    required int width,
    required int height,
    int target = 128,
  }) => decodeSafeBytes(
    bytes: bytes,
    limits: const PictureLimits(),
    targetWidth: target,
    targetHeight: target,
    fit: BoxFit.contain,
    decode: (buffer, {getTargetSize}) async {
      buffer.dispose();
      getTargetSize!(width, height);
      return _Codec(this);
    },
  );
}

class _Codec implements ui.Codec {
  _Codec(this.engine);

  final _Engine engine;

  @override
  int get frameCount => 1;

  @override
  int get repetitionCount => 0;

  @override
  Future<ui.FrameInfo> getNextFrame() {
    final frame = Completer<ui.FrameInfo>();
    engine.decoding.add(frame);
    return frame.future;
  }

  @override
  void dispose() {}
}

Future<void> _turn() => Future<void>.delayed(const Duration(milliseconds: 20));

void _finish(_Engine engine) =>
    engine.decoding.removeAt(0).completeError(StateError('done'));

Uint8List _png(int width, int height) {
  final bytes = manyChunkPng(0);
  bytes.setAll(16, [...be32(width), ...be32(height)]);
  return bytes;
}

/// A JPEG of three components up to its first scan, which holds [scanned] of them.
Uint8List _jpeg(int width, int height, {int sof = 0xc0, int scanned = 3}) =>
    Uint8List.fromList([
      0xff, 0xd8, 0xff, sof, 0, 17, 8, ...be16(height), ...be16(width), 3, //
      for (var i = 1; i <= 3; i++) ...[i, 0x11, 0],
      0xff, 0xda, 0, 6 + 2 * scanned, scanned,
      for (var i = 1; i <= scanned; i++) ...[i, 0],
      0, 63, 0,
    ]);

/// A frame as an engine answers one.
class _Frame implements ui.FrameInfo {
  _Frame(this.image);

  @override
  final ui.Image image;

  @override
  Duration get duration => Duration.zero;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(forgetPictureDecodes);

  test('decodes at once hold 32 million pixels between them', () async {
    final engine = _Engine();
    for (var i = 0; i < 3; i++) {
      final codec = await engine.open(
        _png(4000, 4000),
        width: 4000,
        height: 4000,
      );
      codec.getNextFrame().ignore();
    }
    await _turn();
    expect(engine.decoding, hasLength(2));
    _finish(engine);
    await _turn();
    expect(engine.decoding, hasLength(2));
  });

  test('one larger than that decodes alone', () async {
    final engine = _Engine();
    for (final (width, height) in [(1000, 1000), (8000, 6000), (10, 10)]) {
      final codec = await engine.open(
        _png(width, height),
        width: width,
        height: height,
      );
      codec.getNextFrame().ignore();
    }
    await _turn();
    expect(engine.decoding, hasLength(1));
    _finish(engine);
    await _turn();
    // The large one, and nothing beside it.
    expect(engine.decoding, hasLength(1));
    _finish(engine);
    await _turn();
    expect(engine.decoding, hasLength(1));
  });

  /// How many of four JPEGs of 16 million pixels, asked for small, decode at once.
  Future<int> atOnce(Uint8List jpeg) async {
    final engine = _Engine();
    for (var i = 0; i < 4; i++) {
      final codec = await engine.open(jpeg, width: 4000, height: 4000);
      codec.getNextFrame().ignore();
    }
    await _turn();
    return engine.decoding.length;
  }

  test('a JPEG decoded small counts as small as it is', () async {
    expect(await atOnce(_jpeg(4000, 4000)), 4);
  });

  test(
    'a progressive JPEG counts whole: it is held while it is read',
    () async {
      expect(await atOnce(_jpeg(4000, 4000, sof: 0xc2, scanned: 1)), 2);
    },
  );

  test('so does a sequential one of more scans than one', () async {
    expect(await atOnce(_jpeg(4000, 4000, scanned: 1)), 2);
  });

  test('a disposed animation gives its turn back once', () async {
    final engine = _Engine();
    final codec = await engine.open(
      _png(4000, 5000),
      width: 4000,
      height: 5000,
    );
    codec.getNextFrame().ignore();
    await _turn();
    final answer = engine.decoding.removeAt(0);
    codec.dispose();
    codec.dispose();
    // It answers all the same, after all: the frame is let go.
    final image = await createTestImage(width: 1, height: 1);
    await _turn();
    answer.complete(_Frame(image));
    await _turn();
    expect(image.debugDisposed, isTrue);
    for (var i = 0; i < 2; i++) {
      final next = await engine.open(
        _png(4000, 5000),
        width: 4000,
        height: 5000,
      );
      next.getNextFrame().ignore();
    }
    await _turn();
    expect(engine.decoding, hasLength(1));
  });

  for (final brand in ['avif', 'heic']) {
    test('Android decodes a $brand as it opens it, so in its turn', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final engine = _Engine();
      final held = await engine.open(
        _png(4000, 5000),
        width: 4000,
        height: 5000,
      );
      held.getNextFrame().ignore();
      await _turn();
      var opened = false;
      final waiting = decodeSafeBytes(
        bytes: madeHeif(brand, sizes: [(4000, 5000)]),
        limits: const PictureLimits(),
        targetWidth: 128,
        targetHeight: 128,
        fit: BoxFit.contain,
        decode: (buffer, {getTargetSize}) async {
          opened = true;
          buffer.dispose();
          getTargetSize!(4000, 5000);
          return _Codec(engine);
        },
      );
      await _turn();
      expect(opened, isFalse);
      _finish(engine);
      await waiting;
      expect(opened, isTrue);
    });
  }
}
