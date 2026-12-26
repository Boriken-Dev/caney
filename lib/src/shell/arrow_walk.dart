import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// What [walkWithArrows] found. Each place is told by its focus node's label, or by the widget and the words in it.
final class ArrowWalk {
  const ArrowWalk._(this.reached, this.missed, this.traps);

  /// The places an arrow comes to, in the order they were found.
  final List<String> reached;

  /// The places that take the focus and that no arrow comes to.
  final List<String> missed;

  /// The places arrows come to and do not get away from.
  final List<String> traps;

  @override
  String toString() => 'reached $reached, missed $missed, traps $traps';
}

/// Walks a screen as a remote does, from where the first arrow comes to, for a test that every control of it can be reached and left:
///
/// ```dart
/// final walk = await walkWithArrows((key) async {
///   await tester.sendKeyEvent(key);
///   await tester.pumpAndSettle();
/// });
/// expect(walk.missed, isEmpty);
/// expect(walk.traps, isEmpty);
/// ```
///
/// The screen stands below a `ShellReachScope` with `Steering.arrows`. An arrow is pressed again up to [within] times where the focus
/// stays, as it does along the rows of a table, and at each step what lies to both sides is looked at too. OK is never pressed.
Future<ArrowWalk> walkWithArrows(
  Future<void> Function(LogicalKeyboardKey key) press, {
  int within = 60,
}) async {
  const up = LogicalKeyboardKey.arrowUp, down = LogicalKeyboardKey.arrowDown;
  const left = LogicalKeyboardKey.arrowLeft;
  const right = LogicalKeyboardKey.arrowRight;
  FocusNode? now() {
    final node = FocusManager.instance.primaryFocus;
    if (node == null || node is FocusScopeNode) return null;
    // One around others that is passed over itself, as the frame's own, is no place.
    return node.skipTraversal && node.traversalDescendants.isNotEmpty
        ? null
        : node;
  }

  if (now() == null) await press(down);
  final first = now();
  if (first == null) return ArrowWalk._(const [], _places(const {}), const []);
  final found = <FocusNode>[first];
  // Where the arrows go from each place.
  final to = <FocusNode, Set<FocusNode>>{};

  /// Whether [key] left [node] for another place.
  Future<bool> leaves(FocusNode node, LogicalKeyboardKey key) async {
    await press(key);
    final there = now();
    if (there == null || there == node) return false;
    if (!found.contains(there)) found.add(there);
    (to[node] ??= {}).add(there);
    return true;
  }

  for (var i = 0; i < found.length; i++) {
    final node = found[i];
    for (final key in const [up, down, left, right]) {
      final across = key == up || key == down
          ? const [left, right]
          : const [up, down];
      for (var step = 0; step < within; step++) {
        if (node.context == null) break;
        if (now() != node) node.requestFocus();
        FocusManager.instance.applyFocusChangesIfNeeded();
        if (await leaves(node, key)) break;
        for (final side in across) {
          if (await leaves(node, side) && node.context != null) {
            node.requestFocus();
            FocusManager.instance.applyFocusChangesIfNeeded();
          }
        }
      }
    }
  }

  Set<FocusNode> beyond(FocusNode node) {
    final all = <FocusNode>{node};
    final ahead = [node];
    while (ahead.isNotEmpty) {
      for (final next in to[ahead.removeLast()] ?? const <FocusNode>{}) {
        if (all.add(next)) ahead.add(next);
      }
    }
    return all;
  }

  final reach = {for (final node in found) node: beyond(node)};
  return ArrowWalk._(
    [for (final node in found) _nameOf(node)],
    _places(found.toSet()),
    [
      for (final node in found)
        if (!reach[node]!.contains(first) &&
            reach[node]!.every((each) => reach[each]!.contains(node)))
          _nameOf(node),
    ],
  );
}

/// The places on the screen that take the focus, but for those [without].
List<String> _places(Set<FocusNode> without) => [
  for (final node in FocusManager.instance.rootScope.traversalDescendants)
    if (node is! FocusScopeNode && !without.contains(node) && _isSeen(node))
      _nameOf(node),
];

bool _isSeen(FocusNode node) {
  final context = node.context;
  if (context == null || !context.mounted || node.rect.isEmpty) return false;
  final route = ModalRoute.of(context);
  final at = FocusManager.instance.primaryFocus?.context;
  final over = at == null ? null : ModalRoute.of(at);
  // Under a sheet, a menu or a dialog there is nothing to come to.
  return over is PopupRoute ? route == over : route?.isCurrent ?? true;
}

String _nameOf(FocusNode node) {
  final context = node.context;
  if (context == null) return node.debugLabel ?? 'gone';
  final words = <String>[];
  void look(Element element) {
    if (element.widget case final Text text) {
      words.add(text.data ?? text.textSpan?.toPlainText() ?? '');
    } else {
      element.visitChildren(look);
    }
  }

  (context as Element).visitChildren(look);
  final label = node.debugLabel;
  if (words.isEmpty) return label ?? '${context.widget.runtimeType}';
  return label == null ? words.join(' ') : '$label: ${words.join(' ')}';
}
