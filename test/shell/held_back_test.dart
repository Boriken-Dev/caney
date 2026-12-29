import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final answers = <bool>[];
  var asked = 0;
  setUp(() {
    answers.clear();
    asked = 0;
  });

  // In a browser a remote's OK presses no plain button, and a test has no pad to press there.
  const keys = [
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.space,
    if (!kIsWeb) LogicalKeyboardKey.select,
    if (!kIsWeb) LogicalKeyboardKey.gameButtonA,
  ];

  Widget app(Future<bool> Function(BuildContext context) ask) => MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: Builder(
          builder: (context) => TextButton(
            autofocus: true,
            onPressed: () async {
              asked++;
              answers.add(await ask(context));
            },
            child: const Text('Go'),
          ),
        ),
      ),
    ),
  );

  Future<bool> remove(BuildContext context) => confirmRemoval(
    context,
    title: 'Delete the run?',
    action: 'Delete the run',
  );

  final delete = find.widgetWithText(FilledButton, 'Delete the run');

  /// Where the removing button comes to be, and the dialog closed again.
  Future<Offset> place(WidgetTester tester) async {
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    final place = tester.getCenter(delete);
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    answers.clear();
    return place;
  }

  /// Gives the removing button the keys, at once.
  Future<void> toRemove(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }

  testWidgets('the second press of a double click removes nothing, and one '
      'after half a second does', (tester) async {
    await tester.pumpWidget(app(remove));
    final there = await place(tester);
    await tester.tap(find.text('Go'));
    // The frame the dialog comes in: the half second counts from here.
    await tester.pump();
    for (final wait in [40, 60, 150, 200]) {
      await tester.pump(Duration(milliseconds: wait));
      await tester.tapAt(there);
    }
    await tester.pump();
    expect(answers, isEmpty);
    expect(delete, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(there);
    await tester.pumpAndSettle();
    expect(answers, [true]);
  });

  testWidgets('no key presses it in that time, and a screen reader cannot', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(app(remove));
    await tester.tap(find.text('Go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await toRemove(tester);
    for (final key in keys) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
    expect(
      tester.getSemantics(delete),
      isSemantics(isButton: true, hasTapAction: false),
    );
    expect(answers, isEmpty);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getSemantics(delete), isSemantics(hasTapAction: true));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(answers, [true]);
    semantics.dispose();
  });

  testWidgets('a key held from before presses nothing, however long', (
    tester,
  ) async {
    await tester.pumpWidget(app(remove));
    for (final key in keys) {
      answers.clear();
      await tester.tap(find.text('Go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await toRemove(tester);
      // Down inside the half second, and held past it.
      await tester.sendKeyDownEvent(key);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.sendKeyRepeatEvent(key);
      await tester.sendKeyRepeatEvent(key);
      await tester.sendKeyUpEvent(key);
      await tester.pump();
      expect(answers, isEmpty, reason: key.debugName);
      // A new press, the half second over.
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(answers, [true], reason: key.debugName);
    }
  });

  testWidgets('keeping is not held back', (tester) async {
    await tester.pumpWidget(app(remove));
    await tester.tap(find.text('Go'));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(answers, [false, false]);
  });

  testWidgets('a held key opens the dialog once, and it stays', (tester) async {
    await tester.pumpWidget(app(remove));
    for (final key in keys) {
      asked = 0;
      answers.clear();
      await tester.sendKeyDownEvent(key);
      await tester.pump(const Duration(milliseconds: 500));
      for (var i = 0; i < 20; i++) {
        await tester.sendKeyRepeatEvent(key);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();
      expect((asked, answers.length), (1, 0), reason: key.debugName);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a held key that closes the dialog does not open it again', (
    tester,
  ) async {
    await tester.pumpWidget(app(remove));
    for (final key in [...keys, LogicalKeyboardKey.escape]) {
      asked = 0;
      answers.clear();
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(key);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.sendKeyRepeatEvent(key);
      }
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();
      expect([asked, ...answers], [1, false], reason: key.debugName);
    }
  });

  testWidgets('a held shortcut of the app asks once', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    var shown = 0;
    await tester.pumpWidget(
      CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.delete): () {
            shown++;
            remove(navigator.currentState!.overlay!.context);
          },
        },
        child: MaterialApp(
          navigatorKey: navigator,
          home: const Scaffold(body: Focus(autofocus: true, child: Text('.'))),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.delete);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.delete);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect((shown, delete.evaluate().length), (1, 1));
  });

  testWidgets('an app\'s own dialog holds a button the same way', (
    tester,
  ) async {
    var sent = 0;
    await tester.pumpWidget(
      app((context) async {
        await showShellDialog<void>(
          context,
          builder: (context) => ShellDialog(
            title: 'Send it?',
            body: const Text('To all.'),
            actions: [
              HeldBack(
                time: const Duration(seconds: 2),
                child: FilledButton(
                  autofocus: true,
                  onPressed: () => sent++,
                  child: const Text('Send'),
                ),
              ),
            ],
          ),
        );
        return true;
      }),
    );
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Send'), warnIfMissed: false);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sent, 0);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Send'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sent, 2);
  });

  testWidgets('a text field in a dialog still has a held key', (tester) async {
    await tester.pumpWidget(
      app((context) async {
        await showShellDialog<void>(
          context,
          builder: (context) => const ShellDialog(
            title: 'Name it',
            body: TextField(autofocus: true),
          ),
        );
        return true;
      }),
    );
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    // Not taken by the dialog: the platform types what nobody took.
    final down = await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    final again = await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    expect((down, again), (false, false));
  });
}
