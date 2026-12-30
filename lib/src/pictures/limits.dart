import 'package:flutter/widgets.dart';

import '../shell/shell_words.dart';

/// Why a picture was refused or could not be shown.
enum PictureFailureKind {
  /// The address is malformed or its scheme is not allowed.
  refusedAddress,

  /// The declared or decoded dimensions, pixel count, frame count, or byte size exceed [PictureLimits].
  tooLarge,

  /// Fetching the picture failed (network error, HTTP status, or CORS blocked on the web).
  loadFailed,

  /// The bytes are not a readable picture or failed to decode.
  unreadable,
}

/// Details of a failed or refused picture, safe to log or show (never holds addresses with queries or request headers).
@immutable
final class PictureFailure {
  const PictureFailure({
    required this.kind,
    this.width,
    this.height,
    this.frames,
    this.bytes,
    this.statusCode,
    this.corsBlocked = false,
  });

  final PictureFailureKind kind;

  /// Width in pixels when known (for [PictureFailureKind.tooLarge]).
  final int? width;

  /// Height in pixels when known (for [PictureFailureKind.tooLarge]).
  final int? height;

  /// Frame count when known (for animated pictures that exceed limits).
  final int? frames;

  /// Byte length when known (for [PictureFailureKind.tooLarge] by bytes).
  final int? bytes;

  /// HTTP status code when the server answered with an error.
  final int? statusCode;

  /// In a browser, true when another server's picture could not be read: it sends no leave (CORS), or it could not be
  /// reached, which a page is not told apart.
  final bool corsBlocked;

  /// A plain, localized sentence describing this failure, through [ShellWords].
  String message(BuildContext context) {
    final words = ShellWords.of(context);
    return switch (kind) {
      PictureFailureKind.refusedAddress => words.pictureRefused,
      PictureFailureKind.tooLarge =>
        width != null && height != null
            ? (frames != null && frames! > 1
                  ? words.pictureTooLargeFrames(width!, height!, frames!)
                  : words.pictureTooLarge(width!, height!))
            : words.pictureTooManyBytes,
      PictureFailureKind.loadFailed => words.pictureFailed,
      PictureFailureKind.unreadable => words.pictureUnreadable,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is PictureFailure &&
      other.kind == kind &&
      other.width == width &&
      other.height == height &&
      other.frames == frames &&
      other.bytes == bytes &&
      other.statusCode == statusCode &&
      other.corsBlocked == corsBlocked;

  @override
  int get hashCode =>
      Object.hash(kind, width, height, frames, bytes, statusCode, corsBlocked);

  @override
  String toString() {
    final parts = <String>[kind.name];
    if (width != null && height != null) parts.add('${width}x$height');
    if (frames != null && frames! > 1) parts.add('$frames frames');
    if (bytes != null) parts.add('$bytes bytes');
    if (statusCode != null) parts.add('HTTP $statusCode');
    if (corsBlocked) parts.add('CORS');
    return 'PictureFailure(${parts.join(', ')})';
  }
}

/// Bounds a picture is held to before it is decoded. The defaults allow a 36 megapixel photograph, about 160 MB for a
/// moment as some decoders work, and refuse what claims gigabytes.
@immutable
final class PictureLimits {
  const PictureLimits({
    this.maxWidth = 8192,
    this.maxHeight = 8192,
    this.maxPixels = 40 * 1000 * 1000,
    this.maxFrames = 500,
    this.maxBytes = 20 * 1024 * 1024,
  }) : assert(maxWidth > 0),
       assert(maxHeight > 0),
       assert(maxPixels > 0),
       assert(maxFrames > 0),
       assert(maxBytes > 0);

  /// Maximum allowed width in pixels.
  final int maxWidth;

  /// Maximum allowed height in pixels.
  final int maxHeight;

  /// Maximum allowed total pixels (`width * height * frames`), so an animation counts every frame.
  final int maxPixels;

  /// Maximum allowed animation frames.
  final int maxFrames;

  /// Maximum allowed encoded size in bytes.
  final int maxBytes;

  /// Returns a [PictureFailure] if [width], [height] and [frames] exceed these limits, or null when within bounds.
  PictureFailure? check({
    required int width,
    required int height,
    int frames = 1,
  }) {
    if (width <= 0 || height <= 0 || frames <= 0) {
      return const PictureFailure(kind: PictureFailureKind.unreadable);
    }
    if (width > maxWidth || height > maxHeight || frames > maxFrames) {
      return PictureFailure(
        kind: PictureFailureKind.tooLarge,
        width: width,
        height: height,
        frames: frames,
      );
    }
    // Division avoids 64-bit signed integer overflow for huge 32-bit header values.
    if (height > maxPixels ~/ width) {
      return PictureFailure(
        kind: PictureFailureKind.tooLarge,
        width: width,
        height: height,
        frames: frames,
      );
    }
    final framePixels = width * height;
    if (frames > maxPixels ~/ framePixels) {
      return PictureFailure(
        kind: PictureFailureKind.tooLarge,
        width: width,
        height: height,
        frames: frames,
      );
    }
    return null;
  }

  /// Returns a [PictureFailure] if [length] exceeds [maxBytes], or null when within bounds.
  PictureFailure? checkBytes(int length) {
    if (length > maxBytes) {
      return PictureFailure(kind: PictureFailureKind.tooLarge, bytes: length);
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is PictureLimits &&
      other.maxWidth == maxWidth &&
      other.maxHeight == maxHeight &&
      other.maxPixels == maxPixels &&
      other.maxFrames == maxFrames &&
      other.maxBytes == maxBytes;

  @override
  int get hashCode =>
      Object.hash(maxWidth, maxHeight, maxPixels, maxFrames, maxBytes);

  @override
  String toString() =>
      'PictureLimits(${maxWidth}x$maxHeight, maxPixels: $maxPixels, '
      'maxFrames: $maxFrames, maxBytes: $maxBytes)';
}

/// A [PictureFailure] on its way to the widget; not exported.
final class PictureFailureException implements Exception {
  const PictureFailureException(this.failure);

  final PictureFailure failure;

  @override
  String toString() => failure.toString();
}
