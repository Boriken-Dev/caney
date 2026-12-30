import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _failed = 'The sign-out did not go through. You may still be signed in.';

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
}) {
  final flow = SignOutFlow(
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
      find.text('No se cerró la sesión. Puede que sigas dentro.'),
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
