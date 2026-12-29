import 'dart:async';
import 'dart:convert';

import 'package:caney/sign_in.dart';
import 'package:coqui_access/sign_in.dart';

const _unreachable = SignInDenied('unreachable');

/// What an answer nobody waits for is: of a sign-in that is gone.
const _gone = SignInDenied('ended');

/// caney's sign-in flow over a host built on coqui-access. The app sends the requests and keeps the session.
///
/// Every reply becomes caney's own answer: `done` once [onDone] has kept what came with it, `more` the next offer, `refused` a
/// [SignInDenied], or a [SignInHeld] where the host says how long to wait. A request with no reply, or with one that cannot be
/// read, is `unreachable`: the waiting sign-in's token is kept and the same step can be tried again.
///
/// One object is one person's way through signing in. Keep it for as long as the flow shows: a new one begins again.
class AccessSignIn extends SignInBackend {
  /// [address] is the server's, as the app knows it: an `http` or `https` address, of which a passkey is asked for the scheme,
  /// host and port. [send] sends one request to the host and answers the decoded reply.
  ///
  /// [onDone] gets what the host sent with `done` (null when nothing), and is awaited before the flow hears of it. What it
  /// throws is not passed on: a step then throws a [StateError] and [offer] a [SignInDenied] `failed`, and nobody is signed in.
  AccessSignIn({
    required Uri address,
    required SignInSend send,
    required this._onDone,
    this._kinds,
    this._passwordLabel,
    this._passwordTab,
  }) : _origin = address.origin,
       client = SignInClient(send: send);

  /// The client every call goes through, for a step of the app's own. Its answers are coqui_access's: [onDone] is not
  /// called for them.
  final SignInClient client;

  final String _origin;
  final FutureOr<void> Function(Object? data) _onDone;
  final Set<SignInMethodKind>? _kinds;
  final String? _passwordLabel;
  final String? _passwordTab;

  /// Goes up when the calls still out are given up.
  int _turn = 0;

  @override
  Set<SignInMethodKind> get kinds => _kinds ?? super.kinds;

  @override
  Future<SignInOffer?> offer() async {
    final turn = _turn;
    final reply = await client.offer();
    if (turn != _turn) throw _gone;
    switch (reply) {
      case SignInReplyDone(:final data):
        if (!await _keep(data)) throw const SignInDenied('failed');
        return null;
      case SignInReplyMore():
        return _offerOf(reply);
      case SignInReplyRefused():
        throw _refusal(reply);
    }
  }

  /// An empty [account] is the password of the sign-in that waits: no name is sent.
  @override
  Future<SignInAnswer> password(String account, String password) =>
      _step(() => client.password(account.isEmpty ? null : account, password));

  @override
  Future<SignInAnswer> code(String code, {required bool recovery}) =>
      _step(() => recovery ? client.recoveryCode(code) : client.code(code));

  @override
  Future<SignInAnswer> certificate() => _step(client.certificate);

  @override
  Future<SignInAnswer> accessKey(String key) =>
      _step(() => client.accessKey(key));

  @override
  Future<SignInAnswer> account(String account) =>
      _step(() => client.account(account));

  @override
  Future<SignInAnswer> proxy() => _step(client.proxy);

  /// What [authenticator] throws passes through, for the screen to say: [PasskeyCancelled], [PasskeySiteRefused] (the host
  /// asks for a passkey of another site than [address], or [address] can have none), or a failure of the device.
  @override
  Future<SignInAnswer> passkey(PasskeyAuthenticator authenticator) async {
    final turn = _turn;
    final SignInPasskeyReply first;
    try {
      first = await client.passkeyChallenge();
    } on Object {
      return _unreachable;
    }
    if (turn != _turn) return _gone;
    switch (first) {
      case SignInReply():
        return _answer(first, turn);
      case SignInChallenge(:final options, :final handle):
        final PasskeyRequest request;
        try {
          request = PasskeyRequest.fromJson(
            jsonDecode(options) as Map<String, Object?>,
            origin: _origin,
          );
        } on Object {
          // Not JSON, no object, or one with what this app cannot carry.
          return _unreachable;
        }
        final assertion = await authenticator.get(request);
        // Not sent for a sign-in nobody waits for: the host would sign this person in.
        if (turn != _turn) return _gone;
        return _step(
          () => client.passkey(jsonEncode(assertion.toJson()), handle: handle),
        );
    }
  }

  @override
  Future<void> startAgain() {
    _turn++;
    return client.startAgain();
  }

  @override
  void abandon() => _turn++;

  Future<SignInAnswer> _step(Future<SignInReply> Function() call) async {
    final turn = _turn;
    final SignInReply reply;
    try {
      reply = await call();
    } on Object {
      // No reply, or a SignInReplyError: neither is a refusal, and the client keeps its token.
      return _unreachable;
    }
    return _answer(reply, turn);
  }

  Future<SignInAnswer> _answer(SignInReply reply, int turn) async {
    if (turn != _turn) return _gone;
    switch (reply) {
      case SignInReplyDone(:final data):
        // An Error is what the flow says "sign in failed" for; an exception would read as a server not reached.
        if (!await _keep(data)) {
          throw StateError('onDone failed: the sign-in was not kept.');
        }
        return const SignInDone();
      case SignInReplyMore():
        return SignInMore(_offerOf(reply));
      case SignInReplyRefused():
        return _refusal(reply);
    }
  }

  /// Whether [_onDone] took [data]. Its error may hold the data, so it goes no further.
  Future<bool> _keep(Object? data) async {
    try {
      await _onDone(data);
      return true;
    } on Object {
      return false;
    }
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
    passwordLabel: _passwordLabel,
    passwordTab: _passwordTab,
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
