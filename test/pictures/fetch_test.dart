@TestOn('vm')
library;

import 'dart:io';

import 'package:caney/src/pictures/fetch_io.dart';
import 'package:caney/src/pictures/limits.dart';
import 'package:flutter_test/flutter_test.dart';

/// A server on this computer that answers by the request's path.
Future<HttpServer> _serve(void Function(HttpRequest request) answer) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen(answer);
  addTearDown(() => server.close(force: true));
  return server;
}

Uri _at(HttpServer server, String path) =>
    Uri.parse('http://127.0.0.1:${server.port}$path');

void _redirect(HttpRequest request, String to) {
  request.response
    ..statusCode = 302
    ..headers.set('location', to)
    ..close();
}

Future<PictureFailure> _refusal(Future<Object?> fetch) async {
  try {
    await fetch;
  } on PictureFailureException catch (error) {
    return error.failure;
  }
  fail('not refused');
}

void main() {
  const headers = {'Authorization': 'Bearer secret', 'X-Token': 'secret'};

  test('headers follow a redirect to the same server, and no other', () async {
    final seen = <String, List<String?>>{};
    void record(HttpRequest request) {
      seen[request.uri.path] = [
        request.headers.value('authorization'),
        request.headers.value('x-token'),
      ];
    }

    final other = await _serve((request) {
      record(request);
      request.response
        ..add([1, 2, 3])
        ..close();
    });
    final first = await _serve((request) {
      record(request);
      if (request.uri.path == '/start') return _redirect(request, '/same');
      _redirect(request, '${_at(other, '/away')}');
    });

    final bytes = await platformFetchPictureBytes(
      _at(first, '/start'),
      headers,
      const PictureLimits(),
    );
    expect(bytes, [1, 2, 3]);
    expect(seen['/start'], ['Bearer secret', 'secret']);
    expect(seen['/same'], ['Bearer secret', 'secret']);
    expect(seen['/away'], [null, null]);
  });

  test('a redirect with no end, or to what is not http, is refused', () async {
    var asked = 0;
    final server = await _serve((request) {
      asked++;
      _redirect(
        request,
        request.uri.path == '/file' ? 'file:///etc/passwd' : '/again',
      );
    });
    for (final path in ['/file', '/loop']) {
      final why = await _refusal(
        platformFetchPictureBytes(
          _at(server, path),
          const {},
          const PictureLimits(),
        ),
      );
      expect(why.kind, PictureFailureKind.loadFailed, reason: path);
    }
    expect(asked, lessThan(10));
  });

  test('a redirect to an address with a user name is refused', () async {
    var reached = 0;
    final other = await _serve((request) {
      reached++;
      request.response
        ..add([1])
        ..close();
    });
    final first = await _serve((request) {
      _redirect(request, 'http://admin:admin@127.0.0.1:${other.port}/x');
    });
    final why = await _refusal(
      platformFetchPictureBytes(
        _at(first, '/a'),
        const {},
        const PictureLimits(),
      ),
    );
    expect(why.kind, PictureFailureKind.loadFailed);
    expect(reached, 0);
  });

  test('more bytes than allowed are not read, declared or not', () async {
    final server = await _serve((request) {
      final response = request.response;
      if (request.uri.path == '/declared') {
        response.contentLength = 100;
      }
      response
        ..add(List.filled(100, 7))
        ..close();
    });
    for (final path in ['/declared', '/chunked']) {
      final why = await _refusal(
        platformFetchPictureBytes(
          _at(server, path),
          const {},
          const PictureLimits(maxBytes: 10),
        ),
      );
      expect(why.kind, PictureFailureKind.tooLarge, reason: path);
    }
  });

  test('an error status is told, and nothing of the address', () async {
    final server = await _serve((request) {
      request.response
        ..statusCode = 404
        ..write('no such picture')
        ..close();
    });
    final why = await _refusal(
      platformFetchPictureBytes(
        _at(server, '/a.png?ticket=secret'),
        headers,
        const PictureLimits(),
      ),
    );
    expect(why.statusCode, 404);
    expect('$why', isNot(contains('secret')));
  });
}
