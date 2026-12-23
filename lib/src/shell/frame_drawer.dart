// The frame's drawer, below `ShellBreakpoints.compact`: the labelled rail and, under it, the section's
// side pane. Private to the package.
import 'package:material_ui/material_ui.dart';

import '../../look.dart';
import 'shell_look.dart';

/// [child] with the rail [width] wide: the drawer's and the More sheet's labelled rail fill them.
Widget withRailWidth(BuildContext context, double width, Widget child) {
  final theme = Theme.of(context);
  final look = ShellLook.of(context).copyWith(railWidth: width);
  return Theme(
    data: theme.copyWith(
      extensions: [
        for (final each in theme.extensions.values)
          if (each is! ShellLook) each,
        look,
      ],
    ),
    child: child,
  );
}

/// The width of the drawer in a frame [frameWidth] wide.
double drawerWidth(double frameWidth) => (frameWidth * .85).clamp(0.0, 320.0);

/// A drawer [width] wide holding [rail] over [side], either of which may be absent.
class FrameDrawer extends StatelessWidget {
  const FrameDrawer({super.key, required this.width, this.rail, this.side});

  final double width;
  final Widget? rail, side;

  @override
  Widget build(BuildContext context) {
    final rail = this.rail, side = this.side;
    return Drawer(
      width: width,
      backgroundColor: ShellLook.of(context).rail,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (rail != null)
              Expanded(
                flex: side == null ? 1 : 2,
                child: withRailWidth(context, width, rail),
              ),
            if (rail != null && side != null)
              Divider(height: 1, color: LookTokens.of(context).border),
            if (side != null) Expanded(flex: 3, child: side),
          ],
        ),
      ),
    );
  }
}
