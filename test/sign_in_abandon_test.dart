// SignInFlow: its backend is told when the flow stops waiting for a call of it.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_flow_support.dart';
import 'sign_in_support.dart';

const _ended = 'This sign in has ended. Start again.';

/// A flow over [backend] for each of [names], side by side.
Widget _flows(SignInBackend backend, List<String> names) => MaterialApp(
  home: Row(
    children: [
      for (final name in names)
        Expanded(
          key: ValueKey(name),
          child: SignInFlow(
            backend: backend,
            brand: const SignInBrand(name: 'Acme'),
            onSignedIn: () {},
          ),
        ),
    ],
  ),
);

Finder _in(String name, Finder what) =>
    find.descendant(of: find.byKey(ValueKey(name)), matching: what);

void main() {
  group('the backend is told of a call the flow gave up', () {
    Future<FakeBackend> calling(
      WidgetTester tester,
      Completer<SignInAnswer> answer, {
      Duration? endsIn,
    }) async {
      final backend = FakeBackend(
        first: SignInOffer(methods: const ['totp'], next: true, endsIn: endsIn),
      )..onCode = (_, _) => answer.future;
      await pumpFlow(tester, flowApp(backend: backend));
      await type(tester, secretField(SignInMethodKind.totp), '000000');
      await tester.tap(submitButton());
      await tester.pump();
      return backend;
    }

    testWidgets('when the time is up, before the offer', (tester) async {
      final answer = Completer<SignInAnswer>();
      final backend = await calling(
        tester,
        answer,
        endsIn: const Duration(seconds: 10),
      );
      await tester.pump(const Duration(seconds: 11));
      await tester.pump();
      expect(backend.events, ['offer', 'abandon', 'offer']);
      answer.complete(const SignInDone());
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('when there is another backend, the old one', (tester) async {
      final answer = Completer<SignInAnswer>();
      final old = await calling(tester, answer);
      final next = FakeBackend(first: passwordOffer);
      await tester.pumpWidget(flowApp(backend: next));
      await tester.pump();
      await tester.pump();
      expect(old.abandons, 1);
      answer.complete(const SignInDone());
      await tester.pump();
    });

    testWidgets('when the flow is gone', (tester) async {
      final answer = Completer<SignInAnswer>();
      final backend = await calling(tester, answer);
      await tester.pumpWidget(const SizedBox());
      expect(backend.abandons, 1);
      answer.complete(const SignInDone());
      await tester.pump();
    });

    testWidgets('the first question too', (tester) async {
      final backend = FakeBackend()
        ..onOffer = () => Completer<SignInOffer?>().future;
      await pumpFlow(tester, flowApp(backend: backend));
      await tester.pumpWidget(const SizedBox());
      expect(backend.abandons, 1);
    });

    testWidgets('not for the next flow of the same backend', (tester) async {
      final backend = FakeBackend()
        ..onOffer = () => Completer<SignInOffer?>().future;
      await pumpFlow(tester, flowApp(backend: backend));
      // The flow moves in the tree: the new one begins and the old one goes in the same frame.
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('moved'),
          child: flowApp(backend: backend),
        ),
      );
      await tester.pump();
      expect(backend.events, ['offer', 'abandon', 'offer']);
    });

    testWidgets('not another backend, of the old one\'s call', (tester) async {
      final answer = Completer<SignInAnswer>();
      final old = await calling(tester, answer);
      final next = FakeBackend(first: passwordOffer);
      await tester.pumpWidget(flowApp(backend: next));
      await tester.pump();
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      expect(old.abandons, 1);
      expect(next.abandons, 0);
      answer.complete(const SignInDone());
      await tester.pump();
    });

    testWidgets('never with no call out', (tester) async {
      final backend = FakeBackend(
        first: const SignInOffer(
          methods: ['totp'],
          next: true,
          endsIn: Duration(seconds: 10),
        ),
      );
      await pumpFlow(tester, flowApp(backend: backend));
      await tester.pump(const Duration(seconds: 11));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('Start again'));
      await tester.pump();
      await tester.pump();
      await tester.pumpWidget(
        flowApp(backend: FakeBackend(first: passwordOffer)),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      expect(backend.abandons, 0);
    });
  });

  group('the newest flow of a backend is its one', () {
    Future<void> show(
      WidgetTester tester,
      SignInBackend backend,
      List<String> names,
    ) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_flows(backend, names));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('the one before says its sign-in has ended', (tester) async {
      final backend = FakeBackend(first: passwordOffer);
      await show(tester, backend, ['a']);
      await show(tester, backend, ['a', 'b']);
      expect(_in('a', find.text(_ended)), findsOneWidget);
      expect(_in('a', find.text('Start again')), findsOneWidget);
      expect(_in('b', find.text(_ended)), findsNothing);
      expect(backend.events, ['offer', 'offer']);
    });

    testWidgets('it gives up its calls, and nothing of the newer as it goes', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..onOffer = () => Completer<SignInOffer?>().future;
      await show(tester, backend, ['a']);
      await show(tester, backend, ['a', 'b']);
      expect(backend.events, ['offer', 'abandon', 'offer']);
      await show(tester, backend, ['b']);
      expect(backend.events, ['offer', 'abandon', 'offer']);
      await tester.pumpWidget(const SizedBox());
      expect(backend.abandons, 2);
    });

    testWidgets('Start again makes the one before the newest', (tester) async {
      final backend = FakeBackend(first: passwordOffer);
      await show(tester, backend, ['a']);
      await show(tester, backend, ['a', 'b']);
      await tester.tap(_in('a', find.text('Start again')));
      await tester.pump();
      await tester.pump();
      expect(backend.startAgains, 1);
      expect(_in('a', find.text(_ended)), findsNothing);
      expect(_in('b', find.text(_ended)), findsOneWidget);
    });

    testWidgets('a flow that has signed in is left as it is', (tester) async {
      var answer = 0;
      final backend = FakeBackend()
        ..onOffer = () async => answer++ == 0 ? null : passwordOffer;
      await show(tester, backend, ['a']);
      await show(tester, backend, ['a', 'b']);
      expect(_in('a', find.text(_ended)), findsNothing);
    });
  });
}
