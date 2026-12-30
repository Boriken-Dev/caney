// A call that is given up: its request is aborted, and a cookie it may still set is cleared before anybody else is asked.
import 'dart:async';

import 'package:caney/sign_in.dart';
import 'package:caney_access/caney_access.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'host.dart';

/// A host that keeps the session in a cookie, behind a browser's requests. A password is answered when the test says so.
final class CookieHost {
  CookieHost({this.aborts = false});

  /// The app's send heeds [send]'s `givenUp`: the request ends at once and its cookie is never set.
  final bool aborts;

  /// Who the browser's session cookie says is signed in.
  String? cookie;

  final requests = <SignInRequest>[];

  /// Completes the password of a name.
  final answers = <String, Completer<void>>{};

  /// The `givenUp` of each request, by its call: true once it has completed.
  final given = <String, bool>{};

  bool startAgainFails = false;

  List<String> get calls => [for (final request in requests) request.call];

  Future<Object?> send(SignInRequest request, [Future<void>? givenUp]) async {
    requests.add(request);
    given[request.call] = false;
    unawaited(givenUp?.then((_) => given[request.call] = true));
    switch (request.call) {
      case SignInCall.offer:
        return cookie == null ? more(['password']) : done(cookie);
      case SignInCall.startAgain:
        if (startAgainFails) throw StateError('no network');
        cookie = null;
        return null;
      case SignInCall.password:
        final name = request.body['name']! as String;
        final answer = answers[name] = Completer<void>();
        if (aborts) {
          final aborted = await Future.any([
            answer.future.then((_) => false),
            givenUp!.then((_) => true),
          ]);
          if (aborted) throw StateError('aborted');
        } else {
          await answer.future;
        }
        cookie = name;
        return done(name);
      case SignInCall.code:
        return more(['totp'], next: true, token: 'waiting');
      default:
        throw StateError('nothing answers ${request.call}');
    }
  }
}

({AccessSignIn backend, List<Object?> kept}) _over(CookieHost host) {
  final kept = <Object?>[];
  return (
    backend: AccessSignIn(address: address, send: host.send, onDone: kept.add),
    kept: kept,
  );
}

/// [call], with what it threw as its answer.
Future<Object?> _settled(Future<Object?> call) =>
    call.then<Object?>((answer) => answer, onError: (Object error) => error);

void main() {
  final ways = <String, void Function(AccessSignIn)>{
    'abandoned': (b) => b.abandon(),
    'started again': (b) => unawaited(b.startAgain()),
    'abandoned and started again': (b) {
      b.abandon();
      unawaited(b.startAgain());
    },
  };

  for (final MapEntry(key: way, value: give) in ways.entries) {
    group(way, () {
      test('the request is told', () async {
        final host = CookieHost();
        final run = _over(host);
        unawaited(_settled(run.backend.password('alice', 'hunter2')));
        await pumpEventQueue();
        expect(host.given[SignInCall.password], isFalse);
        give(run.backend);
        await pumpEventQueue();
        expect(host.given[SignInCall.password], isTrue);
      });

      test('an app that aborts: the host is told at once', () async {
        final host = CookieHost(aborts: true);
        final run = _over(host);
        unawaited(_settled(run.backend.password('alice', 'hunter2')));
        await pumpEventQueue();
        give(run.backend);
        final offer = await run.backend.offer();
        expect(offer?.methods, ['password']);
        expect(host.calls, ['password', 'start_again', 'offer']);
        expect(host.cookie, isNull);
        expect(run.kept, isEmpty);
      });

      test('an app that does not abort: a late cookie is cleared '
          'before anybody is asked', () async {
        final host = CookieHost();
        final run = _over(host);
        unawaited(_settled(run.backend.password('alice', 'hunter2')));
        await pumpEventQueue();
        give(run.backend);
        final offer = _settled(run.backend.offer());
        await pumpEventQueue();
        // Neither the question nor the end goes out while the old request can still set its cookie.
        expect(host.calls, ['password']);
        host.answers['alice']!.complete();
        expect(await offer, isA<SignInOffer>());
        expect(host.calls, ['password', 'start_again', 'offer']);
        expect(host.cookie, isNull);
        expect(run.kept, isEmpty);
      });
    });
  }

  test(
    'a flow\'s own abandon tells its requests and no other flow\'s',
    () async {
      final host = CookieHost();
      final run = _over(host);
      final one = run.backend.forFlow(), other = run.backend.forFlow();
      var first = false;
      unawaited(_settled(one.password('alice', 'hunter2')));
      await pumpEventQueue();
      unawaited(_settled(other.password('bob', 'swordfish')));
      await pumpEventQueue();
      first = host.given[SignInCall.password]!;
      other.abandon();
      await pumpEventQueue();
      expect(first, isFalse);
      expect(host.given[SignInCall.password], isTrue);
      host.answers['alice']!.complete();
      await pumpEventQueue();
      expect(run.kept, ['alice']);
    },
  );

  test('a request of the app\'s own is never given up', () async {
    final host = CookieHost();
    final run = _over(host);
    unawaited(run.backend.client.password('alice', 'hunter2'));
    await pumpEventQueue();
    run.backend.abandon();
    await pumpEventQueue();
    expect(host.given[SignInCall.password], isFalse);
    expect(host.calls, ['password']);
  });

  test('nothing is ended when nothing that signs in was out', () async {
    final host = CookieHost();
    final run = _over(host);
    await run.backend.code('123456', recovery: false);
    run.backend.abandon();
    final offered = run.backend.offer();
    run.backend.abandon();
    await _settled(offered);
    await pumpEventQueue();
    expect(host.calls, ['code', 'offer']);
  });

  test('a session kept since the request went out is not ended', () async {
    final host = CookieHost();
    final run = _over(host);
    final one = run.backend.forFlow(), other = run.backend.forFlow();
    unawaited(_settled(one.password('alice', 'hunter2')));
    await pumpEventQueue();
    final bob = _settled(other.password('bob', 'swordfish'));
    await pumpEventQueue();
    host.answers['bob']!.complete();
    expect(await bob, isA<SignInDone>());
    one.abandon();
    host.answers['alice']!.complete();
    await pumpEventQueue();
    expect(host.calls, ['password', 'password']);
    expect(run.kept, ['bob']);
  });

  test('an end that fails holds nobody up and is told', () async {
    final told = <String>[];
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) => told.add(message!);
    addTearDown(() => debugPrint = print);
    final host = CookieHost(aborts: true)..startAgainFails = true;
    final run = _over(host);
    unawaited(_settled(run.backend.password('alice', 'hunter2')));
    await pumpEventQueue();
    run.backend.abandon();
    expect((await run.backend.offer())?.methods, ['password']);
    expect(host.calls, ['password', 'start_again', 'offer']);
    expect(told, ['AccessSignIn: start_again: no reply (StateError)']);
  });

  test('startAgain throws what its own request threw', () async {
    final host = CookieHost(aborts: true)..startAgainFails = true;
    final run = _over(host);
    unawaited(_settled(run.backend.password('alice', 'hunter2')));
    await pumpEventQueue();
    await expectLater(run.backend.startAgain(), throwsStateError);
    expect((await run.backend.offer())?.methods, ['password']);
  });

  testWidgets('a flow whose time runs out asks again only once the request '
      'has ended and the host was told', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final host = Host();
    final kept = Kept(host);
    final code = Completer<Object?>();
    host.on[SignInCall.offer] = () => more(['totp'], next: true, endsInS: 10);
    host.on[SignInCall.code] = () => code.future;
    host.on[SignInCall.startAgain] = () => null;
    var signedIn = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SignInFlow(
          backend: kept.backend,
          brand: const SignInBrand(name: 'Acme'),
          onSignedIn: () => signedIn++,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('sign-in-secret-totp')),
      '123456',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sign-in-submit')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();
    expect(host.calls, ['offer', 'code']);
    code.complete(done('alice'));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(host.calls, ['offer', 'code', 'start_again', 'offer']);
    expect(signedIn, 0);
    expect(kept.kept, isEmpty);
  });
}
