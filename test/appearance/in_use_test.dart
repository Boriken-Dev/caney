// What apps that are on the looks ran into: a plate for a picture that is not theirs, component themes of their own, a
// selected row that reads with any accent, a scene turned off for a part, and grounds of high contrast that are seen.
import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:caney/src/sign_in/background.dart' show contrastRatio;
import 'package:caney/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _white = Color(0xFFFFFFFF), _black = Color(0xFF000000);

LookTokens _tokens(AppLook look, Brightness side, {bool high = false}) =>
    look.theme(side, highContrast: high).extension<LookTokens>()!;

/// Neutral with its own tokens changed by [light].
AppLook _changed(LookTokens Function(LookTokens tokens) light) => AppLook(
  id: 'own',
  label: 'Own',
  light: BasicLooks.neutral.light.copyWith(
    tokens: light(BasicLooks.neutral.light.tokens),
  ),
  dark: BasicLooks.neutral.dark,
);

AppLook _own({
  bool componentThemes = true,
  ThemeData Function(
    ThemeData theme,
    Brightness brightness, {
    required bool highContrast,
  })?
  refine,
}) => AppLook(
  id: 'own',
  label: 'Own',
  componentThemes: componentThemes,
  refine: refine,
  light: BasicLooks.paper.light,
  dark: BasicLooks.paper.dark,
);

/// Every component theme caney sets, by its name.
Map<String, Object?> _components(ThemeData theme) => {
  'appBar': theme.appBarTheme,
  'bottomSheet': theme.bottomSheetTheme,
  'card': theme.cardTheme,
  'checkbox': theme.checkboxTheme,
  'chip': theme.chipTheme,
  'dataTable': theme.dataTableTheme,
  'datePicker': theme.datePickerTheme,
  'dialog': theme.dialogTheme,
  'divider': theme.dividerTheme,
  'drawer': theme.drawerTheme,
  'dropdownMenu': theme.dropdownMenuTheme,
  'elevatedButton': theme.elevatedButtonTheme,
  'expansionTile': theme.expansionTileTheme,
  'filledButton': theme.filledButtonTheme,
  'floatingActionButton': theme.floatingActionButtonTheme,
  'iconButton': theme.iconButtonTheme,
  'inputDecoration': theme.inputDecorationTheme,
  'listTile': theme.listTileTheme,
  'menu': theme.menuTheme,
  'menuButton': theme.menuButtonTheme,
  'outlinedButton': theme.outlinedButtonTheme,
  'popupMenu': theme.popupMenuTheme,
  'progressIndicator': theme.progressIndicatorTheme,
  'radio': theme.radioTheme,
  'scrollbar': theme.scrollbarTheme,
  'segmentedButton': theme.segmentedButtonTheme,
  'slider': theme.sliderTheme,
  'snackBar': theme.snackBarTheme,
  'switch': theme.switchTheme,
  'tabBar': theme.tabBarTheme,
  'textButton': theme.textButtonTheme,
  'textSelection': theme.textSelectionTheme,
  'timePicker': theme.timePickerTheme,
  'tooltip': theme.tooltipTheme,
};

/// The grounds of a selected row, at rest and under a pointer, over [under].
List<Color> _row(Color selected, Color under, Brightness side) {
  final row = Color.alphaBlend(selected, under);
  final pointer = side == Brightness.dark ? _white : _black;
  return [row, Color.alphaBlend(pointer.withValues(alpha: .04), row)];
}

void main() {
  group('the plate', () {
    test('of a light side of the basic looks is one a white mark and a black '
        'one read on', () {
      for (final look in BasicLooks.all) {
        final plate = _tokens(look, Brightness.light).plate;
        expect(plate, isNotNull, reason: look.id);
        for (final mark in [_white, _black]) {
          expect(
            contrastRatio(mark, plate!),
            greaterThanOrEqualTo(4.5),
            reason: '${look.id} $mark',
          );
        }
      }
    });

    test('that a mark does not read on is named by checkLook', () {
      for (final (plate, mark) in [(_white, 'white'), (_black, 'black')]) {
        expect(
          checkLook(_changed((tokens) => tokens.copyWith(plate: plate))),
          contains('own light: a $mark mark on the plate: 1.00:1, below 3:1'),
        );
      }
      // One that both read on as graphics do is left alone.
      expect(
        checkLook(
          _changed((tokens) => tokens.copyWith(plate: const Color(0xFF808080))),
        ),
        isEmpty,
      );
    });

    test('is not given in high contrast to a look that has none', () {
      final look = _changed(
        (tokens) => LookTokens(
          bg: tokens.bg,
          surface: tokens.surface,
          raised: tokens.raised,
          border: tokens.border,
          text: tokens.text,
          muted: tokens.muted,
          accent: tokens.accent,
          onAccent: tokens.onAccent,
          success: tokens.success,
          warning: tokens.warning,
          danger: tokens.danger,
          focus: tokens.focus,
        ),
      );
      expect(_tokens(look, Brightness.light, high: true).plate, isNull);
    });
  });

  group('a look with no component themes', () {
    final plain = _components(ThemeData());

    test('has the colours, the text and the extensions, and no component '
        'theme', () {
      final full = _own();
      final bare = _own(componentThemes: false);
      for (final side in Brightness.values) {
        for (final high in const [false, true]) {
          final theme = bare.theme(side, highContrast: high);
          final other = full.theme(side, highContrast: high);
          final found = _components(theme);
          for (final name in plain.keys) {
            expect(found[name], plain[name], reason: '$name $side $high');
          }
          expect(theme.colorScheme, other.colorScheme);
          expect(theme.textTheme, other.textTheme);
          expect(theme.visualDensity, other.visualDensity);
          expect(theme.scaffoldBackgroundColor, other.scaffoldBackgroundColor);
          expect(theme.extension<LookTokens>(), other.extension<LookTokens>());
          expect(theme.extension<ShellLook>(), other.extension<ShellLook>());
          expect(theme.extensions.keys, other.extensions.keys);
        }
      }
    });

    test('has what refine changes, and stays so with a brand and read from '
        'JSON', () {
      final look = _own(
        componentThemes: false,
        refine: (theme, side, {required highContrast}) =>
            theme.copyWith(splashFactory: NoSplash.splashFactory),
      );
      final branded = look.branded(
        const AppBrand(name: 'x', accent: '#004D40'),
      );
      final read = AppLook.fromJson('{}', base: look);
      for (final each in [look, branded, read]) {
        expect(each.componentThemes, isFalse);
        final theme = each.theme(Brightness.light);
        expect(theme.splashFactory, NoSplash.splashFactory);
        expect(theme.dialogTheme, plain['dialog']);
      }
      expect(BasicLooks.neutral.componentThemes, isTrue);
    });

    test('may have caney\'s in high contrast, and one with them may have none '
        'there, as each side says, with a brand and read from JSON too', () {
      /// The component themes that a theme has of its own.
      Set<String> of(ThemeData theme) {
        final found = _components(theme);
        return {
          for (final name in plain.keys)
            if (found[name] != plain[name]) name,
        };
      }

      AppLook look(bool themes, {bool? light, bool? dark}) => AppLook(
        id: 'own',
        label: 'Own',
        componentThemes: themes,
        light: BasicLooks.paper.light.copyWith(
          highContrast: LookContrast(componentThemes: light),
        ),
        dark: BasicLooks.paper.dark.copyWith(
          highContrast: LookContrast(componentThemes: dark),
        ),
      );
      final all = of(_own().theme(Brightness.light, highContrast: true));
      expect(all, containsAll(['dialog', 'filledButton', 'switch']));

      for (final (mine, light, dark) in [
        (look(false, light: true), true, false),
        (look(false, dark: true), false, true),
        (look(true, light: false), false, true),
        (look(false), false, false),
        (look(true), true, true),
      ]) {
        const brand = AppBrand(name: 'x', accent: '#004D40');
        for (final each in [
          mine,
          mine.branded(brand),
          AppLook.fromJson('{"light": {}, "dark": {}}', base: mine),
        ]) {
          for (final (side, themes) in [
            (Brightness.light, light),
            (Brightness.dark, dark),
          ]) {
            expect(
              of(each.theme(side, highContrast: true)),
              themes ? all : isEmpty,
              reason: '${mine.componentThemes} $side $themes',
            );
            // Outside high contrast it is as the look says.
            expect(
              of(each.theme(side)),
              mine.componentThemes ? all : isEmpty,
              reason: '${mine.componentThemes} $side',
            );
          }
        }
      }
      const off = LookContrast(componentThemes: true);
      expect(
        BasicLooks.paper.light
            .copyWith(highContrast: off)
            .copyWith(strict: true)
            .highContrast,
        same(off),
      );
    });
  });

  group('a selected row', () {
    // Five steps of each channel, as an accent.
    final accents = [
      for (var n = 0; n < 125; n++)
        Color.fromARGB(
          255,
          (n ~/ 25) * 255 ~/ 4,
          (n ~/ 5 % 5) * 255 ~/ 4,
          (n % 5) * 255 ~/ 4,
        ),
    ];

    test('of ShellLook.fromLook reads with any accent, under the pointer '
        'too', () {
      final wrong = <String>[];
      for (final look in BasicLooks.all) {
        for (final side in Brightness.values) {
          for (final accent in accents) {
            final tokens = _tokens(look, side).copyWith(accent: accent);
            final shell = ShellLook.fromLook(tokens);
            // A twentieth of the usual wash.
            final faintest = _row(
              accent.withValues(alpha: .16 / 20),
              tokens.surface,
              side,
            );
            for (final (name, colour) in [
              ('accent', tokens.accent),
              ('onSelected', shell.onSelected),
              ('muted', tokens.muted),
            ]) {
              // What does not read on a wash that is hardly there reads on none.
              if (faintest.any((on) => contrastRatio(colour, on) < 4.55)) {
                continue;
              }
              for (final on in _row(shell.selected, tokens.surface, side)) {
                if (contrastRatio(colour, on) < 4.5) {
                  wrong.add('${look.id} ${side.name} $accent: $name');
                }
              }
            }
          }
        }
      }
      expect(wrong, isEmpty);
    });

    test('keeps the usual wash where that reads', () {
      for (final side in Brightness.values) {
        final tokens = _tokens(BasicLooks.neutral, side);
        expect(
          ShellLook.fromLook(tokens).selected,
          Color.alphaBlend(
            tokens.accent.withValues(alpha: .16),
            tokens.surface,
          ),
        );
      }
    });

    test('of a strict side reads at 7:1', () {
      final side = BasicLooks.contrast.dark.copyWith(
        tokens: BasicLooks.contrast.dark.tokens.copyWith(
          accent: const Color(0xFFFFFFFF),
          muted: const Color(0xFFC0C0C0),
        ),
      );
      final tokens = side.tokens;
      for (final on in _row(
        side.shellLook.selected,
        tokens.surface,
        Brightness.dark,
      )) {
        expect(contrastRatio(tokens.muted, on), greaterThanOrEqualTo(7));
      }
    });
  });

  testWidgets('no LookScene draws under one that turns them off, and what is '
      'below keeps its state', (tester) async {
    final look = AppLook(
      id: 'own',
      label: 'Own',
      light: BasicLooks.neutral.light.copyWith(
        scene: (canvas, size, place, tokens) {},
      ),
      dark: BasicLooks.neutral.dark,
    );
    Widget app({required bool enabled, bool inner = true}) => MaterialApp(
      theme: look.theme(Brightness.light),
      home: LookScene(
        place: 'around',
        child: LookScenes(
          enabled: enabled,
          child: LookScenes(
            enabled: inner,
            child: const LookScene(
              place: 'player',
              child: Material(child: TextField()),
            ),
          ),
        ),
      ),
    );
    final scenes = find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint &&
          '${widget.painter.runtimeType}' == '_ScenePainter',
    );
    await tester.pumpWidget(app(enabled: true));
    expect(scenes, findsNWidgets(2));
    await tester.enterText(find.byType(TextField), 'kept');
    // The one around them stays; one below turns on nothing that one above turned off.
    for (final inner in [true, false]) {
      await tester.pumpWidget(app(enabled: false, inner: inner));
      expect(scenes, findsOneWidget);
      expect(find.text('kept'), findsOneWidget);
    }
    await tester.pumpWidget(app(enabled: true, inner: false));
    expect(scenes, findsOneWidget);
    await tester.pumpWidget(app(enabled: true));
    expect(scenes, findsNWidgets(2));
  });

  group('the dark side of contrast', () {
    test('has cards and panels a step off the ground', () {
      final tokens = _tokens(BasicLooks.contrast, Brightness.dark);
      final shell = BasicLooks.contrast.dark.shellLook;
      for (final (name, on) in [
        ('surface', tokens.surface),
        ('rail', shell.rail),
        ('bar', shell.bar),
      ]) {
        expect(
          contrastRatio(on, tokens.bg),
          greaterThanOrEqualTo(1.2),
          reason: name,
        );
      }
      expect(
        contrastRatio(tokens.raised, tokens.surface),
        greaterThanOrEqualTo(1.15),
      );
    });
  });

  test('a wash of the accent up to 15 % leaves muted text readable on every '
      'side of the basic looks, under the pointer too', () {
    double worst(double strength) {
      var least = 21.0;
      for (final look in BasicLooks.all) {
        for (final side in Brightness.values) {
          final tokens = _tokens(look, side);
          final minimum = look == BasicLooks.contrast ? 7 : 4.5;
          for (final under in [tokens.bg, tokens.surface, tokens.raised]) {
            final wash = tokens.accent.withValues(alpha: strength);
            for (final on in _row(wash, under, side)) {
              final ratio = contrastRatio(tokens.muted, on) / minimum;
              if (ratio < least) least = ratio;
            }
          }
        }
      }
      return least;
    }

    expect(worst(.15), greaterThanOrEqualTo(1));
    // The figure on the page is not far from what holds.
    expect(worst(.20), lessThan(1));
  });
}
