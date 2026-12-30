// What the app's send says for itself: a refusal of its own, and a sign-in it made without the host.
import 'dart:async';

import 'package:caney/sign_in.dart';
import 'package:caney_access/caney_access.dart';
import 'package:flutter_test/flutter_test.dart';

import 'host.dart';

Matcher _denied(String reason, {bool ended = false}) => isA<SignInDenied>()
    .having((a) => a.reason, 'reason', reason)
    .having((a) => a.ended, 'ended', ended);

/// A host where nobody is signed in, and whose start_again answers.
Host _host() => Host()
  ..on[SignInCall.offer] = () {
    return more(['password']);
  }
  ..on[SignInCall.startAgain] = () {
    return null;
  };

void main() {
  group('a refusal thrown by send', () {
    const older = SignInDenied('older_node');

    test('is the answer of every call', () async {
      final host = _host();
      for (final call in [
        SignInCall.password,
        SignInCall.code,
        SignInCall.recoveryCode,
        SignInCall.certificate,
        SignInCall.accessKey,
        SignInCall.account,
        SignInCall.proxy,
        SignInCall.passkeyChallenge,
      ]) {
        host.on[call] = () => throw older;
      }
      final backend = Kept(host).backend;
      for (final answer in [
        backend.password('alice', 'x'),
        backend.code('1', recovery: false),
        backend.code('1', recovery: true),
        backend.certificate(),
        backend.accessKey('k'),
        backend.account('alice'),
        backend.proxy(),
        backend.passkey(Device()),
      ]) {
        expect(await answer, same(older));
      }
    });

    test('with a wait is that wait', () async {
      const held = SignInHeld(30, reason: 'busy');
      final host = _host()..on[SignInCall.password] = () => throw held;
      expect(await Kept(host).backend.password('alice', 'x'), same(held));
    });

    test('is thrown by the first question and by startAgain', () async {
      final host = _host()
        ..on[SignInCall.offer] = () {
          throw older;
        }
        ..on[SignInCall.startAgain] = () {
          throw older;
        };
      final backend = Kept(host).backend;
      await expectLater(backend.offer(), throwsA(same(older)));
      await expectLater(backend.startAgain(), throwsA(same(older)));
    });

    // The app had a reply to refuse, so the browser may have had its cookie.
    test(
      'after its request was given up is answered with start_again',
      () async {
        final late_ = Completer<Object?>();
        final host = _host()
          ..on[SignInCall.password] = () {
            return late_.future;
          };
        final backend = AccessSignIn(
          address: address,
          send: host.send,
          onDone: (_) {},
          timeLimit: const Duration(milliseconds: 30),
        );
        await backend.password('alice', 'x');
        await pumpEventQueue();
        expect(host.calls, ['password', 'start_again']);
        late_.completeError(older);
        await pumpEventQueue();
        expect(host.calls, ['password', 'start_again', 'start_again']);
      },
    );

    test(
      'at a step leaves the host owed a start_again, as no reply does',
      () async {
        final host = _host()..on[SignInCall.password] = () => throw older;
        final backend = Kept(host).backend;
        await backend.password('alice', 'x');
        await backend.offer();
        expect(host.calls, ['password', 'start_again', 'offer']);
      },
    );
  });

  group('a sign-in the app made itself', () {
    test('is kept as a done is, and reads as signed in', () async {
      final session = Object();
      final host = _host()
        ..on[SignInCall.password] = () => AccessAppDone(session);
      final kept = Kept(host);
      expect(await kept.backend.password('', 'ck_key'), isA<SignInDone>());
      expect(kept.kept, [same(session)]);
    });

    test(
      'at the first question too, and for a step of the app\'s own',
      () async {
        final host = Host()
          ..on[SignInCall.offer] = () => const AccessAppDone(7);
        final kept = Kept(host);
        expect(await kept.backend.offer(), isNull);
        expect(kept.kept, [7]);
        expect(
          await kept.backend.client.offer(),
          isA<SignInReplyDone>().having((r) => r.data, 'data', 7),
        );
      },
    );

    // The host's done brings a cookie that takes the place of any other; the app's own brings none.
    test(
      'after a step without a reply is kept only once the host was told',
      () async {
        final events = <String>[];
        final host = _host()
          ..on[SignInCall.password] = () {
            throw StateError('lost');
          }
          ..on[SignInCall.accessKey] = () {
            return const AccessAppDone('key');
          }
          ..on[SignInCall.startAgain] = () {
            events.add('start_again');
            return null;
          };
        final kept = Kept(host)..before = () => events.add('onDone');
        await kept.backend.password('alice', 'x');
        expect(await kept.backend.accessKey('k'), isA<SignInDone>());
        expect(events, ['start_again', 'onDone']);
      },
    );

    test('is not kept while the host cannot be told', () async {
      final host = _host()
        ..on[SignInCall.password] = () {
          throw StateError('lost');
        }
        ..on[SignInCall.accessKey] = () {
          return const AccessAppDone('key');
        }
        ..on[SignInCall.startAgain] = () {
          throw StateError('lost');
        };
      final kept = Kept(host);
      await kept.backend.password('alice', 'x');
      expect(await kept.backend.accessKey('k'), _denied('unreachable'));
      expect(kept.kept, isEmpty);
    });

    test('takes no debt away that another left', () async {
      final slow = Completer<Object?>();
      var fail = true;
      final host = _host()
        ..on[SignInCall.password] = () {
          return slow.future;
        }
        ..on[SignInCall.accessKey] = () {
          return const AccessAppDone('key');
        }
        ..on[SignInCall.startAgain] = () {
          if (fail) throw StateError('lost');
          return null;
        };
      final kept = Kept(host);
      unawaited(kept.backend.password('alice', 'x'));
      await pumpEventQueue();
      kept.backend.abandon();
      slow.complete(more(['totp'], next: true));
      await pumpEventQueue();
      expect(await kept.backend.accessKey('k'), _denied('unreachable'));
      fail = false;
      expect(await kept.backend.accessKey('k'), isA<SignInDone>());
      expect(kept.kept, ['key']);
    });
  });
}
