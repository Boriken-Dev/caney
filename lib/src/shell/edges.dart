import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'id_rows.dart';

/// What has the focus next as it comes among [nodes]: what [last] had it there, else the rows one of which is chosen, else the
/// first that is read. Null with nothing there that takes it, or with [only] where [last] is not there.
FocusNode? entryOf(
  Iterable<FocusNode> nodes, {
  FocusNode? last,
  bool only = false,
}) {
  final open = [
    for (final node in nodes)
      if (node is! FocusScopeNode &&
          node.context != null &&
          node.canRequestFocus &&
          !node.skipTraversal &&
          // Below a sheet or a menu.
          (ModalRoute.of(node.context!)?.isCurrent ?? true))
        node,
  ];
  if (open.isEmpty) return null;
  if (last != null && open.contains(last)) return last;
  if (only) return null;
  for (final node in open) {
    if (IdRowsState.isAtChosen(node)) return node;
  }
  return ReadingOrderTraversalPolicy.sort(open).first;
}

/// What had the focus last in [scope], through the scopes within it.
FocusNode? lastIn(FocusScopeNode scope) {
  FocusNode? at = scope.focusedChild;
  while (at is FocusScopeNode) {
    at = at.focusedChild;
  }
  return at;
}

/// The nearest of [nodes] that way from [from], with what is level with it before what is not. Only what lies [beyond], all of [from] by
/// default.
FocusNode? nearestTo(
  Rect from,
  Iterable<FocusNode> nodes,
  TraversalDirection direction, {
  Rect? beyond,
}) {
  final edge = beyond ?? from;
  FocusNode? best;
  (double, double)? least;
  for (final node in nodes) {
    if (entryOf([node]) == null) continue;
    final at = node.rect, middle = at.center;
    final (lies, away, aside) = switch (direction) {
      TraversalDirection.up => (
        middle.dy <= edge.top,
        from.top - at.bottom,
        _apart(from.left, from.right, at.left, at.right),
      ),
      TraversalDirection.down => (
        middle.dy >= edge.bottom,
        at.top - from.bottom,
        _apart(from.left, from.right, at.left, at.right),
      ),
      TraversalDirection.left => (
        middle.dx <= edge.left,
        from.left - at.right,
        _apart(from.top, from.bottom, at.top, at.bottom),
      ),
      TraversalDirection.right => (
        middle.dx >= edge.right,
        at.left - from.right,
        _apart(from.top, from.bottom, at.top, at.bottom),
      ),
    };
    if (!lies || at.isEmpty) continue;
    if (least == null ||
        aside < least.$1 ||
        aside == least.$1 && away < least.$2) {
      (best, least) = (node, (aside, away));
    }
  }
  return best;
}

/// How far two stretches are from being level: zero where they overlap. Two that only touch are a row above and a row below.
double _apart(double start, double end, double from, double to) {
  final gap = math.max(from - end, start - to);
  return gap < 0 ? 0 : gap + 1;
}

/// Whether any of [node] is seen in what it is scrolled in.
bool isInView(FocusNode node) {
  if (node.context == null) return false;
  final view = Scrollable.maybeOf(node.context!)?.context.findRenderObject();
  if (view is! RenderBox || !view.hasSize) return true;
  return (view.localToGlobal(Offset.zero) & view.size).overlaps(node.rect);
}
