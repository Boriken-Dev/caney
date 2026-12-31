// The computer's ticket.
import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_flow_support.dart';
import 'sign_in_support.dart';

const _ticket = SignInMethod(SignInMethodKind.negotiate, 'This computer');
const _words = SignInStrings();

Future<void> _press(WidgetTester tester) async {
  await tester.tap(submitButton());
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
}

void main() {
  test('the kind has the id the server uses', () {
    expect(SignInMethodKind.negotiate.id, 'negotiate');
    expect(SignInMethodKind.fromId('negotiate'), SignInMethodKind.negotiate);
    expect(const SignInCallbacks().offers(SignInMethodKind.negotiate), isFalse);
  });

  testWidgets('the screen shows a note and a button, and no field', (
    tester,
  ) async {
    final named = <String?>[];
    await pumpSignIn(
      tester,
      methods: const [_ticket],
      callbacks: SignInCallbacks(
        negotiate: (account) {
          named.add(account);
          return const SignInRefused('no');
        },
      ),
    );
    expect(find.text(_words.negotiateNote), findsOneWidget);
    expect(find.text(_words.negotiateButton), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await _press(tester);
    expect(named, [null]);
  });

  testWidgets('each reason of a ticket has words of its own, and none says to '
      'press again', (tester) async {
    final said = <String>{};
    for (final reason in [
      'no_ticket',
      'ticket_not_sent',
      'ticket_refused',
      'server_unproven',
      'failed',
    ]) {
      final words = _words.refusal(reason, SignInMethodKind.negotiate)!;
      expect(words, isNot(contains('Try again')), reason: reason);
      said.add(words);
      final backend = FakeBackend(
        first: const SignInOffer(methods: ['negotiate']),
      )..onNegotiate = () async => SignInDenied(reason);
      await pumpFlow(tester, flowApp(backend: backend));
      await _press(tester);
      expect(backend.calls, ['negotiate']);
      expect(find.text(words), findsOneWidget);
    }
    expect(said, hasLength(5));
  });

  testWidgets('it stands beside the proxy and the certificate, each with its '
      'own words and call', (tester) async {
    final backend = FakeBackend(
      first: const SignInOffer(methods: ['negotiate', 'proxy', 'certificate']),
    );
    await pumpFlow(tester, flowApp(backend: backend));
    for (final (kind, label, button) in [
      (
        SignInMethodKind.negotiate,
        _words.negotiateMethod,
        _words.negotiateButton,
      ),
      (SignInMethodKind.proxy, _words.proxyMethod, _words.proxyButton),
      (
        SignInMethodKind.certificate,
        _words.certificateMethod,
        _words.certificateButton,
      ),
    ]) {
      expect(
        find.descendant(of: tabFor(kind), matching: find.text(label)),
        findsOneWidget,
      );
      await tester.tap(tabFor(kind));
      await tester.pump();
      expect(find.text(button), findsOneWidget);
      await _press(tester);
      expect(backend.calls.last, kind.id);
    }
  });
}
