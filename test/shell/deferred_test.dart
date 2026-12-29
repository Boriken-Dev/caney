import 'dart:async';

import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:caney/src/web/reload_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A part whose every load waits to be answered.
final class _Server {
  final asked = <Completer<void>>[];

  Future<void> load() {
    asked.add(Completer());
    return asked.last.future;
  }
}

void main() {
  late _Server server;
  late DeferredPart part;
  final reloaded = <int>[];
  final before = pageReload;

  setUp(() {
    server = _Server();
    part = DeferredPart(server.load);
    reloaded.clear();
    pageReload = null;
  });
  tearDown(() => pageReload = before);

  Widget app(List<Widget> children, {ShellWords? words}) => MaterialApp(
    builder: (context, child) =>
        words == null ? child! : ShellWordsScope(words: words, child: child!),
    home: Scaffold(
      body: Column(
        children: [for (final child in children) Expanded(child: child)],
      ),
    ),
  );

  Widget view([String says = 'the part']) =>
      DeferredView(part: part, builder: (context) => Text(says));

  Future<void> fail(WidgetTester tester) async {
    server.asked.last.completeError(StateError('404'));
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isStateError);
  }

  testWidgets('nothing is drawn for a quarter of a second, then that it loads, '
      'then the part', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(app([view()]));
    await tester.pump(const Duration(milliseconds: 240));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(Text), findsNothing);
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    server.asked.single.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text('the part'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    semantics.dispose();
  });

  testWidgets(
    'a quick load draws nothing but the part, and a part that is here '
    'is there at once',
    (tester) async {
      await tester.pumpWidget(app([view()]));
      server.asked.single.complete();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(find.text('the part'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(part.isReady, isTrue);
      await tester.pumpWidget(app([view(), view('again')]));
      expect(find.text('again'), findsOneWidget);
      expect(server.asked.length, 1);
    },
  );

  testWidgets('one load is shared by all who ask', (tester) async {
    var done = 0;
    unawaited(part.load().then((_) => done++));
    await tester.pumpWidget(app([view('one'), view('two')]));
    unawaited(part.load().then((_) => done++));
    await tester.pump();
    expect(server.asked.length, 1);
    server.asked.single.complete();
    await tester.pump();
    await tester.pump();
    expect((done, find.text('one').evaluate().length), (2, 1));
    expect(find.text('two'), findsOneWidget);
  });

  testWidgets('a load that fails says so, and is asked again by the press of '
      'one for all', (tester) async {
    await tester.pumpWidget(app([view('one'), view('two')]));
    await fail(tester);
    expect(find.text('This part could not be loaded.'), findsNWidgets(2));
    expect(find.text('Load the page again'), findsNothing);
    expect(part.error, isStateError);
    await tester.tap(find.text('Try again').first);
    await tester.pump();
    expect(server.asked.length, 2);
    server.asked.last.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text('one'), findsOneWidget);
    expect(find.text('two'), findsOneWidget);
    expect(part.error, isNull);
  });

  testWidgets('a part that failed is loaded again by a view that comes later', (
    tester,
  ) async {
    await tester.pumpWidget(app([view()]));
    await fail(tester);
    await tester.pumpWidget(app([const SizedBox()]));
    await tester.pumpWidget(app([view()]));
    await tester.pump();
    expect(server.asked.length, 2);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    server.asked.last.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text('the part'), findsOneWidget);
  });

  testWidgets('where the page can be loaded again, that is offered', (
    tester,
  ) async {
    pageReload = () => reloaded.add(1);
    await tester.pumpWidget(app([view()]));
    await fail(tester);
    expect(
      find.text('If the app has been updated, load the page again.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Load the page again'));
    expect(reloaded, [1]);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('another part in its place is loaded', (tester) async {
    await tester.pumpWidget(app([view()]));
    server.asked.single.complete();
    await tester.pump();
    await tester.pump();
    final other = _Server();
    final next = DeferredPart(other.load);
    await tester.pumpWidget(
      app([DeferredView(part: next, builder: (_) => const Text('next'))]),
    );
    await tester.pump();
    expect(other.asked.length, 1);
    other.asked.single.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text('next'), findsOneWidget);
  });

  testWidgets('its words are the app\'s', (tester) async {
    pageReload = () {};
    await tester.pumpWidget(app([view()], words: AppWords('es').shell));
    await fail(tester);
    expect(find.text('No se pudo cargar esta parte.'), findsOneWidget);
    expect(find.text('Volver a cargar la página'), findsOneWidget);
  });

  testWidgets('a remote tries again, in a low and narrow room with text at '
      'twice its size from right to left', (tester) async {
    pageReload = () {};
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => ShellReachScope(
          reach: const ShellReach(steering: Steering.arrows),
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: child!,
            ),
          ),
        ),
        home: Scaffold(
          body: SizedBox(
            width: 240,
            height: 260,
            child: Column(
              children: [
                // Where the keys are before: a button of the app's above the part.
                TextButton(
                  autofocus: true,
                  onPressed: () {},
                  child: const Text('Above'),
                ),
                Expanded(child: view()),
              ],
            ),
          ),
        ),
      ),
    );
    await fail(tester);
    expect(tester.takeException(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump();
    expect(server.asked.length, 2);
    server.asked.last.complete();
    await tester.pumpAndSettle();
  });

  group('a load that does not answer', () {
    final again = find.widgetWithText(TextButton, 'Try again');
    final turning = find.byType(CircularProgressIndicator);

    /// Twenty seconds with no answer.
    Future<void> hang(WidgetTester tester, Widget shown) async {
      await tester.pumpWidget(shown);
      await tester.pump(const Duration(seconds: 19));
      expect(again, findsNothing);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump();
    }

    testWidgets('can be asked for again after twenty seconds, beside the wait, '
        'by all who show it', (tester) async {
      await hang(tester, app([view('one'), view('two')]));
      expect(again, findsNWidgets(2));
      expect(turning, findsNWidgets(2));
      expect(server.asked.length, 1);
      await tester.tap(again.first);
      await settle(tester);
      expect(server.asked.length, 2);
      expect(again, findsNothing);
      expect(turning, findsNWidgets(2));
      server.asked.last.complete();
      await settle(tester);
      expect(find.text('one'), findsOneWidget);
      // The old answer comes late, and is nothing.
      server.asked.first.completeError(StateError('late'));
      await settle(tester);
      expect(tester.takeException(), isStateError);
      expect(find.text('two'), findsOneWidget);
      expect(part.error, isNull);
    });

    testWidgets('counts if it answers before the new one', (tester) async {
      var done = 0;
      unawaited(part.load().then((_) => done++));
      await hang(tester, app([view()]));
      await tester.tap(again);
      await settle(tester);
      server.asked.first.complete();
      await settle(tester);
      expect(find.text('the part'), findsOneWidget);
      expect((part.isReady, done), (true, 1));
      server.asked.last.complete();
      await settle(tester);
    });

    testWidgets('its failure does not end the new one, and it may still answer '
        'after the new one failed', (tester) async {
      await hang(tester, app([view()]));
      await tester.tap(again);
      await settle(tester);
      server.asked.first.completeError(StateError('old'));
      await settle(tester);
      expect(tester.takeException(), isStateError);
      expect(part.error, isNull);
      expect(find.text('This part could not be loaded.'), findsNothing);
      await tester.pump(const Duration(seconds: 21));
      await tester.tap(again);
      await settle(tester);
      server.asked.last.completeError(StateError('new'));
      await settle(tester);
      expect(tester.takeException(), isStateError);
      expect(find.text('This part could not be loaded.'), findsOneWidget);
      server.asked[1].complete();
      await settle(tester);
      expect(find.text('the part'), findsOneWidget);
    });

    testWidgets('a load asked for after twenty seconds is a new one, and both '
        'who asked are answered', (tester) async {
      var done = 0;
      unawaited(part.load().then((_) => done++));
      await tester.pump(const Duration(seconds: 19));
      unawaited(part.load().then((_) => done++));
      await tester.pump();
      expect(server.asked.length, 1);
      await tester.pump(const Duration(seconds: 1));
      unawaited(part.load().then((_) => done++));
      await tester.pump();
      expect(server.asked.length, 2);
      server.asked.last.complete();
      await settle(tester);
      expect(done, 3);
    });

    testWidgets('offers to load the page again too, and in a low room', (
      tester,
    ) async {
      pageReload = () => reloaded.add(1);
      await tester.binding.setSurfaceSize(const Size(240, 120));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await hang(tester, app([view()]));
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Load the page again'));
      await tester.tap(find.text('Load the page again'));
      expect(reloaded, [1]);
      server.asked.single.complete();
      await settle(tester);
    });
  });

  testWidgets('a part let go while it loads still loads', (tester) async {
    Object? failed;
    var done = false;
    part.load().then((_) => done = true, onError: (e) => failed = e).ignore();
    await tester.pump();
    part.dispose();
    server.asked.single.complete();
    await tester.pump();
    await tester.pump();
    expect((done, failed, part.isReady), (true, null, true));
  });
}
