import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../look.dart';
import 'reach.dart';

/// For the `side` of a button of caney's: a ring in [LookTokens.focus], [ShellReach.ring] wide, while it has the focus
/// and keys are in use. Null, which leaves the side to [themed], at rest and where that theme marks the focus itself.
/// A [filled] button has the ring apart from it, so that it is not lost against the fill.
WidgetStateProperty<BorderSide?> ringSide(
  BuildContext context, {
  ButtonStyle? themed,
  bool filled = false,
}) {
  final look = LookTokens.of(context), width = ShellReach.of(context).ring;
  // On a ground that may be the accent itself, that of text.
  final color = filled && look.focus == look.accent ? look.text : look.focus;
  return WidgetStateProperty.resolveWith((states) {
    if (width == 0 || !states.contains(WidgetState.focused) || !keysInUse) {
      return null;
    }
    final own = themed?.side;
    if (own != null &&
        own.resolve(states) !=
            own.resolve({...states}..remove(WidgetState.focused))) {
      return null;
    }
    return BorderSide(
      color: color,
      width: width,
      strokeAlign: filled ? 3 : BorderSide.strokeAlignInside,
    );
  });
}

/// A ring in [LookTokens.focus], [ShellReach.ring] wide, around [child] while it, or anything in it, has the
/// keyboard focus and the person is using a keyboard or a remote.
class FocusRing extends StatefulWidget {
  const FocusRing({
    super.key,
    required this.radius,
    this.fromKeys = false,
    required this.child,
  });

  final BorderRadius radius;

  /// Only for a focus that a key brought: around what takes the focus at a press too, as text that is selected does.
  final bool fromKeys;
  final Widget child;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  // It never takes the focus itself.
  final _node = FocusNode(
    debugLabel: 'FocusRing',
    canRequestFocus: false,
    skipTraversal: true,
  );
  bool _focused = false;

  /// A key was down as the focus came.
  bool _keyed = false;

  @override
  void initState() {
    super.initState();
    // What is inside may come with the focus, from another place in the tree, and nothing tells of that.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _follow(_node.hasFocus);
    });
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  void _follow(bool focused) {
    if (focused == _focused) return;
    setState(() {
      _focused = focused;
      _keyed = HardwareKeyboard.instance.logicalKeysPressed.isNotEmpty;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ring =
        _focused && marksFocus(context) && (_keyed || !widget.fromKeys);
    return Focus(
      focusNode: _node,
      // The focusable node inside reports its own.
      includeSemantics: false,
      onFocusChange: _follow,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: widget.radius,
          border: ring
              ? Border.all(
                  color: LookTokens.of(context).focus,
                  width: ShellReach.of(context).ring,
                )
              : null,
        ),
        child: widget.child,
      ),
    );
  }
}
