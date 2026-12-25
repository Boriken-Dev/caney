// The sign-in screen and flow over time and between steps: waits, focus, the account a step names, words that change.
import 'dart:ui' show SemanticsRole;

import 'package:caney/caney.dart';
import 'package:caney/src/sign_in/uptime.dart' as clock;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_flow_support.dart';
import 'sign_in_support.dart';

bool _focused(WidgetTester tester, SignInMethodKind kind) =>
    tester.widget<TextField>(secretField(kind)).focusNode!.hasFocus;

Future<void> _enter(WidgetTester tester) async {
  await type(tester, accountField(), 'ana');
  await type(tester, secretField(SignInMethodKind.password), 'x');
  await tester.tap(submitButton());
  await tester.pump();
}

void _labels(WidgetTester tester, Set<String> into) {
  final data = tester
      .getSemantics(find.byKey(const ValueKey('sign-in-notice')))
      .getSemanticsData();
  if (data.flagsCollection.isLiveRegion) into.add(data.label);
}

void main() {
  group('focus', () {
    for (final slow in [false, true]) {
      testWidgets('is in the field after a refusal, answer slow: $slow', (
        tester,
      ) async {
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(
            password: (a, p) async {
              if (slow) await Future<void>.delayed(const Duration(seconds: 1));
              return const SignInRefused('no');
            },
          ),
        );
        await type(tester, accountField(), 'ana');
        await type(tester, secretField(SignInMethodKind.password), 'x');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(seconds: 2));
        await tester.pump();
        expect(find.text('no'), findsOneWidget);
        expect(_focused(tester, SignInMethodKind.password), isTrue);
      });
    }

    testWidgets('is in the field after a callback that throws', (tester) async {
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(
          password: (a, p) async {
            await Future<void>.delayed(const Duration(seconds: 1));
            throw StateError('down');
          },
        ),
      );
      await type(tester, accountField(), 'ana');
      await type(tester, secretField(SignInMethodKind.password), 'x');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('Sign in failed. Try again.'), findsOneWidget);
      expect(_focused(tester, SignInMethodKind.password), isTrue);
    });
  });

  group('the account of a next step', () {
    testWidgets('is not the one typed for a method that does not use it', (
      tester,
    ) async {
      String? given;
      await pumpSignIn(
        tester,
        methods: const [passwordMethod, certificateMethod],
        callbacks: SignInCallbacks(
          password: (a, p) => const SignInRefused('no'),
          certificate: (a) => const SignInNextStep([totpMethod]),
          totp: (a, c) {
            given = a;
            return const SignedIn();
          },
        ),
      );
      await type(tester, accountField(), 'bob');
      await tester.tap(tabFor(SignInMethodKind.certificate));
      await tester.pump();
      await tester.tap(submitButton());
      await tester.pump();
      await tester.pump();
      expect(find.text('Signing in as bob'), findsNothing);
      expect(find.text('Continuing your sign-in'), findsOneWidget);
      await type(tester, secretField(SignInMethodKind.totp), '1');
      await tester.tap(submitButton());
      await tester.pump();
      expect(given, isNot('bob'));
    });

    testWidgets('is the one the callback names, for any method', (
      tester,
    ) async {
      await pumpSignIn(
        tester,
        methods: const [passwordMethod, certificateMethod],
        callbacks: SignInCallbacks(
          password: (a, p) => const SignInRefused('no'),
          certificate: (a) =>
              const SignInNextStep([totpMethod], account: 'carla'),
          totp: (a, c) => const SignedIn(),
        ),
      );
      await tester.tap(tabFor(SignInMethodKind.certificate));
      await tester.pump();
      await tester.tap(submitButton());
      await tester.pump();
      await tester.pump();
      expect(find.text('Signing in as carla'), findsOneWidget);
    });

    testWidgets('a flow after the proxy does not name the typed account', (
      tester,
    ) async {
      final backend = FakeBackend(
        first: const SignInOffer(methods: ['password', 'proxy']),
      )..onProxy = (() async => const SignInMore(nextOffer));
      await pumpFlow(tester, flowApp(backend: backend));
      await type(tester, accountField(), 'bob');
      await tester.tap(tabFor(SignInMethodKind.proxy));
      await tester.pump();
      await tester.tap(submitButton());
      await tester.pump();
      await tester.pump();
      expect(find.text('Signing in as bob'), findsNothing);
      expect(find.text('Continuing your sign-in'), findsOneWidget);
    });
  });

  group('a wait', () {
    testWidgets('ends at its time, however late the timer ticks', (
      tester,
    ) async {
      useMovedTime();
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(password: (a, p) => const SignInWait(600)),
      );
      await _enter(tester);
      expect(find.textContaining('Try again in 600 seconds'), findsOneWidget);
      // A hidden page runs one tick after ten minutes.
      movedTime = const Duration(seconds: 600);
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Try again in'), findsNothing);
      expect(find.text('You can try again.'), findsOneWidget);
      await type(tester, secretField(SignInMethodKind.password), 'y');
      expect(tester.widget<FilledButton>(submitButton()).enabled, isTrue);
    });

    test('the clock it counts against does not go back', () {
      final first = clock.uptime();
      expect(clock.uptime(), greaterThanOrEqualTo(first));
      expect(clock.secondsUntil(const Duration(seconds: 3), Duration.zero), 3);
      expect(
        clock.secondsUntil(
          const Duration(seconds: 3),
          const Duration(milliseconds: 2500),
        ),
        1,
      );
      expect(
        clock.secondsUntil(
          const Duration(seconds: 3),
          const Duration(seconds: 9),
        ),
        0,
      );
    });

    testWidgets('start again in it leaves the first step usable', (
      tester,
    ) async {
      var again = 0;
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(
          password: (a, p) => const SignInNextStep([totpMethod]),
          totp: (a, c) => const SignInWait(30),
          startAgain: () => again++,
        ),
      );
      await type(tester, accountField(), 'ana');
      await type(tester, secretField(SignInMethodKind.password), 'x');
      await tester.tap(submitButton());
      await tester.pump();
      await type(tester, secretField(SignInMethodKind.totp), '1');
      await tester.tap(submitButton());
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('sign-in-notice')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sign-in-start-again')));
      await tester.pump();
      expect(again, 1);
      expect(find.byKey(const ValueKey('sign-in-notice')), findsNothing);
      await type(tester, accountField(), 'ana');
      await type(tester, secretField(SignInMethodKind.password), 'x');
      expect(tester.widget<FilledButton>(submitButton()).enabled, isTrue);
      await tester.pump(const Duration(seconds: 31));
    });

    testWidgets('is announced once, with its time as it began', (tester) async {
      useMovedTime();
      final handle = tester.ensureSemantics();
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(password: (a, p) => const SignInWait(5)),
      );
      await _enter(tester);
      final labels = <String>{};
      for (var i = 0; i < 4; i++) {
        movedTime += const Duration(seconds: 1);
        await tester.pump(const Duration(seconds: 1));
        _labels(tester, labels);
      }
      expect(find.textContaining('Try again in'), findsOneWidget);
      expect(labels, {'Too many attempts. Try again in 5 seconds.'});
      movedTime += const Duration(seconds: 2);
      await tester.pump(const Duration(seconds: 2));
      _labels(tester, labels);
      expect(labels, contains('You can try again.'));
      expect(labels, hasLength(2));
      handle.dispose();
    });
  });

  testWidgets('the tabs have a tab bar above them', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpSignIn(
      tester,
      methods: const [passwordMethod, certificateMethod],
      callbacks: SignInCallbacks(
        password: (a, p) => const SignedIn(),
        certificate: (a) => const SignedIn(),
      ),
    );
    final roles = <SemanticsRole>[];
    for (
      SemanticsNode? at = tester.getSemantics(
        tabFor(SignInMethodKind.password),
      );
      at != null;
      at = at.parent
    ) {
      roles.add(at.getSemanticsData().role);
    }
    expect(roles.first, SemanticsRole.tab);
    expect(roles, contains(SemanticsRole.tabBar));
    handle.dispose();
  });

  group('the flow', () {
    testWidgets('is done when the person is signed in, whatever the time', (
      tester,
    ) async {
      var signedIn = 0;
      var done = false;
      final backend = FakeBackend()
        ..onOffer = (() async => done
            ? null
            : const SignInOffer(
                methods: ['totp'],
                next: true,
                endsIn: Duration(minutes: 5),
              ))
        ..onCode = ((c, r) async {
          done = true;
          return const SignInDone();
        });
      await pumpFlow(
        tester,
        flowApp(backend: backend, onSignedIn: () => signedIn++),
      );
      await type(tester, secretField(SignInMethodKind.totp), '123456');
      await tester.tap(submitButton());
      await tester.pump();
      await tester.pump();
      expect(signedIn, 1);
      await tester.pump(const Duration(minutes: 6));
      expect(signedIn, 1);
      expect(backend.offers, 1);
    });

    testWidgets('keeps the notice of the app for the first step', (
      tester,
    ) async {
      var answers = 0;
      final backend = FakeBackend()
        ..onOffer = (() async => passwordOffer)
        ..onPassword = ((a, p) async => answers++ == 0
            ? const SignInDenied('ended')
            : const SignInMore(nextOffer));
      await pumpFlow(
        tester,
        flowApp(
          backend: backend,
          notice: const SignInNotice(message: 'OLD REFUSAL'),
        ),
      );
      expect(find.text('OLD REFUSAL'), findsOneWidget);
      for (var i = 0; i < 2; i++) {
        await type(tester, accountField(), 'ana');
        await type(tester, secretField(SignInMethodKind.password), 'x');
        await tester.tap(submitButton());
        for (var j = 0; j < 4; j++) {
          await tester.pump();
        }
      }
      expect(secretField(SignInMethodKind.totp), findsOneWidget);
      expect(find.text('OLD REFUSAL'), findsNothing);
    });

    testWidgets('a new language reaches the screen shown', (tester) async {
      final backend = FakeBackend(first: passwordOffer);
      await pumpFlow(tester, flowApp(backend: backend));
      expect(find.text('Account'), findsOneWidget);
      await pumpFlow(
        tester,
        flowApp(
          backend: backend,
          strings: const SignInStrings(
            heading: 'Entrar',
            account: 'Cuenta',
            password: 'Clave',
            submit: 'Entrar ya',
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Account'), findsNothing);
      expect(find.text('Cuenta'), findsOneWidget);
      expect(find.text('Entrar'), findsOneWidget);
      expect(find.text('Entrar ya'), findsOneWidget);
    });

    testWidgets('a new language keeps what was typed and the step', (
      tester,
    ) async {
      final backend = FakeBackend(first: passwordOffer)
        ..onPassword = ((a, p) async => const SignInMore(nextOffer));
      await pumpFlow(tester, flowApp(backend: backend));
      await type(tester, accountField(), 'ana');
      await type(tester, secretField(SignInMethodKind.password), 'x');
      await tester.tap(submitButton());
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
      await type(tester, secretField(SignInMethodKind.totp), '12');
      await pumpFlow(
        tester,
        flowApp(
          backend: backend,
          strings: const SignInStrings(heading: 'Entrar', code: 'Código'),
        ),
      );
      await tester.pump();
      expect(find.text('Entrar'), findsOneWidget);
      expect(secretField(SignInMethodKind.totp), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
    });

    testWidgets('a hold counts to its time', (tester) async {
      useMovedTime();
      final handle = tester.ensureSemantics();
      final backend = FakeBackend()
        ..onOffer = (() async => throw const SignInHeld(120));
      await pumpFlow(tester, flowApp(backend: backend));
      expect(find.textContaining('Try again in 120 seconds'), findsOneWidget);
      movedTime = const Duration(seconds: 30);
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Try again in 90 seconds'), findsOneWidget);
      movedTime = const Duration(seconds: 120);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('sign-in-retry')), findsOneWidget);
      expect(find.textContaining('Try again in'), findsNothing);
      handle.dispose();
    });
  });
}
