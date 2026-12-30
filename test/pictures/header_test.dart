import 'dart:typed_data';

import 'package:caney/pictures.dart';
import 'package:caney/src/pictures/address.dart';
import 'package:caney/src/pictures/header.dart';
import 'package:caney/src/pictures/steps.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _be32(int value) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, value, Endian.big);

Uint8List _le32(int value) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, value, Endian.little);

Uint8List _le32Signed(int value) =>
    Uint8List(4)..buffer.asByteData().setInt32(0, value, Endian.little);

Uint8List _le16(int value) =>
    Uint8List(2)..buffer.asByteData().setUint16(0, value, Endian.little);

Uint8List _be16(int value) =>
    Uint8List(2)..buffer.asByteData().setUint16(0, value, Endian.big);

Uint8List _pngChunk(String type, List<int> data) => Uint8List.fromList([
  ..._be32(data.length),
  ...type.codeUnits,
  ...data,
  0,
  0,
  0,
  0,
]);

Uint8List _pngHeader(
  int width,
  int height, {
  List<Uint8List> extraChunks = const [],
}) => Uint8List.fromList([
  0x89,
  0x50,
  0x4e,
  0x47,
  0x0d,
  0x0a,
  0x1a,
  0x0a,
  ..._pngChunk('IHDR', [..._be32(width), ..._be32(height), 8, 6, 0, 0, 0]),
  for (final chunk in extraChunks) ...chunk,
  ..._pngChunk('IEND', const []),
]);

Uint8List _apngActl(int frames) =>
    _pngChunk('acTL', [..._be32(frames), ..._be32(0)]);

Uint8List _apngFctl(int seq, int width, int height) => _pngChunk('fcTL', [
  ..._be32(seq),
  ..._be32(width),
  ..._be32(height),
  ..._be32(0),
  ..._be32(0),
  ..._be16(1),
  ..._be16(10),
  0,
  0,
]);

Uint8List _jpegHeader(
  int width,
  int height, {
  int sof = 0xc0,
  bool withApp0 = true,
  bool extraFill = false,
}) => Uint8List.fromList([
  0xff,
  0xd8,
  if (withApp0) ...[0xff, 0xe0, 0x00, 0x04, 0x00, 0x00],
  if (extraFill) ...[0xff, 0xff, 0x01, 0xff, 0xd0],
  0xff,
  sof,
  0x00,
  0x0b,
  0x08,
  ..._be16(height),
  ..._be16(width),
  0x01,
  0x00,
  0x00,
  0xff,
  0xd9,
]);

Uint8List _gifHeader(
  int width,
  int height, {
  String version = 'GIF89a',
  int gctBits = -1,
  List<(int w, int h, int lctBits)> frames = const [],
}) {
  final out = <int>[
    ...version.codeUnits,
    ..._le16(width),
    ..._le16(height),
    gctBits >= 0 ? (0x80 | (gctBits & 7)) : 0,
    0,
    0,
  ];
  if (gctBits >= 0) {
    out.addAll(List.filled(3 * (1 << (gctBits + 1)), 0));
  }
  for (final (fw, fh, lctBits) in frames) {
    // Graphic Control Extension before frame.
    out.addAll([0x21, 0xf9, 4, 0, 10, 0, 0, 0]);
    // Image Descriptor.
    out.addAll([
      0x2c,
      0,
      0,
      0,
      0,
      ..._le16(fw),
      ..._le16(fh),
      lctBits >= 0 ? (0x80 | (lctBits & 7)) : 0,
    ]);
    if (lctBits >= 0) {
      out.addAll(List.filled(3 * (1 << (lctBits + 1)), 0));
    }
    // LZW min code size + one 1-byte sub-block + block terminator.
    out.addAll([2, 1, 0, 0]);
  }
  out.add(0x3b);
  return Uint8List.fromList(out);
}

Uint8List _webpChunk(String fourcc, List<int> payload) => Uint8List.fromList([
  ...fourcc.codeUnits,
  ..._le32(payload.length),
  ...payload,
  if (payload.length.isOdd) 0,
]);

Uint8List _webpContainer(List<Uint8List> chunks) {
  final body = <int>[...'WEBP'.codeUnits, for (final c in chunks) ...c];
  return Uint8List.fromList([
    ...'RIFF'.codeUnits,
    ..._le32(body.length),
    ...body,
  ]);
}

Uint8List _webpVp8(int width, int height, {bool keyframe = true}) =>
    _webpContainer([
      _webpChunk('VP8 ', [
        keyframe ? 0x00 : 0x01,
        0x00,
        0x00,
        0x9d,
        0x01,
        0x2a,
        ..._le16(width & 0x3fff),
        ..._le16(height & 0x3fff),
      ]),
    ]);

Uint8List _webpVp8l(int width, int height) {
  final bits = ((width - 1) & 0x3fff) | (((height - 1) & 0x3fff) << 14);
  return _webpContainer([
    _webpChunk('VP8L', [0x2f, ..._le32(bits)]),
  ]);
}

Uint8List _webpVp8x(
  int width,
  int height, {
  bool animated = false,
  List<Uint8List> extra = const [],
}) {
  final w = width - 1;
  final h = height - 1;
  return _webpContainer([
    _webpChunk('VP8X', [
      animated ? 0x02 : 0x00,
      0,
      0,
      0,
      w & 0xff,
      (w >> 8) & 0xff,
      (w >> 16) & 0xff,
      h & 0xff,
      (h >> 8) & 0xff,
      (h >> 16) & 0xff,
    ]),
    ...extra,
  ]);
}

Uint8List _webpAnmf(int width, int height) {
  final w = width - 1;
  final h = height - 1;
  return _webpChunk('ANMF', [
    0,
    0,
    0,
    0,
    0,
    0,
    w & 0xff,
    (w >> 8) & 0xff,
    (w >> 16) & 0xff,
    h & 0xff,
    (h >> 8) & 0xff,
    (h >> 16) & 0xff,
    10,
    0,
    0,
    0,
  ]);
}

Uint8List _bmpV3(int width, int height) => Uint8List.fromList([
  0x42,
  0x4d,
  ..._le32(54),
  0,
  0,
  0,
  0,
  ..._le32(54),
  ..._le32(40),
  ..._le32Signed(width),
  ..._le32Signed(height),
  ..._le16(1),
  ..._le16(24),
  ...List.filled(24, 0),
]);

Uint8List _bmpCore(int width, int height) => Uint8List.fromList([
  0x42,
  0x4d,
  ..._le32(26),
  0,
  0,
  0,
  0,
  ..._le32(26),
  ..._le32(12),
  ..._le16(width),
  ..._le16(height),
  ..._le16(1),
  ..._le16(24),
]);

void main() {
  group('inspectPictureHeader', () {
    test('reads PNG and APNG frames', () {
      final still = inspectPictureHeader(_pngHeader(640, 480));
      expect(
        still,
        const PictureHeader(format: PictureFormat.png, width: 640, height: 480),
      );

      final apng = inspectPictureHeader(
        _pngHeader(
          200,
          100,
          extraChunks: [
            _apngActl(3),
            _apngFctl(0, 200, 100),
            _apngFctl(1, 200, 100),
            _apngFctl(2, 200, 100),
          ],
        ),
      );
      expect(apng?.format, PictureFormat.png);
      expect(apng?.width, 200);
      expect(apng?.height, 100);
      expect(apng?.frames, 3);
      expect(apng?.animated, isTrue);

      // Lying acTL claims 1 frame while 4 fcTL chunks exist; fcTL also claims larger width.
      final lying = inspectPictureHeader(
        _pngHeader(
          10,
          10,
          extraChunks: [
            _apngActl(1),
            _apngFctl(0, 10, 10),
            _apngFctl(1, 5000, 10),
            _apngFctl(2, 10, 10),
            _apngFctl(3, 10, 10),
          ],
        ),
      );
      expect(lying?.frames, 4);
      expect(lying?.width, 5000);
      expect(lying?.animated, isTrue);
    });

    test('rejects invalid or truncated PNG', () {
      expect(inspectPictureHeader(_pngHeader(0, 10)), isNull);
      expect(inspectPictureHeader(_pngHeader(10, 0)), isNull);
      expect(inspectPictureHeader(_pngHeader(0x80000000, 10)), isNull);
      expect(
        inspectPictureHeader(Uint8List.fromList([0x89, 0x50, 0x4e, 0x47])),
        isNull,
      );
    });

    test('reads JPEG across SOF markers and fill bytes', () {
      expect(
        inspectPictureHeader(_jpegHeader(1920, 1080)),
        const PictureHeader(
          format: PictureFormat.jpeg,
          width: 1920,
          height: 1080,
        ),
      );
      expect(
        inspectPictureHeader(_jpegHeader(800, 600, sof: 0xc2, extraFill: true)),
        const PictureHeader(
          format: PictureFormat.jpeg,
          width: 800,
          height: 600,
        ),
      );
      // Invalid segment length < 2 does not loop or misread.
      final badLen = Uint8List.fromList([
        0xff,
        0xd8,
        0xff,
        0xe0,
        0x00,
        0x01,
        0xff,
        0xc0,
      ]);
      expect(inspectPictureHeader(badLen), isNull);
      // Height 0 (DNL) is not a usable still size.
      expect(inspectPictureHeader(_jpegHeader(100, 0)), isNull);
    });

    test('passes over stray bytes between JPEG segments, as decoders do', () {
      final plain = _jpegHeader(640, 480);
      final stray = Uint8List.fromList([
        ...plain.sublist(0, 8),
        0x00, 0x12, 0xff, 0x00, 0x34, //
        ...plain.sublist(8),
      ]);
      expect(inspectPictureHeader(stray)?.width, 640);
    });

    test('reads GIF and counts animation frames and frame bounds', () {
      final still = inspectPictureHeader(
        _gifHeader(
          320,
          240,
          version: 'GIF87a',
          gctBits: 1,
          frames: [(320, 240, -1)],
        ),
      );
      expect(
        still,
        const PictureHeader(
          format: PictureFormat.gif,
          width: 320,
          height: 240,
          frames: 1,
          animated: false,
        ),
      );

      final anim = inspectPictureHeader(
        _gifHeader(
          100,
          100,
          gctBits: 0,
          frames: [(100, 100, -1), (100, 100, 2), (4000, 100, -1)],
        ),
      );
      expect(anim?.format, PictureFormat.gif);
      expect(anim?.width, 4000);
      expect(anim?.height, 100);
      expect(anim?.frames, 3);
      expect(anim?.animated, isTrue);
    });

    test('reads WebP VP8, VP8L, VP8X and animated ANMF frames', () {
      expect(
        inspectPictureHeader(_webpVp8(640, 360)),
        const PictureHeader(
          format: PictureFormat.webp,
          width: 640,
          height: 360,
        ),
      );
      expect(inspectPictureHeader(_webpVp8(640, 360, keyframe: false)), isNull);
      expect(
        inspectPictureHeader(_webpVp8l(1024, 768)),
        const PictureHeader(
          format: PictureFormat.webp,
          width: 1024,
          height: 768,
        ),
      );
      expect(
        inspectPictureHeader(_webpVp8x(4096, 2048)),
        const PictureHeader(
          format: PictureFormat.webp,
          width: 4096,
          height: 2048,
        ),
      );
      final anim = inspectPictureHeader(
        _webpVp8x(
          200,
          150,
          animated: true,
          extra: [
            _webpAnmf(200, 150),
            _webpAnmf(200, 150),
            _webpAnmf(200, 150),
          ],
        ),
      );
      expect(anim?.frames, 3);
      expect(anim?.animated, isTrue);
      // Lying VP8X claims 10x10 canvas while embedded ANMF is 5000x5000.
      final lying = inspectPictureHeader(
        _webpVp8x(10, 10, animated: true, extra: [_webpAnmf(5000, 5000)]),
      );
      expect(lying?.width, 5000);
      expect(lying?.height, 5000);
    });

    test(
      'reads BMP core, v3, top-down negative height, and guards int32 min',
      () {
        expect(
          inspectPictureHeader(_bmpCore(128, 64)),
          const PictureHeader(
            format: PictureFormat.bmp,
            width: 128,
            height: 64,
          ),
        );
        expect(
          inspectPictureHeader(_bmpV3(800, 600)),
          const PictureHeader(
            format: PictureFormat.bmp,
            width: 800,
            height: 600,
          ),
        );
        expect(
          inspectPictureHeader(_bmpV3(800, -600)),
          const PictureHeader(
            format: PictureFormat.bmp,
            width: 800,
            height: 600,
          ),
        );
        // -2147483648 top-down height must not stay negative or crash.
        final extreme = inspectPictureHeader(_bmpV3(10, -0x80000000));
        expect(extreme?.height, 0x80000000);
        expect(inspectPictureHeader(_bmpV3(-10, 10)), isNull);
        expect(inspectPictureHeader(_bmpV3(0, 10)), isNull);
      },
    );

    test('returns null for empty or unknown bytes', () {
      expect(inspectPictureHeader(Uint8List(0)), isNull);
      expect(
        inspectPictureHeader(Uint8List.fromList('<html></html>'.codeUnits)),
        isNull,
      );
    });
  });

  group('PictureLimits', () {
    test(
      'checks width, height, pixels, and animation frames without overflow',
      () {
        const limits = PictureLimits(
          maxWidth: 1000,
          maxHeight: 1000,
          maxPixels: 500000,
          maxFrames: 10,
        );
        expect(limits.check(width: 500, height: 500), isNull);
        expect(
          limits.check(width: 1001, height: 10)?.kind,
          PictureFailureKind.tooLarge,
        );
        expect(
          limits.check(width: 10, height: 1001)?.kind,
          PictureFailureKind.tooLarge,
        );
        // Within width & height, but product exceeds maxPixels.
        expect(
          limits.check(width: 800, height: 800)?.kind,
          PictureFailureKind.tooLarge,
        );
        // Animation frames count toward pixels and maxFrames.
        expect(limits.check(width: 300, height: 300, frames: 5), isNull);
        expect(
          limits.check(width: 300, height: 300, frames: 6)?.kind,
          PictureFailureKind.tooLarge,
        );
        expect(
          limits.check(width: 10, height: 10, frames: 11)?.kind,
          PictureFailureKind.tooLarge,
        );
        // Huge 32-bit values never overflow into a negative product.
        expect(
          limits.check(width: 0x7fffffff, height: 0x7fffffff, frames: 10)?.kind,
          PictureFailureKind.tooLarge,
        );
      },
    );
  });

  group('pictureStep', () {
    test('quantises pixels upward in bounded steps', () {
      expect(pictureStep(1), 32);
      expect(pictureStep(32), 32);
      expect(pictureStep(33), 48);
      expect(pictureStep(200), 256);
      expect(pictureStep(256), 256);
      expect(pictureStep(257), 384);
      expect(pictureStep(5000), 4096);
      expect(pictureStep(5000, max: 2048), 2048);
      expect(pictureStep(0), 32);
      expect(pictureStep(-5), 32);
      expect(pictureStep(double.nan), 4096);
      expect(pictureStep(double.infinity), 4096);
    });
  });

  group('isAllowedPictureAddress', () {
    test('allows http, https, and data:image/*', () {
      expect(isAllowedPictureAddress('https://example.com/a.png'), isTrue);
      expect(
        isAllowedPictureAddress('http://example.com:8080/a.jpg?x=1'),
        isTrue,
      );
      expect(
        isAllowedPictureAddress('data:image/png;base64,iVBORw0KGgo='),
        isTrue,
      );
      expect(isAllowedPictureAddress('data:image/webp;base64,AAAA'), isTrue);
    });

    test('refuses other schemes, userInfo, hidden chars, spaces, and non-image data', () {
      for (final bad in [
        '',
        '   ',
        'file:///etc/passwd',
        'javascript:alert(1)',
        'vbscript:msgbox(1)',
        'ftp://example.com/a.png',
        'blob:https://example.com/1234',
        'data:text/html,<script>alert(1)</script>',
        'data:image/svg+xml,<svg/>',
        'https://user:pass@example.com/a.png',
        'https://example.com/a b.png',
        r'https://example.com/a\b.png',
        'https://example.com/\u202Ea.png',
        'http:example.com/a.png',
        'https:///no-host.png',
        '/relative/off-web.png',
        '//protocol-relative.example/a.png',
      ]) {
        expect(isAllowedPictureAddress(bad), isFalse, reason: bad);
      }
    });

    test('allowsAlso extends safely while keeping hard blocks', () {
      bool allowApp(Uri uri) => uri.scheme == 'app' || uri.scheme == 'blob';
      expect(
        isAllowedPictureAddress('app://icons/1', allowsAlso: allowApp),
        isTrue,
      );
      expect(
        isAllowedPictureAddress(
          'blob:https://example.com/1',
          allowsAlso: allowApp,
        ),
        isTrue,
      );
      // Standard schemes remain allowed.
      expect(
        isAllowedPictureAddress(
          'https://example.com/a.png',
          allowsAlso: allowApp,
        ),
        isTrue,
      );
      // Dangerous addresses stay refused even if allowsAlso returns true.
      expect(
        isAllowedPictureAddress('javascript:alert(1)', allowsAlso: (_) => true),
        isFalse,
      );
      expect(
        isAllowedPictureAddress('vbscript:x', allowsAlso: (_) => true),
        isFalse,
      );
      expect(
        isAllowedPictureAddress(
          'https://user@example.com/a.png',
          allowsAlso: (_) => true,
        ),
        isFalse,
      );
      expect(
        isAllowedPictureAddress(
          'https://example.com/\u202Ea.png',
          allowsAlso: (_) => true,
        ),
        isFalse,
      );
    });
  });
}
