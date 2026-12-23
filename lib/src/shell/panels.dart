import 'package:material_ui/material_ui.dart';

import '../../look.dart';
import 'frame.dart';
import 'layout.dart';
import 'shell_words.dart';

/// Which part of the frame takes the whole work area, the rest kept as it was; never remembered.
enum PanelFocus {
  /// Every part where the layout puts it.
  none,

  /// The section's main view alone.
  main,

  /// The right panel alone.
  right,

  /// The bottom panel alone.
  bottom,
}

/// A panel of a [ShellFrame], at the right or the bottom: its title, its body and its sizes.
///
/// The frame places it as [ShellLayout.panelPlacement] says, or by the window's width: beside the
/// main view from `ShellBreakpoints.wide`, a sheet over it from `compact`, full screen below. The
/// body keeps its state between those; in a window of its own it is built again.
@immutable
class ShellPanel {
  const ShellPanel({
    required this.title,
    required this.body,
    this.size = 360,
    this.minSize = 200,
    this.maxSize = double.infinity,
    this.atStart = false,
    this.windowTitle,
    this.windowSize = const Size(480, 640),
  });

  /// The heading over the body, and what a screen reader calls the panel.
  final String title;

  /// What the panel shows.
  final WidgetBuilder body;

  /// The width of a right panel, or the height of a bottom one, before the person changes it; and
  /// the least and most it may be.
  final double size, minSize, maxSize;

  /// Whether a right panel lies at the start side instead, between the rail and the section, taking
  /// room from it as it does at the end; a bottom panel ignores it. Its body keeps its state when
  /// this changes.
  final bool atStart;

  /// The title of the window the panel goes out to; [title] when null.
  final String? windowTitle;

  /// The size of that window.
  final Size windowSize;
}

/// The buttons that place, focus and close the panel in [slot]: out to a window (where the app
/// has windows), a menu of placements, fill the work area or give it back (beside the main view),
/// and close. The frame draws them in each panel's header; an app may draw them elsewhere in the
/// frame too.
class LayoutControls extends StatelessWidget {
  const LayoutControls({super.key, required this.slot});

  final PanelSlot slot;

  @override
  Widget build(BuildContext context) {
    final frame = ShellFrame.of(context);
    final words = ShellWords.of(context);
    final tokens = LookTokens.of(context);
    final placement = frame.placement(slot);
    final pinned = frame.pinned(slot);
    final mine = slot == PanelSlot.right ? PanelFocus.right : PanelFocus.bottom;
    final focused = frame.focus == mine;
    Widget button(String tip, IconData icon, VoidCallback onPressed) =>
        IconButton(
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          color: tokens.muted,
          icon: Icon(icon, size: 18),
          onPressed: onPressed,
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (frame.canOpenWindows && placement != PanelPlacement.window)
          // A browser opens a window only inside the click: this calls AppWindows.open in it.
          button(
            words.panelWindow,
            Icons.open_in_new,
            () => frame.openWindow(slot),
          ),
        MenuAnchor(
          menuChildren: [
            for (final each in const [
              null,
              PanelPlacement.side,
              PanelPlacement.sheet,
              PanelPlacement.fullScreen,
            ])
              MenuItemButton(
                leadingIcon: Icon(
                  pinned == each ? Icons.check : null,
                  size: 18,
                ),
                onPressed: () => frame.place(slot, each),
                child: Text(words.panelPlacement(each)),
              ),
          ],
          builder: (context, menu, _) => button(
            words.panelPlace,
            Icons.view_quilt_outlined,
            () => menu.isOpen ? menu.close() : menu.open(),
          ),
        ),
        if (placement == PanelPlacement.side ||
            placement == PanelPlacement.sheet)
          focused
              ? button(
                  words.panelRestore,
                  Icons.close_fullscreen,
                  () => frame.setFocus(PanelFocus.none),
                )
              : button(
                  words.panelFocus,
                  Icons.open_in_full,
                  () => frame.setFocus(mine),
                ),
        button(words.panelClose, Icons.close, () => frame.closePanel(slot)),
      ],
    );
  }
}
