// Golden scenes of the panels of the two flows. Text is drawn in the test font (Ahem), so the pictures show layout and colour.
//
// On Windows, where the pictures were drawn: Linux and macOS round the edges of the test font's letters otherwise.
@TestOn('windows')
library;

import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_flow_support.dart';

Future<void> _scene(
  WidgetTester tester,
  String name,
  ThemeMode mode,
  FakeBackend backend, {
  VoidCallback? onSetUp,
}) async {
  await pumpFlow(
    tester,
    flowApp(backend: backend, mode: mode, onSetUp: onSetUp),
    size: const Size(800, 700),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await expectLater(
    find.byType(SignInFlow),
    matchesGoldenFile('goldens/flow_${name}_${mode.name}.png'),
  );
}

/// The sign-out's screen, while it asks or once [refuse] failed the call.
Future<void> _leaving(
  WidgetTester tester,
  String name,
  ThemeMode mode, {
  bool refuse = false,
}) async {
  tester.view.physicalSize = const Size(800, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final answer = Completer<void>();
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(brightness: Brightness.light),
      darkTheme: ThemeData(brightness: Brightness.dark),
      themeMode: mode,
      home: SignOutFlow(
        signOut: (_) => answer.future,
        brand: const SignInBrand(name: 'Acme'),
        onSignedOut: () {},
      ),
    ),
  );
  if (refuse) answer.completeError(Exception('down'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await expectLater(
    find.byType(SignOutFlow),
    matchesGoldenFile('goldens/flow_${name}_${mode.name}.png'),
  );
}

void main() {
  for (final mode in ThemeMode.values.where((m) => m != ThemeMode.system)) {
    testWidgets('loading, ${mode.name}', (tester) {
      final backend = FakeBackend()
        ..onOffer = () => Completer<SignInOffer?>().future;
      return _scene(tester, 'loading', mode, backend);
    });

    testWidgets('cannot reach the server, ${mode.name}', (tester) {
      final backend = FakeBackend()
        ..onOffer = () async => throw Exception('down');
      return _scene(tester, 'unreachable', mode, backend);
    });

    testWidgets('nothing set up, ${mode.name}', (tester) {
      final backend = FakeBackend(first: const SignInOffer(methods: []));
      return _scene(tester, 'nothing_set_up', mode, backend);
    });

    testWidgets('not usable by this app, ${mode.name}', (tester) {
      final backend = FakeBackend(
        first: const SignInOffer(methods: ['frobnicate']),
      );
      return _scene(tester, 'not_usable', mode, backend);
    });

    testWidgets('a step that needs a code set up, ${mode.name}', (tester) {
      final backend = FakeBackend(
        first: const SignInOffer(
          methods: ['totp'],
          next: true,
          setup: SignInSetup.allowed,
        ),
      );
      return _scene(tester, 'setup', mode, backend, onSetUp: () {});
    });

    testWidgets('signing out, ${mode.name}', (tester) {
      return _leaving(tester, 'signing_out', mode);
    });

    testWidgets('a sign-out that did not go through, ${mode.name}', (tester) {
      return _leaving(tester, 'sign_out_failed', mode, refuse: true);
    });
  }
}
