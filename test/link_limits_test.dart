// What a link does at the limits of its multiplexer: many streams at once, a channel that does not take messages, a follower that
// asks and does not read, and a reply too large to carry.
import 'dart:async';
import 'dart:typed_data';

import 'package:caney/instance_link.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _b(List<int> bytes) => Uint8List.fromList(bytes);

var _serial = 0;

Future<(InstanceLink, InstanceLink)> _link([
  LinkChannel? over,
  LinkChannel? other,
]) async {
  final (a, b) = over == null ? memoryChannels() : (over, other!);
  _serial++;
  final both = await Future.wait([
    InstanceLink.connect(
      a,
      me: InstanceInfo(id: 'a$_serial', name: 'A'),
      side: LinkSide.first,
    ),
    InstanceLink.connect(
      b,
      me: InstanceInfo(id: 'b$_serial', name: 'B'),
      side: LinkSide.second,
    ),
  ]);
  return (both[0], both[1]);
}

/// A channel whose sends stop completing while [stalled] is set, as over a stream whose reader is frozen.
final class _Stalling implements LinkChannel {
  _Stalling(this._inner);

  final LinkChannel _inner;
  Completer<void>? stalled;

  @override
  Stream<Uint8List> get incoming => _inner.incoming;

  @override
  Future<void> send(Uint8List bytes) async {
    await stalled?.future;
    await _inner.send(bytes);
  }

  @override
  Future<void> close() => _inner.close();
}

void main() {
  group('more streams than the link holds', () {
    test('hand-overs wait their turn, in order, and all are taken', () async {
      final (a, b) = await _link();
      final seen = <String>[];
      b.offers.listen((offer) {
        seen.add(offer.id);
        unawaited(offer.take(() async {}));
      });
      final results = await Future.wait([
        for (var i = 0; i < 40; i++) a.handOver('id$i', 'page', _b([1])),
      ]);
      expect(results, everyElement(isA<HandOverTaken>()));
      expect(seen, [for (var i = 0; i < 40; i++) 'id$i']);
      await a.close();
    });

    test('calls wait their turn and all are answered', () async {
      final (a, b) = await _link();
      unawaited(() async {
        for (;;) {
          final stream = await b.accept();
          if (stream == null) return;
          unawaited(
            CallStream.serve<int, int>(
              stream,
              decode: (x) => x[0],
              encode: (x) => _b([x]),
              handler: (x) async {
                await Future<void>.delayed(const Duration(milliseconds: 20));
                return x;
              },
            ),
          );
        }
      }());
      final answers = await Future.wait([
        for (var i = 0; i < 40; i++)
          CallStream.call<int, int>(
            a,
            'echo',
            i,
            encode: (x) => _b([x]),
            decode: (x) => x[0],
          ),
      ]);
      expect(answers, [for (var i = 0; i < 40; i++) i]);
      await a.close();
    });

    test(
      'a hand-over that waits for its turn is withdrawn at its time',
      () async {
        final (a, b) = await _link();
        final offers = <HandOverOffer>[];
        b.offers.listen(offers.add);
        final holding = [
          for (var i = 0; i < 16; i++)
            a.handOver(
              'held$i',
              'page',
              _b([1]),
              timeout: const Duration(minutes: 5),
            ),
        ];
        final late = await a
            .handOver(
              'late',
              'page',
              _b([1]),
              timeout: const Duration(milliseconds: 100),
            )
            .timeout(const Duration(seconds: 3));
        expect(late, isA<HandOverWithdrawn>());
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(offers.map((o) => o.id), isNot(contains('late')));
        await a.close();
        await Future.wait(holding);
      },
    );
  });

  test(
    'a hand-over over a channel that stalls is withdrawn at its time',
    () async {
      final (x, y) = memoryChannels();
      final stalling = _Stalling(x);
      final (a, b) = await _link(stalling, y);
      b.offers.listen((_) {});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      stalling.stalled = Completer<void>();
      final result = await a
          .handOver(
            'one',
            'page',
            _b([1]),
            timeout: const Duration(milliseconds: 200),
          )
          .timeout(const Duration(seconds: 3));
      expect(result, isA<HandOverWithdrawn>());
      stalling.stalled!.complete();
      stalling.stalled = null;
      await a.close();
    },
  );

  test('a follower that asks and does not read is sent one snapshot waiting, not one for each ask', () async {
    final (a, b) = await _link();
    var encoded = 0;
    unawaited(() async {
      final stream = (await b.accept())!;
      StatePublisher<int, int>(
        stream,
        StateCodec<int, int>(
          encodeSnapshot: (_) {
            encoded++;
            return Uint8List(64 * 1024);
          },
          decodeSnapshot: (_) => 0,
          encodeUpdate: (_) => _b([1]),
          decodeUpdate: (_) => 0,
        ),
        snapshot: () => 0,
      );
    }());
    final stream = await a.open('state');
    for (var i = 0; i < 500; i++) {
      await stream.send(_b([2]));
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
    var got = 0;
    for (;;) {
      final message = await stream.receive().timeout(
        const Duration(seconds: 1),
        onTimeout: () => null,
      );
      if (message == null) break;
      got++;
    }
    expect(got, lessThan(40));
    expect(encoded, lessThan(40));
    await a.close();
  });

  test(
    'a reply too large for the link is a failure of the call, told to onError',
    () async {
      final errors = <Object>[];
      final unhandled = <Object>[];
      Object? caller;
      await runZonedGuarded(() async {
        final (a, b) = await _link();
        unawaited(() async {
          final stream = (await b.accept())!;
          unawaited(
            CallStream.serve<int, int>(
              stream,
              decode: (x) => x[0],
              encode: (_) => Uint8List(16 * 1024 * 1024),
              handler: (x) => x,
              onError: (e, _) => errors.add(e),
            ),
          );
        }());
        try {
          await CallStream.call<int, int>(
            a,
            'big',
            1,
            encode: (x) => _b([x]),
            decode: (x) => x.length,
          );
        } on Object catch (e) {
          caller = e;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await a.close();
      }, (error, stack) => unhandled.add(error));
      expect(caller, isA<CallFailure>().having((f) => f.code, 'code', 500));
      expect(errors, hasLength(1));
      expect(unhandled, isEmpty);
    },
  );
}
