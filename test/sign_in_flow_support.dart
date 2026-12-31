// Shared by the SignInFlow tests: a backend that records its calls and a pump.
import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A backend whose answers the test sets; every call is recorded, with no secret in the record.
final class FakeBackend extends SignInBackend {
  FakeBackend({this.first, this._kinds});

  final SignInOffer? first;
  final Set<SignInMethodKind>? _kinds;

  @override
  Set<SignInMethodKind> get kinds => _kinds ?? super.kinds;

  /// Answers `offer()`; the first offer given to the constructor when null.
  Future<SignInOffer?> Function()? onOffer;
  Future<SignInAnswer> Function(String account, String password)? onPassword;
  Future<SignInAnswer> Function(String code, bool recovery)? onCode;
  Future<SignInAnswer> Function()? onCertificate;
  Future<SignInAnswer> Function()? onProxy;
  Future<SignInAnswer> Function()? onNegotiate;
  Future<SignInAnswer> Function(PasskeyAuthenticator)? onPasskey;
  Future<void> Function()? onStartAgain;

  int offers = 0;
  int startAgains = 0;
  int abandons = 0;
  final calls = <String>[];

  /// The offers asked and the calls given up, in the order the flow made them.
  final events = <String>[];

  @override
  void abandon() {
    abandons++;
    events.add('abandon');
  }

  @override
  Future<SignInOffer?> offer() {
    offers++;
    events.add('offer');
    return onOffer?.call() ?? Future.value(first);
  }

  @override
  Future<SignInAnswer> password(String account, String password) {
    calls.add('password:$account');
    return onPassword?.call(account, password) ??
        super.password(account, password);
  }

  @override
  Future<SignInAnswer> code(String code, {required bool recovery}) {
    calls.add(recovery ? 'recovery' : 'code');
    return onCode?.call(code, recovery) ?? super.code(code, recovery: recovery);
  }

  @override
  Future<SignInAnswer> certificate() {
    calls.add('certificate');
    return onCertificate?.call() ?? super.certificate();
  }

  @override
  Future<SignInAnswer> proxy() {
    calls.add('proxy');
    return onProxy?.call() ?? super.proxy();
  }

  @override
  Future<SignInAnswer> negotiate() {
    calls.add('negotiate');
    return onNegotiate?.call() ?? super.negotiate();
  }

  @override
  Future<SignInAnswer> passkey(PasskeyAuthenticator authenticator) {
    calls.add('passkey');
    return onPasskey?.call(authenticator) ?? super.passkey(authenticator);
  }

  @override
  Future<void> startAgain() {
    startAgains++;
    return onStartAgain?.call() ?? super.startAgain();
  }
}

const passwordOffer = SignInOffer(methods: ['password']);
const nextOffer = SignInOffer(methods: ['totp', 'recovery_code'], next: true);

Widget flowApp({
  required SignInBackend backend,
  VoidCallback? onSignedIn,
  SignInStrings strings = const SignInStrings(),
  PasskeyAuthenticator? passkeys,
  String Function(String reason, SignInMethodKind? method)? reasonText,
  Map<SignInMethodKind, String> labels = const {},
  VoidCallback? onSetUp,
  SignInNotice? notice,
  Widget Function(BuildContext, Widget)? frame,
  SignInBackground? background,
  ThemeMode mode = ThemeMode.light,
  SignInBrand brand = const SignInBrand(name: 'Acme'),
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: ThemeData(brightness: Brightness.light),
  darkTheme: ThemeData(brightness: Brightness.dark),
  themeMode: mode,
  home: SignInFlow(
    backend: backend,
    brand: brand,
    onSignedIn: onSignedIn ?? () {},
    strings: strings,
    passkeys: passkeys,
    reasonText: reasonText,
    labels: labels,
    onSetUp: onSetUp,
    notice: notice,
    frame: frame,
    background: background,
  ),
);

/// Pumps a flow on a window of [size] and draws the frames that carry the first offer in.
Future<void> pumpFlow(
  WidgetTester tester,
  Widget app, {
  Size size = const Size(800, 900),
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app);
  if (settle) await tester.pump();
  if (settle) await tester.pump();
}

Finder byFlowKey(String name) => find.byKey(ValueKey(name));

/// The flow's own state, to look at what it holds.
State flowState(WidgetTester tester) => tester.state(find.byType(SignInFlow));
