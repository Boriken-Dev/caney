// Calls and state over an InstanceLink: the snapshot and its updates, and the call.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cabuya/cabuya.dart' show DataFrame, Frame, MuxLimits;
import 'package:caney/instance_link.dart';
// The limits of a channel are caney's own channels' to set.
// ignore: implementation_imports
import 'package:caney/src/link/channel.dart' show ChannelTerms;
import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));
String _text(Uint8List bytes) => utf8.decode(bytes);

/// Whether [bytes] carry state update [number].
bool Function(Uint8List) _isUpdate(int number) => (bytes) {
  final frame = Frame.decode(bytes);
  if (frame is! DataFrame || frame.body.length < 5) return false;
  final body = frame.body;
  return body[0] == 1 &&
      ByteData.sublistView(body).getUint32(1, Endian.little) == number;
};

/// A channel that drops what it is given to send when [drop] says so.
final class _Lossy implements LinkChannel {
  _Lossy(this._inner, this.drop);

  final LinkChannel _inner;
  final bool Function(Uint8List) drop;

  @override
  Stream<Uint8List> get incoming => _inner.incoming;

  @override
  Future<void> send(Uint8List bytes) async {
    if (drop(bytes)) return;
    await _inner.send(bytes);
  }

  @override
  Future<void> close() => _inner.close();
}

/// A channel with the multiplexer limits a test asks for.
final class _Limited implements LinkChannel, ChannelTerms {
  _Limited(this._inner, this.limits);

  final LinkChannel _inner;
  @override
  final MuxLimits limits;

  @override
  void begin({required bool first}) {}

  @override
  Stream<Uint8List> get incoming => _inner.incoming;

  @override
  Future<void> send(Uint8List bytes) => _inner.send(bytes);

  @override
  Future<void> close() => _inner.close();
}

Uint8List _number(int value) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, value);
int _numberOf(Uint8List bytes) => ByteData.sublistView(bytes).getUint32(0);
const _numbers = StateCodec<int, int>(
  encodeSnapshot: _number,
  decodeSnapshot: _numberOf,
  encodeUpdate: _number,
  decodeUpdate: _numberOf,
);

Future<Object> _failureOf(Future<Object?> call) async {
  try {
    await call;
  } on Object catch (error) {
    return error;
  }
  fail('the call answered');
}

/// The two ends of a link over [a] and [b].
Future<(InstanceLink, InstanceLink)> _over(LinkChannel a, LinkChannel b) async {
  final links = await Future.wait([
    InstanceLink.connect(
      a,
      me: const InstanceInfo(id: 'opener', name: 'Opener'),
      side: LinkSide.first,
    ),
    InstanceLink.connect(
      b,
      me: const InstanceInfo(id: 'other', name: 'Other'),
      side: LinkSide.second,
    ),
  ]);
  return (links[0], links[1]);
}

/// Two ends of a link over memory channels.
Future<(InstanceLink, InstanceLink)> _joined({MuxLimits? limits}) {
  final (a, b) = memoryChannels();
  if (limits == null) return _over(a, b);
  return _over(_Limited(a, limits), _Limited(b, limits));
}

/// A channel that ends in the very turn a message [endsAt] arrives: what reads it sees that message, then the end.
final class _EndsWithMessage implements LinkChannel {
  _EndsWithMessage(this._inner, this.endsAt) {
    _inner.incoming.listen((bytes) {
      if (_incoming.isClosed) return;
      _incoming.add(bytes);
      if (endsAt(bytes)) unawaited(_incoming.close());
    }, onDone: () => unawaited(_incoming.close()));
  }

  final LinkChannel _inner;
  final bool Function(Uint8List) endsAt;
  final _incoming = StreamController<Uint8List>(sync: true);

  @override
  Stream<Uint8List> get incoming => _incoming.stream;

  @override
  Future<void> send(Uint8List bytes) => _inner.send(bytes);

  @override
  Future<void> close() => _inner.close();
}

void main() {
  group('StateStream', () {
    final codec = StateCodec<int, int>(
      encodeSnapshot: (state) => _bytes('$state'),
      decodeSnapshot: (bytes) => int.parse(_text(bytes)),
      encodeUpdate: (update) => _bytes('$update'),
      decodeUpdate: (bytes) => int.parse(_text(bytes)),
    );

    test('gives the snapshot, then the updates in order', () async {
      final (opener, window) = await _joined();
      var state = 10;
      final stream = await opener.open('state');
      final publisher = StatePublisher<int, int>(
        stream,
        codec,
        snapshot: () => state,
      );
      final follower = StateStream<int, int>((await window.accept())!, codec);
      final events = <StateEvent<int, int>>[];
      final done = follower.events.forEach(events.add);
      state += 1;
      await publisher.update(1);
      state += 2;
      await publisher.update(2);
      await publisher.close();
      await done;
      expect(events, hasLength(3));
      expect((events[0] as StateSnapshot<int, int>).state, 10);
      expect((events[1] as StateUpdate<int, int>).update, 1);
      expect((events[2] as StateUpdate<int, int>).update, 2);
      await opener.close();
      await window.close();
    });

    test('a skipped number asks for a new snapshot', () async {
      final (a, b) = memoryChannels();
      // Update 2 is lost on the way.
      final (opener, window) = await _over(_Lossy(a, _isUpdate(2)), b);
      var state = 0;
      final publisher = StatePublisher<int, int>(
        await opener.open('state'),
        codec,
        snapshot: () => state,
      );
      final follower = StateStream<int, int>((await window.accept())!, codec);
      final seen = <String>[];
      final sub = follower.events.listen((event) {
        seen.add(switch (event) {
          StateSnapshot(:final state) => 'snapshot $state',
          StateUpdate(:final update) => 'update $update',
        });
      });
      for (final n in [1, 2, 3]) {
        state = n;
        await publisher.update(n);
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(seen, ['snapshot 0', 'update 1', 'snapshot 3']);
      state = 4;
      await publisher.update(4);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(seen.last, 'update 4');
      unawaited(sub.cancel());
      await opener.close();
      await window.close();
    });

    test('a lost link ends the events with the stream error', () async {
      final (opener, window) = await _joined();
      final publisher = StatePublisher<int, int>(
        await opener.open('state'),
        codec,
        snapshot: () => 0,
      );
      final follower = StateStream<int, int>((await window.accept())!, codec);
      final events = <StateEvent<int, int>>[];
      final errors = <Object>[];
      final done = Completer<void>();
      follower.events.listen(
        events.add,
        onError: errors.add,
        onDone: done.complete,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(events.single, isA<StateSnapshot<int, int>>());
      await opener.close();
      await done.future;
      expect(errors.single, isA<StreamEnded>());
      expect((errors.single as StreamEnded).reason, 'link-lost');
      expect(publisher, isNotNull);
      await window.close();
    });

    // A listener that is paused is given nothing, so what the stream does at its end cannot wait for the listener.
    test(
      'a codec that throws reaches the events and closes the stream',
      () async {
        final (opener, window) = await _joined();
        final publisher = await opener.open('state');
        final stream = (await window.accept())!;
        var bad = false;
        final follower = StateStream<int, int>(
          stream,
          StateCodec<int, int>(
            encodeSnapshot: (state) => _bytes('$state'),
            decodeSnapshot: (bytes) => bad
                ? throw const FormatException('bad')
                : int.parse(_text(bytes)),
            encodeUpdate: (update) => _bytes('$update'),
            decodeUpdate: (bytes) => int.parse(_text(bytes)),
          ),
        );
        final errors = <Object>[];
        final events = <StateEvent<int, int>>[];
        final done = Completer<void>();
        final subscription = follower.events.listen(
          events.add,
          onError: errors.add,
          onDone: done.complete,
        );
        await publisher.send(Uint8List.fromList([0, 0, 0, 0, 0, 49]));
        await Future<void>.delayed(Duration.zero);
        expect(events, hasLength(1));
        subscription.pause();
        bad = true;
        await publisher.send(Uint8List.fromList([0, 0, 0, 0, 0, 50]));
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await expectLater(
          stream.send(_bytes('x')),
          throwsA(isA<StreamEnded>()),
        );
        expect(
          await publisher.receive().timeout(const Duration(seconds: 2)),
          isNull,
        );
        subscription.resume();
        await done.future;
        expect(errors.single, isA<FormatException>());
        await opener.close();
        await window.close();
      },
    );

    test('events that end in order close the stream', () async {
      final (opener, window) = await _joined();
      final publisher = await opener.open('state');
      final stream = (await window.accept())!;
      final follower = StateStream<int, int>(stream, codec);
      final done = Completer<void>();
      final events = <StateEvent<int, int>>[];
      final subscription = follower.events.listen(
        events.add,
        onDone: done.complete,
      );
      await publisher.send(Uint8List.fromList([0, 0, 0, 0, 0, 49]));
      await Future<void>.delayed(Duration.zero);
      subscription.pause();
      await publisher.finish();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await expectLater(stream.send(_bytes('x')), throwsA(isA<StreamEnded>()));
      subscription.resume();
      await done.future;
      expect(events, hasLength(1));
      await opener.close();
      await window.close();
    });
  });

  group('StatePublisher', () {
    test(
      'a follower that falls behind gets one snapshot for all it missed',
      () async {
        final (opener, window) = await _joined(
          limits: const MuxLimits(window: 64, maxWindow: 64),
        );
        var state = 0;
        final publisher = StatePublisher<int, int>(
          await opener.open('state'),
          _numbers,
          snapshot: () => state,
          maxPending: 8,
        );
        final follower = StateStream<int, int>(
          (await window.accept())!,
          _numbers,
        );
        final sent = <Future<void>>[];
        for (var i = 1; i <= 1000; i++) {
          state = i;
          sent.add(publisher.update(i));
        }
        final seen = <int>[];
        final snapshots = <int>[];
        final last = Completer<void>();
        // The link's end, at the end of the test, is an error of the events.
        final errors = <Object>[];
        follower.events.listen((event) {
          switch (event) {
            case StateSnapshot(:final state):
              snapshots.add(state);
              seen.add(state);
            case StateUpdate(:final update):
              seen.add(update);
          }
          if (seen.last == 1000 && !last.isCompleted) last.complete();
        }, onError: errors.add);
        await last.future.timeout(const Duration(seconds: 5));
        await Future.wait(sent).timeout(const Duration(seconds: 5));
        expect(seen.length, lessThan(100), reason: 'the queue was not dropped');
        expect(snapshots.last, 1000);
        // It goes on as before.
        state = 1001;
        await publisher.update(1001);
        await pumpEventQueue();
        expect(seen.last, 1001);
        expect(
          snapshots.last,
          1000,
          reason: 'one more update needs no snapshot',
        );
        expect(errors, isEmpty);
        await opener.close();
        await window.close();
      },
    );
  });

  group('CallStream', () {
    Future<void> serve(
      InstanceLink window,
      FutureOr<String> Function(String) handler,
    ) async {
      final stream = (await window.accept())!;
      await CallStream.serve<String, String>(
        stream,
        decode: _text,
        encode: _bytes,
        handler: handler,
      );
    }

    Future<String> call(InstanceLink opener, String request) =>
        CallStream.call<String, String>(
          opener,
          'echo',
          request,
          encode: _bytes,
          decode: _text,
        );

    test('returns the reply', () async {
      final (opener, window) = await _joined();
      unawaited(serve(window, (request) => 'you said $request'));
      expect(await call(opener, 'hi'), 'you said hi');
      await opener.close();
      await window.close();
    });

    test('one stream per call, each its own', () async {
      final (opener, window) = await _joined();
      unawaited(() async {
        for (var i = 0; i < 3; i++) {
          await serve(window, (request) => request.toUpperCase());
        }
      }());
      final replies = await Future.wait([
        call(opener, 'a'),
        call(opener, 'b'),
        call(opener, 'c'),
      ]);
      expect(replies, ['A', 'B', 'C']);
      await opener.close();
      await window.close();
    });

    test('gives the typed failure the handler threw', () async {
      final (opener, window) = await _joined();
      unawaited(
        serve(window, (_) => throw const CallFailure(404, 'no such run')),
      );
      final failure = await call(
        opener,
        'x',
      ).then<Object?>((_) => null, onError: (Object e) => e);
      expect(failure, isA<CallFailure>());
      expect((failure as CallFailure).code, 404);
      expect(failure.message, 'no such run');
      await opener.close();
      await window.close();
    });

    test(
      'a handler that throws otherwise fails the call without its text',
      () async {
        final (opener, window) = await _joined();
        unawaited(serve(window, (_) => throw StateError('secret detail')));
        final failure = await call(
          opener,
          'x',
        ).then<Object?>((_) => null, onError: (Object e) => e);
        expect(failure, isA<CallFailure>());
        expect((failure as CallFailure).message, isNot(contains('secret')));
        await opener.close();
        await window.close();
      },
    );

    test('fails differently on a link that went', () async {
      final (opener, window) = await _joined();
      final stream = (await () async {
        final pending = window.accept();
        final reply = call(
          opener,
          'x',
        ).then<Object?>((_) => null, onError: (Object e) => e);
        return (await pending, reply);
      }());
      final reply = stream.$2;
      await window.close();
      final failure = await reply;
      expect(failure, isA<StreamEnded>());
      expect(failure, isNot(isA<CallFailure>()));
      expect((failure as StreamEnded).reason, 'link-lost');
      await opener.close();
    });

    test(
      'a reply that arrived is returned when the link goes before finish',
      () async {
        final (a, b) = memoryChannels();
        final link = _EndsWithMessage(
          a,
          (bytes) => utf8.decode(bytes, allowMalformed: true).contains('said'),
        );
        final (opener, window) = await _over(link, b);
        unawaited(serve(window, (request) => 'you said $request'));
        expect(await call(opener, 'hi'), 'you said hi');
        await opener.close();
        await window.close();
      },
    );

    test('a call on a link already closed fails as a lost link', () async {
      final (opener, window) = await _joined();
      await opener.close();
      final failure = await call(
        opener,
        'x',
      ).then<Object?>((_) => null, onError: (Object e) => e);
      expect(failure, isA<StreamEnded>());
      expect((failure as StreamEnded).reason, 'link-lost');
      await window.close();
    });

    test(
      'an error the handler did not choose is reported here and hidden there',
      () async {
        final (opener, window) = await _joined();
        final reported = <Object>[];
        unawaited(() async {
          final stream = (await window.accept())!;
          await CallStream.serve<String, String>(
            stream,
            decode: _text,
            encode: _bytes,
            handler: (_) => throw StateError('the secret path /srv/x'),
            onError: (error, stack) => reported.add(error),
          );
        }());
        final failure = await _failureOf(
          CallStream.call<String, String>(
            opener,
            'greet',
            'ada',
            encode: _bytes,
            decode: _text,
          ),
        );
        expect(failure, isA<CallFailure>());
        expect('$failure', isNot(contains('/srv/x')));
        expect(reported.single, isA<StateError>());
        await opener.close();
        await window.close();
      },
    );

    test('an error nobody listens for goes to FlutterError', () async {
      final (opener, window) = await _joined();
      final before = FlutterError.onError;
      final reported = <Object>[];
      FlutterError.onError = (details) => reported.add(details.exception);
      addTearDown(() => FlutterError.onError = before);
      unawaited(() async {
        await CallStream.serve<String, String>(
          (await window.accept())!,
          decode: _text,
          encode: _bytes,
          handler: (_) => throw StateError('a bug'),
        );
      }());
      await _failureOf(
        CallStream.call<String, String>(
          opener,
          'greet',
          'ada',
          encode: _bytes,
          decode: _text,
        ),
      );
      expect(reported.single, isA<StateError>());
      await opener.close();
      await window.close();
    });

    test('a reply that is no reply ends as broken', () async {
      for (final reply in [
        [1],
        [1, 0, 0],
        [7, 1, 2, 3, 4, 5],
      ]) {
        final (opener, window) = await _joined();
        unawaited(() async {
          final stream = (await window.accept())!;
          await stream.receive();
          await stream.send(Uint8List.fromList(reply));
          await stream.finish();
        }());
        final failure = await _failureOf(
          CallStream.call<String, String>(
            opener,
            'greet',
            'ada',
            encode: _bytes,
            decode: _text,
          ),
        );
        expect(failure, isA<StreamEnded>(), reason: '$reply');
        expect((failure as StreamEnded).reason, 'broken', reason: '$reply');
        await opener.close();
        await window.close();
      }
    });
  });
}
