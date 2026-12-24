// A link between two instances over memoryChannels: who is there, named streams, and how the link ends.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cabuya/cabuya.dart' show Mux, Side;
import 'package:caney/instance_link.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));
String _text(Uint8List bytes) => utf8.decode(bytes);

const _ada = InstanceInfo(id: 'ada-1', name: 'Ada');
const _bob = InstanceInfo(id: 'bob-1', name: 'Bob');

Future<(InstanceLink, InstanceLink)> _linked() async {
  final (a, b) = memoryChannels();
  final links = await Future.wait([
    InstanceLink.connect(a, me: _ada, side: LinkSide.first),
    InstanceLink.connect(b, me: _bob, side: LinkSide.second),
  ]);
  return (links[0], links[1]);
}

/// A channel that never answers and says when it was closed.
final class _Silent implements LinkChannel {
  final _incoming = StreamController<Uint8List>();
  var closed = false;
  var sent = 0;

  @override
  Stream<Uint8List> get incoming => _incoming.stream;

  @override
  Future<void> send(Uint8List bytes) async => sent++;

  @override
  Future<void> close() async {
    closed = true;
    await _incoming.close();
  }
}

void main() {
  test('each end learns who the other says it is', () async {
    final (ada, bob) = await _linked();
    expect(ada.peer, _bob);
    expect(bob.peer, _ada);
    await ada.close();
    await bob.close();
  });

  test(
    'an empty name is allowed; an empty id or one past 256 bytes is not',
    () async {
      final (a, b) = memoryChannels();
      final both = await Future.wait([
        InstanceLink.connect(
          a,
          me: const InstanceInfo(id: 'x', name: ''),
          side: LinkSide.first,
        ),
        InstanceLink.connect(b, me: _bob, side: LinkSide.second),
      ]);
      expect(both[1].peer.name, '');
      await both[0].close();
      for (final me in [
        const InstanceInfo(id: '', name: 'n'),
        InstanceInfo(id: 'é' * 129, name: 'n'),
        InstanceInfo(id: 'x', name: 'n' * 257),
      ]) {
        final (c, _) = memoryChannels();
        await expectLater(
          InstanceLink.connect(c, me: me, side: LinkSide.first),
          throwsArgumentError,
        );
      }
    },
  );

  test('connect fails when the other end does not answer in time, and closes the channel', () async {
    final channel = _Silent();
    await expectLater(
      InstanceLink.connect(
        channel,
        me: _ada,
        side: LinkSide.first,
        timeout: const Duration(milliseconds: 50),
      ),
      throwsA(isA<TimeoutException>()),
    );
    expect(channel.closed, isTrue);
    expect(channel.sent, greaterThan(0));
  });

  test(
    'connect fails when the channel ends first, with the channel\'s reason',
    () async {
      final (a, b) = memoryChannels();
      final pending = InstanceLink.connect(a, me: _ada, side: LinkSide.first);
      await b.close();
      await expectLater(pending, throwsA(isA<StreamEnded>()));
    },
  );

  test('a peer that says too much of itself is refused', () async {
    // The other end is a bare multiplexer that sends an id of 300 bytes.
    final (a, b) = memoryChannels();
    final pending = InstanceLink.connect(a, me: _ada, side: LinkSide.first);
    final raw = Mux(incoming: b.incoming, send: b.send, side: Side.answered);
    final hello = await raw.open('caney/hello', _bytes('Mallory'));
    await hello.send(Uint8List(300)..fillRange(0, 300, 0x41));
    await expectLater(
      pending,
      throwsA(isA<StreamEnded>().having((e) => e.reason, 'reason', 'broken')),
    );
    await b.close();
  });

  test(
    'a stream the other end opens under caney/ never reaches accept',
    () async {
      final (a, b) = memoryChannels();
      final pending = InstanceLink.connect(a, me: _ada, side: LinkSide.first);
      final raw = Mux(incoming: b.incoming, send: b.send, side: Side.answered);
      final hello = await raw.open('caney/hello', _bytes('Raw'));
      await hello.send(_bytes('raw-1'));
      final link = await pending;
      expect(link.peer, const InstanceInfo(id: 'raw-1', name: 'Raw'));
      final own = await raw.open('caney/whatever');
      await raw.open('app');
      expect((await link.accept())!.protocol, 'app');
      await expectLater(
        own.receive(),
        throwsA(
          isA<StreamEnded>().having((e) => e.reason, 'reason', 'refused'),
        ),
      );
      await link.close();
    },
  );

  test('named streams go both ways; caney\'s own are not the app\'s', () async {
    final (ada, bob) = await _linked();
    final out = await ada.open('notes', _bytes('meta'));
    final back = await bob.open('replies');
    final seen = (await bob.accept())!;
    expect(seen.protocol, 'notes');
    expect(_text(seen.metadata), 'meta');
    final seenBack = (await ada.accept())!;
    expect(seenBack.protocol, 'replies');
    await out.send(_bytes('hello'));
    await back.send(_bytes('hi'));
    expect(_text((await seen.receive())!), 'hello');
    expect(_text((await seenBack.receive())!), 'hi');
    expect(() => ada.open('caney/hello'), throwsArgumentError);
    expect(() => ada.open('caney/anything'), throwsArgumentError);
    await ada.close();
    await bob.close();
  });

  test('closing ends the link at both ends, with why', () async {
    final (ada, bob) = await _linked();
    final out = await ada.open('notes');
    final seen = (await bob.accept())!;
    final read = seen.receive().then<Object?>(
      (v) => v,
      onError: (Object e) => e,
    );
    await ada.close();
    expect(await ada.ended, 'closed');
    expect(await bob.ended, 'ended');
    final end = await read;
    expect(end, isA<StreamEnded>());
    expect((end as StreamEnded).reason, 'link-lost');
    expect(await bob.accept(), isNull);
    expect(await ada.accept(), isNull);
    await expectLater(out.send(_bytes('x')), throwsA(isA<StreamEnded>()));
    await expectLater(ada.open('notes'), throwsA(isA<StreamEnded>()));
    await bob.close();
    expect(await bob.ended, 'ended', reason: 'the first reason stays');
  });

  test('a page channel is the web\'s alone', () {
    expect(() => pageChannel('name'), throwsUnsupportedError);
  });

  test('a stream opened before the other end accepts waits for it', () async {
    final (ada, bob) = await _linked();
    final out = await ada.open('early');
    await out.send(_bytes('waiting'));
    await pumpEventQueue();
    final seen = (await bob.accept())!;
    expect(_text((await seen.receive())!), 'waiting');
    await ada.close();
  });
}
