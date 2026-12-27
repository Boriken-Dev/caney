# Appearance: looks, brand, words and the person's choice

`package:caney/appearance.dart` (also in `caney.dart`), over the `LookTokens`, `ShellLook` and `ShellWords` of
[../shell/AGENTS.md](../shell/AGENTS.md), which an app that uses nothing here goes on using as before. One word for one thing:
a **look** is the theme, the **mode** is system, light or dark, and no value or stored text joins two of look, mode and language.

## Looks

```dart
class AppLook {
  AppLook({required String id, required String label, required LookSide light, required LookSide dark,
      String? description, WordPack? words, bool brandable = true,
      ThemeData Function(ThemeData theme, Brightness brightness, {required bool highContrast})? refine});
  factory AppLook.fromSeed(String id, String label, Color seed);
  LookSide side(Brightness brightness);
  ThemeData theme(Brightness brightness, {bool highContrast = false});   // the same object each time it is asked for
  AppLook branded(AppBrand brand);
  Map<String, Object?> toJson();
}
final class LookSide {
  const LookSide({required LookTokens tokens, ShellLook? shell, List<ThemeExtension> extensions = const [],
      String? fontFamily, List<String>? fontFamilyFallback, LookScenePainter? scene, LookContrast? highContrast});
  ShellLook get shellLook;    // shell, else ShellLook.fromLook(tokens)
  LookSide copyWith({...});
}
final class LookContrast { const LookContrast({LookTokens? tokens, ShellLook? shell, List<ThemeExtension>? extensions, LookScenePainter? scene}); }
typedef LookScenePainter = void Function(Canvas canvas, Size size, String place, LookTokens tokens);
abstract final class BasicLooks { static final AppLook neutral, paper, slate, terminal, contrast; static final List<AppLook> all; }
// package:caney/testing.dart
List<String> checkLook(AppLook look, {double minimum = 4.5});   // one line per thing wrong, empty when nothing is
```

- `id` is what is stored and never changes; `label` may. `description` is a key of the words.
- A look has both sides; it cannot be made with one.
- `theme` gives a whole `ThemeData`: a `ColorScheme` from the tokens and the themes of fields, buttons, segmented buttons, tabs,
  menus, dialogs, sheets, drawers, cards, list tiles, switches, checkboxes, radios, chips, tooltips, progress, sliders, selection,
  scrollbars, app bars, dividers, date and time pickers, snack bars and data tables. A button with the keyboard focus has a ring
  in `focus`. Its extensions: `LookTokens`, `ShellLook`, `TerminalLook`, then the side's own (one of the same type takes caney's
  place).
- **What is off** is drawn faint, `muted` at half strength, as a `ToolButton` that is off: it is not meant to read at 4.5:1. The
  text typed in a field that is off, and a slider or chip that is off, are Flutter's own (`text` at 38%).
- `refine` gets the finished theme, the high contrast ones too: a colour it sets there undoes them. Its extensions carry the look: keep them when adding to them
  (`theme.copyWith(extensions: [...theme.extensions.values, mine])`).
- `fromSeed` draws both sides from a `ColorScheme.fromSeed`, the accent moved until it reads.
- **A font.** `terminal`'s `monospace` is the system's. A browser page has no such face, so its text is not monospace there until
  the app bundles one and names it, in a copy of the look: each side's `fontFamily`, and for a terminal screen a `TerminalLook`
  among the side's extensions ([../terminal/AGENTS.md](../terminal/AGENTS.md)).
- **High contrast** follows the system (`MaterialApp.highContrastTheme`): `BasicLooks.contrast`'s colours at the look's sizes, with
  the look's extensions, words and fonts, and no scene; a side's `highContrast` changes any of that (an app turns its wallpaper off
  there). A brand does not reach it.
- **The basic looks**: `neutral` (plain greys, small corners), `paper` (warm), `slate` (cool), `terminal` (monospace, compact,
  square) and `contrast` (everything at 7:1). Each passes `checkLook` on both sides. An app offers the ones it lists, in its order.
- **`checkLook`**: on each side at `minimum`, and in high contrast on each at 7:1 at least: `checkContrast` with the shell's
  grounds; `accent`, `onSelected` and `muted` on a selected row under the pointer; `focus` at 3:1 on `bg`, `surface`, `raised`,
  `rail`, `bar` and `selected`, and on `accent` unless `bg` is at 3:1 there (a filled button's ring stands off it by a gap); a
  `focus` the look gives that a person could take for the accent, by how far apart they are in lightness and hue; `onScrim` on
  `scrim` over white and over black (4.5:1, in high contrast 7:1); the light side light and the dark one dark; and both sides with
  the same types of extensions. An app's test calls it over its own looks, branded as it ships them.
- **`toJson`**: `{"id", "label", "light": side, "dark": side}`, a side `{"colors": {bg, surface, raised, border, text, muted, accent,
  onAccent, success, warning, danger, focus, scrim, onScrim, plate?}, "shell": {rail, bar, selected, onSelected, selectedIcon?},
  "sizes": {radius, controlRadius, gap, padding, iconRailWidth, namedRailWidth, railWidth, barHeight, rowHeight?, rowGap}}`,
  colours `#RRGGBB` or `#AARRGGBB`. Nothing reads it back.

## Brand

`AppBrand` is [caney_core's](../../../packages/caney_core/AGENTS.md): `name`, `shortName`, `accent`, `accentOnDark`, `mark`, and
`AppBrand.ofBuild(or:)`, so that `--dart-define-from-file=brand.json` renames a build:
`{"BRAND_NAME": "Acme Studio", "BRAND_SHORT_NAME": "Acme", "BRAND_ACCENT": "#9A5B1E", "BRAND_ACCENT_ON_DARK": "#D9A066"}`.

```dart
AppLook branded(AppBrand brand);           // on AppLook
extension BrandWidgets on AppBrand { SignInBrand signIn(); }   // mark: an ImageProvider, or a widget as the wordmark
```

- `branded` takes `accent` for the light side and `accentOnDark` for the dark one, with black or white on it, whichever reads. An
  accent below 4.5:1 on one of the side's grounds, a selected row under the pointer among them, is moved toward black or white, its
  hue kept, until it reads on all of them, `muted` still reads on the wash it makes, and it is not taken for a `focus` of the
  side's own. Where no colour reads on all (a light page with a dark rail) the brand's stays as given, and `checkLook` names the
  ground.
  `terminal` and `contrast` keep their own (`brandable: false`), as does a look with nothing to change (the same object).
- `signIn()` leaves the sign-in screen's accent to the theme, which has the moved one.

## Parts of the app

```dart
class LookScene extends StatelessWidget { const LookScene({required String place, required Widget child}); }
class LookSideOf extends StatelessWidget { const LookSideOf({AppLook? look, Brightness? brightness, required Widget child}); }
SystemUiOverlayStyle systemMarksOver(Color ground);
```

- `LookScene` draws what the side in force has for `place` under `child`: no pointer, no focus, not read out, still, in a layer of
  its own, so what changes above does not draw it again. Nothing where the look has none.
- `LookSideOf` gives what is below the other side of the look, or another look, in the same mode: `LookSideOf(brightness:
  Brightness.dark, child: player)` keeps a player on black in a light look, its dialogs and menus too, and the system's marks.
  `LookSideOf(look: BasicLooks.terminal, child: terminal)` gives one terminal a look of its own.
- A terminal (`terminal.dart`) takes its colours from the look in force: ground, accent as the cursor, the look's text on a dark
  side and black on a light one, and the sixteen colours moved until they read on the ground at 4.5:1, at 7:1 in high contrast and
  in `contrast` (black on a dark ground stays black). A program also lays its default text on these colours: on a light side that
  reads at 4.2:1 or better, in high contrast at about 3:1; on a dark side nothing is promised of it. A change of look or side
  reaches an open session. A side's own `TerminalLook` among its extensions takes their place.
- `systemMarksOver(ground)`: a telephone's clock and battery follow the ground they stand on, not the mode. `AppBar` does it from
  its bar; a page with a ground of its own wraps itself in `AnnotatedRegion(value: systemMarksOver(ground), ...)`.
