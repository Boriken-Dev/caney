import 'dart:ui' show Tristate;

import 'package:caney/caney.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../shell/keys_in_use.dart';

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

void _nothing() {}

void main() {
  setUp(keysInUse);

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

  testWidgets('has no language row where the app gives no words', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('es')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await _pump(tester, _appearance(words: null));
    expect(find.text('Mode'), findsOneWidget);
    expect(find.text('Language'), findsNothing);
    expect(find.text('Idioma'), findsNothing);
  });

  testWidgets('has no row for a language stored where there is no choice', (
    tester,
  ) async {
    final appearance = _appearance(words: null)
      ..choice = const AppearanceChoice(language: 'es');
    await _pump(tester, appearance);
    expect(find.text('Language'), findsNothing);
    expect(find.textContaining('not available'), findsNothing);
    expect(appearance.choice.language, 'es');
    // One the organisation set is said.
    appearance.lockedLanguage = 'es';
    await tester.pumpAndSettle();
    expect(find.text('Spanish is not available'), findsOneWidget);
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

  for (final steering in [Steering.pointer, Steering.arrows]) {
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

  for (final steering in [Steering.pointer, Steering.arrows]) {
    testWidgets('is entered at the chosen tile and the chosen parts '
        '(${steering.name})', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(700, 900);
      addTearDown(tester.view.reset);
      // The last look and the middle mode: neither what a list begins with.
      final appearance = _appearance()
        ..choose(look: 'slate', mode: ThemeMode.light);
      await tester.pumpWidget(
        ShellReachScope(
          reach: ShellReach(steering: steering),
          child: AppearanceBuilder(
            appearance: appearance,
            builder: (context, look) => MaterialApp(
              theme: look.theme,
              builder: look.builder,
              home: Scaffold(
                body: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextButton(onPressed: () {}, child: const Text('Above')),
                    AppearanceSettings(appearance: appearance),
                    // Under the rows' controls, which are at the end.
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () {},
                        child: const Text('Below'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      String at() {
        final words = <String>[];
        void visit(Element element) {
          if (element.widget case Text(:final data?)) words.add(data);
          element.visitChildren(visit);
        }

        (FocusManager.instance.primaryFocus!.context! as Element).visitChildren(
          visit,
        );
        return words.join(' ');
      }

      final keys = steering == Steering.pointer;
      Future<String> go({required bool back}) async {
        if (keys && back) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        }
        await tester.sendKeyEvent(
          keys
              ? LogicalKeyboardKey.tab
              : back
              ? LogicalKeyboardKey.arrowUp
              : LogicalKeyboardKey.arrowDown,
        );
        if (keys && back) {
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        }
        await tester.pumpAndSettle();
        return at();
      }

      Focus.of(tester.element(find.text('Above'))).requestFocus();
      await tester.pump();
      expect(await go(back: false), startsWith('Slate'));
      expect(await go(back: false), 'Light');
      // Tab walks on through the parts after the chosen one.
      if (keys) expect(await go(back: false), 'Dark');
      expect(await go(back: false), 'System');

      Focus.of(tester.element(find.text('Below'))).requestFocus();
      await tester.pump();
      expect(await go(back: true), 'System');
      expect(await go(back: true), 'Light');
      if (keys) expect(await go(back: true), 'System');
      expect(await go(back: true), startsWith('Slate'));
    });
  }

  /// The notes of the three rows, each a text and a button that counts its presses.
  Widget noted(
    Appearance appearance,
    List<String> pressed, {
    ShellReach reach = const ShellReach(),
  }) {
    Widget note(String row) => Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('Note on the $row'),
        TextButton(
          onPressed: () => pressed.add(row),
          child: Text('Reset the $row'),
        ),
      ],
    );
    return AppearanceBuilder(
      appearance: appearance,
      builder: (context, look) => MaterialApp(
        theme: look.theme,
        builder: (context, child) =>
            ShellReachScope(reach: reach, child: look.builder(context, child)),
        home: Scaffold(
          body: SingleChildScrollView(
            child: AppearanceSettings(
              appearance: appearance,
              lookNote: note('look'),
              modeNote: note('mode'),
              languageNote: note('language'),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets("draws the app's notes under each row's name, and reads them "
      'with it', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 1200);
    addTearDown(tester.view.reset);
    final pressed = <String>[];
    await tester.pumpWidget(noted(_appearance(), pressed));
    for (final (row, name, below) in [
      ('look', 'Theme', 'Neutral'),
      ('mode', 'Mode', 'Light'),
      ('language', 'Language', 'Español'),
    ]) {
      final note = find.text('Note on the $row');
      expect(
        tester.getRect(note).top,
        greaterThanOrEqualTo(tester.getRect(find.text(name)).bottom),
        reason: row,
      );
      expect(
        tester.getRect(note).top,
        lessThan(tester.getRect(find.text(below)).top),
        reason: row,
      );
      // One thing to a screen reader, the name and then the note.
      expect(
        tester.getSemantics(note).label,
        startsWith('$name\nNote on the $row'),
        reason: row,
      );
      expect(
        tester.getSemantics(find.text('Reset the $row')),
        isSemantics(isButton: true, hasTapAction: true, isFocusable: true),
        reason: row,
      );
      await tester.tap(find.text('Reset the $row'));
    }
    expect(pressed, ['look', 'mode', 'language']);
    semantics.dispose();
  });

  testWidgets('keeps the button of a note where the row is locked', (
    tester,
  ) async {
    final pressed = <String>[];
    final appearance = _appearance(
      lockedLook: 'paper',
      lockedMode: ThemeMode.dark,
    )..lockedLanguage = 'es';
    await tester.pumpWidget(noted(appearance, pressed));
    for (final row in ['look', 'mode', 'language']) {
      await tester.ensureVisible(find.text('Reset the $row'));
      await tester.tap(find.text('Reset the $row'));
    }
    expect(pressed, ['look', 'mode', 'language']);
    expect(find.text('Lo fija tu organización'), findsNWidgets(3));
  });

  testWidgets('goes down past notes with their button under the text, with '
      'a remote', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    const note = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Set on this computer'),
        Text('An administrator can change it'),
        TextButton(onPressed: _nothing, child: Text('Put back')),
      ],
    );
    const after = SettingsRow(
      title: 'Wallpaper',
      control: TextButton(onPressed: _nothing, child: Text('Change')),
    );
    for (final width in const [900.0, 1200.0]) {
      tester.view.physicalSize = Size(width, 1200);
      final appearance = _appearance();
      await tester.pumpWidget(
        KeyedSubtree(
          key: ValueKey(width),
          child: AppearanceBuilder(
            appearance: appearance,
            builder: (context, look) => MaterialApp(
              theme: look.theme,
              // Below the app's own actions, or the arrows are Flutter's.
              builder: (context, child) => ShellReachScope(
                reach: const ShellReach(steering: Steering.arrows),
                child: look.builder(context, child),
              ),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: AppearanceSettings(
                    appearance: appearance,
                    lookNote: note,
                    modeNote: note,
                    languageNote: note,
                    children: const [after],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      bool reached() =>
          Focus.of(tester.element(find.text('Change'))).hasPrimaryFocus;
      // From the mode's control, at its row's end, where a remote also is.
      Focus.of(tester.element(find.text('Light'))).requestFocus();
      await tester.pumpAndSettle();
      for (var i = 0; i < 20 && !reached(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
      }
      expect(reached(), isTrue, reason: 'at $width');
    }
  });

  for (final steering in [Steering.pointer, Steering.arrows]) {
    testWidgets("reaches a note's button by keys (${steering.name})", (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(700, 1200);
      addTearDown(tester.view.reset);
      final pressed = <String>[];
      final appearance = _appearance();
      await tester.pumpWidget(
        noted(appearance, pressed, reach: ShellReach(steering: steering)),
      );
      final remote = steering == Steering.arrows;
      final ok = remote ? LogicalKeyboardKey.select : LogicalKeyboardKey.enter;
      Future<void> send(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      bool onButton() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<TextButton>() !=
          null;
      Future<void> pressIfButton() async {
        if (onButton()) await send(ok);
      }

      for (var i = 0; i < 30 && pressed.toSet().length < 3; i++) {
        if (!remote) {
          await send(LogicalKeyboardKey.tab);
          await pressIfButton();
          continue;
        }
        await send(LogicalKeyboardKey.arrowDown);
        if (onButton()) {
          await send(ok);
        } else {
          // Beside the row's control, at its start: left from there, and back.
          final control = FocusManager.instance.primaryFocus;
          await send(LogicalKeyboardKey.arrowLeft);
          if (onButton()) {
            await send(ok);
            await send(LogicalKeyboardKey.arrowRight);
            expect(FocusManager.instance.primaryFocus, control);
          }
        }
      }
      expect(pressed.toSet(), {'look', 'mode', 'language'});
    });
  }

  testWidgets('names a chosen look and language that are not there', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final appearance = _appearance(
      words: const WordPack(
        strings: {
          'en': {'look.acme-night.name': 'Acme night'},
          'es': {'look.acme-night.name': 'Acme noche'},
        },
      ),
    );
    appearance.choice = const AppearanceChoice(
      look: 'acme-night',
      language: 'fr',
    );
    await _pump(tester, appearance);
    expect(find.text('Acme night is not available'), findsOneWidget);
    expect(find.text('French is not available'), findsOneWidget);
    // The default in force is what is marked.
    expect(
      tester
          .getSemantics(find.bySemanticsLabel(RegExp('^Neutral')).first)
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    Set<Object?> chosen<T>() => tester
        .widget<SegmentedButton<T>>(find.byType(SegmentedButton<T>))
        .selected;
    expect(chosen<String>(), {''});
    appearance.choose(language: 'es');
    await tester.pumpAndSettle();
    expect(find.text('Acme noche no está disponible'), findsOneWidget);
    expect(find.text('French is not available'), findsNothing);
    appearance.choice = const AppearanceChoice(look: 'other-night');
    await tester.pumpAndSettle();
    // Nothing names it: its id.
    expect(find.text('other-night is not available'), findsOneWidget);
    appearance.choose(look: 'slate');
    await tester.pumpAndSettle();
    expect(find.textContaining('is not available'), findsNothing);
    semantics.dispose();
  });

  testWidgets('says of a missing look where there is one look alone', (
    tester,
  ) async {
    final appearance = _appearance(looks: [BasicLooks.neutral]);
    await _pump(tester, appearance);
    expect(find.text('Theme'), findsNothing);
    appearance.choice = const AppearanceChoice(look: 'gone');
    await tester.pumpAndSettle();
    expect(find.text('gone is not available'), findsOneWidget);
    expect(find.text('Theme'), findsOneWidget);
  });

  testWidgets('says both of what the organisation set and is not there', (
    tester,
  ) async {
    final appearance = _appearance(lockedLook: 'acme')..lockedLanguage = 'fr';
    await _pump(tester, appearance);
    expect(find.text('Set by your organisation'), findsNWidgets(2));
    expect(find.text('acme is not available'), findsOneWidget);
    expect(find.text('French is not available'), findsOneWidget);
  });

  testWidgets("marks the person's look, not one that is only shown", (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final appearance = _appearance()..shownLook = 'slate';
    appearance.choose(look: 'paper');
    await _pump(tester, appearance);
    Tristate chosen(String name) => tester
        .getSemantics(find.bySemanticsLabel(RegExp('^$name')).first)
        .flagsCollection
        .isSelected;
    expect(chosen('Paper'), Tristate.isTrue);
    expect(chosen('Slate'), Tristate.isFalse);
    await tester.tap(find.byType(AppearanceButton));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Theme: Paper')),
      isSemantics(isChecked: true),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Theme: Slate')),
      isSemantics(isChecked: false),
    );
    semantics.dispose();
  });

  testWidgets("marks the app's default mode while none is chosen", (
    tester,
  ) async {
    final appearance = Appearance(
      looks: [BasicLooks.neutral],
      defaultMode: ThemeMode.dark,
    );
    addTearDown(appearance.dispose);
    await _pump(tester, appearance);
    expect(
      tester
          .widget<SegmentedButton<ThemeMode>>(
            find.byType(SegmentedButton<ThemeMode>),
          )
          .selected,
      {ThemeMode.dark},
    );
    // The language row has a 'System' too.
    await tester.tap(
      find.descendant(
        of: find.byType(SegmentedButton<ThemeMode>),
        matching: find.text('System'),
      ),
    );
    await tester.pumpAndSettle();
    expect(appearance.choice.mode, 'system');
  });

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
