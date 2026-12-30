import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'checks.dart';
import 'limits.dart';

final HttpClient _client = HttpClient()
  ..connectionTimeout = const Duration(seconds: 30);

/// The longest a server may be silent.
const _quiet = Duration(seconds: 30);
const _maxRedirects = 5;

const _failed = PictureFailureException(
  PictureFailure(kind: PictureFailureKind.loadFailed),
);

/// Gets [uri], reading no more than [limits] allow and putting nothing of [uri] or [headers] into an error.
///
/// Redirects are followed here: [headers] stop at the first one that leaves [uri]'s scheme, host and port, which
/// `HttpClient` would do for the sign-in headers it knows and not for the app's own.
Future<Uint8List> platformFetchPictureBytes(
  Uri uri,
  Map<String, String> headers,
  PictureLimits limits,
) async {
  HttpClientRequest? request;
  try {
    var at = uri;
    var trusted = true;
    for (var redirects = 0; redirects <= _maxRedirects; redirects++) {
      request = await _client.getUrl(at).timeout(_quiet);
      request.followRedirects = false;
      if (trusted) headers.forEach(request.headers.set);
      final response = await request.close().timeout(_quiet);
      final status = response.statusCode;
      final to = response.headers.value(HttpHeaders.locationHeader);
      if (to != null && const [301, 302, 303, 307, 308].contains(status)) {
        await _leave(response);
        at = at.resolve(to);
        // A name and password in an address would be sent as a sign-in.
        if (at.userInfo.isNotEmpty ||
            !(at.isScheme('http') || at.isScheme('https'))) {
          break;
        }
        trusted = trusted && at.origin == uri.origin;
        continue;
      }
      if (status < 200 || status >= 300) {
        await _leave(response);
        throw PictureFailureException(
          PictureFailure(
            kind: PictureFailureKind.loadFailed,
            statusCode: status,
          ),
        );
      }
      return await _read(response, limits);
    }
    throw _failed;
  } on PictureFailureException {
    rethrow;
  } on Object {
    request?.abort();
    throw _failed;
  }
}

/// Closes the connection with the body unread.
Future<void> _leave(HttpClientResponse response) =>
    response.listen(null).cancel();

Future<Uint8List> _read(
  HttpClientResponse response,
  PictureLimits limits,
) async {
  final declared = limits.checkBytes(response.contentLength);
  if (declared != null) {
    await _leave(response);
    throw PictureFailureException(declared);
  }
  final read = BytesBuilder(copy: false);
  // Leaving the loop by the throw cancels the response.
  await for (final chunk in response.timeout(_quiet)) {
    read.add(chunk);
    final over = limits.checkBytes(read.length);
    if (over != null) throw PictureFailureException(over);
  }
  return read.takeBytes();
}
