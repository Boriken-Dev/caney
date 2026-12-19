// The sign-in screen: each method's callback and each result, the tabs and the picker, autofill, passkeys, the background's contrast.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_support.dart';

bool submitEnabled(WidgetTester tester) =>
    tester.widget<FilledButton>(submitButton()).onPressed != null;

int _finished(WidgetTester tester) => tester.testTextInput.log
    .where((c) => c.method == 'TextInput.finishAutofillContext')
    .length;

void main() {
  group('methods', () {
    testWidgets(
      'password: the account and the password reach the callback, a result of SignedIn finishes autofill',
      (tester) async {
        final calls = <(String, String)>[];
        var signedIn = 0;
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(
            password: (account, password) {
              calls.add((account, password));
              return const SignedIn();
            },
          ),
          onSignedIn: () => signedIn++,
        );
        await tester.enterText(accountField(), ' alice ');
        await tester.enterText(
          secretField(SignInMethodKind.password),
          'hunter2',
        );
        await tester.tap(submitButton());
        await tester.pump();
        expect(calls, [('alice', 'hunter2')]);
        expect(signedIn, 1);
        expect(_finished(tester), 1);
        expect(find.text('Signed in.'), findsOneWidget);
        expect(submitEnabled(tester), isFalse);
      },
    );

    testWidgets('the keyboard action submits', (tester) async {
      final calls = <String>[];
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(
          password: (account, password) {
            calls.add(password);
            return const SignedIn();
          },
        ),
      );
      await tester.enterText(accountField(), 'alice');
      await tester.enterText(secretField(SignInMethodKind.password), 'pw');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(calls, ['pw']);
    });

    testWidgets(
      'one-time code: the account and the code reach the callback, and the field asks for oneTimeCode',
      (tester) async {
        final calls = <(String, String)>[];
        await pumpSignIn(
          tester,
          methods: const [totpMethod],
          callbacks: SignInCallbacks(
            totp: (account, code) {
              calls.add((account, code));
              return const SignedIn();
            },
          ),
        );
        final field = tester.widget<TextField>(
          secretField(SignInMethodKind.totp),
        );
        expect(field.autofillHints, [AutofillHints.oneTimeCode]);
        await tester.enterText(accountField(), 'alice');
        await tester.enterText(secretField(SignInMethodKind.totp), '123456');
        await tester.tap(submitButton());
        await tester.pump();
        expect(calls, [('alice', '123456')]);
      },
    );

    testWidgets('recovery code: the code reaches its own callback', (
      tester,
    ) async {
      final calls = <(String, String)>[];
      await pumpSignIn(
        tester,
        methods: const [recoveryMethod],
        callbacks: SignInCallbacks(
          recoveryCode: (account, code) {
            calls.add((account, code));
            return const SignedIn();
          },
        ),
      );
      await tester.enterText(accountField(), 'alice');
      await tester.enterText(
        secretField(SignInMethodKind.recoveryCode),
        'abcd-efgh',
      );
      await tester.tap(submitButton());
      await tester.pump();
      expect(calls, [('alice', 'abcd-efgh')]);
    });

    testWidgets(
      'the account and password fields carry the autofill hints a password manager reads',
      (tester) async {
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
        );
        expect(tester.widget<TextField>(accountField()).autofillHints, [
          AutofillHints.username,
        ]);
        expect(
          tester
              .widget<TextField>(secretField(SignInMethodKind.password))
              .autofillHints,
          [AutofillHints.password],
        );
        expect(find.byType(AutofillGroup), findsOneWidget);
      },
    );

    testWidgets('certificate: the tab only reports and retries', (
      tester,
    ) async {
      final calls = <String?>[];
      await pumpSignIn(
        tester,
        methods: const [certificateMethod],
        callbacks: SignInCallbacks(
          certificate: (account) {
            calls.add(account);
            return const SignInRefused('No certificate was sent.');
          },
        ),
      );
      expect(accountField(), findsNothing);
      await tester.tap(submitButton());
      await tester.pump();
      expect(calls, [null]);
      expect(find.text('No certificate was sent.'), findsOneWidget);
    });

    testWidgets(
      'passkey: the callback gets the platform authenticator and a refusal of the person is a message',
      (tester) async {
        final fake = FakePasskeys();
        final seen = <PasskeyAuthenticator>[];
        await pumpSignIn(
          tester,
          methods: const [passkeyMethod],
          passkeys: fake,
          callbacks: SignInCallbacks(
            passkey: (account, authenticator) async {
              seen.add(authenticator);
              await authenticator.get(const PasskeyRequest(challenge: 'c'));
              return const SignedIn();
            },
          ),
        );
        await tester.tap(submitButton());
        await tester.pump();
        expect(seen, [fake]);
        expect(fake.requests.single.challenge, 'c');
        expect(find.text('Signed in.'), findsOneWidget);
      },
    );

    testWidgets(
      'passkey dismissed: a quiet message, and the person may try again',
      (tester) async {
        final fake = FakePasskeys()..failWith = const PasskeyCancelled();
        await pumpSignIn(
          tester,
          methods: const [passkeyMethod],
          passkeys: fake,
          callbacks: SignInCallbacks(
            passkey: (account, authenticator) async {
              await authenticator.get(const PasskeyRequest(challenge: 'c'));
              return const SignedIn();
            },
          ),
        );
        await tester.tap(submitButton());
        await tester.pump();
        expect(find.text('The passkey was not used.'), findsOneWidget);
        expect(submitEnabled(tester), isTrue);
      },
    );

    testWidgets(
      'passkey where it is not available: says so and offers no button press',
      (tester) async {
        var called = false;
        await pumpSignIn(
          tester,
          methods: const [passkeyMethod],
          passkeys: FakePasskeys(available: false),
          callbacks: SignInCallbacks(
            passkey: (_, _) {
              called = true;
              return const SignedIn();
            },
          ),
        );
        expect(
          find.text('Passkeys are not available in this app yet.'),
          findsOneWidget,
        );
        expect(submitEnabled(tester), isFalse);
        expect(called, isFalse);
      },
    );

    testWidgets('the platform authenticator is the stub off the web', (
      tester,
    ) async {
      expect(PasskeyAuthenticator.platform.available, isFalse);
      await expectLater(
        PasskeyAuthenticator.platform.get(const PasskeyRequest(challenge: 'c')),
        throwsUnsupportedError,
      );
    });

    testWidgets('an empty account or secret is told and calls nothing', (
      tester,
    ) async {
      var called = false;
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(
          password: (_, _) {
            called = true;
            return const SignedIn();
          },
        ),
      );
      await tester.tap(submitButton());
      await tester.pump();
      expect(find.text('Enter the account.'), findsOneWidget);
      await tester.enterText(accountField(), 'alice');
      await tester.tap(submitButton());
      await tester.pump();
      expect(find.text('Enter it to continue.'), findsOneWidget);
      expect(called, isFalse);
    });
  });

  group('results', () {
    testWidgets(
      'refused: the message shows, the secret is cleared and the account kept',
      (tester) async {
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(
            password: (_, _) =>
                const SignInRefused('Wrong account or password.'),
          ),
        );
        await tester.enterText(accountField(), 'alice');
        await tester.enterText(secretField(SignInMethodKind.password), 'nope');
        await tester.tap(submitButton());
        await tester.pump();
        expect(find.text('Wrong account or password.'), findsOneWidget);
        expect(
          tester
              .widget<TextField>(secretField(SignInMethodKind.password))
              .controller!
              .text,
          '',
        );
        expect(
          tester.widget<TextField>(accountField()).controller!.text,
          'alice',
        );
        expect(submitEnabled(tester), isTrue);
        expect(_finished(tester), 0);
      },
    );

    testWidgets(
      'wait: the count runs down, nothing is sent meanwhile, then the button returns',
      (tester) async {
        var calls = 0;
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(
            password: (_, _) {
              calls++;
              return const SignInWait(3);
            },
          ),
        );
        await tester.enterText(accountField(), 'alice');
        await tester.enterText(secretField(SignInMethodKind.password), 'pw');
        await tester.tap(submitButton());
        await tester.pump();
        expect(find.textContaining('Try again in 3 seconds.'), findsOneWidget);
        expect(submitEnabled(tester), isFalse);
        await tester.pump(const Duration(seconds: 1));
        expect(find.textContaining('Try again in 2 seconds.'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        expect(find.textContaining('Try again in 1 second.'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        expect(find.textContaining('Try again'), findsNothing);
        expect(submitEnabled(tester), isTrue);
        expect(calls, 1);
      },
    );

    testWidgets(
      'next step: the account is named, the methods are the ones given, and the proof reaches that callback',
      (tester) async {
        final totp = <(String, String)>[];
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(
            password: (_, _) =>
                const SignInNextStep([totpMethod, recoveryMethod]),
            totp: (account, code) {
              totp.add((account, code));
              return const SignedIn();
            },
            recoveryCode: (_, _) => const SignedIn(),
          ),
        );
        await tester.enterText(accountField(), 'alice');
        await tester.enterText(secretField(SignInMethodKind.password), 'pw');
        await tester.tap(submitButton());
        await tester.pump();
        expect(find.text('Signing in as alice'), findsOneWidget);
        expect(accountField(), findsNothing);
        expect(tabFor(SignInMethodKind.totp), findsOneWidget);
        expect(tabFor(SignInMethodKind.recoveryCode), findsOneWidget);
        expect(tabFor(SignInMethodKind.password), findsNothing);
        await tester.enterText(secretField(SignInMethodKind.totp), '654321');
        await tester.tap(submitButton());
        await tester.pump();
        expect(totp, [('alice', '654321')]);
      },
    );

    testWidgets('next step names the account the callback gives', (
      tester,
    ) async {
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(
          password: (_, _) =>
              const SignInNextStep([totpMethod], account: 'alice@example.org'),
          totp: (_, _) => const SignedIn(),
        ),
      );
      await tester.enterText(accountField(), 'alice');
      await tester.enterText(secretField(SignInMethodKind.password), 'pw');
      await tester.tap(submitButton());
      await tester.pump();
      expect(find.text('Signing in as alice@example.org'), findsOneWidget);
    });

    testWidgets(
      'a screen started at the next step does not ask for the account',
      (tester) async {
        final calls = <(String, String)>[];
        await pumpSignIn(
          tester,
          methods: const [totpMethod],
          step: const SignInStep.next(account: 'bob'),
          callbacks: SignInCallbacks(
            totp: (account, code) {
              calls.add((account, code));
              return const SignedIn();
            },
          ),
        );
        expect(accountField(), findsNothing);
        await tester.enterText(secretField(SignInMethodKind.totp), '111111');
        await tester.tap(submitButton());
        await tester.pump();
        expect(calls, [('bob', '111111')]);
      },
    );

    testWidgets('a callback that throws is a failure message, not a crash', (
      tester,
    ) async {
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(
          password: (_, _) => throw StateError('network'),
        ),
      );
      await tester.enterText(accountField(), 'alice');
      await tester.enterText(secretField(SignInMethodKind.password), 'pw');
      await tester.tap(submitButton());
      await tester.pump();
      expect(find.text('Sign in failed. Try again.'), findsOneWidget);
      expect(submitEnabled(tester), isTrue);
    });

    testWidgets(
      'while a callback runs the button is busy and takes no second press',
      (tester) async {
        final done = Completer<SignInResult>();
        var calls = 0;
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(
            password: (_, _) {
              calls++;
              return done.future;
            },
          ),
        );
        await tester.enterText(accountField(), 'alice');
        await tester.enterText(secretField(SignInMethodKind.password), 'pw');
        await tester.tap(submitButton());
        await tester.pump();
        expect(find.text('Signing in'), findsOneWidget);
        expect(submitEnabled(tester), isFalse);
        done.complete(const SignedIn());
        await tester.pump();
        expect(calls, 1);
      },
    );
  });

  group('tabs and picker', () {
    SignInCallbacks all() => SignInCallbacks(
      password: (_, _) => const SignedIn(),
      totp: (_, _) => const SignedIn(),
      recoveryCode: (_, _) => const SignedIn(),
      certificate: (_) => const SignedIn(),
      passkey: (_, _) => const SignedIn(),
    );

    testWidgets(
      'up to four methods on a wide screen are centred tabs, and a tab switches the form',
      (tester) async {
        await pumpSignIn(
          tester,
          methods: const [
            SignInMethod(SignInMethodKind.password, 'Pw'),
            SignInMethod(SignInMethodKind.totp, 'Code'),
            SignInMethod(SignInMethodKind.recoveryCode, 'Rec'),
          ],
          callbacks: all(),
        );
        expect(find.byKey(const ValueKey('sign-in-picker')), findsNothing);
        for (final kind in [
          SignInMethodKind.password,
          SignInMethodKind.totp,
          SignInMethodKind.recoveryCode,
        ]) {
          expect(tabFor(kind), findsOneWidget);
        }
        final mid =
            (tester.getTopLeft(tabFor(SignInMethodKind.password)).dx +
                tester
                    .getBottomRight(tabFor(SignInMethodKind.recoveryCode))
                    .dx) /
            2;
        expect(mid, closeTo(400, 2), reason: 'the row of tabs is centred');
        await tester.tap(tabFor(SignInMethodKind.recoveryCode));
        await tester.pump();
        expect(secretField(SignInMethodKind.recoveryCode), findsOneWidget);
        expect(secretField(SignInMethodKind.password), findsNothing);
      },
    );

    testWidgets('five methods are a picker', (tester) async {
      await pumpSignIn(
        tester,
        methods: const [
          passwordMethod,
          totpMethod,
          recoveryMethod,
          passkeyMethod,
          certificateMethod,
        ],
        callbacks: all(),
      );
      expect(find.byKey(const ValueKey('sign-in-picker')), findsOneWidget);
      expect(tabFor(SignInMethodKind.totp), findsNothing);
      await tester.tap(find.byKey(const ValueKey('sign-in-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('One-time code').last);
      await tester.pumpAndSettle();
      expect(secretField(SignInMethodKind.totp), findsOneWidget);
    });

    testWidgets('a narrow screen is a picker too', (tester) async {
      await pumpSignIn(
        tester,
        methods: const [passwordMethod, totpMethod],
        callbacks: all(),
        size: const Size(360, 800),
      );
      expect(find.byKey(const ValueKey('sign-in-picker')), findsOneWidget);
    });

    testWidgets('one method has no selector', (tester) async {
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: all(),
      );
      expect(find.byKey(const ValueKey('sign-in-picker')), findsNothing);
      expect(tabFor(SignInMethodKind.password), findsNothing);
    });

    testWidgets('a tab is a semantics tab that says whether it is selected', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpSignIn(
        tester,
        methods: const [passwordMethod, totpMethod],
        callbacks: all(),
      );
      final node = tester.getSemantics(tabFor(SignInMethodKind.password));
      expect(node.flagsCollection.isSelected.toBoolOrNull(), isTrue);
      expect(
        tester
            .getSemantics(tabFor(SignInMethodKind.totp))
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isFalse,
      );
      handle.dispose();
    });
  });

  group('background', () {
    test(
      'a panel keeps 4.5 contrast over the lightest and the darkest picture',
      () {
        for (final (surface, text) in [
          (const Color(0xFFFFFFFF), const Color(0xFF1B1B1F)),
          (const Color(0xFF121212), const Color(0xFFE6E1E5)),
        ]) {
          final alpha = panelOpacityFor(
            surface: surface,
            text: text,
            opacity: 0.2,
          );
          for (final below in const [Color(0xFF000000), Color(0xFFFFFFFF)]) {
            final blended = Color.alphaBlend(
              surface.withValues(alpha: alpha),
              below,
            );
            expect(
              contrastRatio(text, blended),
              greaterThanOrEqualTo(4.5),
              reason: '$surface/$text at $alpha over $below',
            );
          }
        }
      },
    );

    test('a panel already opaque enough stays as asked', () {
      expect(
        panelOpacityFor(
          surface: const Color(0xFFFFFFFF),
          text: const Color(0xFF000000),
          opacity: 0.92,
        ),
        0.92,
      );
    });

    test('contrastRatio is the WCAG ratio', () {
      expect(
        contrastRatio(const Color(0xFF000000), const Color(0xFFFFFFFF)),
        closeTo(21, 0.01),
      );
      expect(
        contrastRatio(const Color(0xFF777777), const Color(0xFF777777)),
        1,
      );
    });

    testWidgets(
      'the picture fades in, unless the person asked for reduced motion',
      (tester) async {
        final png = (await tester.runAsync(
          () => bandedPng(const Size(64, 64)),
        ))!;
        final background = SignInBackground(
          image: MemoryImage(png),
          gradient: const SignInGradient(
            light: [Color(0xFFEEEEEE), Color(0xFFCCCCCC)],
            dark: [Color(0xFF222222), Color(0xFF000000)],
          ),
        );
        for (final still in [false, true]) {
          await pumpSignIn(
            tester,
            methods: const [passwordMethod],
            callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
            background: background,
            disableAnimations: still,
          );
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          expect(
            find.byKey(const ValueKey('sign-in-background-fade')),
            still ? findsNothing : findsOneWidget,
          );
        }
      },
    );

    testWidgets('a picture that cannot load leaves the gradient', (
      tester,
    ) async {
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
        background: SignInBackground(
          image: MemoryImage(Uint8List.fromList([1, 2, 3])),
          gradient: const SignInGradient(
            light: [Color(0xFFEEEEEE), Color(0xFFCCCCCC)],
            dark: [Color(0xFF222222), Color(0xFF000000)],
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(submitButton(), findsOneWidget);
    });
  });

  test('method kinds are named by the ids a server uses', () {
    expect(
      SignInMethodKind.fromId('recovery_code'),
      SignInMethodKind.recoveryCode,
    );
    expect(
      SignInMethodKind.fromId('certificate'),
      SignInMethodKind.certificate,
    );
    expect(SignInMethodKind.fromId('sms'), isNull);
    expect(
      [for (final k in SignInMethodKind.values) k.id],
      ['password', 'certificate', 'totp', 'recovery_code', 'passkey'],
    );
  });
}
