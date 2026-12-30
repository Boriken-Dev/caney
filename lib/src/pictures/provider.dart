import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'address.dart';
import 'checks.dart';
import 'fetch_stub.dart'
    if (dart.library.io) 'fetch_io.dart'
    if (dart.library.js_interop) 'fetch_web.dart';
import 'header.dart';
import 'limits.dart';

/// Gets a picture's bytes for [AppPicture.address] in place of caney's own request: the app's client, its sign-in or
/// a scheme of its own. What it throws is shown as [PictureFailureKind.loadFailed] and is not logged.
typedef PictureFetcher = Future<Uint8List> Function(
  Uri address,
  Map<String, String> headers,
);

/// What one widget has fetched, so a box that grows decodes the same bytes again. Not part of a provider's identity, and
/// holding no more than the bytes: a provider stays in the image cache after its widget is gone.
final class PictureBytes {
  Future<Uint8List>? _kept;

  Future<Uint8List> of(Future<Uint8List> Function() fetch) => _kept ??= fetch();

  void drop() => _kept = null;
}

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
}) async {
  final over = limits.checkBytes(buffer.length);
  if (over != null) {
    buffer.dispose();
    throw PictureFailureException(over);
  }
  var width = 0;
  var height = 0;
  final ui.Codec codec;
  try {
    codec = await decode(
      buffer,
      getTargetSize: (w, h) {
        final over = limits.check(width: w, height: h);
        if (over != null) throw PictureFailureException(over);
        width = w;
        height = h;
        final ours = decodeSizeFor(
          intrinsicWidth: w,
          intrinsicHeight: h,
          maxWidth: targetWidth,
          maxHeight: targetHeight,
          fit: fit,
        );
        return inner == null ? ours : _smaller(ours, inner(w, h), w, h);
      },
    );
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
  return codec;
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
  ) => _completer(
    key,
    decodeSafeBytes(
      bytes: key.bytes,
      limits: key.ask.limits,
      targetWidth: key.ask.width,
      targetHeight: key.ask.height,
      fit: key.ask.fit,
      decode: decode,
    ),
  );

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
    required this.bytes,
    required this.ask,
  });

  final ParsedPictureAddress address;
  final Map<String, String> headers;
  final PictureFetcher? fetch;
  final PictureBytes bytes;
  final PictureAsk ask;

  @override
  Future<Object> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<Object>(
        address.isData ? _DataKey(address.data!, ask) : this,
      );

  @override
  ImageStreamCompleter loadImage(Object key, ImageDecoderCallback decode) =>
      _completer(key, _load(decode));

  Future<Uint8List> _fetch() async {
    if (address.isData) {
      return decodeDataPictureAddress(address.data!, ask.limits);
    }
    final own = fetch;
    if (own == null) {
      return platformFetchPictureBytes(address.uri, headers, ask.limits);
    }
    try {
      return await own(address.uri, Map.unmodifiable(headers));
    } on Object {
      throw const PictureFailureException(
        PictureFailure(kind: PictureFailureKind.loadFailed),
      );
    }
  }

  Future<ui.Codec> _load(ImageDecoderCallback decode) async => decodeSafeBytes(
    bytes: await bytes.of(_fetch),
    limits: ask.limits,
    targetWidth: ask.width,
    targetHeight: ask.height,
    fit: ask.fit,
    decode: decode,
  );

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

/// Any [ImageProvider], its decode held to the limits and the box. One that makes its images without the engine's
/// decode callback is not held.
@immutable
final class SafeWrappedPictureProvider extends ImageProvider<Object> {
  const SafeWrappedPictureProvider(this.provider, this.ask);

  final ImageProvider provider;
  final PictureAsk ask;

  @override
  Future<Object> obtainKey(ImageConfiguration configuration) {
    // The key of a synchronous provider stays synchronous, so a decoded picture is drawn at once.
    Object? now;
    final later = provider
        .obtainKey(configuration)
        .then<Object>((inner) => now = _WrappedKey(inner, ask));
    final key = now;
    return key == null ? later : SynchronousFuture<Object>(key);
  }

  @override
  ImageStreamCompleter loadImage(Object key, ImageDecoderCallback decode) {
    // The one provider whose bytes are here to read.
    if (provider case final MemoryImage memory) {
      return _completer(
        key,
        decodeSafeBytes(
          bytes: memory.bytes,
          limits: ask.limits,
          targetWidth: ask.width,
          targetHeight: ask.height,
          fit: ask.fit,
          decode: decode,
        ),
        scale: memory.scale,
      );
    }
    final completer = provider.loadImage(
      (key as _WrappedKey).inner,
      (buffer, {getTargetSize}) => _decodeGuarded(
        buffer: buffer,
        limits: ask.limits,
        targetWidth: ask.width,
        targetHeight: ask.height,
        fit: ask.fit,
        decode: decode,
        inner: getTargetSize,
      ),
    );
    _evictOnError(completer, key);
    return completer;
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
  const _WrappedKey(this.inner, this.ask);

  final Object inner;
  final PictureAsk ask;

  @override
  bool operator ==(Object other) =>
      other is _WrappedKey && other.inner == inner && other.ask == ask;

  @override
  int get hashCode => Object.hash(inner, ask);
}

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
