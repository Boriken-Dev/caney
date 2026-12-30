// SignInFlow: its backend is told when the flow stops waiting for a call of it.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_flow_support.dart';
import 'sign_in_support.dart';

/// A backend with one of its own for each flow, whose first question is never answered.
final class _PerFlow extends SignInBackend implements SignInBackendPerFlow {
  final flows = <FakeBackend>[];

  @override
  SignInBackend forFlow() {
    final flow = FakeBackend()
      ..onOffer = () => Completer<SignInOffer?>().future;
    flows.add(flow);
    return flow;
  }

  @override
  Future<SignInOffer?> offer() => throw StateError('a flow calls its own');
}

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

    testWidgets('through the backend of its own flow alone', (tester) async {
      final backend = _PerFlow();
      await pumpFlow(tester, flowApp(backend: backend));
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('moved'),
          child: flowApp(backend: backend),
        ),
      );
      await tester.pump();
      expect(backend.flows.map((flow) => flow.events), [
        ['offer', 'abandon'],
        ['offer'],
      ]);
      await tester.pumpWidget(const SizedBox());
      expect(backend.flows.map((flow) => flow.abandons), [1, 1]);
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
}
