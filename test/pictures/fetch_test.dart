@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:caney/src/pictures/fetch_io.dart';
import 'package:caney/src/pictures/fetches.dart';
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

/// A server that says it sends 1000 bytes and then does as [then] does. The future ends when the client hangs up.
Future<(Uri, Future<void>)> _slow(void Function(Socket socket) then) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(server.close);
  final gone = Completer<void>();
  void end() {
    if (!gone.isCompleted) gone.complete();
  }

  server.listen((socket) {
    addTearDown(socket.destroy);
    var answered = false;
    socket.listen(
      (_) {
        if (answered) return;
        answered = true;
        then(socket);
      },
      onDone: end,
      onError: (_) => end(),
    );
    socket.done.then((_) {}, onError: (_) => end());
  });
  return (Uri.parse('http://127.0.0.1:${server.port}/a'), gone.future);
}

void _trickle(Socket socket) {
  socket.write('HTTP/1.1 200 OK\r\nContent-Length: 1000\r\n\r\n');
  Timer.periodic(const Duration(milliseconds: 20), (timer) {
    try {
      socket.add([1]);
    } on Object {
      timer.cancel();
    }
  });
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

  test('a fetch nobody wants hangs up, with its answer half read', () async {
    final (address, hungUp) = await _slow(_trickle);
    final unwanted = Completer<void>();
    final refused = _refusal(
      platformFetchPictureBytes(
        address,
        const {},
        const PictureLimits(),
        unwanted: unwanted.future,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    unwanted.complete();
    await hungUp.timeout(const Duration(seconds: 3));
    expect((await refused).kind, PictureFailureKind.loadFailed);
  });

  test('a fetch nobody wants hangs up before any answer', () async {
    final (address, hungUp) = await _slow((_) {});
    final unwanted = Completer<void>();
    final refused = _refusal(
      platformFetchPictureBytes(
        address,
        const {},
        const PictureLimits(),
        unwanted: unwanted.future,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    unwanted.complete();
    await hungUp.timeout(const Duration(seconds: 3));
    expect((await refused).kind, PictureFailureKind.loadFailed);
  });

  test('a server silent for too long fails, and is hung up on', () async {
    for (final answer in <void Function(Socket)>[
      (_) {},
      (socket) => socket.write('HTTP/1.1 200 OK\r\nContent-Length: 9\r\n\r\n'),
    ]) {
      final (address, hungUp) = await _slow(answer);
      final why = await _refusal(
        platformFetchPictureBytes(
          address,
          const {},
          const PictureLimits(),
          quiet: const Duration(milliseconds: 200),
        ),
      ).timeout(const Duration(seconds: 3));
      expect(why.kind, PictureFailureKind.loadFailed);
      await hungUp.timeout(const Duration(seconds: 3));
    }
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

  test('a server that goes on sending keeps its place among the 12', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    pictureSilentLimit = const Duration(milliseconds: 500);
    addTearDown(() => pictureSilentLimit = const Duration(seconds: 4));
    addTearDown(forgetPictureFetches);
    var others = 0;
    final other = await _serve((_) => others++);
    PictureWant want(Uri address) {
      final want = PictureWant(
        address,
        headers: const {},
        fetch: null,
        limits: const PictureLimits(),
      );
      want.fetch.bytes(address).ignore();
      return want;
    }

    final sending = <PictureWant>[];
    for (var server = 0; server < 2; server++) {
      final (address, _) = await _slow(_trickle);
      for (var i = 0; i < 6; i++) {
        sending.add(want(address.replace(path: '/$i')));
      }
    }
    final last = want(_at(other, '/last'));
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(others, 0);
    for (final one in sending) {
      one.release();
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(others, 1);
    last.release();
  });
}
