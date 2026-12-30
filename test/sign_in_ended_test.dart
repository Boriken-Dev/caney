// SignInFlow: a refusal or a hold that ends the sign-in.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_flow_support.dart';
import 'sign_in_support.dart';

const _codeStep = SignInOffer(methods: ['totp'], next: true);

/// A flow on a waiting code step whose code is answered [answer]; the offer after it is the first step's.
Future<FakeBackend> _codeAnswered(
  WidgetTester tester,
  SignInAnswer answer, {
  Future<SignInOffer?> Function()? after,
}) async {
  final backend = FakeBackend()..onCode = (_, _) async => answer;
  backend.onOffer = () => backend.offers == 1
      ? Future.value(_codeStep)
      : after?.call() ?? Future.value(passwordOffer);
  await pumpFlow(tester, flowApp(backend: backend));
  await type(tester, secretField(SignInMethodKind.totp), '000000');
  await tester.tap(submitButton());
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
  return backend;
}

Future<void> _fillPassword(WidgetTester tester) async {
  await type(tester, accountField(), 'alice');
  await type(tester, secretField(SignInMethodKind.password), 'hunter2');
}

Future<void> _password(WidgetTester tester) async {
  await _fillPassword(tester);
  await tester.tap(submitButton());
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
}

bool _enabled(WidgetTester tester) =>
    tester.widget<FilledButton>(submitButton()).onPressed != null;

void main() {
  test('a refusal or a hold is ended when it says so, and by the word', () {
    expect(const SignInDenied('failed').ended, isFalse);
    expect(const SignInDenied('ended').ended, isTrue);
    expect(const SignInDenied('failed', ended: true).ended, isTrue);
    expect(const SignInHeld(5).ended, isFalse);
    expect(const SignInHeld(5, reason: 'ended').ended, isTrue);
    expect(
      const SignInHeld(5, reason: 'unavailable', ended: true).ended,
      isTrue,
    );
  });

  group('a sign-in that ended', () {
    testWidgets('starts again whatever the reason, and says it', (
      tester,
    ) async {
      final backend = await _codeAnswered(
        tester,
        const SignInDenied('too_many_attempts', ended: true),
      );
      expect(backend.offers, 2);
      expect(backend.startAgains, 0);
      expect(secretField(SignInMethodKind.password), findsOneWidget);
      expect(find.text('Too many attempts.'), findsOneWidget);
    });

    testWidgets('by a hold, it starts again and counts on the first step', (
      tester,
    ) async {
      final backend = await _codeAnswered(
        tester,
        const SignInHeld(60, reason: 'unavailable', ended: true),
      );
      expect(backend.offers, 2);
      expect(secretField(SignInMethodKind.password), findsOneWidget);
      const said = 'Sign in is not available right now. Try again.';
      expect(find.textContaining(said), findsOneWidget);
      expect(find.textContaining('Try again in 60 seconds.'), findsOneWidget);
      await _fillPassword(tester);
      expect(_enabled(tester), isFalse);
      await tester.pump(const Duration(seconds: 61));
      expect(find.text('You can try again.'), findsOneWidget);
      expect(_enabled(tester), isTrue);
    });

    testWidgets('a hold with the reason "ended" starts again too', (
      tester,
    ) async {
      final backend = await _codeAnswered(
        tester,
        const SignInHeld(5, reason: 'ended'),
      );
      expect(backend.offers, 2);
      expect(
        find.textContaining('This sign in has ended. Start again.'),
        findsOneWidget,
      );
      expect(find.textContaining('Try again in 5 seconds.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('a hold of no seconds says the reason and counts nothing', (
      tester,
    ) async {
      final backend = await _codeAnswered(
        tester,
        const SignInHeld(0, reason: 'too_many_attempts', ended: true),
      );
      expect(backend.offers, 2);
      expect(find.text('Too many attempts.'), findsOneWidget);
      await _fillPassword(tester);
      expect(_enabled(tester), isTrue);
    });

    testWidgets('a count that ran out while the offer was out is not begun', (
      tester,
    ) async {
      final offer = Completer<SignInOffer?>();
      await _codeAnswered(
        tester,
        const SignInHeld(30, reason: 'too_many_attempts', ended: true),
        after: () => offer.future,
      );
      await tester.pump(const Duration(seconds: 31));
      offer.complete(passwordOffer);
      await tester.pump();
      await tester.pump();
      expect(find.text('Too many attempts.'), findsOneWidget);
      await _fillPassword(tester);
      expect(_enabled(tester), isTrue);
    });

    testWidgets('a new backend has no count of the old one', (tester) async {
      await _codeAnswered(
        tester,
        const SignInHeld(30, reason: 'too_many_attempts', ended: true),
        after: () => Completer<SignInOffer?>().future,
      );
      await tester.pumpWidget(
        flowApp(backend: FakeBackend(first: passwordOffer)),
      );
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Too many attempts.'), findsNothing);
      await _fillPassword(tester);
      expect(_enabled(tester), isTrue);
    });

    testWidgets('a certificate refused and ended asks for the offer once', (
      tester,
    ) async {
      final backend =
          FakeBackend(first: const SignInOffer(methods: ['certificate']))
            ..onCertificate = () async =>
                const SignInDenied('no_certificate', ended: true);
      await pumpFlow(tester, flowApp(backend: backend));
      await tester.tap(submitButton());
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
      expect(backend.offers, 2);
      expect(find.text('No certificate was presented.'), findsOneWidget);
    });
  });

  testWidgets(
    'the reason stays over an offer that failed, until a screen says it',
    (tester) async {
      var offers = 0;
      final backend = FakeBackend()
        ..onOffer = () async {
          if (++offers == 2) throw Exception('lost');
          return passwordOffer;
        }
        ..onPassword = (_, _) async =>
            const SignInDenied('disabled', ended: true);
      await pumpFlow(tester, flowApp(backend: backend));
      await _password(tester);
      expect(find.text('Cannot reach the server.'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pump();
      expect(
        find.text('This account is disabled. Ask an administrator.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('a reason a screen has said does not come back', (tester) async {
    var tries = 0;
    final backend = FakeBackend(first: passwordOffer)
      ..onPassword = (_, _) async => ++tries == 1
          ? const SignInDenied('disabled', ended: true)
          : const SignInMore(SignInOffer(methods: ['nope'], next: true));
    await pumpFlow(tester, flowApp(backend: backend));
    await _password(tester);
    await _password(tester);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('sign-in-account')), findsOneWidget);
    expect(find.textContaining('disabled'), findsNothing);
  });

  testWidgets('a screen begins with the wait it is given', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SignInScreen(
          methods: const [SignInMethod(SignInMethodKind.proxy, 'Organisation')],
          callbacks: SignInCallbacks(proxy: (_) => const SignedIn()),
          brand: const SignInBrand(name: 'Acme'),
          initialWait: const SignInWait(10, message: 'Not yet.'),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Not yet. Try again in 10 seconds.'), findsOneWidget);
    expect(_enabled(tester), isFalse);
    await tester.pump(const Duration(seconds: 11));
    expect(_enabled(tester), isTrue);
  });
}
