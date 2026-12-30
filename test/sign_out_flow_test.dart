import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _failed =
    'The sign-out could not be confirmed. You may still be signed in.';

/// A sign-out the test ends: one entry for each time it was asked.
class _Host {
  final asked = <Completer<void>>[];
  final givenUp = <bool>[];

  Future<void> signOut(Future<void> over) {
    final answer = Completer<void>();
    final index = asked.length;
    asked.add(answer);
    givenUp.add(false);
    unawaited(over.then((_) => givenUp[index] = true));
    return answer.future;
  }
}

Widget _app(
  Future<void> Function(Future<void> givenUp) signOut, {
  VoidCallback? onSignedOut,
  SignInStrings strings = const SignInStrings(),
  String Function(String reason, SignInMethodKind? method)? reasonText,
  Duration? timeLimit,
  Widget Function(BuildContext, Widget)? frame,
  Steering? steering,
  Object? session,
}) {
  final flow = SignOutFlow(
    session: session,
    signOut: signOut,
    brand: const SignInBrand(name: 'Acme'),
    onSignedOut: onSignedOut ?? () {},
    strings: strings,
    reasonText: reasonText,
    timeLimit: timeLimit ?? const Duration(seconds: 30),
    frame: frame,
  );
  return MaterialApp(
    builder: steering == null
        ? null
        : (context, child) => ShellReachScope(
            reach: ShellReach(steering: steering),
            child: child!,
          ),
    home: flow,
  );
}

Finder get _retry => find.widgetWithText(FilledButton, 'Try again');

void main() {
  testWidgets('it asks once, and says when it went through, once', (
    tester,
  ) async {
    final host = _Host();
    var out = 0;
    await tester.pumpWidget(_app(host.signOut, onSignedOut: () => out++));
    await tester.pump();
    expect(find.text('Sign out'), findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
    expect(find.text('Signing out'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(_retry, findsNothing);
    expect(host.asked, hasLength(1));
    expect(out, 0);

    host.asked.single.complete();
    await tester.pump();
    expect(out, 1);
    expect(find.text('Signed out.'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pump(const Duration(hours: 1));
    expect(out, 1);
    expect(host.asked, hasLength(1));
    expect(host.givenUp, [false]);
  });

  testWidgets('where it failed it waits for the person', (tester) async {
    final host = _Host();
    var out = 0;
    await tester.pumpWidget(_app(host.signOut, onSignedOut: () => out++));
    host.asked.single.completeError(Exception('no answer'));
    await tester.pump();
    expect(find.text(_failed), findsOneWidget);
    expect(find.textContaining('no answer'), findsNothing);
    await tester.pump(const Duration(hours: 1));
    expect(host.asked, hasLength(1));
    expect(out, 0);

    await tester.tap(_retry);
    await tester.pump();
    expect(find.text('Signing out'), findsOneWidget);
    expect(_retry, findsNothing);
    expect(host.asked, hasLength(2));
    host.asked.last.complete();
    await tester.pump();
    expect(out, 1);
  });

  testWidgets('it asks once the build that made it is done', (tester) async {
    var busy = false;
    var leaving = false;
    late StateSetter above, leave;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, set) {
          above = set;
          return MaterialApp(
            home: StatefulBuilder(
              builder: (context, set) {
                leave = set;
                if (!leaving) return const Scaffold();
                return SignOutFlow(
                  signOut: (_) {
                    above(() => busy = true);
                    return Completer<void>().future;
                  },
                  brand: const SignInBrand(name: 'Acme'),
                  onSignedOut: () {},
                );
              },
            ),
          );
        },
      ),
    );
    leave(() => leaving = true);
    await tester.pump();
    await tester.pump();
    expect(busy, isTrue);
    expect(find.text('Signing out'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a call that throws at once has failed', (tester) async {
    await tester.pumpWidget(_app((_) => throw StateError('closed')));
    await tester.pump();
    expect(find.text(_failed), findsOneWidget);
    expect(_retry, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a call is given up after the limit, and not read after that', (
    tester,
  ) async {
    final host = _Host();
    var out = 0;
    await tester.pumpWidget(_app(host.signOut, onSignedOut: () => out++));
    await tester.pump(const Duration(seconds: 29));
    expect(find.text('Signing out'), findsOneWidget);
    expect(host.givenUp, [false]);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(host.givenUp, [true]);
    expect(find.text(_failed), findsOneWidget);

    // An app's request that ends quietly when it is given up has not signed anybody out.
    host.asked.single.complete();
    await tester.pump();
    expect(out, 0);
    expect(find.text(_failed), findsOneWidget);

    await tester.tap(_retry);
    await tester.pump();
    host.asked.last.complete();
    await tester.pump();
    expect(out, 1);
  });

  testWidgets('a late failure changes nothing of the next call', (
    tester,
  ) async {
    final host = _Host();
    var out = 0;
    await tester.pumpWidget(
      _app(
        host.signOut,
        onSignedOut: () => out++,
        timeLimit: const Duration(seconds: 5),
      ),
    );
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    await tester.tap(_retry);
    await tester.pump();
    host.asked.first.completeError(Exception('cancelled'));
    await tester.pump();
    expect(find.text('Signing out'), findsOneWidget);
    host.asked.last.complete();
    await tester.pump();
    expect(out, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('taken off the screen, it gives its call up and says nothing', (
    tester,
  ) async {
    final host = _Host();
    var out = 0;
    await tester.pumpWidget(_app(host.signOut, onSignedOut: () => out++));
    await tester.pumpWidget(const MaterialApp(home: Text('elsewhere')));
    await tester.pump();
    expect(host.givenUp, [true]);
    host.asked.single.complete();
    await tester.pump();
    expect(out, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Try again pressed twice before a frame asks once', (
    tester,
  ) async {
    final host = _Host();
    await tester.pumpWidget(_app(host.signOut));
    host.asked.single.completeError(Exception('x'));
    await tester.pump();
    await tester.tap(_retry);
    await tester.tap(_retry);
    await tester.pump();
    expect(host.asked, hasLength(2));
    host.asked.last.complete();
    await tester.pump();
    // A call that was lost track of would end the screen's time limit later.
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Signed out.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('another session in the same place is signed out too', (
    tester,
  ) async {
    final host = _Host();
    await tester.pumpWidget(_app(host.signOut, session: ('a', 1)));
    host.asked.single.complete();
    await tester.pump();
    await tester.pumpWidget(_app(host.signOut, session: ('a', 1)));
    expect(host.asked, hasLength(1));
    await tester.pumpWidget(_app(host.signOut, session: ('b', 1)));
    await tester.pump();
    expect(host.asked, hasLength(2));
    expect(find.text('Signing out'), findsOneWidget);
    host.asked.last.completeError(Exception('x'));
    await tester.pump();
    expect(find.text(_failed), findsOneWidget);
    await tester.pumpWidget(_app(host.signOut, session: ('c', 1)));
    await tester.pump();
    expect(host.asked, hasLength(3));
    expect(find.text('Signing out'), findsOneWidget);
  });

  testWidgets('a call tells only the onSignedOut it was begun with', (
    tester,
  ) async {
    final host = _Host();
    final told = <String>[];
    Widget screen(String session, String name) =>
        _app(host.signOut, session: session, onSignedOut: () => told.add(name));
    await tester.pumpWidget(screen('a', 'a'));
    await tester.pumpWidget(screen('b', 'b'));
    await tester.pump();
    expect(host.givenUp, [true, false]);
    host.asked.first.complete();
    await tester.pump();
    expect(told, isEmpty);
    await tester.pumpWidget(screen('b', 'b, built again'));
    host.asked.last.complete();
    await tester.pump();
    expect(told, ['b']);
    // Given up as its time ends nothing more.
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Signed out.'), findsOneWidget);
  });

  testWidgets('pushed as a route, Back waits until it is done', (tester) async {
    final host = _Host();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SignOutFlow(
                  signOut: host.signOut,
                  brand: const SignInBrand(name: 'Acme'),
                  onSignedOut: () {},
                ),
              ),
            ),
            child: const Text('Leave'),
          ),
        ),
      ),
    );
    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    await tester.tap(find.text('Leave'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await back();
    expect(find.byType(SignOutFlow), findsOneWidget);
    expect(host.givenUp, [false]);
    host.asked.single.completeError(Exception('x'));
    await tester.pump();
    await back();
    expect(find.byType(SignOutFlow), findsOneWidget);
    await tester.tap(_retry);
    await tester.pump();
    host.asked.last.complete();
    await tester.pump();
    await back();
    expect(find.byType(SignOutFlow), findsNothing);
  });

  testWidgets('onSignedOut can leave a pushed route with maybePop', (
    tester,
  ) async {
    final host = _Host();
    final routes = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: routes, home: const Text('the app')),
    );
    routes.currentState!.push(
      MaterialPageRoute<void>(
        builder: (context) => SignOutFlow(
          signOut: host.signOut,
          brand: const SignInBrand(name: 'Acme'),
          onSignedOut: () => routes.currentState!.maybePop(),
        ),
      ),
    );
    // Not pumpAndSettle: the busy panel would run out its time limit.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    host.asked.single.complete();
    await tester.pumpAndSettle();
    expect(find.text('the app'), findsOneWidget);
    expect(find.byType(SignOutFlow), findsNothing);
  });

  testWidgets('a hidden app is told of the sign-out without a frame', (
    tester,
  ) async {
    final host = _Host();
    var told = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SignOutFlow(
          signOut: host.signOut,
          brand: const SignInBrand(name: 'Acme'),
          onSignedOut: () => told++,
        ),
      ),
    );
    await tester.pump();
    void show(AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);
    show(AppLifecycleState.inactive);
    show(AppLifecycleState.hidden);
    host.asked.single.complete();
    await tester.pump();
    expect(told, 1);
    show(AppLifecycleState.inactive);
    show(AppLifecycleState.resumed);
  });

  testWidgets('as the first route, Back leaves the app as ever', (
    tester,
  ) async {
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(_app(_Host().signOut));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(calls, contains('SystemNavigator.pop'));
  });

  testWidgets('a control the person moved to keeps the focus as it fails', (
    tester,
  ) async {
    final host = _Host();
    var left = 0;
    await tester.pumpWidget(
      _app(
        host.signOut,
        steering: Steering.arrows,
        frame: (context, panel) => Column(
          children: [
            Material(
              child: TextButton(
                onPressed: () => left++,
                child: const Text('Another server'),
              ),
            ),
            Expanded(child: panel),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    host.asked.single.completeError(Exception('x'));
    await tester.pump();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(left, 1);
    expect(host.asked, hasLength(1));
  });

  testWidgets('a wait that signOut throws gives its reason too', (
    tester,
  ) async {
    String words(String reason, SignInMethodKind? method) =>
        'The server is $reason.';
    await tester.pumpWidget(
      _app(
        (_) async => throw const SignInHeld(30, reason: 'busy'),
        reasonText: words,
      ),
    );
    await tester.pump();
    expect(find.text('$_failed The server is busy.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _app((_) async => throw const SignInHeld(30), reasonText: words),
    );
    await tester.pump();
    expect(find.text(_failed), findsOneWidget);
  });

  testWidgets('built again, it does not ask again', (tester) async {
    final first = _Host();
    final second = _Host();
    await tester.pumpWidget(_app(first.signOut));
    await tester.pumpWidget(_app(second.signOut));
    expect(first.asked, hasLength(1));
    expect(second.asked, isEmpty);
    first.asked.single.completeError(Exception('x'));
    await tester.pump();
    await tester.tap(_retry);
    await tester.pump();
    expect(second.asked, hasLength(1));
  });

  testWidgets('the app may say why, after what the screen says', (
    tester,
  ) async {
    Future<void> refused(Future<void> _) async =>
        throw const SignInDenied('older');
    await tester.pumpWidget(_app(refused));
    await tester.pump();
    expect(find.text(_failed), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _app(
        refused,
        reasonText: (reason, method) {
          expect((reason, method), ('older', null));
          return 'The server is older than this app.';
        },
      ),
    );
    await tester.pump();
    expect(
      find.text('$_failed The server is older than this app.'),
      findsOneWidget,
    );
  });

  testWidgets('its words are caney\'s, in Spanish too', (tester) async {
    final strings = AppWords('es').signInStrings;
    final host = _Host();
    await tester.pumpWidget(_app(host.signOut, strings: strings));
    expect(find.text('Cerrar sesión'), findsOneWidget);
    expect(find.text('Saliendo'), findsOneWidget);
    host.asked.single.completeError(Exception('x'));
    await tester.pump();
    expect(
      find.text(
        'No se pudo confirmar el cierre de sesión. Puede que la sesión siga abierta.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Probar otra vez'));
    await tester.pump();
    host.asked.last.complete();
    await tester.pump();
    expect(find.text('Ya saliste.'), findsOneWidget);
  });

  testWidgets('a screen reader hears the heading and each message', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final host = _Host();
    await tester.pumpWidget(_app(host.signOut));
    expect(
      tester.getSemantics(find.text('Sign out')),
      isSemantics(isHeader: true),
    );
    expect(
      tester.getSemantics(find.text('Signing out')),
      isSemantics(label: 'Signing out', isLiveRegion: true),
    );
    host.asked.single.completeError(Exception('x'));
    await tester.pump();
    await tester.pump();
    expect(
      tester.getSemantics(find.text(_failed)),
      isSemantics(label: _failed, isLiveRegion: true),
    );
    expect(
      tester.getSemantics(_retry),
      isSemantics(isButton: true, isFocused: true, hasTapAction: true),
    );
    semantics.dispose();
  });

  testWidgets('OK on a remote tries again, each time', (tester) async {
    final host = _Host();
    await tester.pumpWidget(_app(host.signOut, steering: Steering.arrows));
    for (var turn = 1; turn <= 3; turn++) {
      host.asked.last.completeError(Exception('x'));
      await tester.pump();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(host.asked, hasLength(turn + 1));
    }
  });

  testWidgets('a remote has Try again where the screen replaced a page', (
    tester,
  ) async {
    final host = _Host();
    var leaving = false;
    late StateSetter leave;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => ShellReachScope(
          reach: const ShellReach(steering: Steering.arrows),
          child: child!,
        ),
        home: StatefulBuilder(
          builder: (context, set) {
            leave = set;
            if (!leaving) {
              return Scaffold(
                body: FilledButton(
                  autofocus: true,
                  onPressed: () => set(() => leaving = true),
                  child: const Text('Leave'),
                ),
              );
            }
            return SignOutFlow(
              signOut: host.signOut,
              brand: const SignInBrand(name: 'Acme'),
              onSignedOut: () {},
            );
          },
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(leaving, isTrue);
    leave(() {});
    host.asked.single.completeError(Exception('x'));
    await tester.pump();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(host.asked, hasLength(2));
  });

  testWidgets('the app\'s frame is around every panel, right to left too', (
    tester,
  ) async {
    final host = _Host();
    await tester.pumpWidget(
      _app(
        host.signOut,
        frame: (context, panel) => Directionality(
          textDirection: TextDirection.rtl,
          child: Column(
            children: [
              const Text('the app\'s way back'),
              Expanded(child: panel),
            ],
          ),
        ),
      ),
    );
    expect(find.text('the app\'s way back'), findsOneWidget);
    host.asked.single.completeError(Exception('x'));
    await tester.pump();
    expect(find.text('the app\'s way back'), findsOneWidget);
    await tester.tap(_retry);
    await tester.pump();
    host.asked.last.complete();
    await tester.pump();
    expect(find.text('the app\'s way back'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
