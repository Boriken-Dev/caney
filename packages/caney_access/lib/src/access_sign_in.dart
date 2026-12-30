import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:caney/sign_in.dart';
import 'package:coqui_access/sign_in.dart';
import 'package:flutter/foundation.dart';

const _unreachable = SignInDenied('unreachable');
const _unreadable = SignInDenied('unreadable');

/// What an answer nobody waits for is: of a sign-in that is gone.
const _gone = SignInDenied('ended');

/// The calls that sign nobody in: giving one up leaves nothing to end at the host.
const _signsNobodyIn = {
  SignInCall.offer,
  SignInCall.passkeyChallenge,
  SignInCall.startAgain,
};

/// The key, in the zone of a request, of the [AccessSignIn] that makes it.
final _asker = Object();

/// A reply that came after nobody waited for it. Thrown out of the sender, so the client reads nothing of it and its token
/// stays as it is.
class _Late implements Exception {
  const _Late();
}

/// Sends one request to the host, as coqui_access's [SignInSend] does. [givenUp] completes when nobody waits for the reply
/// any more: abort the request then, so that what the host would answer cannot reach the person's browser.
typedef AccessSend = Future<Object?> Function(
  SignInRequest request,
  Future<void> givenUp,
);

/// caney's sign-in flow over a host built on coqui-access. The app sends the requests and keeps the session.
///
/// Every reply becomes caney's own answer: `done` once [onDone] has kept what came with it, `more` the next offer, `refused` a
/// [SignInDenied], or a [SignInHeld] where the host says how long to wait. A request with no reply is `unreachable`, a reply
/// that cannot be read `unreadable`: in both the waiting sign-in's token is kept and the same step can be tried again.
///
/// A `done` is the end of the sign-in: while [onDone] runs nothing is offered or tried, and no two of them run at once.
///
/// Giving a call up (a flow does it when its time is up, it is gone or it starts again) completes its request's `givenUp`.
/// Where a call that can sign in was still out, the host is then told `start_again`, once that request has ended, and until it
/// is told nothing else is asked.
///
/// One object is one host's sign-in: keep it for as long as a flow shows, since a new one begins the flow again. Each flow
/// over it has calls of its own ([forFlow]); they share the waiting sign-in's token.
class AccessSignIn extends SignInBackend implements SignInBackendPerFlow {
  /// [address] is the server's, as the app knows it: an `http` or `https` address, of which a passkey is asked for the scheme,
  /// host and port ([PasskeyRequest.originOf], an [ArgumentError] for an address that states none). [send] sends one request
  /// to the host and answers the decoded reply. Give it a time limit.
  ///
  /// [onDone] gets what the host sent with `done` (null when nothing), and is awaited before the flow hears of it. What it
  /// throws is not passed on: a step then throws a [StateError] and [offer] a [SignInDenied] `failed`, and nobody is signed in.
  AccessSignIn({
    required Uri address,
    required AccessSend send,
    required FutureOr<void> Function(Object? data) onDone,
    Set<SignInMethodKind>? kinds,
    String? passwordLabel,
    String? passwordTab,
  }) : this._(
         _Host(
           PasskeyRequest.originOf(address),
           send,
           onDone,
           kinds,
           passwordLabel,
           passwordTab,
         ),
         forAll: true,
       );

  AccessSignIn._(this._host, {required this._forAll});

  final _Host _host;

  /// This is the object the app made: giving its calls up gives up those of every flow.
  final bool _forAll;

  /// Goes up when the calls of this flow that are still out are given up.
  int _turns = 0;

  /// What a call was made at, to tell whether it has been given up.
  (int, int) get _now => (_host.turns, _turns);

  /// The client every call goes through, for a step of the app's own. Its answers are coqui_access's: [onDone] is not
  /// called for them, and only the client's own rules say what a late one does.
  SignInClient get client => _host.client;

  @override
  Set<SignInMethodKind> get kinds => _host.kinds ?? super.kinds;

  @override
  AccessSignIn forFlow() => AccessSignIn._(_host, forAll: false);

  @override
  Future<SignInOffer?> offer() async {
    final turn = _now;
    if (_host.busy) {
      if (await _host.settled()) return null;
      if (turn != _now) throw _gone;
    }
    final SignInReply reply;
    try {
      reply = await _ask((client) => client.offer());
    } on Object catch (error) {
      if (turn != _now) throw _gone;
      final answer = _noAnswer(SignInCall.offer, error);
      if (identical(answer, _unreadable)) throw answer;
      rethrow;
    }
    if (turn != _now) throw _gone;
    switch (reply) {
      case SignInReplyDone(:final data):
        if (await _host.keep(data) == false) {
          throw const SignInDenied('failed');
        }
        return null;
      case SignInReplyMore():
        return _offerOf(reply);
      case SignInReplyRefused():
        throw _refusal(reply);
    }
  }

  /// An empty [account] is the password of the sign-in that waits: no name is sent.
  @override
  Future<SignInAnswer> password(String account, String password) => _step(
    SignInCall.password,
    (client) => client.password(account.isEmpty ? null : account, password),
  );

  @override
  Future<SignInAnswer> code(String code, {required bool recovery}) => recovery
      ? _step(SignInCall.recoveryCode, (client) => client.recoveryCode(code))
      : _step(SignInCall.code, (client) => client.code(code));

  @override
  Future<SignInAnswer> certificate() =>
      _step(SignInCall.certificate, (client) => client.certificate());

  @override
  Future<SignInAnswer> accessKey(String key) =>
      _step(SignInCall.accessKey, (client) => client.accessKey(key));

  @override
  Future<SignInAnswer> account(String account) =>
      _step(SignInCall.account, (client) => client.account(account));

  @override
  Future<SignInAnswer> proxy() =>
      _step(SignInCall.proxy, (client) => client.proxy());

  /// What [authenticator] throws passes through, for the screen to say: [PasskeyCancelled], [PasskeySiteRefused] (the host
  /// asks for a passkey of another site than [address], or [address] can have none), or a failure of the device.
  @override
  Future<SignInAnswer> passkey(PasskeyAuthenticator authenticator) async {
    final turn = _now;
    if (_host.busy) {
      if (await _host.settled()) return _gone;
      if (turn != _now) return _gone;
    }
    final SignInPasskeyReply first;
    try {
      first = await _ask((client) => client.passkeyChallenge());
    } on Object catch (error) {
      return turn != _now
          ? _gone
          : _noAnswer(SignInCall.passkeyChallenge, error);
    }
    if (turn != _now) return _gone;
    switch (first) {
      case SignInReply():
        return _answer(first, turn);
      case SignInChallenge(:final options, :final handle):
        final request = _requestOf(options);
        if (request == null) return _unreadable;
        final assertion = await authenticator.get(request);
        // Not sent for a sign-in nobody waits for: the host would sign this person in.
        if (turn != _now) return _gone;
        return _step(
          SignInCall.passkey,
          (client) =>
              client.passkey(jsonEncode(assertion.toJson()), handle: handle),
        );
    }
  }

  @override
  Future<void> startAgain() async {
    _giveUp();
    // Somebody who is being signed in leaves nothing to start again.
    if (_host.keeping != null && await _host.kept()) return;
    await _host.end();
  }

  @override
  void abandon() {
    final signing = [
      for (final sent in _giveUp())
        if (!_signsNobodyIn.contains(sent.call)) sent.moved,
    ];
    // The end is tried once, and what stops it is told where it is sent.
    if (signing.isNotEmpty) {
      _host.end(since: signing.reduce(min)).ignore();
    }
  }

  /// The requests out that this gives up.
  List<_Sent> _giveUp() {
    if (_forAll) {
      _host.turns++;
    } else {
      _turns++;
    }
    return _host.abort();
  }

  /// [call] made as this flow's, so that its reply is not read once it has been given up.
  Future<T> _ask<T>(Future<T> Function(SignInClient client) call) =>
      runZoned(() => call(client), zoneValues: {_asker: this});

  Future<SignInAnswer> _step(
    String name,
    Future<SignInReply> Function(SignInClient client) call,
  ) async {
    final turn = _now;
    if (_host.busy) {
      // Somebody else has signed in meanwhile: nothing is tried.
      if (await _host.settled()) return _gone;
      if (turn != _now) return _gone;
    }
    final SignInReply reply;
    try {
      reply = await _ask(call);
    } on Object catch (error) {
      // No reply, or one that cannot be read: neither is a refusal, and the client keeps its token.
      return turn != _now ? _gone : _noAnswer(name, error);
    }
    return _answer(reply, turn);
  }

  Future<SignInAnswer> _answer(SignInReply reply, (int, int) turn) async {
    if (turn != _now) return _gone;
    switch (reply) {
      case SignInReplyDone(:final data):
        return switch (await _host.keep(data)) {
          true => const SignInDone(),
          // Another was signed in meanwhile, and this one is not kept.
          null => _gone,
          // An Error is what the flow says "sign in failed" for; an exception would read as a server not reached.
          false => throw StateError('onDone failed: the sign-in was not kept.'),
        };
      case SignInReplyMore():
        return SignInMore(_offerOf(reply));
      case SignInReplyRefused():
        return _refusal(reply);
    }
  }

  SignInDenied _noAnswer(String call, Object error) {
    if (error is SignInReplyError) {
      _tell(call, 'a reply that cannot be read: ${error.message}');
      return _unreadable;
    }
    _tell(call, 'no reply (${error.runtimeType})');
    return _unreachable;
  }

  /// The device's request for the host's [options], or null for options that cannot be read.
  PasskeyRequest? _requestOf(String options) {
    String fault;
    Object? decoded;
    try {
      decoded = jsonDecode(options);
      fault = 'not a JSON object';
    } on FormatException {
      // Its message quotes the text.
      fault = 'not JSON';
    }
    if (decoded is Map<String, Object?>) {
      try {
        return PasskeyRequest.fromJson(decoded, origin: _host.origin);
      } on FormatException catch (error) {
        // It names members, never values.
        fault = error.message;
      }
    }
    _tell(SignInCall.passkeyChallenge, 'the options cannot be read: $fault');
    return null;
  }

  SignInOffer _offerOf(SignInReplyMore more) => SignInOffer(
    methods: more.methods,
    next: more.next,
    endsIn: switch (more.endsInS) {
      final seconds? => Duration(seconds: seconds),
      null => null,
    },
    setup: SignInSetup.values.asNameMap()[more.setup],
    certificate: more.certificate,
    passwordLabel: _host.passwordLabel,
    passwordTab: _host.passwordTab,
  );

  SignInAnswer _refusal(SignInReplyRefused reply) => switch (reply.againInS) {
    final seconds? => SignInHeld(
      seconds,
      reason: reply.reason,
      ended: reply.ended,
    ),
    null => SignInDenied(reply.reason, ended: reply.ended),
  };
}

/// Tells the developer the kind of a fault, and never a value of the request or the reply.
void _tell(String call, String fault) {
  if (kDebugMode) debugPrint('AccessSignIn: $call: $fault');
}

/// A request that is out.
class _Sent {
  _Sent(this.by, this.at, this.call, this.moved);

  /// Null for a call the app made of the client itself, which is never given up.
  final AccessSignIn? by;

  /// What [by] was at when it asked.
  final (int, int)? at;

  final String call;

  /// The host's [_Host.moved] as the request went out.
  final int moved;

  final givenUp = Completer<void>();
  final over = Completer<void>();

  bool get stale => by != null && by!._now != at;
}

/// A `start_again` on its way.
class _Ending {
  _Ending(this.since);

  /// Not sent once somebody has moved on since then; null when the person asked, which is always sent.
  int? since;

  /// The `start_again` has gone out, or has been found needless.
  bool decided = false;

  /// Completes as the request does, and throws what it threw.
  late final Future<void> request;

  /// Completes when [request] has, however it did.
  late final Future<void> over;
}

/// What the flows of one [AccessSignIn] share: the client, the app's callbacks, the requests out and the `done` being kept.
class _Host {
  _Host(
    this.origin,
    this._send,
    this._onDone,
    this.kinds,
    this.passwordLabel,
    this.passwordTab,
  );

  final String origin;
  final AccessSend _send;
  final FutureOr<void> Function(Object? data) _onDone;
  final Set<SignInMethodKind>? kinds;
  final String? passwordLabel;
  final String? passwordTab;

  late final SignInClient client = SignInClient(send: _sendOrDrop);

  /// Goes up when the calls of every flow that are still out are given up.
  int turns = 0;

  /// The `onDone`s under way, which run one after another: true once one of them has kept. Null when none runs.
  Future<bool>? keeping;

  final _out = <_Sent>{};

  /// Goes up when a reply somebody waits for signs in or leaves a sign-in waiting.
  int moved = 0;

  _Ending? _ending;

  /// An `onDone` or a `start_again` is under way, which a new call waits for.
  bool get busy => keeping != null || _ending != null;

  Future<Object?> _sendOrDrop(SignInRequest request) async {
    final by = Zone.current[_asker] as AccessSignIn?;
    final sent = _Sent(by, by?._now, request.call, moved);
    _out.add(sent);
    try {
      final reply = await _send(request, sent.givenUp.future);
      if (sent.stale) throw const _Late();
      if (reply case {'kind': 'done'} || {'kind': 'more', 'next': true}) {
        moved++;
      }
      return reply;
    } finally {
      _out.remove(sent);
      sent.over.complete();
    }
  }

  /// Completes the `givenUp` of the requests whose calls have been given up, and answers those.
  List<_Sent> abort() {
    final gone = [
      for (final sent in _out)
        if (sent.stale && !sent.givenUp.isCompleted) sent,
    ];
    for (final sent in gone) {
      sent.givenUp.complete();
    }
    return gone;
  }

  /// Sends `start_again` once no request is out, so that no reply can follow it. With [since], it is not sent once somebody
  /// has moved on since then.
  Future<void> end({int? since}) {
    final waiting = _ending;
    if (waiting != null && !waiting.decided) {
      if (since == null) waiting.since = null;
      return waiting.request;
    }
    final ending = _Ending(since);
    ending.request = _end(ending, waiting?.over);
    ending.over = ending.request.then(
      (_) {},
      onError: (Object error) =>
          _tell(SignInCall.startAgain, 'no reply (${error.runtimeType})'),
    );
    _ending = ending;
    unawaited(
      ending.over.whenComplete(() {
        if (identical(_ending, ending)) _ending = null;
      }),
    );
    return ending.request;
  }

  Future<void> _end(_Ending ending, Future<void>? before) async {
    if (before != null) await before;
    while (_out.isNotEmpty) {
      await Future.wait([for (final sent in _out) sent.over.future]);
    }
    final running = keeping;
    final signedIn = running != null && await running;
    ending.decided = true;
    final since = ending.since;
    if (signedIn || (since != null && moved != since)) return;
    await client.startAgain();
  }

  /// Waits for what is [busy]. True when an `onDone` kept.
  Future<bool> settled() async {
    Future<bool>? keeps;
    _Ending? ends;
    while (true) {
      // What has been waited for may not have been cleared yet, so it is not waited for again.
      if (keeping case final running? when !identical(running, keeps)) {
        keeps = running;
        if (await running) return true;
      } else if (_ending case final running? when !identical(running, ends)) {
        ends = running;
        await running.over;
      } else {
        return false;
      }
    }
  }

  /// Waits for the `onDone`s under way. True when one of them kept.
  Future<bool> kept() async {
    var running = keeping;
    while (running != null) {
      if (await running) return true;
      // Another may have begun meanwhile.
      running = identical(running, keeping) ? null : keeping;
    }
    return false;
  }

  /// Hands [data] to `onDone`, after the one that runs. True: kept. False: it threw. Null: another was kept meanwhile, and
  /// this one is not.
  Future<bool?> keep(Object? data) {
    final mine = _keepAfter(keeping, data);
    final all = mine.then((kept) => kept ?? true);
    keeping = all;
    unawaited(
      all.whenComplete(() {
        if (identical(keeping, all)) keeping = null;
      }),
    );
    return mine;
  }

  Future<bool?> _keepAfter(Future<bool>? before, Object? data) async {
    if (before != null && await before) return null;
    try {
      await _onDone(data);
      return true;
    } on Object {
      // Its error may hold the data, so it goes no further.
      return false;
    }
  }
}
