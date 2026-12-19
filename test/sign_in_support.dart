// Shared by the sign-in tests: the methods, a fake authenticator, a pump, finders and a generated picture.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const passwordMethod = SignInMethod(SignInMethodKind.password, 'Password');
const totpMethod = SignInMethod(SignInMethodKind.totp, 'One-time code');
const recoveryMethod = SignInMethod(
  SignInMethodKind.recoveryCode,
  'Recovery code',
);
const passkeyMethod = SignInMethod(SignInMethodKind.passkey, 'Passkey');
const certificateMethod = SignInMethod(
  SignInMethodKind.certificate,
  'Certificate',
);

const testBrand = SignInBrand(name: 'Canoa');

final class FakePasskeys implements PasskeyAuthenticator {
  FakePasskeys({this.available = true});

  @override
  final bool available;
  final requests = <PasskeyRequest>[];
  Object? failWith;

  @override
  Future<PasskeyAssertion> get(PasskeyRequest request) async {
    requests.add(request);
    final error = failWith;
    if (error != null) throw error;
    return const PasskeyAssertion(
      id: 'id',
      rawId: 'raw',
      authenticatorData: 'auth',
      clientDataJson: 'client',
      signature: 'sig',
    );
  }
}

Future<void> pumpSignIn(
  WidgetTester tester, {
  required List<SignInMethod> methods,
  required SignInCallbacks callbacks,
  SignInStep step = const SignInStep.first(),
  SignInBackground? background,
  PasskeyAuthenticator? passkeys,
  VoidCallback? onSignedIn,
  Size size = const Size(800, 900),
  ThemeMode mode = ThemeMode.light,
  bool disableAnimations = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(brightness: Brightness.light),
      darkTheme: ThemeData(brightness: Brightness.dark),
      themeMode: mode,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(disableAnimations: disableAnimations),
        child: child!,
      ),
      home: SignInScreen(
        methods: methods,
        callbacks: callbacks,
        brand: testBrand,
        step: step,
        background: background,
        passkeys: passkeys,
        onSignedIn: onSignedIn,
      ),
    ),
  );
}

Finder accountField() => find.byKey(const ValueKey('sign-in-account'));
Finder secretField(SignInMethodKind kind) =>
    find.byKey(ValueKey('sign-in-secret-${kind.id}'));
Finder submitButton() => find.byKey(const ValueKey('sign-in-submit'));
Finder tabFor(SignInMethodKind kind) =>
    find.byKey(ValueKey('sign-in-tab-${kind.id}'));

/// A picture of [size] with diagonal bands, as PNG bytes: busy enough that text over it would be hard to read.
Future<Uint8List> bandedPng(
  Size size, {
  Color a = const Color(0xFF1E88E5),
  Color b = const Color(0xFFFDD835),
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(Offset.zero & size, ui.Paint()..color = a);
  final paint = ui.Paint()..color = b;
  for (var x = -size.height; x < size.width; x += 60) {
    canvas.drawPath(
      ui.Path()
        ..moveTo(x, 0)
        ..lineTo(x + 30, 0)
        ..lineTo(x + 30 + size.height, size.height)
        ..lineTo(x + size.height, size.height)
        ..close(),
      paint,
    );
  }
  final image = await recorder.endRecording().toImage(
    size.width.toInt(),
    size.height.toInt(),
  );
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}
