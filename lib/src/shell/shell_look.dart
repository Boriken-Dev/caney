import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../look.dart';

/// The values of the shell's own parts, built from [LookTokens]: the rail and bar grounds, the
/// selected entry, and the sizes the shell is laid out in.
///
/// An app puts one in `ThemeData.extensions`, or leaves it out and [ShellLook.of] derives it from
/// the theme's [LookTokens].
@immutable
final class ShellLook extends ThemeExtension<ShellLook> {
  const ShellLook({
    required this.rail,
    required this.bar,
    required this.selected,
    required this.onSelected,
    this.iconRailWidth = 56,
    this.railWidth = 226,
    this.barHeight = 56,
    this.selectedDecoration,
    this.selectedIcon,
    this.railPadding = const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    this.rowHeight = 44,
    this.rowGap = 4,
  });

  /// The shell's grounds from [look]: the rail and the bar on `surface`, the selected entry a wash
  /// of `accent` on it with `text` over it.
  factory ShellLook.fromLook(LookTokens look) => ShellLook(
    rail: look.surface,
    bar: look.surface,
    selected: Color.alphaBlend(
      look.accent.withValues(alpha: .16),
      look.surface,
    ),
    onSelected: look.text,
  );

  /// The theme's own [ShellLook], else [ShellLook.fromLook] of [LookTokens.of].
  static ShellLook of(BuildContext context) =>
      Theme.of(context).extension<ShellLook>() ??
      ShellLook.fromLook(LookTokens.of(context));

  /// The ground of the rail and its side pane, and of the top bar.
  final Color rail, bar;

  /// The ground of the selected entry, and the colour of its icon and text.
  final Color selected, onSelected;

  /// The rail's width with icons alone, and with labels beside them.
  final double iconRailWidth, railWidth;

  /// The top bar's height.
  final double barHeight;

  /// What the rail draws behind its selected entry in place of the fill [selected]: a border, a
  /// gradient, a glow. The ink and the focus ring follow the corners of a [BoxDecoration], or of a
  /// [ShapeDecoration] with a [RoundedRectangleBorder]. [onSelected] must read over it.
  final Decoration? selectedDecoration;

  /// The colour of the selected entry's icon in the rail; null: [onSelected].
  final Color? selectedIcon;

  /// Around the rail's entries, inside what scrolls. The entries at the foot take the sides alone.
  final EdgeInsetsGeometry railPadding;

  /// The least height of a rail entry (text enlarged by the person makes it taller), and the room
  /// between two.
  final double rowHeight, rowGap;

  @override
  ShellLook copyWith({
    Color? rail,
    Color? bar,
    Color? selected,
    Color? onSelected,
    double? iconRailWidth,
    double? railWidth,
    double? barHeight,
    Decoration? selectedDecoration,
    Color? selectedIcon,
    EdgeInsetsGeometry? railPadding,
    double? rowHeight,
    double? rowGap,
  }) => ShellLook(
    rail: rail ?? this.rail,
    bar: bar ?? this.bar,
    selected: selected ?? this.selected,
    onSelected: onSelected ?? this.onSelected,
    iconRailWidth: iconRailWidth ?? this.iconRailWidth,
    railWidth: railWidth ?? this.railWidth,
    barHeight: barHeight ?? this.barHeight,
    selectedDecoration: selectedDecoration ?? this.selectedDecoration,
    selectedIcon: selectedIcon ?? this.selectedIcon,
    railPadding: railPadding ?? this.railPadding,
    rowHeight: rowHeight ?? this.rowHeight,
    rowGap: rowGap ?? this.rowGap,
  );

  @override
  ShellLook lerp(ShellLook? other, double t) {
    if (other == null) return this;
    return ShellLook(
      rail: Color.lerp(rail, other.rail, t)!,
      bar: Color.lerp(bar, other.bar, t)!,
      selected: Color.lerp(selected, other.selected, t)!,
      onSelected: Color.lerp(onSelected, other.onSelected, t)!,
      iconRailWidth: lerpDouble(iconRailWidth, other.iconRailWidth, t)!,
      railWidth: lerpDouble(railWidth, other.railWidth, t)!,
      barHeight: lerpDouble(barHeight, other.barHeight, t)!,
      selectedDecoration: Decoration.lerp(
        selectedDecoration,
        other.selectedDecoration,
        t,
      ),
      selectedIcon: selectedIcon == null && other.selectedIcon == null
          ? null
          : Color.lerp(
              selectedIcon ?? onSelected,
              other.selectedIcon ?? other.onSelected,
              t,
            ),
      railPadding: EdgeInsetsGeometry.lerp(railPadding, other.railPadding, t)!,
      rowHeight: lerpDouble(rowHeight, other.rowHeight, t)!,
      rowGap: lerpDouble(rowGap, other.rowGap, t)!,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ShellLook &&
      other.rail == rail &&
      other.bar == bar &&
      other.selected == selected &&
      other.onSelected == onSelected &&
      other.iconRailWidth == iconRailWidth &&
      other.railWidth == railWidth &&
      other.barHeight == barHeight &&
      other.selectedDecoration == selectedDecoration &&
      other.selectedIcon == selectedIcon &&
      other.railPadding == railPadding &&
      other.rowHeight == rowHeight &&
      other.rowGap == rowGap;

  @override
  int get hashCode => Object.hash(
    rail,
    bar,
    selected,
    onSelected,
    iconRailWidth,
    railWidth,
    barHeight,
    selectedDecoration,
    selectedIcon,
    railPadding,
    rowHeight,
    rowGap,
  );
}
