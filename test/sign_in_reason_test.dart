// SignInFlow: a reason the screen has no words for is told to the developer too.
import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_flow_support.dart';
import 'sign_in_support.dart';

/// What `debugPrint` was given while a password was answered [answer].
Future<List<String>> _printed(
  WidgetTester tester,
  SignInAnswer answer, {
  String Function(String reason, SignInMethodKind? method)? reasonText,
}) async {
  final printed = <String>[];
  final backend = FakeBackend(first: passwordOffer)
    ..onPassword = (_, _) async => answer;
  await pumpFlow(tester, flowApp(backend: backend, reasonText: reasonText));
  await type(tester, accountField(), 'alice');
  await type(tester, secretField(SignInMethodKind.password), 'hunter2');
  final before = debugPrint;
  debugPrint = (message, {wrapWidth}) => printed.add(message ?? '');
  try {
    await tester.tap(submitButton());
    await tester.pump();
    await tester.pump();
  } finally {
    debugPrint = before;
  }
  return printed;
}

void main() {
  testWidgets('the reason alone, of a refusal', (tester) async {
    final printed = await _printed(
      tester,
      const SignInDenied('account_locked'),
    );
    expect(printed, ['SignInFlow: no words for the reason "account_locked"']);
    expect(find.text('Sign in was refused.'), findsOneWidget);
  });

  testWidgets('of a hold too', (tester) async {
    final printed = await _printed(
      tester,
      const SignInHeld(5, reason: 'closed_tonight'),
    );
    expect(printed, ['SignInFlow: no words for the reason "closed_tonight"']);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('also where the app answers with the unknown words', (
    tester,
  ) async {
    final printed = await _printed(
      tester,
      const SignInDenied('account_locked'),
      reasonText: (reason, method) => const SignInStrings().unknownReason,
    );
    expect(printed, hasLength(1));
  });

  testWidgets('not of one with words, the app\'s or the screen\'s', (
    tester,
  ) async {
    for (final reason in ['failed', 'unreachable', 'disabled']) {
      await tester.pumpWidget(const SizedBox());
      expect(await _printed(tester, SignInDenied(reason)), isEmpty);
    }
    await tester.pumpWidget(const SizedBox());
    expect(
      await _printed(
        tester,
        const SignInDenied('account_locked'),
        reasonText: (reason, method) => 'Locked.',
      ),
      isEmpty,
    );
  });
}
