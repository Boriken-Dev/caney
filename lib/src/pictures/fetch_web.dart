import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'limits.dart';

/// Fetches [uri] in a browser via `XMLHttpRequest`, aborting if [limits.maxBytes] is exceeded and flagging cross-origin
/// read refusals via [PictureFailure.corsBlocked]. Never logs [uri] or [headers].
Future<Uint8List> platformFetchPictureBytes(
  Uri uri,
  Map<String, String> headers,
  PictureLimits limits,
) {
  final completer = Completer<Uint8List>();
  final request = web.XMLHttpRequest();
  var abortedForSize = false;

  void fail(PictureFailure failure) {
    if (!completer.isCompleted) {
      completer.completeError(PictureFailureException(failure));
    }
  }

  try {
    request
      ..open('GET', uri.toString(), true)
      ..responseType = 'arraybuffer';
    headers.forEach((name, value) => request.setRequestHeader(name, value));
  } on Object {
    fail(const PictureFailure(kind: PictureFailureKind.loadFailed));
    return completer.future;
  }

  request.addEventListener(
    'progress',
    ((web.ProgressEvent event) {
      if (completer.isCompleted) return;
      final size = event.lengthComputable && event.total > event.loaded
          ? event.total
          : event.loaded;
      if (size > limits.maxBytes) {
        abortedForSize = true;
        request.abort();
        fail(PictureFailure(kind: PictureFailureKind.tooLarge, bytes: size));
      }
    }).toJS,
  );

  request.addEventListener(
    'load',
    ((web.Event _) {
      if (completer.isCompleted) return;
      final status = request.status;
      final ok = (status >= 200 && status < 300) || status == 304;
      if (!ok) {
        fail(
          PictureFailure(
            kind: PictureFailureKind.loadFailed,
            statusCode: status == 0 ? null : status,
          ),
        );
        return;
      }
      final response = request.response;
      if (response == null || !response.isA<JSArrayBuffer>()) {
        fail(const PictureFailure(kind: PictureFailureKind.unreadable));
        return;
      }
      final bytes = (response as JSArrayBuffer).toDart.asUint8List();
      if (bytes.length > limits.maxBytes) {
        fail(
          PictureFailure(
            kind: PictureFailureKind.tooLarge,
            bytes: bytes.length,
          ),
        );
        return;
      }
      if (bytes.isEmpty) {
        fail(const PictureFailure(kind: PictureFailureKind.unreadable));
        return;
      }
      completer.complete(bytes);
    }).toJS,
  );

  request.addEventListener(
    'error',
    ((web.Event _) {
      if (abortedForSize || completer.isCompleted) return;
      final scheme = uri.scheme.toLowerCase();
      final crossOrigin =
          (scheme == 'http' || scheme == 'https') &&
          Uri.base.hasAuthority &&
          uri.origin != Uri.base.origin;
      fail(
        PictureFailure(
          kind: PictureFailureKind.loadFailed,
          corsBlocked: crossOrigin,
        ),
      );
    }).toJS,
  );

  request.addEventListener(
    'abort',
    ((web.Event _) {
      if (!abortedForSize) {
        fail(const PictureFailure(kind: PictureFailureKind.loadFailed));
      }
    }).toJS,
  );

  try {
    request.send();
  } on Object {
    fail(const PictureFailure(kind: PictureFailureKind.loadFailed));
  }
  return completer.future;
}
