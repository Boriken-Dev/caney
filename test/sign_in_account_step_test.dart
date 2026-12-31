// A next step that asks for the account.
import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_flow_support.dart';
import 'sign_in_support.dart';

const _ticket = SignInMethod(SignInMethodKind.negotiate, 'This computer');
const _words = SignInStrings();

final _startAgain = find.byKey(const ValueKey('sign-in-start-again'));

Future<void> _press(WidgetTester tester) async {
  await tester.tap(submitButton());
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
}

bool _enabled(WidgetTester tester) =>
    tester.widget<FilledButton>(submitButton()).enabled;

/// The step a ticket leads to: a password, of an account nobody has named.
const _passwordToo = SignInOffer(
  methods: ['password'],
  next: true,
  asksAccount: true,
  endsIn: Duration(seconds: 30),
);

void main() {
  group('a step that asks for the account', () {
    FakeBackend ticket() =>
        FakeBackend(first: const SignInOffer(methods: ['negotiate']))
          ..onNegotiate = () async => const SignInMore(_passwordToo);

    testWidgets('has the account field and "start again", and takes no empty '
        'account', (tester) async {
      final backend = ticket();
      await pumpFlow(tester, flowApp(backend: backend));
      await _press(tester);
      expect(find.text(_words.continuing), findsOneWidget);
      expect(_startAgain, findsOneWidget);
      expect(accountField(), findsOneWidget);
      await type(tester, secretField(SignInMethodKind.password), 'x');
      expect(_enabled(tester), isFalse);
      await type(tester, accountField(), '  ');
      expect(_enabled(tester), isFalse);
      await type(tester, accountField(), 'ana');
      await _press(tester);
      expect(backend.calls, ['negotiate', 'password:ana']);
    });

    testWidgets('keeps the time of the waiting sign-in', (tester) async {
      final backend = ticket();
      await pumpFlow(tester, flowApp(backend: backend));
      await _press(tester);
      await tester.pump(const Duration(seconds: 29));
      expect(accountField(), findsOneWidget);
      expect(backend.offers, 1);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(backend.offers, 2);
      expect(find.text(_words.timeUp), findsOneWidget);
      expect(find.text(_words.negotiateButton), findsOneWidget);
      expect(_startAgain, findsNothing);
    });

    testWidgets('starts again from the first step', (tester) async {
      final backend = ticket();
      await pumpFlow(tester, flowApp(backend: backend));
      await _press(tester);
      await tester.tap(_startAgain);
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
      expect(backend.startAgains, 1);
      expect(find.text(_words.negotiateButton), findsOneWidget);
      expect(find.text(_words.continuing), findsNothing);
    });

    testWidgets('may be the first offer, of a sign-in that waited', (
      tester,
    ) async {
      final backend = FakeBackend(first: _passwordToo);
      await pumpFlow(tester, flowApp(backend: backend));
      expect(accountField(), findsOneWidget);
      expect(_startAgain, findsOneWidget);
      await tester.pump(const Duration(seconds: 31));
    });

    testWidgets('names the account typed for it on the step after', (
      tester,
    ) async {
      final backend = ticket()
        ..onPassword = (_, _) async => const SignInMore(nextOffer);
      await pumpFlow(tester, flowApp(backend: backend));
      await _press(tester);
      await type(tester, accountField(), 'ana');
      await type(tester, secretField(SignInMethodKind.password), 'x');
      await _press(tester);
      expect(find.text('Signing in as ana'), findsOneWidget);
    });

    testWidgets(
      'a code asks no account: it belongs to the sign-in that waits',
      (tester) async {
        final backend = FakeBackend(
          first: const SignInOffer(
            methods: ['password', 'totp'],
            next: true,
            asksAccount: true,
          ),
        );
        await pumpFlow(tester, flowApp(backend: backend));
        expect(accountField(), findsOneWidget);
        await tester.tap(tabFor(SignInMethodKind.totp));
        await tester.pump();
        expect(accountField(), findsNothing);
        await type(tester, secretField(SignInMethodKind.totp), '1');
        expect(_enabled(tester), isTrue);
      },
    );

    testWidgets('is not asked where the offer does not say so', (tester) async {
      final backend =
          FakeBackend(first: const SignInOffer(methods: ['negotiate']))
            ..onNegotiate = () async => const SignInMore(
              SignInOffer(methods: ['password'], next: true),
            );
      await pumpFlow(tester, flowApp(backend: backend));
      await _press(tester);
      expect(accountField(), findsNothing);
      await type(tester, secretField(SignInMethodKind.password), 'x');
      await _press(tester);
      expect(backend.calls, ['negotiate', 'password:']);
    });
  });

  group('on the screen alone, after a method that named nobody', () {
    Future<List<String>> step(WidgetTester tester, String? account) async {
      final sent = <String>[];
      await pumpSignIn(
        tester,
        methods: const [_ticket],
        callbacks: SignInCallbacks(
          negotiate: (_) =>
              SignInNextStep(const [passwordMethod], account: account),
          password: (account, _) {
            sent.add(account);
            return const SignedIn();
          },
        ),
      );
      await _press(tester);
      expect(find.text(_words.continuing), findsOneWidget);
      return sent;
    }

    testWidgets('the password step asks for the account', (tester) async {
      final sent = await step(tester, null);
      await type(tester, secretField(SignInMethodKind.password), 'x');
      expect(_enabled(tester), isFalse);
      await type(tester, accountField(), 'ana');
      await _press(tester);
      expect(sent, ['ana']);
    });

    testWidgets('an empty account from the app asks nothing', (tester) async {
      final sent = await step(tester, '');
      expect(accountField(), findsNothing);
      await type(tester, secretField(SignInMethodKind.password), 'x');
      await _press(tester);
      expect(sent, ['']);
    });
  });

  test('a next step with no account is not the first step', () {
    expect(const SignInStep.next(account: null).isNext, isTrue);
    expect(
      const SignInStep.next(account: null),
      isNot(const SignInStep.first()),
    );
  });
}
