// A link carried whole by one stream of a cabuya link that exists.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cabuya/cabuya.dart' show Mux, MuxLimits, Side;
import 'package:caney/instance_link.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));
String _text(Uint8List bytes) => utf8.decode(bytes);

/// One stream of an outer link at each end: the one that opened it and the one that accepted it.
Future<(MuxStream, MuxStream)> _outer() async {
  final (a, b) = memoryChannels();
  final dialed = Mux(incoming: a.incoming, send: a.send, side: Side.dialed);
  final answered = Mux(incoming: b.incoming, send: b.send, side: Side.answered);
  final opened = await dialed.open('app-link');
  return (opened, (await answered.accept())!);
}

Future<(InstanceLink, InstanceLink)> _linked() async {
  final (opened, accepted) = await _outer();
  final links = await Future.wait([
    InstanceLink.connect(
      streamChannel(opened),
      me: const InstanceInfo(id: 'here', name: 'Here'),
      side: LinkSide.first,
    ),
    InstanceLink.connect(
      streamChannel(accepted),
      me: const InstanceInfo(id: 'there', name: 'There'),
      side: LinkSide.second,
    ),
  ]);
  return (links[0], links[1]);
}

void main() {
  test(
    'a link runs inside one stream: who is there, a call, a hand-over',
    () async {
      final (here, there) = await _linked();
      expect(here.peer.id, 'there');
      expect(there.peer.id, 'here');
      unawaited(() async {
        final stream = (await there.accept())!;
        await CallStream.serve<String, String>(
          stream,
          decode: _text,
          encode: _bytes,
          handler: (text) => text.toUpperCase(),
        );
      }());
      expect(
        await CallStream.call<String, String>(
          here,
          'shout',
          'hi',
          encode: _bytes,
          decode: _text,
        ),
        'HI',
      );
      there.offers.listen((offer) => offer.take(() async {}));
      expect(
        await here.handOver('inner-1', 'draft', _bytes('d')),
        isA<HandOverTaken>(),
      );
      await here.close();
      expect(await there.ended, 'ended');
    },
  );

  test(
    'a reader inside that does not read holds only its own stream',
    () async {
      final (here, there) = await _linked();
      final slow = await here.open('slow');
      final quick = await here.open('quick');
      await there.accept();
      final quickThere = (await there.accept())!;
      // Past the inner window of the slow stream, which nobody reads: its sender waits, and nothing else does.
      final waiting = () async {
        for (var i = 0; i < 4; i++) {
          await slow.send(Uint8List(128 * 1024));
        }
      }();
      var slowDone = false;
      // It fails as the link closes at the end of the test.
      unawaited(waiting.then((_) => slowDone = true, onError: (Object _) {}));
      await quick.send(_bytes('through'));
      expect(_text((await quickThere.receive())!), 'through');
      expect(slowDone, isFalse);
      await here.close();
    },
  );

  test(
    'a stream whose window is not larger than the windows inside is refused',
    () async {
      final (a, b) = memoryChannels();
      const small = MuxLimits(window: 256 * 1024, maxWindow: 256 * 1024);
      final dialed = Mux(
        incoming: a.incoming,
        send: a.send,
        side: Side.dialed,
        limits: small,
      );
      Mux(
        incoming: b.incoming,
        send: b.send,
        side: Side.answered,
        limits: small,
      );
      final stream = await dialed.open('app-link');
      expect(() => streamChannel(stream), throwsArgumentError);
    },
  );

  test('the outer stream closed ends the link at both ends', () async {
    final (opened, accepted) = await _outer();
    final links = await Future.wait([
      InstanceLink.connect(
        streamChannel(opened),
        me: const InstanceInfo(id: 'here', name: 'Here'),
        side: LinkSide.first,
      ),
      InstanceLink.connect(
        streamChannel(accepted),
        me: const InstanceInfo(id: 'there', name: 'There'),
        side: LinkSide.second,
      ),
    ]);
    accepted.close(CloseReason.revoked, 'signed out');
    expect(await links[0].ended, 'failed');
    expect(await links[1].ended, 'ended');
  });
}
