// SignInFlow: the app's half of a sign-in, over a backend. One group per bullet of what the flow does, then the rules.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_flow_support.dart';
import 'sign_in_support.dart';

int _finished(WidgetTester tester) => tester.testTextInput.log
    .where(
      (c) =>
          c.method == 'TextInput.finishAutofillContext' && c.arguments == true,
    )
    .length;

bool _live(WidgetTester tester, Finder text) {
  for (SemanticsNode? n = tester.getSemantics(text); n != null; n = n.parent) {
    if (n.flagsCollection.isLiveRegion) return true;
  }
  return false;
}

Future<void> _signInWithPassword(WidgetTester tester) async {
  await type(tester, accountField(), 'alice');
  await type(tester, secretField(SignInMethodKind.password), 'hunter2');
  await tester.tap(submitButton());
  await tester.pump();
}

final class _OwnPasskeys implements PasskeyAuthenticator {
  @override
  bool get available => true;

  @override
  Future<PasskeyAssertion> get(PasskeyRequest request) =>
      throw UnimplementedError();
}

void main() {
  group('loading, cannot reach, nothing set up', () {
    testWidgets('a loading panel shows until the offer arrives', (
      tester,
    ) async {
      final offer = Completer<SignInOffer?>();
      final backend = FakeBackend()..onOffer = () => offer.future;
      await pumpFlow(tester, flowApp(backend: backend));
      expect(find.text('Loading'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byKey(const ValueKey('sign-in-submit')), findsNothing);
      offer.complete(passwordOffer);
      await tester.pump();
      await tester.pump();
      expect(find.text('Loading'), findsNothing);
      expect(submitButton(), findsOneWidget);
    });

    testWidgets(
      'an offer that throws shows "cannot reach" with a retry, and never the error',
      (tester) async {
        var fail = true;
        final backend = FakeBackend(first: passwordOffer)
          ..onOffer = () async {
            if (fail) throw Exception('connection to 10.0.0.7 refused');
            return passwordOffer;
          };
        await pumpFlow(tester, flowApp(backend: backend));
        expect(find.text('Cannot reach the server.'), findsOneWidget);
        expect(find.textContaining('10.0.0.7'), findsNothing);
        fail = false;
        await tester.tap(find.byKey(const ValueKey('sign-in-retry')));
        await tester.pump();
        await tester.pump();
        expect(backend.offers, 2);
        expect(find.text('Cannot reach the server.'), findsNothing);
        expect(submitButton(), findsOneWidget);
      },
    );

    testWidgets('an offer refused says why, with a retry that asks again', (
      tester,
    ) async {
      var refuse = true;
      final backend = FakeBackend(first: passwordOffer)
        ..onOffer = () async {
          if (refuse) throw const SignInDenied('unavailable');
          return passwordOffer;
        };
      await pumpFlow(tester, flowApp(backend: backend));
      expect(find.text('Cannot reach the server.'), findsNothing);
      expect(
        find.text('Sign in is not available right now. Try again.'),
        findsOneWidget,
      );
      refuse = false;
      await tester.tap(find.byKey(const ValueKey('sign-in-retry')));
      await tester.pump();
      await tester.pump();
      expect(backend.offers, 2);
      expect(submitButton(), findsOneWidget);
    });

    testWidgets(
      'an offer held counts down with its reason, and the retry comes when the wait is over',
      (tester) async {
        final backend = FakeBackend(first: passwordOffer)
          ..onOffer = () async =>
              throw const SignInHeld(3, reason: 'unavailable');
        await pumpFlow(tester, flowApp(backend: backend));
        const words = 'Sign in is not available right now. Try again.';
        final retry = find.byKey(const ValueKey('sign-in-retry'));
        expect(find.text('$words Try again in 3 seconds.'), findsOneWidget);
        expect(retry, findsNothing);
        await tester.pump(const Duration(seconds: 2));
        expect(find.text('$words Try again in 1 second.'), findsOneWidget);
        expect(retry, findsNothing);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text(words), findsOneWidget);
        expect(retry, findsOneWidget);
        expect(backend.offers, 1);
      },
    );

    testWidgets(
      'an offer held for no time has its retry at once, and one with no reason says "too many attempts"',
      (tester) async {
        final backend = FakeBackend(first: passwordOffer)
          ..onOffer = () async => throw const SignInHeld(0);
        await pumpFlow(tester, flowApp(backend: backend));
        expect(find.textContaining('Too many attempts.'), findsOneWidget);
        expect(find.byKey(const ValueKey('sign-in-retry')), findsOneWidget);
      },
    );

    testWidgets(
      'a new backend ends the count of the one before, and so does the flow going',
      (tester) async {
        final held = FakeBackend(first: passwordOffer)
          ..onOffer = () async => throw const SignInHeld(30);
        await pumpFlow(tester, flowApp(backend: held));
        final next = FakeBackend(first: passwordOffer);
        await pumpFlow(tester, flowApp(backend: next));
        expect(submitButton(), findsOneWidget);
        await tester.pump(const Duration(seconds: 31));
        expect(submitButton(), findsOneWidget);
        await pumpFlow(tester, flowApp(backend: held));
        // A timer left running fails the test at its end.
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets('a "start again" refused says why', (tester) async {
      final backend = FakeBackend(first: nextOffer)
        ..onStartAgain = () async => throw const SignInDenied('unavailable');
      await pumpFlow(tester, flowApp(backend: backend));
      await tester.tap(find.text('Start again'));
      await tester.pump();
      await tester.pump();
      expect(
        find.text('Sign in is not available right now. Try again.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('sign-in-retry')), findsOneWidget);
    });

    testWidgets('an offer with no methods says nothing is set up', (
      tester,
    ) async {
      final backend = FakeBackend(first: const SignInOffer(methods: []));
      await pumpFlow(tester, flowApp(backend: backend));
      expect(find.text('No way to sign in is set up here.'), findsOneWidget);
      expect(submitButton(), findsNothing);
    });

    testWidgets(
      'methods the app does not know leave "this app cannot use it", not "nothing is set up"',
      (tester) async {
        final backend = FakeBackend(
          first: const SignInOffer(methods: ['frobnicate', 'smoke_signal']),
        );
        await pumpFlow(tester, flowApp(backend: backend));
        expect(find.textContaining('cannot use'), findsOneWidget);
        expect(find.text('No way to sign in is set up here.'), findsNothing);
      },
    );
  });

  group('methods', () {
    testWidgets('an id the app does not know is dropped, the order kept', (
      tester,
    ) async {
      final backend = FakeBackend(
        first: const SignInOffer(methods: ['totp', 'frobnicate', 'password']),
      );
      await pumpFlow(tester, flowApp(backend: backend));
      final totp = tester.getTopLeft(tabFor(SignInMethodKind.totp)).dx;
      final password = tester.getTopLeft(tabFor(SignInMethodKind.password)).dx;
      expect(totp, lessThan(password));
      expect(tabFor(SignInMethodKind.passkey), findsNothing);
      expect(find.text('frobnicate'), findsNothing);
    });

    testWidgets('a passkey this device cannot use is left out', (tester) async {
      final backend = FakeBackend(
        first: const SignInOffer(methods: ['password', 'totp', 'passkey']),
      );
      await pumpFlow(
        tester,
        flowApp(backend: backend, passkeys: FakePasskeys(available: false)),
      );
      expect(tabFor(SignInMethodKind.passkey), findsNothing);
      expect(tabFor(SignInMethodKind.password), findsOneWidget);
    });

    testWidgets('a passkey this device can use is offered', (tester) async {
      final backend = FakeBackend(
        first: const SignInOffer(methods: ['password', 'passkey']),
      );
      await pumpFlow(
        tester,
        flowApp(backend: backend, passkeys: FakePasskeys()),
      );
      expect(tabFor(SignInMethodKind.passkey), findsOneWidget);
    });

    testWidgets(
      'a passkey that is the only way is shown, and the screen says why it cannot be used',
      (tester) async {
        final backend = FakeBackend(
          first: const SignInOffer(methods: ['passkey']),
        );
        await pumpFlow(
          tester,
          flowApp(backend: backend, passkeys: FakePasskeys(available: false)),
        );
        expect(
          find.text('Passkeys are not available in this app yet.'),
          findsOneWidget,
        );
        expect(tester.widget<FilledButton>(submitButton()).onPressed, isNull);
      },
    );

    testWidgets(
      'a certificate the request did not carry is left out, null keeps it',
      (tester) async {
        final without = FakeBackend(
          first: const SignInOffer(
            methods: ['password', 'certificate'],
            certificate: false,
          ),
        );
        await pumpFlow(tester, flowApp(backend: without));
        expect(tabFor(SignInMethodKind.certificate), findsNothing);

        final unknown = FakeBackend(
          first: const SignInOffer(methods: ['password', 'certificate']),
        );
        await pumpFlow(tester, flowApp(backend: unknown));
        expect(tabFor(SignInMethodKind.certificate), findsOneWidget);

        final carried = FakeBackend(
          first: const SignInOffer(
            methods: ['password', 'certificate'],
            certificate: true,
          ),
        );
        await pumpFlow(tester, flowApp(backend: carried));
        expect(tabFor(SignInMethodKind.certificate), findsOneWidget);
      },
    );

    testWidgets('a certificate that is the only way is shown with the reason', (
      tester,
    ) async {
      final backend = FakeBackend(
        first: const SignInOffer(methods: ['certificate'], certificate: false),
      );
      await pumpFlow(tester, flowApp(backend: backend));
      expect(
        find.text('This connection did not present a certificate.'),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('the certificate button says "try again" only once something '
        'was tried', (tester) async {
      final backend = FakeBackend(
        first: const SignInOffer(methods: ['certificate']),
      )..onCertificate = () async => const SignInDenied('failed');
      await pumpFlow(tester, flowApp(backend: backend));
      expect(find.text('Use the certificate'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      await tester.tap(submitButton());
      await tester.pump();
      await tester.pump();
      expect(find.text('That certificate was not accepted.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Use the certificate'), findsNothing);
      // Another backend was not tried.
      await pumpFlow(
        tester,
        flowApp(
          backend: FakeBackend(
            first: const SignInOffer(methods: ['certificate']),
          ),
        ),
      );
      expect(find.text('Use the certificate'), findsOneWidget);
    });

    testWidgets('no certificate where it is the only way: the offer is asked '
        'again, and the reason stays', (tester) async {
      var offer = const SignInOffer(
        methods: ['certificate'],
        certificate: false,
      );
      final backend = FakeBackend()
        ..onOffer = (() async => offer)
        ..onCertificate = () async => const SignInDenied('no_certificate');
      await pumpFlow(tester, flowApp(backend: backend));
      offer = const SignInOffer(methods: ['certificate', 'password']);
      await tester.tap(submitButton());
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
      expect(backend.calls, ['certificate']);
      expect(backend.offers, 2);
      expect(tabFor(SignInMethodKind.password), findsOneWidget);
      expect(find.text('No certificate was presented.'), findsOneWidget);
    });

    testWidgets('no certificate beside another way, or on a later step, leaves '
        'the screen as it is', (tester) async {
      for (final offer in const [
        SignInOffer(methods: ['certificate', 'password']),
        SignInOffer(methods: ['certificate'], next: true),
      ]) {
        final backend = FakeBackend(first: offer)
          ..onCertificate = () async => const SignInDenied('no_certificate');
        await pumpFlow(tester, flowApp(backend: backend));
        await tester.tap(submitButton());
        for (var i = 0; i < 4; i++) {
          await tester.pump();
        }
        expect(backend.calls, ['certificate']);
        expect(backend.offers, 1);
        expect(find.text('No certificate was presented.'), findsOneWidget);
      }
    });

    testWidgets('a kind the backend does not have is left out, and an offer of '
        'nothing else is not usable here', (tester) async {
      const offer = SignInOffer(methods: ['passkey', 'proxy', 'password']);
      await pumpFlow(
        tester,
        flowApp(
          backend: FakeBackend(
            first: offer,
            kinds: {SignInMethodKind.password, SignInMethodKind.proxy},
          ),
        ),
      );
      expect(tabFor(SignInMethodKind.proxy), findsOneWidget);
      expect(tabFor(SignInMethodKind.password), findsOneWidget);
      expect(tabFor(SignInMethodKind.passkey), findsNothing);
      await pumpFlow(
        tester,
        flowApp(
          backend: FakeBackend(first: offer, kinds: {SignInMethodKind.totp}),
        ),
      );
      expect(
        find.text(
          'This app cannot use the way of signing in that the server asks for.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the tab of a password may have words of its own', (
      tester,
    ) async {
      await pumpFlow(
        tester,
        flowApp(
          backend: FakeBackend(
            first: const SignInOffer(
              methods: ['password', 'proxy'],
              passwordLabel: 'Password or key',
              passwordTab: 'By password',
            ),
          ),
        ),
      );
      expect(
        find.descendant(
          of: tabFor(SignInMethodKind.password),
          matching: find.text('By password'),
        ),
        findsOneWidget,
      );
      expect(find.text('Password or key'), findsOneWidget);
    });

    testWidgets('a call that throws says the server was not reached, in the '
        "app's words where it has them, and keeps the step", (tester) async {
      for (final (words, said) in [
        (null, 'Cannot reach the server.'),
        ('Nobody there', 'Nobody there'),
      ]) {
        final backend = FakeBackend(first: nextOffer)
          ..onCode = (_, _) async => throw Exception('10.0.0.7 refused');
        final asked = <(String, SignInMethodKind?)>[];
        await pumpFlow(
          tester,
          flowApp(
            backend: backend,
            strings: words == null
                ? const SignInStrings()
                : const SignInStrings().copyWith(
                    refusal: (reason, method) {
                      asked.add((reason, method));
                      return words;
                    },
                  ),
          ),
        );
        await type(tester, secretField(SignInMethodKind.totp), '123456');
        await tester.tap(submitButton());
        await tester.pump();
        await tester.pump();
        expect(find.text(said), findsOneWidget);
        expect(secretField(SignInMethodKind.totp), findsOneWidget);
        expect(backend.offers, 1);
        if (words != null) {
          expect(asked, contains(('unreachable', SignInMethodKind.totp)));
        }
      }
    });

    testWidgets('a passkey that fails is a failed sign-in, unless the backend '
        'says that the server was not reached', (tester) async {
      for (final (answer, said) in <(Future<SignInAnswer> Function(), String)>[
        (() async => throw Exception('x'), 'Sign in failed. Try again.'),
        (
          () async => const SignInDenied('unreachable'),
          'Cannot reach the server.',
        ),
      ]) {
        final backend = FakeBackend(
          first: const SignInOffer(methods: ['passkey']),
        )..onPasskey = (_) => answer();
        await pumpFlow(
          tester,
          flowApp(backend: backend, passkeys: _OwnPasskeys()),
        );
        await tester.tap(submitButton());
        await tester.pump();
        await tester.pump();
        expect(find.text(said), findsOneWidget);
      }
    });

    testWidgets('proxy is a kind of its own, with its own words and call', (
      tester,
    ) async {
      expect(SignInMethodKind.fromId('proxy'), SignInMethodKind.proxy);
      expect(SignInMethodKind.proxy.id, 'proxy');
      final backend = FakeBackend(first: const SignInOffer(methods: ['proxy']))
        ..onProxy = () async => const SignInDone();
      var signedIn = 0;
      await pumpFlow(
        tester,
        flowApp(backend: backend, onSignedIn: () => signedIn++),
      );
      expect(
        find.text('Continue as the account your organisation says you are.'),
        findsOneWidget,
      );
      await tester.tap(submitButton());
      await tester.pump();
      await tester.pump();
      expect(backend.calls, ['proxy']);
      expect(signedIn, 1);
    });

    testWidgets('the password tab and field take the offer\'s name for it', (
      tester,
    ) async {
      final backend = FakeBackend(
        first: const SignInOffer(
          methods: ['password', 'totp'],
          passwordLabel: 'Access key',
        ),
      );
      await pumpFlow(tester, flowApp(backend: backend));
      expect(find.text('Access key'), findsWidgets);
      await tester.tap(tabFor(SignInMethodKind.totp));
      await tester.pump();
      await tester.tap(tabFor(SignInMethodKind.password));
      await tester.pump();
      final field = tester.widget<TextField>(
        secretField(SignInMethodKind.password),
      );
      expect(field.decoration!.labelText, 'Access key');
    });

    testWidgets('labels name the tabs, English words otherwise', (
      tester,
    ) async {
      final backend = FakeBackend(
        first: const SignInOffer(
          methods: ['password', 'totp', 'recovery_code'],
        ),
      );
      await pumpFlow(
        tester,
        flowApp(
          backend: backend,
          labels: const {SignInMethodKind.totp: 'Authenticator app'},
        ),
      );
      expect(find.text('Authenticator app'), findsOneWidget);
      expect(find.text('Password'), findsWidgets);
      expect(find.text('Recovery code'), findsWidgets);
    });

    testWidgets('each method reaches its own call of the backend', (
      tester,
    ) async {
      final backend = FakeBackend(
        first: const SignInOffer(
          methods: ['certificate', 'passkey', 'totp', 'recovery_code'],
          next: true,
        ),
      );
      backend.onCertificate = () async => const SignInDenied('failed');
      backend.onPasskey = (_) async => const SignInDenied('failed');
      backend.onCode = (code, recovery) async => const SignInDenied('failed');
      await pumpFlow(
        tester,
        flowApp(backend: backend, passkeys: FakePasskeys()),
      );
      await tester.tap(submitButton());
      await tester.pump();
      await tester.pump();
      await tester.tap(tabFor(SignInMethodKind.passkey));
      await tester.pump();
      await tester.tap(submitButton());
      await tester.pump();
      await tester.pump();
      await tester.tap(tabFor(SignInMethodKind.totp));
      await tester.pump();
      await type(tester, secretField(SignInMethodKind.totp), '123456');
      await tester.tap(submitButton());
      await tester.pump();
      await tester.pump();
      await tester.tap(tabFor(SignInMethodKind.recoveryCode));
      await tester.pump();
      await type(
        tester,
        secretField(SignInMethodKind.recoveryCode),
        'abcd-efgh',
      );
      await tester.tap(submitButton());
      await tester.pump();
      await tester.pump();
      expect(backend.calls, ['certificate', 'passkey', 'code', 'recovery']);
    });

    testWidgets('a backend that wrote only offer answers "not offered"', (
      tester,
    ) async {
      final backend = FakeBackend(first: passwordOffer);
      await pumpFlow(tester, flowApp(backend: backend));
      await _signInWithPassword(tester);
      await tester.pump();
      expect(
        find.text('This way of signing in is not offered here.'),
        findsOneWidget,
      );
    });
  });

  group('a later step', () {
    testWidgets(
      'an offer that is a later step opens at it: the account is not asked',
      (tester) async {
        final backend = FakeBackend(first: nextOffer)
          ..onCode = (code, recovery) async => const SignInDone();
        await pumpFlow(tester, flowApp(backend: backend));
        expect(accountField(), findsNothing);
        expect(find.text('Continuing your sign-in'), findsOneWidget);
        expect(secretField(SignInMethodKind.totp), findsOneWidget);
        await type(tester, secretField(SignInMethodKind.totp), '123456');
        await tester.tap(submitButton());
        await tester.pump();
        expect(backend.calls, ['code']);
      },
    );

    testWidgets(
      'a password answered "more" moves on, the account named; a recovery code says so',
      (tester) async {
        final backend = FakeBackend(first: passwordOffer);
        backend.onPassword = (_, _) async => const SignInMore(nextOffer);
        backend.onCode = (code, recovery) async => const SignInDone();
        await pumpFlow(tester, flowApp(backend: backend));
        await _signInWithPassword(tester);
        await tester.pump();
        expect(find.text('Signing in as alice'), findsOneWidget);
        await tester.tap(tabFor(SignInMethodKind.recoveryCode));
        await tester.pump();
        await type(tester, secretField(SignInMethodKind.recoveryCode), 'abcd');
        await tester.tap(submitButton());
        await tester.pump();
        expect(backend.calls, ['password:alice', 'recovery']);
      },
    );

    testWidgets(
      'a time that is up goes back to the start, saying so, counted from the offer\'s arrival',
      (tester) async {
        // The offer takes 10 s to come; its 30 s count from then.
        final backend = FakeBackend()
          ..onOffer = () async {
            await Future<void>.delayed(const Duration(seconds: 10));
            return const SignInOffer(
              methods: ['totp'],
              next: true,
              endsIn: Duration(seconds: 30),
            );
          };
        await pumpFlow(tester, flowApp(backend: backend), settle: false);
        await tester.pump(const Duration(seconds: 10));
        await tester.pump();
        expect(secretField(SignInMethodKind.totp), findsOneWidget);
        await tester.pump(const Duration(seconds: 29));
        expect(secretField(SignInMethodKind.totp), findsOneWidget);
        expect(backend.offers, 1);
        backend.onOffer = () async => passwordOffer;
        await tester.pump(const Duration(seconds: 2));
        await tester.pump();
        await tester.pump();
        expect(backend.offers, 2);
        expect(
          find.text('The time to finish signing in ran out. Start again.'),
          findsOneWidget,
        );
        expect(secretField(SignInMethodKind.password), findsOneWidget);
      },
    );

    testWidgets('a refused code does not move the time of the step', (
      tester,
    ) async {
      final backend = FakeBackend(
        first: const SignInOffer(
          methods: ['totp'],
          next: true,
          endsIn: Duration(seconds: 30),
        ),
      )..onCode = (code, recovery) async => const SignInDenied('failed');
      await pumpFlow(tester, flowApp(backend: backend));
      await tester.pump(const Duration(seconds: 20));
      await type(tester, secretField(SignInMethodKind.totp), '000000');
      await tester.tap(submitButton());
      await tester.pump();
      await tester.pump();
      expect(find.text('That code was not accepted.'), findsOneWidget);
      backend.onOffer = () async => passwordOffer;
      await tester.pump(const Duration(seconds: 11));
      await tester.pump();
      await tester.pump();
      expect(
        find.text('The time to finish signing in ran out. Start again.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'a step that ends in a moment is not counted when its offer says nothing of time',
      (tester) async {
        final backend = FakeBackend(first: nextOffer);
        await pumpFlow(tester, flowApp(backend: backend));
        await tester.pump(const Duration(hours: 3));
        expect(backend.offers, 1);
        expect(secretField(SignInMethodKind.totp), findsOneWidget);
      },
    );

    testWidgets('"start again" asks the backend, then begins with its offer', (
      tester,
    ) async {
      final backend = FakeBackend(first: nextOffer);
      await pumpFlow(tester, flowApp(backend: backend));
      expect(find.text('Start again'), findsOneWidget);
      backend.onOffer = () async => passwordOffer;
      await tester.tap(find.byKey(const ValueKey('sign-in-start-again')));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(backend.startAgains, 1);
      expect(backend.offers, 2);
      expect(secretField(SignInMethodKind.password), findsOneWidget);
      expect(find.text('Start again'), findsNothing);
    });
  });

  group('reasons', () {
    testWidgets(
      'a wrong password and a wrong code are told apart by the method tried',
      (tester) async {
        final backend = FakeBackend(first: passwordOffer)
          ..onPassword = (_, _) async => const SignInDenied('failed');
        await pumpFlow(tester, flowApp(backend: backend));
        await _signInWithPassword(tester);
        await tester.pump();
        expect(
          find.text('The account or password was not accepted.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('reasonText is given the reason and the method just tried', (
      tester,
    ) async {
      final asked = <(String, SignInMethodKind?)>[];
      final backend = FakeBackend(
        first: const SignInOffer(methods: ['passkey']),
      )..onPasskey = (_) async => const SignInDenied('failed');
      await pumpFlow(
        tester,
        flowApp(
          backend: backend,
          passkeys: FakePasskeys(),
          reasonText: (reason, method) {
            asked.add((reason, method));
            return 'App says $reason for ${method?.id}';
          },
        ),
      );
      await tester.tap(submitButton());
      await tester.pump();
      await tester.pump();
      expect(asked, [('failed', SignInMethodKind.passkey)]);
      expect(find.text('App says failed for passkey'), findsOneWidget);
    });

    testWidgets(
      'English words for each refusal, and one for a reason nobody knows',
      (tester) async {
        const reasons = {
          'failed': 'The account or password was not accepted.',
          'not_offered': 'This way of signing in is not offered here.',
          'unavailable': 'Sign in is not available right now. Try again.',
          'no_certificate': 'No certificate was presented.',
          'certificate_expired': 'The certificate has expired.',
          'certificate_not_enrolled':
              'This certificate is not set up for any account.',
          'disabled': 'This account is disabled. Ask an administrator.',
          'origin': 'Sign in was refused.',
        };
        for (final MapEntry(:key, :value) in reasons.entries) {
          final backend = FakeBackend(first: passwordOffer)
            ..onPassword = (_, _) async => SignInDenied(key);
          await pumpFlow(tester, flowApp(backend: backend));
          await _signInWithPassword(tester);
          await tester.pump();
          expect(find.text(value), findsOneWidget, reason: key);
        }
      },
    );

    testWidgets(
      '"held" counts down with its reason, "too many attempts" when it gives none',
      (tester) async {
        final backend = FakeBackend(first: passwordOffer)
          ..onPassword = (_, _) async => const SignInHeld(5);
        await pumpFlow(tester, flowApp(backend: backend));
        await _signInWithPassword(tester);
        await tester.pump();
        expect(find.textContaining('Too many attempts.'), findsOneWidget);
        expect(find.textContaining('Try again in 5 seconds.'), findsOneWidget);
        expect(tester.widget<FilledButton>(submitButton()).onPressed, isNull);
        await tester.pump(const Duration(seconds: 5));
        await type(tester, secretField(SignInMethodKind.password), 'pw');
        expect(
          tester.widget<FilledButton>(submitButton()).onPressed,
          isNotNull,
        );
      },
    );

    testWidgets(
      '"unavailable" keeps the step and what was typed, but the secret',
      (tester) async {
        final backend = FakeBackend(first: passwordOffer)
          ..onPassword = (_, _) async => const SignInDenied('unavailable');
        await pumpFlow(tester, flowApp(backend: backend));
        await _signInWithPassword(tester);
        await tester.pump();
        expect(
          tester.widget<TextField>(accountField()).controller!.text,
          'alice',
        );
        expect(
          tester
              .widget<TextField>(secretField(SignInMethodKind.password))
              .controller!
              .text,
          '',
        );
        expect(backend.offers, 1);
        expect(
          find.text('Sign in is not available right now. Try again.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('"ended" goes back to the first step with a notice', (
      tester,
    ) async {
      final backend = FakeBackend(first: nextOffer)
        ..onCode = (code, recovery) async => const SignInDenied('ended');
      await pumpFlow(tester, flowApp(backend: backend));
      backend.onOffer = () async => passwordOffer;
      await type(tester, secretField(SignInMethodKind.totp), '123456');
      await tester.tap(submitButton());
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(backend.offers, 2);
      expect(secretField(SignInMethodKind.password), findsOneWidget);
      expect(find.text('This sign in has ended. Start again.'), findsOneWidget);
    });
  });

  group('setting a factor up', () {
    testWidgets('"allowed" is a notice with a button that calls onSetUp', (
      tester,
    ) async {
      var setUp = 0;
      final backend = FakeBackend(
        first: const SignInOffer(
          methods: ['totp'],
          next: true,
          setup: SignInSetup.allowed,
        ),
      );
      await pumpFlow(tester, flowApp(backend: backend, onSetUp: () => setUp++));
      expect(
        find.text('This account needs a code set up before it can sign in.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('sign-in-notice-action')));
      expect(setUp, 1);
      expect(find.text('Set one up'), findsOneWidget);
    });

    testWidgets('"administrator" says to ask one, with no button', (
      tester,
    ) async {
      final backend = FakeBackend(
        first: const SignInOffer(
          methods: ['totp'],
          next: true,
          setup: SignInSetup.administrator,
        ),
      );
      await pumpFlow(tester, flowApp(backend: backend, onSetUp: () {}));
      expect(
        find.text('This account needs a code set up. Ask an administrator.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('sign-in-notice-action')), findsNothing);
    });

    testWidgets(
      'an answer "more" that needs a setup shows the notice on the next step',
      (tester) async {
        final backend = FakeBackend(first: passwordOffer)
          ..onPassword = (_, _) async => const SignInMore(
            SignInOffer(
              methods: ['totp'],
              next: true,
              setup: SignInSetup.administrator,
            ),
          );
        await pumpFlow(tester, flowApp(backend: backend));
        await _signInWithPassword(tester);
        await tester.pump();
        await tester.pump();
        expect(find.text('Signing in as alice'), findsOneWidget);
        expect(
          find.text('This account needs a code set up. Ask an administrator.'),
          findsOneWidget,
        );
      },
    );
  });

  group('the end', () {
    testWidgets(
      '"done" finishes the autofill context, then calls onSignedIn once',
      (tester) async {
        final order = <String>[];
        final backend = FakeBackend(first: passwordOffer)
          ..onPassword = (_, _) async => const SignInDone();
        await pumpFlow(
          tester,
          flowApp(
            backend: backend,
            onSignedIn: () =>
                order.add('signedIn after ${_finished(tester)} finish'),
          ),
        );
        await _signInWithPassword(tester);
        await tester.pump();
        expect(order, ['signedIn after 1 finish']);
      },
    );

    testWidgets(
      'an offer of null is a sign-in already: onSignedIn, with no autofill context finished',
      (tester) async {
        var signedIn = 0;
        final backend = FakeBackend();
        await pumpFlow(
          tester,
          flowApp(backend: backend, onSignedIn: () => signedIn++),
        );
        expect(signedIn, 1);
        expect(_finished(tester), 0);
        await tester.pump(const Duration(seconds: 5));
        expect(signedIn, 1);
      },
    );
  });

  group('no browser is assumed', () {
    testWidgets('the flow runs on a platform authenticator of the app\'s own', (
      tester,
    ) async {
      final passkeys = FakePasskeys();
      PasskeyAuthenticator? given;
      final backend =
          FakeBackend(first: const SignInOffer(methods: ['passkey']))
            ..onPasskey = (a) async {
              given = a;
              return const SignInDone();
            };
      await pumpFlow(tester, flowApp(backend: backend, passkeys: passkeys));
      await tester.tap(submitButton());
      await tester.pump();
      expect(given, same(passkeys));
    });
  });

  group('frame', () {
    testWidgets(
      'wraps the loading panel, the unreachable panel and the screen',
      (tester) async {
        Widget frame(BuildContext context, Widget panel) => Stack(
          children: [
            panel,
            const Positioned(left: 0, top: 0, child: Text('another node')),
          ],
        );
        final offer = Completer<SignInOffer?>();
        final backend = FakeBackend()..onOffer = () => offer.future;
        await pumpFlow(tester, flowApp(backend: backend, frame: frame));
        expect(find.text('Loading'), findsOneWidget);
        expect(find.text('another node'), findsOneWidget);

        offer.completeError(Exception('down'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Cannot reach the server.'), findsOneWidget);
        expect(find.text('another node'), findsOneWidget);

        backend.onOffer = () async => passwordOffer;
        await tester.tap(find.byKey(const ValueKey('sign-in-retry')));
        await tester.pump();
        await tester.pump();
        expect(submitButton(), findsOneWidget);
        expect(find.text('another node'), findsOneWidget);
      },
    );

    testWidgets('wraps the nothing-set-up and the not-usable panels', (
      tester,
    ) async {
      Widget frame(BuildContext context, Widget panel) => Column(
        children: [
          const Text('another node'),
          Expanded(child: panel),
        ],
      );
      for (final methods in [
        <String>[],
        ['frobnicate'],
      ]) {
        final backend = FakeBackend(first: SignInOffer(methods: methods));
        await pumpFlow(tester, flowApp(backend: backend, frame: frame));
        expect(find.text('another node'), findsOneWidget);
      }
    });
  });

  group('every new word is in SignInStrings', () {
    testWidgets('each panel and notice shows the app\'s words', (tester) async {
      const strings = SignInStrings(
        loading: 'L-loading',
        unreachable: 'L-unreachable',
        retry: 'L-retry',
        nothingSetUp: 'L-none',
        notUsable: 'L-not-usable',
        timeUp: 'L-time',
        setupAllowed: 'L-setup',
        setupAction: 'L-setup-action',
        setupAdministrator: 'L-admin',
        unknownReason: 'L-unknown',
        continuing: 'L-continuing',
        certificateMissing: 'L-no-cert',
      );
      final offer = Completer<SignInOffer?>();
      final backend = FakeBackend()..onOffer = () => offer.future;
      await pumpFlow(tester, flowApp(backend: backend, strings: strings));
      expect(find.text('L-loading'), findsOneWidget);
      offer.completeError(Exception('x'));
      await tester.pump();
      await tester.pump();
      expect(find.text('L-unreachable'), findsOneWidget);
      expect(find.text('L-retry'), findsOneWidget);

      for (final (methods, text) in [
        (<String>[], 'L-none'),
        (['frobnicate'], 'L-not-usable'),
      ]) {
        final b = FakeBackend(first: SignInOffer(methods: methods));
        await pumpFlow(tester, flowApp(backend: b, strings: strings));
        expect(find.text(text), findsOneWidget);
      }

      final next = FakeBackend(
        first: const SignInOffer(
          methods: ['totp'],
          next: true,
          setup: SignInSetup.allowed,
        ),
      );
      await pumpFlow(
        tester,
        flowApp(backend: next, strings: strings, onSetUp: () {}),
      );
      expect(find.text('L-continuing'), findsOneWidget);
      expect(find.text('L-setup'), findsOneWidget);
      expect(find.text('L-setup-action'), findsOneWidget);

      final admin = FakeBackend(
        first: const SignInOffer(
          methods: ['totp'],
          next: true,
          setup: SignInSetup.administrator,
        ),
      );
      await pumpFlow(tester, flowApp(backend: admin, strings: strings));
      expect(find.text('L-admin'), findsOneWidget);

      final cert = FakeBackend(
        first: const SignInOffer(methods: ['certificate'], certificate: false),
      );
      await pumpFlow(tester, flowApp(backend: cert, strings: strings));
      expect(find.text('L-no-cert'), findsOneWidget);

      final unknown = FakeBackend(first: passwordOffer)
        ..onPassword = (_, _) async => const SignInDenied('origin');
      await pumpFlow(tester, flowApp(backend: unknown, strings: strings));
      await _signInWithPassword(tester);
      await tester.pump();
      expect(find.text('L-unknown'), findsOneWidget);

      final timed = FakeBackend(
        first: const SignInOffer(
          methods: ['totp'],
          next: true,
          endsIn: Duration(seconds: 3),
        ),
      );
      await pumpFlow(tester, flowApp(backend: timed, strings: strings));
      timed.onOffer = () async => passwordOffer;
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      await tester.pump();
      expect(find.text('L-time'), findsOneWidget);
    });

    test('copyWith changes what it is given and keeps the rest', () {
      final strings = const SignInStrings().copyWith(
        password: 'Access key',
        loading: 'Wait',
      );
      expect(strings.password, 'Access key');
      expect(strings.loading, 'Wait');
      expect(strings.submit, 'Sign in');
    });
  });

  group('answers that come late change nothing', () {
    testWidgets('after the widget is gone', (tester) async {
      var signedIn = 0;
      final answer = Completer<SignInAnswer>();
      final backend = FakeBackend(first: passwordOffer)
        ..onPassword = (_, _) => answer.future;
      await pumpFlow(
        tester,
        flowApp(backend: backend, onSignedIn: () => signedIn++),
      );
      await _signInWithPassword(tester);
      await tester.pumpWidget(const SizedBox());
      final before = _finished(tester);
      answer.complete(const SignInDone());
      await tester.pump();
      expect(signedIn, 0);
      expect(_finished(tester), before);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'after a new backend: its offer is shown, the old answer is not',
      (tester) async {
        var signedIn = 0;
        final answer = Completer<SignInAnswer>();
        final old = FakeBackend(first: passwordOffer)
          ..onPassword = (_, _) => answer.future;
        await pumpFlow(
          tester,
          flowApp(backend: old, onSignedIn: () => signedIn++),
        );
        await _signInWithPassword(tester);
        final fresh = FakeBackend(first: const SignInOffer(methods: ['totp']));
        await tester.pumpWidget(
          flowApp(backend: fresh, onSignedIn: () => signedIn++),
        );
        await tester.pump();
        await tester.pump();
        expect(fresh.offers, 1);
        expect(secretField(SignInMethodKind.totp), findsOneWidget);
        final before = _finished(tester);
        answer.complete(const SignInDone());
        await tester.pump();
        await tester.pump();
        expect(signedIn, 0);
        expect(_finished(tester), before);
        expect(secretField(SignInMethodKind.totp), findsOneWidget);
      },
    );

    testWidgets('an offer that comes after a new backend is not shown', (
      tester,
    ) async {
      final late = Completer<SignInOffer?>();
      final old = FakeBackend()..onOffer = () => late.future;
      await pumpFlow(tester, flowApp(backend: old));
      final fresh = FakeBackend(first: const SignInOffer(methods: ['totp']));
      await tester.pumpWidget(flowApp(backend: fresh));
      await tester.pump();
      await tester.pump();
      late.complete(passwordOffer);
      await tester.pump();
      await tester.pump();
      expect(secretField(SignInMethodKind.totp), findsOneWidget);
      expect(secretField(SignInMethodKind.password), findsNothing);
    });

    testWidgets('after "start again": the step\'s old time is not counted', (
      tester,
    ) async {
      final backend = FakeBackend(
        first: const SignInOffer(
          methods: ['totp'],
          next: true,
          endsIn: Duration(seconds: 30),
        ),
      );
      await pumpFlow(tester, flowApp(backend: backend));
      backend.onOffer = () async => passwordOffer;
      await tester.tap(find.byKey(const ValueKey('sign-in-start-again')));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(backend.offers, 2);
      await tester.pump(const Duration(minutes: 5));
      expect(backend.offers, 2);
      expect(
        find.text('The time to finish signing in ran out. Start again.'),
        findsNothing,
      );
    });

    testWidgets('an answer to "start again" that comes after a new backend', (
      tester,
    ) async {
      final again = Completer<void>();
      final old = FakeBackend(first: nextOffer)
        ..onStartAgain = () => again.future;
      await pumpFlow(tester, flowApp(backend: old));
      await tester.tap(find.byKey(const ValueKey('sign-in-start-again')));
      await tester.pump();
      final fresh = FakeBackend(first: const SignInOffer(methods: ['totp']));
      await tester.pumpWidget(flowApp(backend: fresh));
      await tester.pump();
      await tester.pump();
      again.complete();
      await tester.pump();
      await tester.pump();
      expect(old.offers, 1);
      expect(fresh.offers, 1);
      expect(secretField(SignInMethodKind.totp), findsOneWidget);
    });

    testWidgets(
      'a time that is up while a code is being sent: the code\'s answer is dropped',
      (tester) async {
        var signedIn = 0;
        final answer = Completer<SignInAnswer>();
        final backend = FakeBackend(
          first: const SignInOffer(
            methods: ['totp'],
            next: true,
            endsIn: Duration(seconds: 10),
          ),
        )..onCode = (code, recovery) => answer.future;
        await pumpFlow(
          tester,
          flowApp(backend: backend, onSignedIn: () => signedIn++),
        );
        await type(tester, secretField(SignInMethodKind.totp), '123456');
        await tester.tap(submitButton());
        await tester.pump();
        backend.onOffer = () async => passwordOffer;
        // The answer comes at the instant the time is up, before a frame is drawn: the screen is still there.
        Timer(
          const Duration(seconds: 10),
          () => answer.complete(const SignInDone()),
        );
        await tester.pump(const Duration(seconds: 11));
        await tester.pump();
        await tester.pump();
        expect(signedIn, 0);
        expect(secretField(SignInMethodKind.password), findsOneWidget);
      },
    );
  });

  group('two presses make one call', () {
    testWidgets('the button and the keyboard together', (tester) async {
      final answer = Completer<SignInAnswer>();
      final backend = FakeBackend(first: passwordOffer)
        ..onPassword = (_, _) => answer.future;
      await pumpFlow(tester, flowApp(backend: backend));
      await type(tester, accountField(), 'alice');
      await type(tester, secretField(SignInMethodKind.password), 'pw');
      await tester.tap(submitButton());
      await tester.tap(submitButton());
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(backend.calls, ['password:alice']);
      answer.complete(const SignInDenied('failed'));
      await tester.pump();
    });

    testWidgets('the retry button', (tester) async {
      final backend = FakeBackend()
        ..onOffer = () async => throw Exception('down');
      await pumpFlow(tester, flowApp(backend: backend));
      final retry = find.byKey(const ValueKey('sign-in-retry'));
      final completer = Completer<SignInOffer?>();
      backend.onOffer = () => completer.future;
      await tester.tap(retry);
      await tester.tap(retry, warnIfMissed: false);
      await tester.pump();
      expect(backend.offers, 2);
      completer.complete(passwordOffer);
      await tester.pump();
    });
  });

  group('nothing typed is kept', () {
    testWidgets(
      'not in the flow\'s state, not in what it shows after an error',
      (tester) async {
        final backend = FakeBackend(first: passwordOffer)
          ..onPassword = (account, password) async =>
              throw Exception('backend failed for $account with $password');
        await pumpFlow(tester, flowApp(backend: backend));
        await type(tester, accountField(), 'alice-the-account');
        await type(
          tester,
          secretField(SignInMethodKind.password),
          'hunter2-the-secret',
        );
        await tester.tap(submitButton());
        await tester.pump();
        await tester.pump();
        expect(find.text('Cannot reach the server.'), findsOneWidget);
        expect(find.textContaining('hunter2'), findsNothing);
        final state = flowState(tester);
        expect(state.toString(), isNot(contains('hunter2')));
        expect(state.toString(), isNot(contains('alice-the-account')));
      },
    );

    test('toString of the new classes shows no secret', () {
      const offer = SignInOffer(
        methods: ['password'],
        passwordLabel: 'Access key',
      );
      for (final object in <Object>[
        offer,
        const SignInDone(),
        const SignInMore(offer),
        const SignInDenied('failed'),
        const SignInHeld(5, reason: 'too_many_attempts'),
        FakeBackend(first: offer),
      ]) {
        expect(object.toString(), isNot(contains('hunter2')));
      }
      expect(const SignInDenied('failed').toString(), contains('failed'));
    });
  });

  group('a new backend', () {
    testWidgets('begins again with its offer', (tester) async {
      final one = FakeBackend(first: passwordOffer);
      await pumpFlow(tester, flowApp(backend: one));
      await type(tester, accountField(), 'alice');
      final two = FakeBackend(first: const SignInOffer(methods: ['totp']));
      await tester.pumpWidget(flowApp(backend: two));
      expect(find.text('Loading'), findsOneWidget);
      await tester.pump();
      await tester.pump();
      expect(two.offers, 1);
      expect(secretField(SignInMethodKind.totp), findsOneWidget);
      expect(
        accountField().evaluate().isEmpty ||
            tester.widget<TextField>(accountField()).controller!.text.isEmpty,
        isTrue,
      );
    });
  });

  group('keyboard and announcement', () {
    testWidgets(
      'each message panel is a live region and its retry button is reached by Tab',
      (tester) async {
        final handle = tester.ensureSemantics();
        final panels = <(List<String>?, String)>[
          (null, 'Cannot reach the server.'),
          (<String>[], 'No way to sign in is set up here.'),
          (
            ['frobnicate'],
            'This app cannot use the way of signing in that the server asks for.',
          ),
        ];
        for (final (methods, text) in panels) {
          final backend = FakeBackend(
            first: methods == null ? null : SignInOffer(methods: methods),
          );
          if (methods == null) {
            backend.onOffer = () async => throw Exception('down');
          }
          var retried = 0;
          final counted = backend.onOffer;
          backend.onOffer = () {
            retried++;
            return counted?.call() ??
                Future.value(SignInOffer(methods: methods ?? const []));
          };
          await pumpFlow(tester, flowApp(backend: backend));
          expect(_live(tester, find.text(text)), isTrue, reason: text);
          final before = retried;
          // The retry button holds the focus or is the next stop; Enter presses it.
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump();
          await tester.pump();
          expect(retried, greaterThan(before), reason: text);
        }
        handle.dispose();
      },
    );

    testWidgets('the loading panel is a live region too', (tester) async {
      final handle = tester.ensureSemantics();
      final backend = FakeBackend()
        ..onOffer = () => Completer<SignInOffer?>().future;
      await pumpFlow(tester, flowApp(backend: backend));
      expect(_live(tester, find.text('Loading')), isTrue);
      handle.dispose();
    });

    testWidgets('the retry button is announced as a button', (tester) async {
      final handle = tester.ensureSemantics();
      final backend = FakeBackend()
        ..onOffer = () async => throw Exception('down');
      await pumpFlow(tester, flowApp(backend: backend));
      final node = tester.getSemantics(
        find.byKey(const ValueKey('sign-in-retry')),
      );
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      handle.dispose();
    });
  });
}
