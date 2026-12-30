import 'dart:async';

import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final said = <String>[];
  setUp(said.clear);

  Widget app(Widget child) => MaterialApp(
    home: Scaffold(body: Center(child: child)),
  );

  EditableText field(WidgetTester tester) =>
      tester.widget<EditableText>(find.byType(EditableText));

  Finder clear() => find.byIcon(Icons.close);

  testWidgets('a magnifier, the text, and a button that clears it once there '
      'is some', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(app(SearchField(onChanged: said.add)));
    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(clear(), findsNothing);
    await tester.enterText(find.byType(TextField), 'dome');
    await tester.pump();
    expect(said, ['dome']);
    expect(
      tester.getSemantics(clear()),
      isSemantics(
        tooltip: 'Clear the search',
        isButton: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(clear());
    await tester.pump();
    expect(said, ['dome', '']);
    expect(field(tester).controller.text, '');
    expect(field(tester).focusNode.hasFocus, isTrue);
    expect(clear(), findsNothing);
    semantics.dispose();
  });

  testWidgets('its icons are the size the look gives tools, and a button grows '
      'for one too large for it', (tester) async {
    final text = TextEditingController(text: 'dome');
    addTearDown(text.dispose);
    Future<List<double>> drawn(double? size, VisualDensity density) async {
      const tokens = LookTokens(
        bg: Color(0xFFFFFFFF),
        surface: Color(0xFFFFFFFF),
        raised: Color(0xFFFFFFFF),
        border: Color(0xFF808080),
        text: Color(0xFF000000),
        muted: Color(0xFF404040),
        accent: Color(0xFF0000AA),
        onAccent: Color(0xFFFFFFFF),
        success: Color(0xFF006600),
        warning: Color(0xFF885500),
        danger: Color(0xFFAA0000),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            extensions: [
              tokens.copyWith(density: density),
              ShellLook.fromLook(tokens).copyWith(toolIconSize: size),
            ],
          ),
          home: Scaffold(
            body: Column(
              children: [
                SearchField(controller: text),
                const ToolButton(
                  icon: Icons.add,
                  tooltip: 'Add',
                  onPressed: null,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return [
        // The field gives its own icons boxes of 48: the size is what is drawn.
        tester.widget<Icon>(find.byIcon(Icons.search)).size!,
        tester.getSize(find.byIcon(Icons.close)).width,
        // A button on its own, for its side.
        tester.getSize(find.widgetWithIcon(IconButton, Icons.add)).width,
      ];
    }

    expect(await drawn(null, VisualDensity.compact), [16, 16, 28]);
    expect(await drawn(null, VisualDensity.standard), [18, 18, 40]);
    expect(await drawn(24, VisualDensity.compact), [24, 24, 28]);
    expect(await drawn(32, VisualDensity.compact), [32, 32, 36]);
  });

  testWidgets('it has the app\'s controller, hint and submit', (tester) async {
    final text = TextEditingController(text: 'old');
    addTearDown(text.dispose);
    final sent = <String>[];
    await tester.pumpWidget(
      app(
        SearchField(
          controller: text,
          hint: 'Find a run',
          onSubmitted: sent.add,
          autofocus: true,
        ),
      ),
    );
    await tester.pump();
    expect(clear(), findsOneWidget);
    expect(field(tester).focusNode.hasFocus, isTrue);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    expect(sent, ['old']);
    text.clear();
    await tester.pump();
    expect(clear(), findsNothing);
    expect(find.text('Find a run'), findsOneWidget);
  });

  testWidgets('Escape clears first and leaves the page next', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const Text('under')),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          body: EscapeLeaves(child: SearchField(onChanged: said.add)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'dome');
    // A held key clears once and leaves nothing.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(said, ['dome', '']);
    expect(find.byType(SearchField), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(SearchField), findsNothing);
  });

  testWidgets('in a dialog Escape clears it, and closes the dialog next', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showShellDialog<void>(
              context,
              builder: (context) => const ShellDialog(
                title: 'Runs',
                body: SearchField(autofocus: true),
              ),
            ),
            child: const Text('Go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'x');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field(tester).controller.text, '');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ShellDialog), findsNothing);
  });

  testWidgets('Escape ends a word being composed, and clears it next', (
    tester,
  ) async {
    await tester.pumpWidget(app(const Text('under')));
    unawaited(
      showShellDialog<void>(
        tester.element(find.text('under')),
        builder: (context) => ShellDialog(
          title: 'Find',
          body: SearchField(autofocus: true, onChanged: said.add),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'dome',
        selection: TextSelection.collapsed(offset: 4),
        composing: TextRange(start: 0, end: 4),
      ),
    );
    await tester.pump();
    said.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ShellDialog), findsOneWidget);
    expect(field(tester).controller.text, 'dome');
    expect(field(tester).controller.value.composing, TextRange.empty);
    expect(said, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ShellDialog), findsOneWidget);
    expect(field(tester).controller.text, '');
    expect(said, ['']);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ShellDialog), findsNothing);
  });

  testWidgets('a screen reader calls it by its hint, with text in it too', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    for (final hint in ['Find a run', null]) {
      await tester.pumpWidget(app(SearchField(key: UniqueKey(), hint: hint)));
      String called() => tester.getSemantics(find.byType(EditableText)).label;
      final name = hint ?? 'Search';
      expect(called(), name);
      await tester.enterText(find.byType(TextField), 'x');
      await tester.pumpAndSettle();
      expect(called(), name);
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      expect(called(), name);
    }
    semantics.dispose();
  });

  testWidgets('its words are the app\'s', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            ShellWordsScope(words: AppWords('es').shell, child: child!),
        home: const Scaffold(body: SearchField()),
      ),
    );
    expect(find.text('Buscar'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'x');
    await tester.pump();
    expect(
      tester.getSemantics(clear()),
      isSemantics(tooltip: 'Borrar la búsqueda'),
    );
    semantics.dispose();
  });

  testWidgets('a remote passes it by the arrows and types in it after OK, in a '
      'narrow room with text at twice its size from right to left', (
    tester,
  ) async {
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
            width: 220,
            child: Column(
              children: [
                TextButton(
                  autofocus: true,
                  onPressed: () {},
                  child: const Text('Above'),
                ),
                const SearchField(),
                TextButton(
                  onPressed: () => said.add('below'),
                  child: const Text('Below'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(field(tester).focusNode.hasFocus, isTrue);
    // In a browser the page's own field has the focus as soon as the app's has.
    expect(tester.testTextInput.isVisible, kIsWeb);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(said, ['below']);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
  });
}
