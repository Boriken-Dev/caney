import 'package:caney/caney.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../shell/frame_support.dart';

const _words = WordPack(
  strings: {
    'en': {'app.title': 'Notes'},
    'es': {'app.title': 'Notas'},
    'ar': {'app.title': 'ملاحظات'},
  },
);

Appearance _appearance({bool fade = true}) {
  final appearance = Appearance(
    looks: [BasicLooks.neutral, BasicLooks.paper],
    words: _words,
    fade: fade,
  );
  addTearDown(appearance.dispose);
  return appearance;
}

Widget _app(
  Appearance appearance,
  Widget home, {
  ShellReach reach = const ShellReach(),
}) => AppearanceBuilder(
  appearance: appearance,
  builder: (context, look) => MaterialApp(
    theme: look.theme,
    darkTheme: look.darkTheme,
    highContrastTheme: look.highContrastTheme,
    highContrastDarkTheme: look.highContrastDarkTheme,
    themeMode: look.themeMode,
    locale: look.locale,
    supportedLocales: look.supportedLocales,
    localizationsDelegates: look.localizationsDelegates,
    builder: (context, child) =>
        ShellReachScope(reach: reach, child: look.builder(context, child)),
    home: home,
  ),
);

/// The words and the look as what is built in the window sees them.
class _Seen extends StatelessWidget {
  const _Seen();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Text(
      '${context.words('app.title')} | ${ShellWords.of(context).more} | '
      '${PlotWords.of(context).missing} | ${MaterialLocalizations.of(context).cancelButtonLabel} | '
      '${Directionality.of(context).name} | ${LookTokens.of(context).radius}',
    ),
  );
}

String _seen(WidgetTester tester, [Finder? within]) => tester
    .widget<Text>(
      find.descendant(
        of: within ?? find.byType(_Seen),
        matching: find.byType(Text),
      ),
    )
    .data!;

void main() {
  testWidgets('gives the app the look, the mode and the language', (
    tester,
  ) async {
    final appearance = _appearance();
    await tester.pumpWidget(_app(appearance, const _Seen()));
    expect(_seen(tester), 'Notes | More | no value | Cancel | ltr | 6.0');
    appearance.choose(look: 'paper', mode: ThemeMode.dark, language: 'es');
    await tester.pumpAndSettle();
    expect(_seen(tester), 'Notas | Más | sin valor | Cancelar | ltr | 12.0');
    final context = tester.element(find.byType(_Seen));
    expect(Theme.of(context).brightness, Brightness.dark);
    appearance.choose(language: 'ar');
    await tester.pumpAndSettle();
    expect(_seen(tester), contains('| rtl |'));
    expect(_seen(tester), startsWith('ملاحظات | More |'));
  });

  testWidgets('has the words and the look in dialogs', (tester) async {
    final appearance = _appearance();
    appearance.choose(language: 'es');
    await tester.pumpWidget(_app(appearance, const _Seen()));
    showDialog<void>(
      context: tester.element(find.byType(_Seen)),
      builder: (_) => const Dialog(child: _Seen()),
    ).ignore();
    await tester.pumpAndSettle();
    expect(_seen(tester, find.byType(Dialog)), startsWith('Notas | Más'));
    appearance.choose(language: 'en', mode: ThemeMode.dark);
    await tester.pumpAndSettle();
    expect(_seen(tester, find.byType(Dialog)), startsWith('Notes | More'));
  });

  testWidgets('follows high contrast and the system mode', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(_app(_appearance(), const _Seen()));
    final context = tester.element(find.byType(_Seen));
    expect(LookTokens.of(context).text, BasicLooks.contrast.dark.tokens.text);
  });

  group('the change of look', () {
    Future<Color> halfway(
      WidgetTester tester,
      Appearance appearance, {
      ShellReach reach = const ShellReach(),
    }) async {
      await tester.pumpWidget(_app(appearance, const _Seen(), reach: reach));
      appearance.choose(mode: ThemeMode.dark);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      return Theme.of(tester.element(find.byType(_Seen)))
          .scaffoldBackgroundColor;
    }

    final dark = BasicLooks.neutral.dark.tokens.bg;

    testWidgets('fades', (tester) async {
      expect(await halfway(tester, _appearance()), isNot(dark));
    });

    testWidgets('is at once with reduced motion', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      expect(await halfway(tester, _appearance()), dark);
    });

    testWidgets('is at once with arrows', (tester) async {
      expect(
        await halfway(
          tester,
          _appearance(),
          reach: const ShellReach(steering: Steering.arrows),
        ),
        dark,
      );
    });

    testWidgets('is at once where the app says so', (tester) async {
      expect(await halfway(tester, _appearance(fade: false)), dark);
    });
  });

  for (final fade in [false, true]) {
    testWidgets('has Japanese on its own baseline (fade: $fade)', (
      tester,
    ) async {
      final appearance = Appearance(
        looks: [BasicLooks.neutral],
        words: const WordPack(
          strings: {
            'ja': {'app.title': 'ノート'},
          },
        ),
        choice: const AppearanceChoice(language: 'ja'),
        fade: fade,
      );
      addTearDown(appearance.dispose);
      await tester.pumpWidget(_app(appearance, const _Seen()));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byType(_Seen)))
            .textTheme
            .bodyMedium!
            .textBaseline,
        TextBaseline.ideographic,
      );
    });
  }

  testWidgets("sets the system's marks for the ground", (tester) async {
    final appearance = _appearance()..choose(mode: ThemeMode.dark);
    await tester.pumpWidget(_app(appearance, const _Seen()));
    expect(
      tester
          .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
            find.ancestor(
              of: find.byType(_Seen),
              matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
            ),
          )
          .map((region) => region.value.statusBarIconBrightness),
      contains(Brightness.light),
    );
  });

  testWidgets("a window of the app's own follows a change while open", (
    tester,
  ) async {
    final appearance = _appearance();
    final windows = FakeWindows();
    addTearDown(windows.dispose);
    windows.open(
      WindowRequest(
        kind: 'own',
        title: 'Own',
        builder: (context) => _app(appearance, const _Seen()),
      ),
    );
    await tester.pumpWidget(
      Directionality(textDirection: TextDirection.ltr, child: windows.draw()),
    );
    expect(_seen(tester), startsWith('Notes | More'));
    appearance.choose(language: 'es', look: 'paper');
    await tester.pumpAndSettle();
    expect(_seen(tester), startsWith('Notas | Más'));
    expect(_seen(tester), endsWith('12.0'));
  });

  testWidgets('a panel out in a window follows a change while open', (
    tester,
  ) async {
    setSize(tester, 1800);
    final appearance = _appearance();
    final windows = FakeWindows();
    addTearDown(windows.dispose);
    final layout = ShellLayout()..setPanelOpen(PanelSlot.right, true);
    addTearDown(layout.dispose);
    final frame = ShellFrame(
      sections: threeSections(),
      layout: layout,
      right: ShellPanel(title: 'Panel', body: (_) => const _Seen()),
    );
    await tester.pumpWidget(
      AppWindowsScope(
        windows: windows,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              SizedBox(width: 1300, child: _app(appearance, frame)),
              Expanded(
                child: MaterialApp(home: Material(child: windows.draw())),
              ),
            ],
          ),
        ),
      ),
    );
    await panelToWindow(tester);
    await tester.pumpAndSettle();
    final window = find.byKey(const ValueKey('window w1'));
    final seen = find.descendant(of: window, matching: find.byType(_Seen));
    expect(_seen(tester, seen), startsWith('Notes | More | no value'));
    appearance.choose(language: 'es', mode: ThemeMode.dark, look: 'paper');
    await tester.pumpAndSettle();
    expect(_seen(tester, seen), startsWith('Notas | Más | sin valor'));
    expect(_seen(tester, seen), endsWith('12.0'));
    expect(Theme.of(tester.element(seen)).brightness, Brightness.dark);
  });
}
