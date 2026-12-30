import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'arrow_keys.dart';
import 'arrow_scroll.dart' show reveal;
import 'edges.dart';
import 'kept_alive.dart';
import 'picture_frame.dart';
import 'reach.dart';

/// Where arrows steer ([Steering.arrows]), gives the focus to a control in [child]: as it appears, and as what had the
/// focus in it goes, to what takes its place. With a pointer or a keyboard it does nothing. `ShellDialog` and
/// `EmptyState` have it built in; `ARROWS.md` has every rule.
///
/// The control is the one with `autofocus`, else the row that is chosen, else the first that is read, of those in
/// view. A text field has it at rest, its `autofocus` too: no keyboard on the screen until OK. A field to be typed into
/// at once is given the focus by the app's own `requestFocus`, or stands outside.
///
/// Nothing is taken from anybody: not from what has the focus beside it, in another window, in a dialog over it or in
/// a `PictureList`.
class FirstFocus extends StatefulWidget {
  const FirstFocus({super.key, required this.child});

  final Widget child;

  @override
  State<FirstFocus> createState() => _FirstFocusState();
}

/// The node of a [FirstFocus], by which one knows another within it.
class _Node extends FocusNode {
  _Node()
    : super(
        debugLabel: 'FirstFocus',
        canRequestFocus: false,
        skipTraversal: true,
      );
}

class _FirstFocusState extends State<FirstFocus> {
  final _node = _Node();

  var _arrows = false, _shown = true;

  /// Something in [widget] is to be given the focus, once there is something and nobody else has it.
  var _owed = false;

  var _afterFrame = false, _soon = false;

  /// What in it had the focus last, until the person took it elsewhere, and the innermost `FirstFocus` it was in.
  FocusNode? _had;
  FocusNode? _within;

  /// Where Flutter put the focus as [_had] went: nobody's choice until a key is pressed.
  FocusNode? _fellTo;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final arrows = byArrows(context);
    final shown = KeptAlive.shownOf(context);
    if (arrows && (!_arrows || shown && !_shown)) _owed = true;
    _shown = shown;
    if (arrows == _arrows) return;
    _arrows = arrows;
    if (arrows) {
      FocusManager.instance.addListener(_checkSoon);
      HardwareKeyboard.instance.addHandler(_acted);
      _checkAfterFrames();
    } else {
      _stop();
    }
  }

  @override
  void dispose() {
    _stop();
    _node.dispose();
    super.dispose();
  }

  void _stop() {
    FocusManager.instance.removeListener(_checkSoon);
    HardwareKeyboard.instance.removeHandler(_acted);
    _arrows = _owed = false;
    _had = _within = _fellTo = null;
  }

  void _has(FocusNode node) {
    _had = node;
    _within = node.ancestors.whereType<_Node>().firstOrNull;
    _owed = false;
    _fellTo = null;
  }

  bool _acted(KeyEvent event) {
    if (event is KeyDownEvent) _fellTo = null;
    return false;
  }

  // Asked after each frame that is drawn, and draws none: what takes another's place is there before Flutter gives it
  // an `autofocus`, which would open the keyboard.
  void _checkAfterFrames() {
    if (_afterFrame) return;
    _afterFrame = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _afterFrame = false;
      if (!mounted || !_arrows) return;
      _check();
      _checkAfterFrames();
    });
  }

  // After the focus changes that are on their way.
  void _checkSoon() {
    if (_soon) return;
    _soon = true;
    scheduleMicrotask(() {
      _soon = false;
      if (mounted && _arrows) _check(settled: true);
    });
  }

  /// [settled]: what this frame asked for has the focus by now.
  void _check({bool settled = false}) {
    // Hidden, as a kept section behind another, or under a page or a dialog: nothing is had or lost there.
    if (_node.ancestors.any((node) => !node.descendantsAreFocusable) ||
        !isInFront(context)) {
      return;
    }
    final now = ArrowKeysState.nextFocus();
    if (_isOurs(now)) return _has(now);
    final other = _other(now);
    if (_had case final had?) {
      if (!_holds(had)) {
        _had = null;
        // One within that is still there gives it to what takes the place.
        final inner = _within;
        _owed =
            inner == _node ||
            !((inner?.context?.mounted ?? false) && inner?.parent != null);
        _fellTo = other;
      } else if (other != null && _isBeside(other)) {
        _had = null;
      }
    }
    // With the focus at the root the person is in no window of ours.
    if (!_owed || now == FocusManager.instance.rootScope) return;
    if (other != null && other != _fellTo) {
      if (_viewOf(other.context!) != _viewOf(context)) return;
      // Else it is on a page under this one, which the focus is leaving for this.
      if (isInFront(other.context!)) _owed = false;
      return;
    }
    _give(settled);
  }

  void _give(bool settled) {
    final open = [
      for (final node in _node.descendants)
        if (node is! FocusScopeNode &&
            _holds(node) &&
            isInFront(node.context!) &&
            !_isPictures(node))
          node,
    ];
    final asked = open.where(asksFocus).firstOrNull;
    // A field that asks is taken at once, before Flutter would give it the focus with a keyboard.
    if (asked != null && (settled || fieldOf(asked) != null)) {
      _take(asked, asked: true);
      return;
    }
    // Anything else after all that this frame asks for, the app's own `requestFocus` among it.
    if (!settled) return _checkSoon();
    final stops = [...open.where((node) => !node.skipTraversal)];
    final seen = [...stops.where((node) => !seenPlace(node).isEmpty)];
    final whole = seen.where((node) => seenPlace(node) == placeOf(node));
    final first = entryOf(whole) ?? entryOf(seen) ?? entryOf(stops);
    if (first != null) _take(first);
  }

  void _take(FocusNode node, {bool asked = false}) {
    _has(node);
    final keys = ArrowKeys.of(context);
    // What is no field and asks, as a terminal, has it as its own `autofocus` would.
    if (keys == null || asked && fieldOf(node) == null) {
      node.requestFocus();
      reveal(node);
    } else {
      keys.rest(node);
    }
  }

  /// Whether [node] can still have the focus.
  static bool _holds(FocusNode node) =>
      (node.context?.mounted ?? false) &&
      node.parent != null &&
      node.canRequestFocus;

  bool _isOurs(FocusNode node) =>
      node is! FocusScopeNode &&
      (!node.skipTraversal || ArrowKeysState.hasOwnKeys(node)) &&
      node.ancestors.contains(_node);

  /// [node], which has the focus, where it is somebody else's: not in this, not around it, and not a node that is only
  /// there to hold what nobody has.
  FocusNode? _other(FocusNode node) {
    if (!_holds(node) ||
        _node.ancestors.contains(node) ||
        node.ancestors.contains(_node)) {
      return null;
    }
    final parks =
        node is! FocusScopeNode &&
        node.skipTraversal &&
        !ArrowKeysState.hasOwnKeys(node);
    return parks ? null : node;
  }

  /// Whether [node] is on the page this is on, in the same window.
  bool _isBeside(FocusNode node) =>
      _viewOf(node.context!) == _viewOf(context) && isInFront(node.context!);

  static Object? _viewOf(BuildContext context) =>
      context.findAncestorWidgetOfExactType<View>()?.view;

  /// Whether [node] is in a `PictureFrame` within this that has a picture: the frame says where its own focus begins.
  bool _isPictures(FocusNode node) {
    final frame = node.context!.findAncestorWidgetOfExactType<PictureFrame>();
    return frame?.picture != null &&
        frame != context.findAncestorWidgetOfExactType<PictureFrame>();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _node,
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    child: widget.child,
  );
}
