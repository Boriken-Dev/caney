import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../shell/kept_alive.dart';

/// Whether what [context] draws is shown and within [margin] of its view and of every scrolled view around it. Asked
/// after a frame's layout.
bool isNearTheScreen(BuildContext context, double margin) {
  if (!Visibility.of(context) ||
      !KeptAlive.shownOf(context) ||
      !TickerMode.valuesOf(context).enabled) {
    return false;
  }
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) {
    return false;
  }
  Rect placed(RenderBox of) =>
      MatrixUtils.transformRect(of.getTransformTo(null), Offset.zero & of.size);

  // What an ancestor does not paint (offstage, a list's row kept alive out of it) is not on the screen.
  RenderObject child = box;
  final viewports = <RenderBox>[];
  for (var parent = box.parent; parent != null; parent = parent.parent) {
    if (!parent.paintsChild(child)) return false;
    if (parent is RenderAbstractViewport && parent is RenderBox) {
      viewports.add(parent as RenderBox);
    }
    child = parent;
  }

  final rect = placed(box);
  for (final viewport in viewports) {
    if (viewport.hasSize && !rect.overlaps(placed(viewport).inflate(margin))) {
      return false;
    }
  }
  final view = View.maybeOf(context);
  if (view == null) return true;
  final screen = Offset.zero & view.physicalSize / view.devicePixelRatio;
  return rect.overlaps(screen.inflate(margin));
}
