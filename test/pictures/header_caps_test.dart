import 'dart:typed_data';

import 'package:caney/src/pictures/header.dart';
import 'package:flutter_test/flutter_test.dart';

import 'made_pictures.dart';

void main() {
  group('a header that cannot be read to its end is not read at all', () {
    test('a GIF with more blocks than are walked, hiding a larger frame', () {
      expect(
        inspectPictureHeader(hidingGif(1, 1)),
        const PictureHeader(format: PictureFormat.gif, width: 400, height: 400),
      );
      expect(inspectPictureHeader(hidingGif(70000, 1)), isNull);
    });

    test('a PNG with more chunks than are walked', () {
      expect(inspectPictureHeader(manyChunkPng(10))?.width, 1);
      expect(inspectPictureHeader(manyChunkPng(70000)), isNull);
    });

    test('a WebP with more chunks than are walked', () {
      expect(inspectPictureHeader(manyChunkWebp(10))?.width, 1);
      expect(inspectPictureHeader(manyChunkWebp(70000)), isNull);
    });
  });

  group('AVIF and HEIF', () {
    test('the largest ispe is the size', () {
      for (final brand in ['avif', 'heic', 'mif1']) {
        final header = inspectPictureHeader(
          madeHeif(brand, sizes: [(64, 48), (60000, 50000), (8, 8)]),
        );
        expect(header?.format, PictureFormat.heif, reason: brand);
        expect((header?.width, header?.height), (60000, 50000), reason: brand);
      }
    });

    test('a sequence\'s track counts too, and its samples are frames', () {
      final header = inspectPictureHeader(
        madeHeif('avis', sizes: [(8, 8)], track: (900, 700, 40)),
      );
      expect((header?.width, header?.height, header?.frames), (900, 700, 40));
    });

    test('with no size, or cut before it, there is no header', () {
      final none = madeHeif('avif', sizes: const []);
      expect(inspectPictureHeader(none), isNull);
      expect(hasKnownPictureSignature(none), isTrue);
      final whole = madeHeif('avif', sizes: [(8, 8)]);
      expect(inspectPictureHeader(whole.sublist(0, whole.length - 6)), isNull);
    });

    test('a video of the same boxes is no picture', () {
      final video = madeHeif('isom', sizes: [(8, 8)], alsoBrand: 'mp42');
      expect(inspectPictureHeader(video), isNull);
      expect(hasKnownPictureSignature(video), isFalse);
    });

    test('boxes inside boxes without end are no harm', () {
      var box = madeBox('meta', [0, 0, 0, 0]);
      for (var i = 0; i < 5000; i++) {
        box = madeBox('meta', [0, 0, 0, 0, ...box]);
      }
      final bytes = Uint8List.fromList([...madeFtyp('avif'), ...box]);
      expect(inspectPictureHeader(bytes), isNull);
    });
  });
}
