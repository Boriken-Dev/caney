// The wash behind a selected row. caney's own: no library exports it.
import 'package:material_ui/material_ui.dart';

import '../../look.dart';

/// [ground] as it is while a pointer is over it, on that side.
Color underPointer(Color ground, Brightness side) => Color.alphaBlend(
  (side == Brightness.dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000))
      .withValues(alpha: .04),
  ground,
);

/// [look]'s accent at 16 % over its surface.
Color usualWash(LookTokens look) =>
    Color.alphaBlend(look.accent.withValues(alpha: .16), look.surface);

/// WCAG 2: whether [colour] on [ground] is at [minimum].
bool _at(Color colour, Color ground, double minimum) {
  final a = colour.computeLuminance(), b = ground.computeLuminance();
  return ((a > b ? a : b) + .05) / ((a > b ? b : a) + .05) >= minimum;
}

/// [usualWash], thinned until the accent, [onSelected] and `muted` read on it at [minimum], at rest and under a
/// pointer. One of them that does not read on the faintest wash, a twentieth of the usual one, is not asked about: no
/// wash that is still seen would help it.
Color readingWash(LookTokens look, {Color? onSelected, double minimum = 4.5}) {
  final side = ThemeData.estimateBrightnessForColor(look.bg);
  bool reads(Color colour, Color ground) =>
      _at(colour, ground, minimum) &&
      _at(colour, underPointer(ground, side), minimum);
  final usual = usualWash(look);
  // To whole channel values, so that what was measured is what is drawn.
  Color wash(int twentieths) => twentieths == 20
      ? usual
      : Color(Color.lerp(look.surface, usual, twentieths / 20)!.toARGB32());
  final faintest = wash(1);
  final asked = [
    for (final colour in [look.accent, onSelected ?? look.text, look.muted])
      if (reads(colour, faintest)) colour,
  ];
  for (var step = 20; step > 1; step--) {
    final ground = wash(step);
    if (asked.every((colour) => reads(colour, ground))) return ground;
  }
  return faintest;
}
