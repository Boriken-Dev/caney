import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'address.dart';
import 'budget.dart';
import 'checks.dart';
import 'fetches.dart';
import 'header.dart';
import 'limits.dart';

/// The size to decode at for a picture of [intrinsicWidth] by [intrinsicHeight] in a box of [maxWidth] by [maxHeight]
/// screen pixels (null: that side does not bound it): its own shape kept, never larger than it is.
ui.TargetImageSize decodeSizeFor({
  required int intrinsicWidth,
  required int intrinsicHeight,
  required int? maxWidth,
  required int? maxHeight,
  required BoxFit fit,
}) {
  const whole = ui.TargetImageSize();
  if (fit == BoxFit.none) return whole;
  final double? byWidth = maxWidth == null ? null : maxWidth / intrinsicWidth;
  final double? byHeight = maxHeight == null
      ? null
      : maxHeight / intrinsicHeight;
  // What covers or fills its box needs both sides; what stays inside it needs the smaller.
  final scale = switch (fit) {
    BoxFit.cover || BoxFit.fill => _either(byWidth, byHeight, math.max),
    BoxFit.fitWidth => byWidth ?? byHeight,
    BoxFit.fitHeight => byHeight ?? byWidth,
    _ => _either(byWidth, byHeight, math.min),
  };
  if (scale == null || scale >= 1) return whole;
  return ui.TargetImageSize(
    width: math.max(1, (intrinsicWidth * scale).round()),
    height: math.max(1, (intrinsicHeight * scale).round()),
  );
}

double? _either(double? a, double? b, double Function(double, double) pick) =>
    a == null || b == null ? a ?? b : pick(a, b);

/// Refuses [bytes] by their header before the engine sees them, then decodes them.
Future<ui.Codec> decodeSafeBytes({
  required Uint8List bytes,
  required PictureLimits limits,
  required int? targetWidth,
  required int? targetHeight,
  required BoxFit fit,
  required ImageDecoderCallback decode,
  ui.TargetImageSizeCallback? inner,
  void Function(Size full)? measured,
}) async {
  final over = limits.checkBytes(bytes.length);
  if (over != null) throw PictureFailureException(over);
  const unreadable = PictureFailureException(
    PictureFailure(kind: PictureFailureKind.unreadable),
  );
  if (bytes.isEmpty) throw unreadable;

  final header = inspectPictureHeader(bytes);
  if (header != null) {
    final over = limits.check(
      width: header.width,
      height: header.height,
      frames: header.frames,
    );
    if (over != null) throw PictureFailureException(over);
  } else if (!limits.allowUnreadSizes ||
      (hasKnownPictureSignature(bytes) && !isHeifPicture(bytes))) {
    // A browser decodes before it says a size: what cannot be read here is not handed to it.
    throw unreadable;
  }

  return _decodeGuarded(
    buffer: await ui.ImmutableBuffer.fromUint8List(bytes),
    limits: limits,
    targetWidth: targetWidth,
    targetHeight: targetHeight,
    fit: fit,
    decode: decode,
    inner: inner,
    measured: measured,
    // A JPEG is decoded at the size asked of it, except in a browser.
    scaled: !kIsWeb && header?.format == PictureFormat.jpeg,
    declared: header == null ? null : header.width * header.height,
  );
}

/// Decodes by the engine's own size and frame count, whatever a header said.
Future<ui.Codec> _decodeGuarded({
  required ui.ImmutableBuffer buffer,
  required PictureLimits limits,
  required int? targetWidth,
  required int? targetHeight,
  required BoxFit fit,
  required ImageDecoderCallback decode,
  ui.TargetImageSizeCallback? inner,
  void Function(Size full)? measured,
  bool scaled = false,
  int? declared,
}) async {
  final over = limits.checkBytes(buffer.length);
  if (over != null) {
    buffer.dispose();
    throw PictureFailureException(over);
  }
  var width = 0;
  var height = 0;
  // What a frame takes to decode, for its turn: all there is where nothing says.
  var pixels = 1 << 30;
  Future<ui.Codec> open() => decode(
    buffer,
    getTargetSize: (w, h) {
      final over = limits.check(width: w, height: h);
      if (over != null) throw PictureFailureException(over);
      width = w;
      height = h;
      measured?.call(Size(w.toDouble(), h.toDouble()));
      var size = decodeSizeFor(
        intrinsicWidth: w,
        intrinsicHeight: h,
        maxWidth: targetWidth,
        maxHeight: targetHeight,
        fit: fit,
      );
      if (inner != null) size = _smaller(size, inner(w, h), w, h);
      pixels = scaled ? (size.width ?? w) * (size.height ?? h) : w * h;
      return size;
    },
  );
  final ui.Codec codec;
  try {
    // A browser decodes as it opens.
    codec = kIsWeb
        ? await inDecodeTurn(declared ?? pixels, open)
        : await open();
  } on PictureFailureException {
    rethrow;
  } on Object {
    throw const PictureFailureException(
      PictureFailure(kind: PictureFailureKind.unreadable),
    );
  }

  final frames = math.max(1, codec.frameCount);
  final tooMany = width > 0
      ? limits.check(width: width, height: height, frames: frames)
      : frames > limits.maxFrames
      ? PictureFailure(kind: PictureFailureKind.tooLarge, frames: frames)
      : null;
  if (tooMany != null) {
    codec.dispose();
    throw PictureFailureException(tooMany);
  }
  return TurnCodec(codec, pixels);
}

ui.TargetImageSize _smaller(
  ui.TargetImageSize a,
  ui.TargetImageSize b,
  int width,
  int height,
) =>
    (a.width ?? width) * (a.height ?? height) <=
        (b.width ?? width) * (b.height ?? height)
    ? a
    : b;

/// The bytes of a `data:image/*` address, refused by their length before they are decoded from the text.
Uint8List decodeDataPictureAddress(String address, PictureLimits limits) {
  final least = dataPictureBytes(address);
  final over = least > maxDataPictureBytes
      ? PictureFailure(kind: PictureFailureKind.tooLarge, bytes: least)
      : limits.checkBytes(least);
  if (over != null) throw PictureFailureException(over);
  try {
    return UriData.parse(address).contentAsBytes();
  } on Object {
    throw const PictureFailureException(
      PictureFailure(kind: PictureFailureKind.unreadable),
    );
  }
}

/// A `data:` address in the image cache: two hashes of its text and its length, so the cache holds none of it.
@immutable
final class _DataKey {
  _DataKey(String text, this.ask)
    : first = text.hashCode,
      second = _fnv(text),
      length = text.length;

  final int first, second, length;
  final PictureAsk ask;

  @override
  bool operator ==(Object other) =>
      other is _DataKey &&
      other.first == first &&
      other.second == second &&
      other.length == length &&
      other.ask == ask;

  @override
  int get hashCode => Object.hash(first, second, length, ask);
}

// FNV-1a, its multiplication by 0x01000193 in two parts that a browser's numbers hold exactly.
int _fnv(String text) {
  var hash = 0x811c9dc5;
  for (var i = 0; i < text.length; i++) {
    final mixed = hash ^ text.codeUnitAt(i);
    hash = (mixed * 0x193 + ((mixed << 24) & 0xffffffff)) & 0xffffffff;
  }
  return hash;
}

/// What a decode was asked for; two widgets that ask the same share it.
@immutable
final class PictureAsk {
  const PictureAsk(this.limits, this.width, this.height, this.fit);

  final PictureLimits limits;

  /// The box in screen pixels, by steps; null: that side does not bound it.
  final int? width, height;
  final BoxFit fit;

  @override
  bool operator ==(Object other) =>
      other is PictureAsk &&
      other.limits == limits &&
      other.width == width &&
      other.height == height &&
      other.fit == fit;

  @override
  int get hashCode => Object.hash(limits, width, height, fit);
}

/// A picture of [bytes], by the same list object.
@immutable
final class SafeBytesPictureProvider
    extends ImageProvider<SafeBytesPictureProvider> {
  const SafeBytesPictureProvider(this.bytes, this.ask);

  final Uint8List bytes;
  final PictureAsk ask;

  @override
  Future<SafeBytesPictureProvider> obtainKey(
    ImageConfiguration configuration,
  ) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    SafeBytesPictureProvider key,
    ImageDecoderCallback decode,
  ) {
    late final ImageStreamCompleter completer;
    return completer = _completer(
      key,
      decodeSafeBytes(
        bytes: key.bytes,
        limits: key.ask.limits,
        targetWidth: key.ask.width,
        targetHeight: key.ask.height,
        fit: key.ask.fit,
        decode: decode,
        measured: (full) => _fullSize[completer] = full,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SafeBytesPictureProvider &&
      identical(other.bytes, bytes) &&
      other.ask == ask;

  @override
  int get hashCode => Object.hash(identityHashCode(bytes), ask);

  @override
  String toString() => 'SafeBytesPictureProvider(${bytes.length} bytes)';
}

/// A picture at a validated address. Its headers and its query are in no `toString`, label or error.
@immutable
final class SafeAddressPictureProvider extends ImageProvider<Object> {
  const SafeAddressPictureProvider({
    required this.address,
    required this.headers,
    required this.fetch,
    required this.want,
    required this.ask,
  });

  final ParsedPictureAddress address;
  final Map<String, String> headers;
  final PictureFetcher? fetch;

  /// Whose request gets the bytes; null for a `data:` address.
  final PictureWant? want;
  final PictureAsk ask;

  @override
  Future<Object> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<Object>(
        address.isData ? _DataKey(address.data!, ask) : this,
      );

  @override
  ImageStreamCompleter loadImage(Object key, ImageDecoderCallback decode) {
    late final ImageStreamCompleter completer;
    return completer = _completer(key, _load(key, decode, () => completer));
  }

  Future<ui.Codec> _load(
    Object key,
    ImageDecoderCallback decode,
    ImageStreamCompleter Function() completer,
  ) async {
    final Uint8List bytes;
    if (address.isData) {
      bytes = decodeDataPictureAddress(address.data!, ask.limits);
    } else {
      bytes = await want!.fetch.bytes(key);
      keepBytesBehind(completer(), bytes);
    }
    return decodeSafeBytes(
      bytes: bytes,
      limits: ask.limits,
      targetWidth: ask.width,
      targetHeight: ask.height,
      fit: ask.fit,
      decode: decode,
      measured: (full) => _fullSize[completer()] = full,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SafeAddressPictureProvider &&
      other.address.uri == address.uri &&
      mapEquals(other.headers, headers) &&
      other.fetch == fetch &&
      other.ask == ask;

  @override
  int get hashCode => Object.hash(
    address.uri,
    Object.hashAllUnordered(
      headers.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    fetch,
    ask,
  );

  @override
  String toString() =>
      'SafeAddressPictureProvider(${redactPictureAddress(address.uri)})';
}

/// The size a [ResizeImage] asks for, as part of a key.
typedef _Resize = (int? width, int? height, ResizeImagePolicy policy, bool up);

/// [provider] without the [ResizeImage]s around it, and the outermost's size.
(ImageProvider, _Resize?) _unwrapped(ImageProvider provider) {
  _Resize? asked;
  var inner = provider;
  while (inner is ResizeImage) {
    asked ??= (inner.width, inner.height, inner.policy, inner.allowUpscaling);
    inner = inner.imageProvider;
  }
  return (inner, asked);
}

/// Whether the bytes of what [provider] is made of can be read here, and so their header.
bool readsPictureBytes(ImageProvider provider) {
  final inner = _unwrapped(provider).$1;
  return inner is MemoryImage ||
      inner is NetworkImage ||
      inner is FileImage ||
      inner is AssetBundleImageProvider;
}

/// The want for a `NetworkImage`'s address, which this part fetches itself; null for any other.
PictureWant? networkPictureWant(ImageProvider provider, PictureLimits limits) {
  final inner = _unwrapped(provider).$1;
  if (inner is! NetworkImage) return null;
  final uri = Uri.tryParse(inner.url);
  if (uri == null) return null;
  return PictureWant(
    kIsWeb ? Uri.base.resolveUri(uri) : uri,
    headers: inner.headers ?? const {},
    fetch: null,
    limits: limits,
  );
}

/// What a [ResizeImage] would ask the engine for.
ui.TargetImageSize _resized(_Resize asked, int width, int height) {
  var (w, h, policy, up) = asked;
  double? scale(int? most, int side) => most == null ? null : most / side;
  switch (policy) {
    case ResizeImagePolicy.exact:
      if (!up && w != null && w > width) w = width;
      if (!up && h != null && h > height) h = height;
      final byWidth = scale(w, width);
      final byHeight = scale(h, height);
      w ??= byHeight == null ? width : math.max(1, (width * byHeight).round());
      h ??= byWidth == null ? height : math.max(1, (height * byWidth).round());
      return ui.TargetImageSize(width: w, height: h);
    case ResizeImagePolicy.fit || ResizeImagePolicy.cover:
      var by =
          _either(
            scale(w, width),
            scale(h, height),
            policy == ResizeImagePolicy.cover ? math.max : math.min,
          ) ??
          1;
      if (!up) by = math.min(by, 1);
      return ui.TargetImageSize(
        width: math.max(1, (width * by).round()),
        height: math.max(1, (height * by).round()),
      );
  }
}

/// Any [ImageProvider], its decode held to the limits and the box. The bytes of memory, a file, an asset and a
/// `NetworkImage` are read here and held to their header first; another provider only to what the engine says, and
/// one that makes its images without the engine's decode callback to nothing.
@immutable
final class SafeWrappedPictureProvider extends ImageProvider<Object> {
  const SafeWrappedPictureProvider(this.provider, this.ask, {this.want});

  final ImageProvider provider;
  final PictureAsk ask;

  /// Whose request gets a `NetworkImage`'s bytes.
  final PictureWant? want;

  @override
  Future<Object> obtainKey(ImageConfiguration configuration) {
    final (inner, resize) = _unwrapped(provider);
    final read = readsPictureBytes(provider);
    // The key of a synchronous provider stays synchronous, so a decoded picture is drawn at once.
    Object? now;
    final later = (read ? inner : provider)
        .obtainKey(configuration)
        .then<Object>((of) => now = _WrappedKey(of, ask, read ? resize : null));
    final key = now;
    return key == null ? later : SynchronousFuture<Object>(key);
  }

  @override
  ImageStreamCompleter loadImage(Object key, ImageDecoderCallback decode) {
    final (inner, resize) = _unwrapped(provider);
    final of = (key as _WrappedKey).inner;
    late final ImageStreamCompleter completer;
    if (!readsPictureBytes(provider)) {
      completer = provider.loadImage(
        of,
        (buffer, {getTargetSize}) => _decodeGuarded(
          buffer: buffer,
          limits: ask.limits,
          targetWidth: ask.width,
          targetHeight: ask.height,
          fit: ask.fit,
          decode: decode,
          inner: getTargetSize,
          measured: (full) => _fullSize[completer] = full,
        ),
      );
      _evictOnError(completer, key);
      return completer;
    }
    Future<ui.Codec> load() async {
      final bytes = await _read(inner, of);
      if (inner is NetworkImage) keepBytesBehind(completer, bytes);
      return decodeSafeBytes(
        bytes: bytes,
        limits: ask.limits,
        targetWidth: ask.width,
        targetHeight: ask.height,
        fit: ask.fit,
        decode: decode,
        inner: resize == null
            ? null
            : (width, height) => _resized(resize, width, height),
        measured: (full) => _fullSize[completer] = full,
      );
    }

    return completer = _completer(
      key,
      load(),
      scale: switch (inner) {
        MemoryImage(:final scale) => scale,
        FileImage(:final scale) => scale,
        NetworkImage(:final scale) => scale,
        _ => of is AssetBundleImageKey ? of.scale : 1,
      },
    );
  }

  Future<Uint8List> _read(ImageProvider inner, Object key) async {
    const failed = PictureFailureException(
      PictureFailure(kind: PictureFailureKind.loadFailed),
    );
    if (inner is MemoryImage) return inner.bytes;
    // A `NetworkImage` whose address is none has no want.
    if (inner is NetworkImage) {
      return want == null ? throw failed : want!.fetch.bytes(key);
    }
    try {
      if (inner is FileImage) {
        final over = ask.limits.checkBytes(await inner.file.length());
        if (over != null) throw PictureFailureException(over);
        return await inner.file.readAsBytes();
      }
      final asset = key as AssetBundleImageKey;
      return Uint8List.sublistView(await asset.bundle.load(asset.name));
    } on PictureFailureException {
      rethrow;
    } on Object {
      throw failed;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SafeWrappedPictureProvider &&
      other.provider == provider &&
      other.ask == ask;

  @override
  int get hashCode => Object.hash(provider, ask);

  // Not the provider's own words: a `NetworkImage`'s hold its address and headers.
  @override
  String toString() => 'SafeWrappedPictureProvider(${provider.runtimeType})';
}

@immutable
final class _WrappedKey {
  const _WrappedKey(this.inner, this.ask, this.resize);

  final Object inner;
  final PictureAsk ask;
  final _Resize? resize;

  @override
  bool operator ==(Object other) =>
      other is _WrappedKey &&
      other.inner == inner &&
      other.ask == ask &&
      other.resize == resize;

  @override
  int get hashCode => Object.hash(inner, ask, resize);
}

/// The size of the whole picture a completer decodes, once the engine has said it.
final _fullSize = Expando<Size>();

Size? fullPictureSize(ImageStreamCompleter completer) => _fullSize[completer];

ImageStreamCompleter _completer(
  Object key,
  Future<ui.Codec> codec, {
  double scale = 1,
}) {
  final completer = MultiFrameImageStreamCompleter(codec: codec, scale: scale);
  _evictOnError(completer, key);
  return completer;
}

/// A failure is not kept in the image cache, and is told to nobody's log when its widget is gone.
void _evictOnError(ImageStreamCompleter completer, Object key) {
  completer.addEphemeralErrorListener((Object _, StackTrace? _) {
    scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
  });
}
