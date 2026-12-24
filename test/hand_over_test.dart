// The hand-over between two instances: ready, go, have, with the link broken at each place in between. Every message goes
// through a wire the test holds, so a break falls exactly where the test puts it.
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cabuya/cabuya.dart'
    show CloseFrame, DataFrame, Frame, Mux, OpenFrame, Side;
import 'package:caney/instance_link.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

const _handOver = 'caney/hand-over';
const _ready = 1;
const _go = 1;
const _have = 2;

/// One way of a [_Wire]: what one end sent, given to the other unless the test holds it.
final class _Way {
  final _to = StreamController<Uint8List>(sync: true);
  final _queue = Queue<Uint8List>();
  bool Function(Frame frame)? _holdAt;
  Completer<void>? _held;
  var _holding = false;

  /// Holds the first message [at] matches and every one after it, until [release]. Completes when one was held.
  Future<void> hold(bool Function(Frame frame) at) {
    _holdAt = at;
    return (_held = Completer<void>()).future;
  }

  /// Gives what was held, in order, and holds nothing more.
  void release() {
    _holding = false;
    _holdAt = null;
    while (_queue.isNotEmpty && !_to.isClosed) {
      _to.add(_queue.removeFirst());
    }
  }

  void _put(Uint8List bytes, Frame? frame) {
    final at = _holdAt;
    if (!_holding && at != null && frame != null && at(frame)) {
      _holding = true;
      _held?.complete();
    }
    if (_holding) {
      _queue.add(bytes);
    } else {
      // In a later microtask, as a channel delivers.
      scheduleMicrotask(() {
        if (!_to.isClosed) _to.add(bytes);
      });
    }
  }
}

/// A channel between two ends that the test can hold in either way and cut at any moment.
final class _Wire {
  _Wire() {
    a = _WireEnd(this, toThem: ab, fromThem: ba);
    b = _WireEnd(this, toThem: ba, fromThem: ab);
  }

  /// From [a] to [b], and back.
  final ab = _Way();
  final ba = _Way();
  late final _WireEnd a;
  late final _WireEnd b;
  var cutDone = false;

  // The protocol of each stream, by id, as the open frames said.
  final protocols = <int, String>{};

  /// Ends the channel at both ends; what is held is lost.
  void cut() {
    if (cutDone) return;
    cutDone = true;
    unawaited(ab._to.close());
    unawaited(ba._to.close());
  }

  /// Whether [frame] is a one-byte answer [byte] on a hand-over stream.
  bool answer(Frame frame, int byte) =>
      frame is DataFrame &&
      protocols[frame.stream] == _handOver &&
      frame.body.length == 1 &&
      frame.body[0] == byte;

  /// Whether [frame] closes a hand-over stream.
  bool closing(Frame frame) =>
      frame is CloseFrame && protocols[frame.stream] == _handOver;
}

final class _WireEnd implements LinkChannel {
  _WireEnd(this._wire, {required this.toThem, required this.fromThem});

  final _Wire _wire;
  final _Way toThem;
  final _Way fromThem;

  @override
  Stream<Uint8List> get incoming => fromThem._to.stream;

  @override
  Future<void> send(Uint8List bytes) async {
    if (_wire.cutDone) throw const StreamEnded('link-lost');
    final copy = Uint8List.fromList(bytes);
    final frame = Frame.decode(copy);
    if (frame is OpenFrame) _wire.protocols[frame.stream] = frame.protocol;
    toThem._put(copy, frame);
  }

  @override
  Future<void> close() async => _wire.cut();
}

var _serial = 0;

/// A sender and a receiver, each with an id of its own to this test, linked over [wire] (a new one when null).
final class _Pair {
  _Pair._(this.wire, this.sender, this.receiver);

  final _Wire wire;
  final InstanceLink sender;
  final InstanceLink receiver;

  static Future<_Pair> make({
    InstanceInfo? senderInfo,
    InstanceInfo? receiverInfo,
  }) async {
    _serial++;
    return link(
      senderInfo ?? InstanceInfo(id: 'sender-$_serial', name: 'Sender'),
      receiverInfo ?? InstanceInfo(id: 'receiver-$_serial', name: 'Receiver'),
    );
  }

  static Future<_Pair> link(InstanceInfo s, InstanceInfo r) async {
    final wire = _Wire();
    final both = await Future.wait([
      InstanceLink.connect(wire.a, me: s, side: LinkSide.first),
      InstanceLink.connect(wire.b, me: r, side: LinkSide.second),
    ]);
    return _Pair._(wire, both[0], both[1]);
  }

  /// The same two instances linked again, as after a page loaded again.
  Future<_Pair> again() => link(receiver.peer, sender.peer);

  Future<void> close() async {
    await sender.close();
    await receiver.close();
  }
}

/// The next offer [link] gets.
Future<HandOverOffer> _nextOffer(InstanceLink link) => link.offers.first;

void main() {
  test('a hand-over that arrives together with the greeting waits for the app that listens as soon as it is linked', () async {
    final wire = _Wire();
    unawaited(wire.ab.hold((_) => true));
    final linked = InstanceLink.connect(
      wire.b,
      me: const InstanceInfo(id: 'early-receiver', name: 'Receiver'),
      side: LinkSide.second,
    );
    var started = 0;
    final served = () async {
      final link = await linked;
      link.offers.listen((offer) async {
        expect(offer.from.id, 'early-sender');
        await offer.take(() async => started++);
      });
      return link;
    }();
    final sender = await InstanceLink.connect(
      wire.a,
      me: const InstanceInfo(id: 'early-sender', name: 'Sender'),
      side: LinkSide.first,
    );
    final result = sender.handOver('early', 'page', _bytes('what'));
    final fate = sender.fateOf('never offered');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    wire.ab.release();
    await served;
    expect(
      await result.timeout(const Duration(seconds: 5)),
      isA<HandOverTaken>(),
    );
    expect(started, 1);
    expect(await fate, HandOverFate.forgotten);
    wire.cut();
  });

  group('a link that ends', () {
    test(
      'before ready: the sender keeps it, take is false, start never runs',
      () async {
        final pair = await _Pair.make();
        final offered = _nextOffer(pair.receiver);
        final result = pair.sender.handOver('draft-1', 'draft', _bytes('d'));
        final offer = await offered;
        pair.wire.cut();
        expect(await result, isA<HandOverUnknown>());
        var ran = false;
        expect(await offer.take(() async => ran = true), isFalse);
        expect(ran, isFalse);
        final next = await pair.again();
        expect(await next.sender.fateOf('draft-1'), HandOverFate.notTaken);
        await next.close();
      },
    );

    test('between ready and go: the sender keeps it, take is false, start never runs', () async {
      final pair = await _Pair.make();
      final goHeld = pair.wire.ab.hold((f) => pair.wire.answer(f, _go));
      final offered = _nextOffer(pair.receiver);
      final result = pair.sender.handOver('draft-2', 'draft', _bytes('d'));
      final offer = await offered;
      var ran = false;
      final taking = offer.take(() async => ran = true);
      await goHeld;
      pair.wire.cut();
      expect(await result, isA<HandOverUnknown>());
      expect(await taking, isFalse);
      expect(ran, isFalse);
      final next = await pair.again();
      expect(await next.sender.fateOf('draft-2'), HandOverFate.notTaken);
      await next.close();
    });

    test(
      'between go and have: the receiver has it, the sender may still',
      () async {
        final pair = await _Pair.make();
        final haveHeld = pair.wire.ba.hold((f) => pair.wire.answer(f, _have));
        final offered = _nextOffer(pair.receiver);
        final result = pair.sender.handOver('draft-3', 'draft', _bytes('d'));
        final offer = await offered;
        var ran = false;
        final taking = offer.take(() async => ran = true);
        await haveHeld;
        pair.wire.cut();
        expect(await result, isA<HandOverUnknown>());
        expect(await taking, isTrue);
        expect(ran, isTrue);
        final next = await pair.again();
        expect(await next.sender.fateOf('draft-3'), HandOverFate.taken);
        await next.close();
      },
    );

    test(
      'while start runs: start goes on, and the fate waits for it',
      () async {
        final pair = await _Pair.make();
        final offered = _nextOffer(pair.receiver);
        final result = pair.sender.handOver('draft-4', 'draft', _bytes('d'));
        final offer = await offered;
        final started = Completer<void>();
        final finish = Completer<void>();
        final taking = offer.take(() async {
          started.complete();
          await finish.future;
        });
        await started.future;
        pair.wire.cut();
        expect(await result, isA<HandOverUnknown>());
        final next = await pair.again();
        final fate = next.sender.fateOf('draft-4');
        await pumpEventQueue();
        finish.complete();
        expect(await taking, isTrue);
        expect(await fate, HandOverFate.taken);
        await next.close();
      },
    );

    test('after have: taken, and start ran once', () async {
      final pair = await _Pair.make();
      var runs = 0;
      pair.receiver.offers.listen((offer) => offer.take(() async => runs++));
      expect(
        await pair.sender.handOver('draft-5', 'draft', _bytes('d')),
        isA<HandOverTaken>(),
      );
      pair.wire.cut();
      expect(runs, 1);
      final next = await pair.again();
      expect(await next.sender.fateOf('draft-5'), HandOverFate.taken);
      await next.close();
    });
  });

  group('the timeout', () {
    test(
      'passes before ready: withdrawn, and a take that comes later is false',
      () async {
        final pair = await _Pair.make();
        final offered = _nextOffer(pair.receiver);
        final result = pair.sender.handOver(
          'late-1',
          'draft',
          _bytes('d'),
          timeout: const Duration(milliseconds: 30),
        );
        final offer = await offered;
        expect(await result, isA<HandOverWithdrawn>());
        var ran = false;
        expect(await offer.take(() async => ran = true), isFalse);
        expect(ran, isFalse);
        expect(await pair.sender.fateOf('late-1'), HandOverFate.notTaken);
        await pair.close();
      },
    );

    test('passes while start runs: still taken', () async {
      final pair = await _Pair.make();
      pair.receiver.offers.listen(
        (offer) => offer.take(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        ),
      );
      final result = await pair.sender.handOver(
        'late-2',
        'draft',
        _bytes('d'),
        timeout: const Duration(milliseconds: 30),
      );
      expect(result, isA<HandOverTaken>());
      await pair.close();
    });

    test(
      'ready and the withdrawal cross on the way: withdrawn, take false',
      () async {
        final pair = await _Pair.make();
        final readyHeld = pair.wire.ba.hold((f) => pair.wire.answer(f, _ready));
        final closeHeld = pair.wire.ab.hold(pair.wire.closing);
        final offered = _nextOffer(pair.receiver);
        final result = pair.sender.handOver(
          'cross-1',
          'draft',
          _bytes('d'),
          timeout: const Duration(milliseconds: 30),
        );
        final offer = await offered;
        var ran = false;
        final taking = offer.take(() async => ran = true);
        await readyHeld;
        await closeHeld;
        expect(await result, isA<HandOverWithdrawn>());
        pair.wire.ba.release();
        pair.wire.ab.release();
        expect(await taking, isFalse);
        expect(ran, isFalse);
        expect(await pair.sender.fateOf('cross-1'), HandOverFate.notTaken);
        await pair.close();
      },
    );
  });

  group('refusals', () {
    test(
      'a start that throws is a refusal; the error is the receiver\'s',
      () async {
        final pair = await _Pair.make();
        final offered = _nextOffer(pair.receiver);
        final result = pair.sender.handOver('bad-1', 'draft', _bytes('d'));
        final offer = await offered;
        await expectLater(
          offer.take(() async => throw StateError('no room')),
          throwsStateError,
        );
        final answer = await result;
        expect(answer, isA<HandOverRefused>());
        expect((answer as HandOverRefused).why, isNot(contains('no room')));
        expect(await pair.sender.fateOf('bad-1'), HandOverFate.notTaken);
        await pair.close();
      },
    );

    test('refused with a reason, which the sender is given', () async {
      final pair = await _Pair.make();
      pair.receiver.offers.listen((offer) => offer.refuse('Not now'));
      final answer = await pair.sender.handOver('no-1', 'draft', _bytes('d'));
      expect((answer as HandOverRefused).why, 'Not now');
      await pair.close();
    });

    test('nobody listening refuses every offer', () async {
      final pair = await _Pair.make();
      final answer = await pair.sender.handOver('no-2', 'draft', _bytes('d'));
      expect(answer, isA<HandOverRefused>());
      await pair.close();
    });

    test('what past the limit is an ArgumentError here', () async {
      final pair = await _Pair.make();
      expect(
        () => pair.sender.handOver(
          'big-1',
          'draft',
          Uint8List(InstanceLink.maxHandOver + 1),
        ),
        throwsArgumentError,
      );
      expect(
        () => pair.sender.handOver('', 'draft', _bytes('d')),
        throwsArgumentError,
      );
      expect(
        () => pair.sender.handOver('x', 'draft', Uint8List(0)),
        throwsArgumentError,
      );
      expect(
        () => pair.sender.handOver('x' * 257, 'draft', _bytes('d')),
        throwsArgumentError,
      );
      await pair.close();
    });

    test('what past the limit is refused there', () async {
      // The sender is a bare multiplexer that does not check.
      final (a, b) = memoryChannels();
      final pending = InstanceLink.connect(
        a,
        me: InstanceInfo(id: 'receiver-big-${++_serial}', name: 'R'),
        side: LinkSide.first,
      );
      final raw = Mux(incoming: b.incoming, send: b.send, side: Side.answered);
      final hello = await raw.open('caney/hello', _bytes('Raw'));
      await hello.send(_bytes('raw'));
      final receiver = await pending;
      var offered = false;
      receiver.offers.listen((_) => offered = true);
      final stream = await raw.open(_handOver);
      await stream.send(_bytes('big-2'));
      await stream.send(_bytes('draft'));
      await stream.send(Uint8List(InstanceLink.maxHandOver + 1));
      await expectLater(
        stream.receive(),
        throwsA(
          isA<StreamEnded>().having((e) => e.reason, 'reason', 'refused'),
        ),
      );
      expect(offered, isFalse);
      await receiver.close();
    });
  });

  group('one id', () {
    test(
      'offered again after it was taken is taken, with no second offer',
      () async {
        final pair = await _Pair.make();
        var offers = 0;
        pair.receiver.offers.listen((offer) {
          offers++;
          offer.take(() async {});
        });
        expect(
          await pair.sender.handOver('once-1', 'draft', _bytes('d')),
          isA<HandOverTaken>(),
        );
        expect(
          await pair.sender.handOver('once-1', 'draft', _bytes('d')),
          isA<HandOverTaken>(),
        );
        final next = await pair.again();
        expect(
          await next.sender.handOver('once-1', 'draft', _bytes('d')),
          isA<HandOverTaken>(),
        );
        expect(offers, 1);
        await pair.close();
        await next.close();
      },
    );

    test('offered twice while the first is open is one offer', () async {
      final pair = await _Pair.make();
      final offers = <HandOverOffer>[];
      pair.receiver.offers.listen(offers.add);
      final first = pair.sender.handOver('once-2', 'draft', _bytes('d'));
      final second = pair.sender.handOver('once-2', 'draft', _bytes('d'));
      // And from a second link of the same two instances.
      final other = await pair.again();
      other.receiver.offers.listen(offers.add);
      final third = other.sender.handOver('once-2', 'draft', _bytes('d'));
      await pumpEventQueue();
      expect(offers, hasLength(1));
      var runs = 0;
      expect(await offers.single.take(() async => runs++), isTrue);
      expect(await first, isA<HandOverTaken>());
      expect(await second, isA<HandOverTaken>());
      expect(await third, isA<HandOverTaken>());
      expect(offers, hasLength(1));
      expect(runs, 1);
      await pair.close();
      await other.close();
    });

    test('offered again after it was refused is offered again', () async {
      final pair = await _Pair.make();
      var offers = 0;
      pair.receiver.offers.listen((offer) {
        if (++offers == 1) {
          offer.refuse('Later');
        } else {
          offer.take(() async {});
        }
      });
      expect(
        await pair.sender.handOver('again-1', 'draft', _bytes('d')),
        isA<HandOverRefused>(),
      );
      expect(
        await pair.sender.handOver('again-1', 'draft', _bytes('d')),
        isA<HandOverTaken>(),
      );
      expect(offers, 2);
      await pair.close();
    });
  });

  test('both ends offer at the same time', () async {
    final pair = await _Pair.make();
    pair.receiver.offers.listen((offer) => offer.take(() async {}));
    pair.sender.offers.listen((offer) => offer.take(() async {}));
    final both = await Future.wait([
      pair.sender.handOver('both-a', 'draft', _bytes('a')),
      pair.receiver.handOver('both-b', 'draft', _bytes('b')),
    ]);
    expect(both, everyElement(isA<HandOverTaken>()));
    await pair.close();
  });

  group('fateOf', () {
    test('an instance that does not remember: forgotten', () async {
      final pair = await _Pair.make();
      expect(await pair.sender.fateOf('never-offered'), HandOverFate.forgotten);
      await pair.close();
    });

    test('a page loaded again remembers nothing: forgotten', () async {
      final pair = await _Pair.make();
      pair.receiver.offers.listen((offer) => offer.take(() async {}));
      expect(
        await pair.sender.handOver('reload-1', 'draft', _bytes('d')),
        isA<HandOverTaken>(),
      );
      await pair.close();
      // Its page loaded again: an instance with no memory.
      final next = await _Pair.link(
        pair.receiver.peer,
        InstanceInfo(
          id: '${pair.sender.peer.id}-loaded-again',
          name: 'Receiver',
        ),
      );
      expect(await next.sender.fateOf('reload-1'), HandOverFate.forgotten);
      await next.close();
    });

    test('past the last 256 ids: forgotten', () async {
      final pair = await _Pair.make();
      pair.receiver.offers.listen((offer) => offer.take(() async {}));
      for (var i = 0; i <= 256; i++) {
        expect(
          await pair.sender.handOver('many-$i', 'draft', _bytes('d')),
          isA<HandOverTaken>(),
        );
      }
      expect(await pair.sender.fateOf('many-0'), HandOverFate.forgotten);
      expect(await pair.sender.fateOf('many-1'), HandOverFate.taken);
      expect(await pair.sender.fateOf('many-256'), HandOverFate.taken);
      await pair.close();
    });
  });

  test(
    'a stream of 5 MB opened by the sender is read while the offer is open',
    () async {
      final pair = await _Pair.make();
      const size = 5 * 1024 * 1024;
      final taken = Completer<int>();
      pair.receiver.offers.listen((offer) async {
        // What names the stream; it is read before the offer is taken.
        final stream = (await pair.receiver.accept())!;
        expect(stream.protocol, 'files');
        var got = 0;
        for (;;) {
          final part = await stream.receive();
          if (part == null) break;
          got += part.length;
        }
        taken.complete(got);
        await offer.take(() async {});
      });
      final result = pair.sender.handOver('files-1', 'draft', _bytes('files'));
      final files = await pair.sender.open('files');
      for (var i = 0; i < 5; i++) {
        await files.send(Uint8List(size ~/ 5)..fillRange(0, size ~/ 5, i));
      }
      await files.finish();
      expect(await taken.future, size);
      expect(await result, isA<HandOverTaken>());
      await pair.close();
    },
  );
}
