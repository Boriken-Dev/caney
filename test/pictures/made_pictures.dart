// Pictures made byte by byte, for what a real encoder would not write.
import 'dart:typed_data';

List<int> be16(int value) => [(value >> 8) & 0xff, value & 0xff];

List<int> be32(int value) => [
  (value >> 24) & 0xff,
  (value >> 16) & 0xff,
  (value >> 8) & 0xff,
  value & 0xff,
];

List<int> le16(int value) => [value & 0xff, (value >> 8) & 0xff];

List<int> le32(int value) => [
  value & 0xff,
  (value >> 8) & 0xff,
  (value >> 16) & 0xff,
  (value >> 24) & 0xff,
];

/// A GIF with a 1x1 canvas, [comments] empty comment blocks, then a 400x400 frame.
Uint8List hidingGif(int comments, int side) => Uint8List.fromList([
  ...'GIF89a'.codeUnits,
  ...le16(side),
  ...le16(side),
  0,
  0,
  0,
  for (var i = 0; i < comments; i++) ...[0x21, 0xfe, 0],
  0x2c,
  0,
  0,
  0,
  0,
  ...le16(400),
  ...le16(400),
  0,
  2,
  1,
  0,
  0,
  0x3b,
]);

List<int> _chunk(String type, List<int> data) => [
  ...be32(data.length),
  ...type.codeUnits,
  ...data,
  0,
  0,
  0,
  0,
];

/// A 1x1 PNG header with [chunks] empty chunks before its end.
Uint8List manyChunkPng(int chunks) => Uint8List.fromList([
  0x89,
  0x50,
  0x4e,
  0x47,
  0x0d,
  0x0a,
  0x1a,
  0x0a,
  ..._chunk('IHDR', [...be32(1), ...be32(1), 8, 6, 0, 0, 0]),
  for (var i = 0; i < chunks; i++) ..._chunk('tEXt', const []),
  ..._chunk('IEND', const []),
]);

/// A 1x1 extended WebP with [chunks] empty chunks.
Uint8List manyChunkWebp(int chunks) {
  final body = <int>[
    ...'WEBP'.codeUnits,
    ...'VP8X'.codeUnits,
    ...le32(10),
    ...List.filled(10, 0),
    for (var i = 0; i < chunks; i++)
      ...['J', 'U', 'N', 'K'].map((c) => c.codeUnitAt(0)).followedBy(le32(0)),
  ];
  return Uint8List.fromList([
    ...'RIFF'.codeUnits,
    ...le32(body.length),
    ...body,
  ]);
}

/// A grey JPEG of 16x8, the left half dark and the right light, with [orientation] in its EXIF where one is given.
Uint8List greyJpeg({int? orientation}) => Uint8List.fromList([
  0xff, 0xd8, //
  if (orientation != null) ...[
    0xff, 0xe1, ...be16(34), ...'Exif'.codeUnits, 0, 0, //
    ...'II'.codeUnits, 42, 0, ...le32(8), ...le16(1), //
    ...le16(0x0112), ...le16(3), ...le32(1), ...le32(orientation), ...le32(0),
  ],
  0xff, 0xdb, ...be16(67), 0, ...List.filled(64, 1), //
  0xff, 0xc0, ...be16(11), 8, ...be16(8), ...be16(16), 1, 1, 0x11, 0, //
  // One code each: a difference of ten bits, and the end of a block.
  0xff, 0xc4, ...be16(20), 0x00, 1, ...List.filled(15, 0), 10, //
  0xff, 0xc4, ...be16(20), 0x10, 1, ...List.filled(15, 0), 0, //
  0xff, 0xda, ...be16(8), 1, 1, 0, 0, 63, 0, //
  0x3f, 0xe7, 0xfe, //
  0xff, 0xd9,
]);

/// A GIF of 2x1 with two frames.
Uint8List twoFrameGif() => Uint8List.fromList([
  ...'GIF89a'.codeUnits,
  ...le16(2),
  ...le16(1),
  0x80,
  0,
  0,
  0,
  0,
  0,
  255,
  255,
  255,
  for (var i = 0; i < 2; i++) ...[
    0x2c,
    ...le16(0),
    ...le16(0),
    ...le16(2),
    ...le16(1),
    0,
    2,
    2,
    0x44,
    0x0a,
    0,
  ],
  0x3b,
]);

/// A PNG that says it is [width] by [height], with nothing in it.
Uint8List claimingPng(int width, int height) => Uint8List.fromList([
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, //
  ..._chunk('IHDR', [...be32(width), ...be32(height), 8, 6, 0, 0, 0]),
  ..._chunk('IEND', const []),
]);

/// An ISO base media box.
List<int> madeBox(String type, List<int> body) => [
  ...be32(body.length + 8),
  ...type.codeUnits,
  ...body,
];

List<int> _full(String type, List<int> body) =>
    madeBox(type, [0, 0, 0, 0, ...body]);

List<int> madeFtyp(String brand, [String? alsoBrand]) => madeBox('ftyp', [
  ...brand.codeUnits,
  ...be32(0),
  ...(alsoBrand ?? brand).codeUnits,
]);

/// An AVIF or HEIF of [sizes] (`ispe`), and with [track] a sequence of its width, height and samples.
Uint8List madeHeif(
  String brand, {
  required List<(int, int)> sizes,
  (int, int, int)? track,
  String? alsoBrand,
}) => Uint8List.fromList([
  ...madeFtyp(brand, alsoBrand),
  ...madeBox('mdat', List.filled(16, 7)),
  if (track case (final width, final height, final samples))
    ...madeBox(
      'moov',
      madeBox('trak', [
        ..._full('tkhd', [
          ...List.filled(72, 0),
          ...be32(width << 16),
          ...be32(height << 16),
        ]),
        ...madeBox(
          'mdia',
          madeBox(
            'minf',
            madeBox('stbl', _full('stsz', [...be32(0), ...be32(samples)])),
          ),
        ),
      ]),
    ),
  ..._full(
    'meta',
    madeBox(
      'iprp',
      madeBox('ipco', [
        for (final (width, height) in sizes)
          ..._full('ispe', [...be32(width), ...be32(height)]),
      ]),
    ),
  ),
]);
