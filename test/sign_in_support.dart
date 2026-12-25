// Shared by the sign-in tests: the methods, a fake authenticator, a pump, finders and a generated picture.
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:caney/caney.dart';
import 'package:caney/src/sign_in/uptime.dart' as clock;
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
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
  SignInBrand brand = testBrand,
  SignInNotice? notice,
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
        brand: brand,
        notice: notice,
        step: step,
        background: background,
        passkeys: passkeys,
        onSignedIn: onSignedIn,
      ),
    ),
  );
}

/// Types [text] into [field] and draws the frame that follows, as a person's typing does: the button follows what is typed.
Future<void> type(WidgetTester tester, Finder field, String text) async {
  await tester.enterText(field, text);
  await tester.pump();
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

/// A drawing in sentinel colours: a field, a disc and a band, with one colour that is not a sentinel.
const sentinelSvg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 160 90">
  <rect width="160" height="90" fill="#a00001"/>
  <circle cx="110" cy="45" r="30" fill="#A00002"/>
  <rect x="0" y="60" width="160" height="12" fill="#a00003"/>
  <rect x="10" y="10" width="20" height="20" fill="#123456"/>
</svg>
''';

/// What the test drawing's sentinels become: the scheme's colours.
final sentinelColours = <String, SignInColour>{
  '#a00001': (scheme) => scheme.primaryContainer,
  '#a00002': (scheme) => scheme.tertiary,
  '#a00003': (scheme) => scheme.secondary,
};

/// An asset bundle of text files.
final class TextBundle extends AssetBundle {
  TextBundle(this.files);

  final Map<String, String> files;

  @override
  Future<ByteData> load(String key) async {
    final text = files[key];
    if (text == null) throw FlutterError('no asset $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(text)));
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final text = files[key];
    if (text == null) throw FlutterError('no asset $key');
    return text;
  }
}

/// The text of the drawing the first [SvgPicture] under the tree was given.
String drawnSvg(WidgetTester tester) {
  final picture = tester.widget<SvgPicture>(find.byType(SvgPicture).first);
  return (picture.bytesLoader as SvgStringLoader).provideSvg(null);
}

/// Lets the drawing load and parse (its parser runs outside the test's fake clock) and settles.
Future<void> settleSvg(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 200)),
  );
  await tester.pumpAndSettle();
}

/// Time that moves only when a test says so: the sign-in's waits count against it, not against the pumps.
Duration movedTime = Duration.zero;

void useMovedTime() {
  movedTime = Duration.zero;
  final real = clock.uptime;
  clock.uptime = () => movedTime;
  addTearDown(() => clock.uptime = real);
}

/// Moves the time by [by] and draws the frame the timers of that long give.
Future<void> passTime(WidgetTester tester, Duration by) async {
  movedTime += by;
  await tester.pump(by);
}
