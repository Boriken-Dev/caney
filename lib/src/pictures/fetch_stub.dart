import 'dart:typed_data';

import 'limits.dart';

/// Platform byte fetcher stub (never reached on IO or web).
Future<Uint8List> platformFetchPictureBytes(
  Uri uri,
  Map<String, String> headers,
  PictureLimits limits, {
  Future<void>? unwanted,
  Duration quiet = const Duration(seconds: 30),
}) => Future.error(
  const PictureFailureException(
    PictureFailure(kind: PictureFailureKind.loadFailed),
  ),
);
