import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:caney/pictures.dart';
import 'package:caney/src/pictures/budget.dart';
import 'package:caney/src/pictures/provider.dart';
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

Uint8List _jpeg(int width, int height) => Uint8List.fromList([
  0xff, 0xd8, 0xff, 0xc0, 0, 11, 8, ...be16(height), ...be16(width), 1, 1, //
  0x11, 0,
]);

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

  test('a JPEG decoded small counts as small as it is', () async {
    final engine = _Engine();
    for (var i = 0; i < 4; i++) {
      final codec = await engine.open(
        _jpeg(4000, 4000),
        width: 4000,
        height: 4000,
      );
      codec.getNextFrame().ignore();
    }
    await _turn();
    expect(engine.decoding, hasLength(4));
  });
}
