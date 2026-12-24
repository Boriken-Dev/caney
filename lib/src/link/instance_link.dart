import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cabuya/cabuya.dart';
import 'package:flutter/foundation.dart' show immutable;

import 'channel.dart';

// caney's own streams on a link. The app's protocols may not begin with `caney/`.
const _ownPrefix = 'caney/';
const _helloProtocol = 'caney/hello';

/// The most bytes of UTF-8 an [InstanceInfo]'s id or name may have.
const int _maxInfo = 256;

/// What an instance says of itself: something to show the person, never a permission.
@immutable
final class InstanceInfo {
  /// [id] is one byte to 256 bytes of UTF-8; [name] at most 256.
  const InstanceInfo({required this.id, required this.name});

  final String id;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is InstanceInfo && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  @override
  String toString() => 'InstanceInfo($id, $name)';
}

/// Which end of a channel this is: [first] made the channel's name or opened the stream, [second] is the other.
enum LinkSide { first, second }

/// A link between two running instances of an app, over a [LinkChannel]: named streams of cabuya's multiplexer, which owns the
/// wire, and a hand-over.
///
/// An end that goes and comes back is a new link: nothing is replayed.
final class InstanceLink {
  InstanceLink._(this._channel, MuxLimits limits, Side side) {
    _mux = Mux(
      incoming: _feed.stream,
      send: _channel.send,
      side: side,
      limits: limits,
    );
    _listen = _channel.incoming.listen(
      _feed.add,
      onError: (Object error) {
        _channelError ??= error;
        _lose('failed');
      },
      onDone: () => _lose('ended'),
    );
    unawaited(_pump());
  }

  /// Links over [channel], telling the other end [me], and completes once the other end has said who it is.
  ///
  /// Throws [ArgumentError] when [me] is out of its bounds, [TimeoutException] when the other end said nothing within [timeout]
  /// (the channel is closed then), and [StreamEnded] when the channel ended first (with the reason the channel gave: `refused`
  /// for a page channel that has two ends already) or the other end said too much of itself (`broken`).
  static Future<InstanceLink> connect(
    LinkChannel channel, {
    required InstanceInfo me,
    required LinkSide side,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final id = utf8.encode(me.id);
    final name = utf8.encode(me.name);
    if (id.isEmpty || id.length > _maxInfo) {
      throw ArgumentError.value(me.id, 'me.id', 'one to $_maxInfo bytes');
    }
    if (name.length > _maxInfo) {
      throw ArgumentError.value(me.name, 'me.name', 'at most $_maxInfo bytes');
    }
    final terms = channel is ChannelTerms ? channel as ChannelTerms : null;
    terms?.begin(first: side == LinkSide.first);
    final link = InstanceLink._(
      channel,
      terms?.limits ?? const MuxLimits(),
      side == LinkSide.first ? Side.dialed : Side.answered,
    );
    unawaited(link._sayHello(id, name));
    try {
      link.peer = await link._heard.future.timeout(timeout);
    } on TimeoutException {
      await link.close();
      throw TimeoutException('the other end did not answer', timeout);
    }
    return link;
  }

  final LinkChannel _channel;

  // Synchronous, so the multiplexer hears the end of the channel in the turn it happens.
  final _feed = StreamController<Uint8List>(sync: true);
  late final Mux _mux;
  late final StreamSubscription<Uint8List> _listen;
  Object? _channelError;
  final _heard = Completer<InstanceInfo>();
  final _ended = Completer<String>();
  String? _why;
  final _waiting = Queue<MuxStream>();
  Completer<void> _arrived = Completer();

  /// What the other end says of itself.
  late final InstanceInfo peer;

  /// Opens a stream for [protocol], a token of printable ASCII with no spaces, commas or equals signs that does not begin with
  /// `caney/`. [metadata] reaches the end that accepts it.
  ///
  /// Throws [ArgumentError] for a protocol of caney's or one that is no token, and [StreamEnded] when the link has ended.
  Future<MuxStream> open(String protocol, [Uint8List? metadata]) {
    if (protocol.startsWith(_ownPrefix)) {
      throw ArgumentError.value(protocol, 'protocol', 'caney/ is caney\'s own');
    }
    return _mux.open(protocol, metadata);
  }

  /// The next stream the other end opened, or null when the link has ended. Never one of caney's own.
  Future<MuxStream?> accept() async {
    for (;;) {
      if (_waiting.isNotEmpty) return _waiting.removeFirst();
      if (_why != null) return null;
      await _arrived.future;
    }
  }

  /// Why the link ended: `closed` (this end closed it), `ended` (the other end closed it, or its channel ended), `failed` (the
  /// channel failed), `silent` (nothing came for the heartbeat's time), or `protocol` (the other end does not speak this).
  ///
  /// Every stream of the link ends then, and its reader sees [StreamEnded] with the reason `link-lost`.
  Future<String> get ended => _ended.future;

  /// Ends the link at both ends. Does nothing once it has ended.
  Future<void> close() async {
    _lose('closed');
    await _channel.close();
  }

  Future<void> _sayHello(Uint8List id, Uint8List name) async {
    try {
      final stream = await _mux.open(_helloProtocol, name);
      await stream.send(id);
      await stream.finish();
      stream.close();
    } on Object {
      // The link ended first; connect hears it from the link.
    }
  }

  Future<void> _pump() async {
    for (;;) {
      final stream = await _mux.accept();
      if (stream == null) break;
      if (!stream.protocol.startsWith(_ownPrefix)) {
        _waiting.add(stream);
        _wake();
      } else if (stream.protocol == _helloProtocol && !_heard.isCompleted) {
        unawaited(_hear(stream));
      } else {
        _serveOwn(stream);
      }
    }
    _lose(_mux.ended == 'protocol' ? 'protocol' : 'silent');
  }

  // One of caney's own streams other than the hello; one it does not know is refused.
  void _serveOwn(MuxStream stream) => stream.close(CloseReason.refused);

  Future<void> _hear(MuxStream stream) async {
    try {
      final id = await stream.receive();
      final name = stream.metadata;
      if (id == null || id.length > _maxInfo || name.length > _maxInfo) {
        throw const FormatException();
      }
      if (!_heard.isCompleted) {
        _heard.complete(
          InstanceInfo(id: utf8.decode(id), name: utf8.decode(name)),
        );
      }
    } on FormatException {
      stream.close(CloseReason.refused, 'too much');
      if (!_heard.isCompleted) {
        _heard.completeError(
          const StreamEnded('broken', 'the other end says too much of itself'),
        );
      }
      unawaited(close());
    } on StreamEnded {
      // The link ended; connect hears it from the link.
    } finally {
      stream.close();
    }
  }

  void _wake() {
    final arrived = _arrived;
    _arrived = Completer();
    arrived.complete();
  }

  void _lose(String why) {
    if (_why != null) return;
    _why = why;
    unawaited(_listen.cancel());
    // An error before the end, so every stream's reader sees the link lost rather than an end in order.
    _feed.addError(const StreamEnded('link-lost'));
    unawaited(_feed.close());
    unawaited(_channel.close().catchError((Object _) {}));
    if (!_heard.isCompleted) {
      final error = _channelError;
      _heard.completeError(
        error is StreamEnded
            ? error
            : const StreamEnded(
                'link-lost',
                'the channel ended before the other end said who it is',
              ),
      );
      // Nobody but connect awaits it.
      unawaited(_heard.future.then<void>((_) {}, onError: (Object _) {}));
    }
    _ended.complete(why);
    _wake();
  }
}
