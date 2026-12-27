import 'package:caney_core/caney_core.dart';
import 'package:material_ui/material_ui.dart';

import '../look/look_tokens.dart';
import '../shell/shell_look.dart';
import '../sign_in/background.dart' show contrastRatio;
import 'basic_looks.dart';
import 'colors.dart';
import 'in_force.dart';
import 'look_side.dart';
import 'theme.dart';

/// A look: the app's colours, sizes and words, in a light side and a dark one. Which side is drawn is the mode's.
class AppLook {
  AppLook({
    required this.id,
    required this.label,
    required this.light,
    required this.dark,
    this.description,
    this.words,
    this.refine,
    this.brandable = true,
  });

  /// A look made of one colour, on both sides.
  factory AppLook.fromSeed(String id, String label, Color seed) {
    LookSide side(Brightness brightness) {
      final tokens = LookTokens.fromScheme(
        ColorScheme.fromSeed(seedColor: seed, brightness: brightness),
      );
      return _withAccent(LookSide(tokens: tokens), tokens.accent);
    }

    return AppLook(
      id: id,
      label: label,
      light: side(Brightness.light),
      dark: side(Brightness.dark),
    );
  }

  /// What is stored; it never changes.
  final String id;

  /// The name a person reads, unless a word `look.<id>.name` says another.
  final String label;

  /// The key of the words for a line about the look, shown beside its name.
  final String? description;

  final LookSide light, dark;

  /// The words and symbols this look sets in place of the app's: any subset.
  final WordPack? words;

  /// Changes what [theme] made, its high contrast themes too: a colour set there undoes their contrast. Its extensions
  /// are caney's and the side's: keep them.
  final ThemeData Function(
    ThemeData theme,
    Brightness brightness, {
    required bool highContrast,
  })?
  refine;

  /// Whether [branded] changes the accent.
  final bool brandable;

  final _themes = <(Brightness, bool), ThemeData>{};

  LookSide side(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  /// The whole theme of a side; the same one each time it is asked for.
  ThemeData theme(Brightness brightness, {bool highContrast = false}) =>
      _themes[(brightness, highContrast)] ??= _theme(brightness, highContrast);

  ThemeData _theme(Brightness brightness, bool highContrast) {
    final drawn = highContrast ? _inContrast(brightness) : side(brightness);
    var theme = lookTheme(
      drawn,
      brightness,
      // What the contrast look promises of its own sides too.
      strict:
          highContrast ||
          identical(drawn, BasicLooks.contrast.side(brightness)),
    );
    theme =
        refine?.call(theme, brightness, highContrast: highContrast) ?? theme;
    return theme.copyWith(
      extensions: [
        ...theme.extensions.values,
        LookInForce(this, highContrast: highContrast),
        if (drawn.scene case final scene?) LookSceneOf(scene, drawn.tokens),
      ],
    );
  }

  LookSide _inContrast(Brightness brightness) {
    final own = side(brightness);
    final change = own.highContrast;
    final plain = BasicLooks.contrast.side(brightness);
    final tokens =
        change?.tokens ??
        plain.tokens.copyWith(
          radius: own.tokens.radius,
          controlRadius: own.tokens.controlRadius,
          gap: own.tokens.gap,
          padding: own.tokens.padding,
          density: own.tokens.density,
          plate: own.tokens.plate,
        );
    var shell = change?.shell;
    if (shell == null) {
      final colours = change?.tokens == null
          ? plain.shellLook
          : ShellLook.fromLook(tokens);
      final sizes = own.shellLook;
      shell = colours.copyWith(
        iconRailWidth: sizes.iconRailWidth,
        namedRailWidth: sizes.namedRailWidth,
        railWidth: sizes.railWidth,
        barHeight: sizes.barHeight,
        railPadding: sizes.railPadding,
        rowHeight: sizes.rowHeight,
        rowGap: sizes.rowGap,
      );
    }
    return LookSide(
      tokens: tokens,
      shell: shell,
      extensions: change?.extensions ?? own.extensions,
      fontFamily: own.fontFamily,
      fontFamilyFallback: own.fontFamilyFallback,
      scene: change?.scene,
    );
  }

  /// This look with the brand's accent on each side, moved where it would not read; the look itself where there is
  /// nothing to change.
  AppLook branded(AppBrand brand) {
    final onLight = brand.accent, onDark = brand.accentOnDark;
    if (!brandable || (onLight == null && onDark == null)) return this;
    return AppLook(
      id: id,
      label: label,
      description: description,
      words: words,
      refine: refine,
      light: onLight == null ? light : _withAccent(light, Color(onLight)),
      dark: onDark == null ? dark : _withAccent(dark, Color(onDark)),
    );
  }

  /// The look as plain values, in a fixed order, for what draws it without Flutter.
  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'light': _sideJson(light),
    'dark': _sideJson(dark),
  };
}

LookSide _withAccent(LookSide side, Color accent) {
  final tokens = side.tokens;
  final shell = side.shellLook;
  Color wash(Color accent) =>
      ShellLook.fromLook(tokens.copyWith(accent: accent)).selected;
  // A selected ground that was the accent's wash follows the new accent; one of the side's own stays.
  final washed = shell.selected == wash(tokens.accent);
  final brightness = ThemeData.estimateBrightnessForColor(tokens.bg);
  List<Color> grounds(Color accent) {
    final selected = Color.alphaBlend(
      washed ? wash(accent) : shell.selected,
      shell.rail,
    );
    return [
      tokens.bg,
      tokens.surface,
      tokens.raised,
      shell.rail,
      shell.bar,
      selected,
      underPointer(selected, brightness),
    ];
  }

  final focus = hasOwnFocus(tokens) ? tokens.focus : null;
  // The wash of a bright accent can take the quiet text's contrast on a selected row away.
  bool quiet(Color accent) =>
      contrastRatio(tokens.muted, grounds(accent).last) >= 4.5;
  bool apart(Color accent) => focus == null || !lookAlike(accent, focus);
  // Where no colour reads on all of them, the brand's stays and `checkLook` names the ground.
  final moved =
      readable(accent, grounds, also: (of) => quiet(of) && apart(of)) ??
      readable(accent, grounds, also: quiet) ??
      readable(accent, grounds) ??
      accent;
  return side.copyWith(
    tokens: tokens.copyWith(accent: moved, onAccent: readingOn(moved)),
    shell: side.shell != null && washed
        ? side.shell!.copyWith(selected: wash(moved))
        : side.shell,
  );
}

String _hex(Color colour) {
  final argb = colour.toARGB32().toRadixString(16).padLeft(8, '0');
  return '#${(argb.startsWith('ff') ? argb.substring(2) : argb).toUpperCase()}';
}

Map<String, Object?> _sideJson(LookSide side) {
  final tokens = side.tokens;
  final shell = side.shellLook;
  return {
    'colors': {
      'bg': _hex(tokens.bg),
      'surface': _hex(tokens.surface),
      'raised': _hex(tokens.raised),
      'border': _hex(tokens.border),
      'text': _hex(tokens.text),
      'muted': _hex(tokens.muted),
      'accent': _hex(tokens.accent),
      'onAccent': _hex(tokens.onAccent),
      'success': _hex(tokens.success),
      'warning': _hex(tokens.warning),
      'danger': _hex(tokens.danger),
      'focus': _hex(tokens.focus),
      'scrim': _hex(tokens.scrim),
      'onScrim': _hex(tokens.onScrim),
      if (tokens.plate case final plate?) 'plate': _hex(plate),
    },
    'shell': {
      'rail': _hex(shell.rail),
      'bar': _hex(shell.bar),
      'selected': _hex(shell.selected),
      'onSelected': _hex(shell.onSelected),
      if (shell.selectedIcon case final icon?) 'selectedIcon': _hex(icon),
    },
    'sizes': {
      'radius': tokens.radius,
      'controlRadius': tokens.controlRadius,
      'gap': tokens.gap,
      'padding': tokens.padding,
      'iconRailWidth': shell.iconRailWidth,
      'namedRailWidth': shell.namedRailWidth,
      'railWidth': shell.railWidth,
      'barHeight': shell.barHeight,
      'rowHeight': ?shell.rowHeight,
      'rowGap': shell.rowGap,
    },
  };
}
