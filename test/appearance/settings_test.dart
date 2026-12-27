import 'dart:ui' show Tristate;

import 'package:caney/caney.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _words = WordPack(
  strings: {
    'en': {'look.paper.note': 'Warm, like a notebook'},
    'es': {'look.paper.note': 'Cálido, como una libreta'},
  },
);

final _paper = AppLook(
  id: 'paper',
  label: 'Paper',
  description: 'look.paper.note',
  light: BasicLooks.paper.light,
  dark: BasicLooks.paper.dark,
);

Appearance _appearance({
  List<AppLook>? looks,
  WordPack? words = _words,
  String? lockedLook,
  ThemeMode? lockedMode,
}) {
  final appearance = Appearance(
    looks: looks ?? [BasicLooks.neutral, _paper, BasicLooks.slate],
    words: words,
    lockedLook: lockedLook,
    lockedMode: lockedMode,
  );
  addTearDown(appearance.dispose);
  return appearance;
}

Future<void> _pump(
  WidgetTester tester,
  Appearance appearance, {
  double width = 700,
  List<Widget> children = const [],
  ShellReach reach = const ShellReach(),
}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    AppearanceBuilder(
      appearance: appearance,
      builder: (context, look) => MaterialApp(
        theme: look.theme,
        darkTheme: look.darkTheme,
        themeMode: look.themeMode,
        locale: look.locale,
        supportedLocales: look.supportedLocales,
        localizationsDelegates: look.localizationsDelegates,
        builder: (context, child) =>
            ShellReachScope(reach: reach, child: look.builder(context, child)),
        home: Scaffold(
          appBar: AppBar(actions: [AppearanceButton(appearance: appearance)]),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: AppearanceSettings(
              appearance: appearance,
              children: children,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('has a row for the look, the mode and the language', (
    tester,
  ) async {
    final appearance = _appearance();
    await _pump(tester, appearance);
    for (final text in [
      'Appearance',
      'Theme',
      'Neutral',
      'Paper',
      'Slate',
      'Warm, like a notebook',
      'Mode',
      'System',
      'Light',
      'Dark',
      'Language',
      'English',
      'Español',
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
  });

  testWidgets('shows a choice at once', (tester) async {
    final appearance = _appearance();
    await _pump(tester, appearance);
    await tester.tap(find.text('Paper'));
    await tester.pumpAndSettle();
    expect(appearance.choice.look, 'paper');
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(appearance.choice.mode, 'dark');
    expect(
      Theme.of(tester.element(find.text('Mode'))).brightness,
      Brightness.dark,
    );
    await tester.tap(find.text('Español'));
    await tester.pumpAndSettle();
    expect(appearance.choice.language, 'es');
    expect(find.text('Apariencia'), findsOneWidget);
    expect(find.text('Cálido, como una libreta'), findsOneWidget);
    expect(find.text('Oscuro'), findsOneWidget);
  });

  testWidgets('has no row for what there is one of', (tester) async {
    await _pump(
      tester,
      _appearance(
        looks: [BasicLooks.neutral],
        words: const WordPack(
          strings: {
            'en': {'a': 'A'},
          },
        ),
      ),
    );
    expect(find.text('Theme'), findsNothing);
    expect(find.text('Language'), findsNothing);
    expect(find.text('Mode'), findsOneWidget);
  });

  testWidgets('takes the rows of the app after its own', (tester) async {
    await _pump(
      tester,
      _appearance(),
      children: const [SettingsRow(title: 'Wallpaper')],
    );
    expect(
      tester.getTopLeft(find.text('Wallpaper')).dy,
      greaterThan(tester.getTopLeft(find.text('Language')).dy),
    );
    expect(find.byType(SettingsGroup), findsOneWidget);
  });

  testWidgets('has the looks in a menu where it is narrow', (tester) async {
    final appearance = _appearance();
    await _pump(tester, appearance, width: 340);
    expect(find.text('Neutral'), findsOneWidget);
    expect(find.text('Slate'), findsNothing);
    await tester.tap(find.text('Neutral'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Slate'));
    await tester.pumpAndSettle();
    expect(appearance.choice.look, 'slate');
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows what the organisation set, and changes none of it', (
    tester,
  ) async {
    final appearance = _appearance(
      lockedLook: 'paper',
      lockedMode: ThemeMode.dark,
    );
    await _pump(tester, appearance);
    expect(find.text('Set by your organisation'), findsNWidgets(2));
    await tester.tap(find.text('Slate'), warnIfMissed: false);
    await tester.tap(find.text('Light'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(appearance.choice.toMap().values.join(), isEmpty);
  });

  testWidgets('is read out: which look is chosen', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, _appearance());
    Tristate chosen(String name) => tester
        .getSemantics(find.bySemanticsLabel(RegExp('^$name')).first)
        .flagsCollection
        .isSelected;
    expect(chosen('Neutral'), Tristate.isTrue);
    expect(chosen('Paper'), Tristate.isFalse);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    semantics.dispose();
  });

  testWidgets('is read out: a look that cannot be changed is off', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    for (final (locked, enabled) in [
      (null, Tristate.isTrue),
      ('paper', Tristate.isFalse),
    ]) {
      await _pump(tester, _appearance(lockedLook: locked));
      expect(
        tester
            .getSemantics(find.bySemanticsLabel(RegExp('^Slate')).first)
            .flagsCollection
            .isEnabled,
        enabled,
        reason: '$locked',
      );
      await tester.pumpWidget(const SizedBox());
    }
    semantics.dispose();
  });

  for (final steering in Steering.values) {
    testWidgets('is used by keys alone (${steering.name})', (tester) async {
      final appearance = _appearance();
      await _pump(tester, appearance, reach: ShellReach(steering: steering));
      final ok = steering == Steering.arrows
          ? LogicalKeyboardKey.select
          : LogicalKeyboardKey.enter;
      // Whether the focus is on a control that shows [name].
      bool on(String name) {
        final node = FocusManager.instance.primaryFocus;
        final focus = node?.context;
        if (node is FocusScopeNode || focus == null) return false;
        var found = false;
        void visit(Element element) {
          final widget = element.widget;
          if (widget is Text && widget.data == name) found = true;
          element.visitChildren(visit);
        }

        (focus as Element).visitChildren(visit);
        return found;
      }

      LogicalKeyboardKey next() => switch (steering) {
        Steering.pointer => LogicalKeyboardKey.tab,
        _ when on('Neutral') => LogicalKeyboardKey.arrowRight,
        _ when on('Slate') || on('Dark') || on('Light') =>
          LogicalKeyboardKey.arrowLeft,
        _ when on('System') => LogicalKeyboardKey.arrowUp,
        _ => LogicalKeyboardKey.arrowDown,
      };

      for (var i = 0; i < 12 && !on('Paper'); i++) {
        await tester.sendKeyEvent(next());
        await tester.pumpAndSettle();
      }
      expect(on('Paper'), isTrue);
      await tester.sendKeyEvent(ok);
      await tester.pumpAndSettle();
      expect(appearance.choice.look, 'paper');
    });
  }

  testWidgets('is a menu behind one button too', (tester) async {
    final appearance = _appearance();
    await _pump(tester, appearance);
    final button = find.byType(AppearanceButton);
    expect(find.byTooltip('Appearance'), findsOneWidget);
    Future<void> choose(String entry) async {
      await tester.tap(button);
      await tester.pumpAndSettle();
      // A menu's entry says what kind it is, which tells it from the page's own words.
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is Text && w.data == entry && w.semanticsLabel != null,
        ),
      );
      await tester.pumpAndSettle();
    }

    await choose('Slate');
    await choose('Dark');
    await choose('Español');
    expect(appearance.choice.toMap(), {
      'look': 'slate',
      'mode': 'dark',
      'language': 'es',
    });
    await choose('Idioma del sistema');
    expect(appearance.choice.language, '');
  });
}
