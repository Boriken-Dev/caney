// Flows over one backend, and replies that come after nobody waits for them.
import 'dart:async';

import 'package:caney/sign_in.dart';
import 'package:caney_access/caney_access.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'host.dart';

Widget _flow(AccessSignIn backend, List<Object?> signedIn) => SignInFlow(
  backend: backend,
  brand: const SignInBrand(name: 'Acme'),
  onSignedIn: () => signedIn.add('in'),
);

void main() {
  group('a flow that replaces another over one backend', () {
    Future<({Host host, Kept kept, GlobalKey<NavigatorState> pages})> start(
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final host = Host();
      final kept = Kept(host);
      final pages = GlobalKey<NavigatorState>();
      return (host: host, kept: kept, pages: pages);
    }

    testWidgets('keeps its own first question when the old one goes', (
      tester,
    ) async {
      final run = await start(tester);
      final offers = [Completer<Object?>(), Completer<Object?>()];
      var asked = 0;
      run.host.on[SignInCall.offer] = () => offers[asked++].future;
      final signedIn = <Object?>[];
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: run.pages,
          home: _flow(run.kept.backend, signedIn),
        ),
      );
      await tester.pump();
      unawaited(
        run.pages.currentState!.pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => _flow(run.kept.backend, signedIn),
          ),
        ),
      );
      // The old flow goes when the transition ends.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      offers[1].complete(more(['password']));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('sign-in-account')), findsOneWidget);
      expect(find.textContaining('has ended'), findsNothing);
      offers[0].complete(done('nobody'));
      await tester.pump();
      expect(run.kept.kept, isEmpty);
    });

    testWidgets('keeps its own password when the old one goes', (tester) async {
      final run = await start(tester);
      run.host.on[SignInCall.offer] = () => more(['password']);
      final replies = [Completer<Object?>(), Completer<Object?>()];
      var tried = 0;
      run.host.on[SignInCall.password] = () => replies[tried++].future;
      final signedIn = <Object?>[];
      Future<void> send(String name) async {
        await tester.enterText(
          find.byKey(const ValueKey('sign-in-account')).last,
          name,
        );
        await tester.enterText(
          find.byKey(const ValueKey('sign-in-secret-password')).last,
          'hunter2',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('sign-in-submit')).last);
        await tester.pump();
      }

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: run.pages,
          home: _flow(run.kept.backend, signedIn),
        ),
      );
      await tester.pump();
      await tester.pump();
      await send('alice');
      unawaited(
        run.pages.currentState!.pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => _flow(run.kept.backend, signedIn),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // The new flow is used while the old one is still there.
      expect(find.byType(SignInFlow, skipOffstage: false), findsNWidgets(2));
      await send('bob');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      replies[1].complete(done('bob'));
      await tester.pump();
      await tester.pump();
      replies[0].complete(done('alice'));
      await tester.pump();
      await tester.pump();
      expect(run.kept.kept, ['bob']);
      expect(signedIn, ['in']);
    });
  });

  group('a late reply changes no token', () {
    final ways = <String, void Function(AccessSignIn)>{
      'abandoned': (b) => b.abandon(),
      'started again': (b) => unawaited(b.startAgain()),
    };

    for (final MapEntry(key: way, value: give) in ways.entries) {
      for (final (late_, what) in [
        (more(['totp'], next: true, token: 'late'), 'more'),
        (done(), 'done'),
        (refused('failed', ended: true), 'end'),
      ]) {
        test('a late $what, $way', () async {
          final host = Host();
          final kept = Kept(host);
          host.on[SignInCall.password] = () =>
              more(['totp'], next: true, token: 'waiting');
          await kept.backend.password('alice', 'hunter2');
          final answer = Completer<Object?>();
          host.on[SignInCall.code] = () => answer.future;
          host.on[SignInCall.startAgain] = () => null;
          final given = kept.backend.code('123456', recovery: false);
          give(kept.backend);
          host.on[SignInCall.password] = () =>
              more(['totp'], next: true, token: 'newer');
          final next = kept.backend.password('bob', 'swordfish');
          await pumpEventQueue();
          expect(host.calls, ['password', 'code']);
          answer.complete(late_);
          await given;
          await next;
          expect(host.calls, ['password', 'code', 'start_again', 'password']);
          expect(host.requests[2].body, {'token': 'waiting'});
          expect(host.last, {'name': 'bob', 'password': 'swordfish'});
          host.on[SignInCall.recoveryCode] = () => refused('failed');
          await kept.backend.code('abcd', recovery: true);
          expect(host.last['token'], 'newer');
        });
      }
    }
  });
}
