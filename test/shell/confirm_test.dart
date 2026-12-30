import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final answers = <bool>[];
  setUp(answers.clear);

  Widget app({
    String? body = 'Its 14 frames go with it.',
    Widget? content,
    String? keep,
    ShellWords? words,
    TransitionBuilder? around,
  }) => MaterialApp(
    builder: (context, child) {
      final made = words == null
          ? child!
          : ShellWordsScope(words: words, child: child!);
      return around?.call(context, made) ?? made;
    },
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: Builder(
          builder: (context) => TextButton(
            autofocus: true,
            onPressed: () async => answers.add(
              await confirmRemoval(
                context,
                title: 'Delete the run?',
                body: body,
                content: content,
                action: 'Delete the run',
                keep: keep,
              ),
            ),
            child: const Text('Go'),
          ),
        ),
      ),
    ),
  );

  /// Asks, and waits until the removing button takes a press.
  Future<void> ask(WidgetTester tester) async {
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('it asks, with the keys on keeping: Enter keeps', (tester) async {
    await tester.pumpWidget(app());
    await ask(tester);
    expect(find.text('Delete the run?'), findsOneWidget);
    expect(find.text('Its 14 frames go with it.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(answers, [false]);
    expect(find.byType(ShellDialog), findsNothing);
  });

  testWidgets('Escape, Back, the ground around it and Keep it keep', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await ask(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await ask(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await ask(tester);
    await tester.tapAt(const Offset(5, 590));
    await tester.pumpAndSettle();
    await ask(tester);
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(answers, [false, false, false, false]);
  });

  testWidgets('the button that removes is named by what it does, in the '
      'colour of danger', (tester) async {
    await tester.pumpWidget(app());
    await ask(tester);
    final remove = find.widgetWithText(FilledButton, 'Delete the run');
    final look = LookTokens.of(tester.element(remove));
    final style = tester.widget<FilledButton>(remove).style!;
    expect(style.backgroundColor!.resolve({}), look.danger);
    expect(style.foregroundColor!.resolve({}), look.bg);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(answers, [true]);
  });

  testWidgets('a question that removes nothing is the same dialog with no '
      'colour of danger, and Cancel', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answers.add(
                await confirmAction(
                  context,
                  title: 'Sign out?',
                  action: 'Sign out',
                ),
              ),
              child: const Text('Go'),
            ),
          ),
        ),
      ),
    );
    await ask(tester);
    final action = find.widgetWithText(FilledButton, 'Sign out');
    final style = tester.widget<FilledButton>(action).style!;
    expect(style.backgroundColor, isNull);
    expect(style.foregroundColor, isNull);
    // The keys are on Cancel.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(answers, [false]);
    await ask(tester);
    expect(find.text('Cancel'), findsOneWidget);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(answers, [false, true]);
  });

  testWidgets('what it says may be a widget, and the word to keep the app\'s', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        body: null,
        content: Column(
          children: [for (var i = 0; i < 60; i++) Text('frame $i')],
        ),
        keep: 'Leave them',
      ),
    );
    await ask(tester);
    expect(find.text('frame 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Leave them'));
    await tester.pumpAndSettle();
    expect(answers, [false]);
  });

  testWidgets('its word to keep is the app\'s', (tester) async {
    await tester.pumpWidget(app(words: AppWords('es').shell));
    await ask(tester);
    expect(find.text('Conservarlo'), findsOneWidget);
  });

  testWidgets('a remote goes to the one that removes and presses it, in a '
      'narrow window with text at twice its size from right to left', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      app(
        around: (context, child) => ShellReachScope(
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
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // OK as it opens keeps.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(answers, [false]);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
    final above =
        tester.getCenter(find.text('Delete the run')).dy <
        tester.getCenter(find.text('Keep it')).dy;
    await tester.sendKeyEvent(
      above ? LogicalKeyboardKey.arrowUp : LogicalKeyboardKey.arrowLeft,
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(answers, [false, true]);
  });
}
