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

/// The CRC a PNG chunk ends with.
int _crc(List<int> data) {
  var c = 0xffffffff;
  for (final byte in data) {
    c ^= byte;
    for (var i = 0; i < 8; i++) {
      c = (c & 1) != 0 ? (c >>> 1) ^ 0xedb88320 : c >>> 1;
    }
  }
  return (c ^ 0xffffffff) & 0xffffffff;
}

/// A PNG chunk an engine takes.
List<int> pngChunk(String type, List<int> data) => [
  ...be32(data.length),
  ...type.codeUnits,
  ...data,
  ...be32(_crc([...type.codeUnits, ...data])),
];

/// The TIFF of an EXIF block: [orientation], and [place] in its GPS list.
List<int> exifTiff(int orientation, String place, {bool big = false}) {
  List<int> short(int v) => big ? be16(v) : le16(v);
  List<int> long(int v) => big ? be32(v) : le32(v);
  return [
    ...(big ? 'MM' : 'II').codeUnits, ...short(42), ...long(8), //
    ...short(2),
    ...short(0x0112), ...short(3), ...long(1), ...short(orientation), 0, 0,
    ...short(0x8825), ...short(4), ...long(1), ...long(38),
    ...long(0),
    ...short(1),
    ...short(0x001c), ...short(7), ...long(place.length), ...long(56),
    ...long(0),
    ...place.codeUnits,
  ];
}

/// A JPEG segment.
List<int> jpegSegment(int marker, List<int> data) => [
  0xff,
  marker,
  ...be16(data.length + 2),
  ...data,
];

/// [greyJpeg] as a phone writes one: a place in its EXIF and XMP, what else is said of it, and a second picture after
/// its end. Each thing to be taken out holds `PLACE`.
Uint8List taggedJpeg({int orientation = 1, bool big = false}) {
  final plain = greyJpeg();
  return Uint8List.fromList([
    0xff, 0xd8, //
    ...jpegSegment(0xe0, [...'JFIF'.codeUnits, 0, 1, 2, 0, 0, 1, 0, 1, 0, 0]),
    ...jpegSegment(0xe0, [...'JFXX'.codeUnits, 0, ...'PLACE thumb'.codeUnits]),
    ...jpegSegment(0xe1, [
      ...'Exif'.codeUnits,
      0,
      0,
      ...exifTiff(orientation, 'PLACE in EXIF', big: big),
    ]),
    ...jpegSegment(0xe1, [
      ...'http://ns.adobe.com/xap/1.0/'.codeUnits,
      0,
      ...'<x exif:GPSAreaInformation="PLACE in XMP"/>'.codeUnits,
    ]),
    ...jpegSegment(0xe2, [...'ICC_PROFILE'.codeUnits, 0, 1, 1, 7, 7]),
    ...jpegSegment(0xe2, [...'MPF'.codeUnits, 0, ...'PLACE table'.codeUnits]),
    ...jpegSegment(0xe4, 'PLACE of the maker'.codeUnits),
    ...jpegSegment(0xed, [
      ...'Photoshop 3.0'.codeUnits,
      0,
      ...'PLACE in IPTC'.codeUnits,
    ]),
    ...jpegSegment(0xee, [...'Adobe'.codeUnits, 0, 100, 0, 0, 0, 0, 1]),
    ...jpegSegment(0xfe, 'PLACE in a comment'.codeUnits),
    ...plain.skip(2),
    0xff, 0xd8, //
    ...jpegSegment(0xe1, [
      ...'Exif'.codeUnits,
      0,
      0,
      ...exifTiff(1, 'PLACE of the second'),
    ]),
    ...plain.skip(2),
  ]);
}

List<int> _zlib(List<int> data) {
  var a = 1;
  var b = 0;
  for (final byte in data) {
    a = (a + byte) % 65521;
    b = (b + a) % 65521;
  }
  return [
    0x78, 0x01, //
    1, ...le16(data.length), ...le16(data.length ^ 0xffff), ...data,
    ...be32(b << 16 | a),
  ];
}

/// A grey PNG of 16x8, the left half dark and the right light or as [at] says, with [before] ahead of its pixels and
/// [after] behind them.
Uint8List greyPng({
  int Function(int x, int y)? at,
  List<int> before = const [],
  List<int> after = const [],
  List<int> beyond = const [],
}) => Uint8List.fromList([
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, //
  ...pngChunk('IHDR', [...be32(16), ...be32(8), 8, 0, 0, 0, 0]),
  ...before,
  ...pngChunk(
    'IDAT',
    _zlib([
      for (var y = 0; y < 8; y++) ...[
        0,
        for (var x = 0; x < 16; x++) at?.call(x, y) ?? (x < 8 ? 64 : 192),
      ],
    ]),
  ),
  ...after,
  ...pngChunk('IEND', const []),
  ...beyond,
]);

/// [greyPng] with a place in every chunk that says something of it, and more after its end.
Uint8List taggedPng({int orientation = 1}) => greyPng(
  before: [
    ...pngChunk('eXIf', exifTiff(orientation, 'PLACE in EXIF')),
    ...pngChunk('tEXt', 'Comment\u0000PLACE in text'.codeUnits),
    ...pngChunk('zTXt', 'Comment\u0000\u0000PLACE packed'.codeUnits),
    ...pngChunk(
      'iTXt',
      'XML:com.adobe.xmp\u0000\u0000\u0000\u0000\u0000PLACE in XMP'.codeUnits,
    ),
  ],
  after: pngChunk('tIME', [...be16(2001), 2, 3, 4, 5, 6]),
  beyond: 'PLACE after the end'.codeUnits,
);

/// A lossless WebP stream of one colour.
List<int> _vp8l(int width, int height) {
  final out = <int>[];
  var held = 0;
  var bits = 0;
  void put(int value, int count) {
    for (var i = 0; i < count; i++) {
      held |= ((value >> i) & 1) << bits++;
      if (bits == 8) {
        out.add(held);
        held = bits = 0;
      }
    }
  }

  put(0x2f, 8);
  put(width - 1, 14);
  put(height - 1, 14);
  // No alpha, version 0, no transform, no colour cache, no groups.
  put(0, 7);
  // Each of the four codes holds one symbol of eight bits, and the fifth one symbol, 0.
  for (final symbol in const [100, 150, 200, 255]) {
    put(1, 1);
    put(0, 1);
    put(1, 1);
    put(symbol, 8);
  }
  put(1, 4);
  if (bits > 0) out.add(held);
  return out;
}

List<int> _riffChunk(String type, List<int> data) => [
  ...type.codeUnits,
  ...le32(data.length),
  ...data,
  if (data.length.isOdd) 0,
];

/// A WebP of 16x8 in one colour; with [exif] or [xmp] it is an extended one that says it has them.
Uint8List plainWebp({List<int>? exif, List<int>? xmp}) {
  final body = [
    ...'WEBP'.codeUnits,
    if (exif != null || xmp != null)
      ..._riffChunk('VP8X', [
        (exif == null ? 0 : 8) | (xmp == null ? 0 : 4),
        0, 0, 0, 15, 0, 0, 7, 0, 0, //
      ]),
    ..._riffChunk('VP8L', _vp8l(16, 8)),
    if (exif != null) ..._riffChunk('EXIF', exif),
    if (xmp != null) ..._riffChunk('XMP ', xmp),
  ];
  return Uint8List.fromList([
    ...'RIFF'.codeUnits,
    ...le32(body.length),
    ...body,
  ]);
}

/// [plainWebp] with a place in its EXIF and XMP.
Uint8List taggedWebp({int orientation = 1}) => plainWebp(
  exif: exifTiff(orientation, 'PLACE in EXIF'),
  xmp: 'PLACE in XMP'.codeUnits,
);

/// [twoFrameGif] with a comment, an XMP block and a place after its end; its loop count stays.
Uint8List taggedGif() {
  final plain = twoFrameGif();
  // The first block follows the header, the screen and its two colours.
  const at = 13 + 6;
  return Uint8List.fromList([
    ...plain.take(at),
    0x21, 0xff, 11, ...'NETSCAPE2.0'.codeUnits, 3, 1, 0, 0, 0, //
    0x21, 0xfe, 12, ...'PLACE said  '.codeUnits, 0,
    0x21, 0xff, 11, ...'XMP DataXMP'.codeUnits, 12, ...'PLACE in XMP'.codeUnits,
    0,
    ...plain.skip(at),
    ...'PLACE after the end'.codeUnits,
  ]);
}
