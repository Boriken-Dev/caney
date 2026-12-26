// Golden scenes of the sign-in screen. Text is drawn in the test font (Ahem), so the pictures show layout, colour and contrast, not letterforms.
//
// On Windows, where the pictures were drawn: Linux and macOS round the edges of the test font's letters otherwise.
@TestOn('windows')
library;

import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_support.dart';

SignInCallbacks _all() => SignInCallbacks(
  password: (_, _) => const SignedIn(),
  totp: (_, _) => const SignedIn(),
  recoveryCode: (_, _) => const SignedIn(),
  certificate: (_) => const SignedIn(),
  passkey: (_, _) => const SignedIn(),
  startAgain: () {},
);

Future<void> _scene(
  WidgetTester tester,
  String name, {
  List<SignInMethod> methods = const [passwordMethod, totpMethod],
  ThemeMode mode = ThemeMode.light,
  Size size = const Size(800, 700),
  SignInBackground? background,
  SignInStep step = const SignInStep.first(),
  SignInBrand brand = testBrand,
  SignInNotice? notice,
}) async {
  await pumpSignIn(
    tester,
    methods: methods,
    callbacks: _all(),
    mode: mode,
    size: size,
    background: background,
    step: step,
    brand: brand,
    notice: notice,
    passkeys: FakePasskeys(),
  );
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await tester.pumpAndSettle();
  await expectLater(
    find.byType(SignInScreen),
    matchesGoldenFile('goldens/$name.png'),
  );
}

void main() {
  const gradient = SignInGradient(
    light: [Color(0xFFDDE8F5), Color(0xFFB8CCE4)],
    dark: [Color(0xFF16202C), Color(0xFF0A0F16)],
  );

  testWidgets('light', (tester) => _scene(tester, 'light'));

  testWidgets('dark', (tester) => _scene(tester, 'dark', mode: ThemeMode.dark));

  for (final mode in ThemeMode.values.where((m) => m != ThemeMode.system)) {
    testWidgets('a background picture, ${mode.name}', (tester) async {
      final png = (await tester.runAsync(
        () => bandedPng(const Size(640, 480)),
      ))!;
      await _scene(
        tester,
        'background_${mode.name}',
        mode: mode,
        background: SignInBackground(
          image: MemoryImage(png),
          gradient: gradient,
        ),
      );
    });
  }

  for (final mode in ThemeMode.values.where((m) => m != ThemeMode.system)) {
    testWidgets(
      'a vector background, ${mode.name}',
      (tester) => _scene(
        tester,
        'svg_${mode.name}',
        mode: mode,
        background: SignInBackground.svgString(
          sentinelSvg,
          colours: sentinelColours,
          gradient: gradient,
        ),
      ),
    );
  }

  testWidgets(
    'a gradient alone',
    (tester) => _scene(
      tester,
      'gradient',
      background: const SignInBackground.gradient(gradient),
    ),
  );

  testWidgets(
    'narrow',
    (tester) => _scene(tester, 'narrow', size: const Size(360, 700)),
  );

  testWidgets(
    'five methods',
    (tester) => _scene(
      tester,
      'five_methods',
      methods: const [
        passwordMethod,
        totpMethod,
        recoveryMethod,
        passkeyMethod,
        certificateMethod,
      ],
    ),
  );

  testWidgets(
    'the next step',
    (tester) => _scene(
      tester,
      'next_step',
      methods: const [totpMethod, recoveryMethod],
      step: const SignInStep.next(account: 'alice'),
    ),
  );

  testWidgets(
    'a wordmark under the mark',
    (tester) => _scene(
      tester,
      'wordmark',
      brand: const SignInBrand(
        name: 'Canoa',
        accent: Color(0xFF1E6FD9),
        wordmark: SizedBox(
          width: 140,
          height: 28,
          child: ColoredBox(color: Color(0xFF1E6FD9)),
        ),
      ),
    ),
  );

  testWidgets(
    'a refusal notice above the button',
    (tester) => _scene(
      tester,
      'refusal',
      notice: const SignInNotice(
        message: 'This account is locked. Ask an administrator.',
      ),
    ),
  );

  testWidgets(
    'a notice with an action',
    (tester) => _scene(
      tester,
      'notice_action',
      notice: SignInNotice(
        message: 'This account needs a one-time code first.',
        action: SignInNoticeAction(label: 'Set up a code', onPressed: () {}),
      ),
    ),
  );

  testWidgets(
    'the next step with start again',
    (tester) => _scene(
      tester,
      'next_step_start_again',
      methods: const [totpMethod, recoveryMethod],
      step: const SignInStep.next(account: 'alice'),
      notice: const SignInNotice(message: 'The code was not accepted.'),
    ),
  );

  for (final mode in ThemeMode.values.where((m) => m != ThemeMode.system)) {
    testWidgets(
      'a background label, ${mode.name}',
      (tester) => _scene(
        tester,
        'label_${mode.name}',
        mode: mode,
        size: const Size(900, 700),
        background: const SignInBackground(
          gradient: gradient,
          label: Text('Dawn over the bay, A. Artist'),
        ),
      ),
    );
  }
}
