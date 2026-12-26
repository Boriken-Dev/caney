import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'edges.dart';
import 'reach.dart';

/// What a remote's arrows do below it, an app's own widgets among them: they go from one thing to the next that lies that way,
/// and at the edge of a part where its [ArrowEdge] says. A held arrow stays within the part.
///
/// A text field that an arrow comes to is as a button is: no keyboard comes onto the screen, and every arrow goes on. OK, or a letter of
/// a keyboard, begins to type. From then on left and right are the caret's, and so are up and down in a text of several lines
/// until its start or its end. Once the keyboard on the screen is closed the field is as it was before.
///
/// What arrows move something within (a plot, a terminal) rests the same way until OK, and OK lets go of it: [keyAt].
class ArrowKeys extends StatefulWidget {
  const ArrowKeys({super.key, required this.arrows, required this.child});

  /// Whether arrows are all there is. Otherwise nothing here is different.
  final bool arrows;
  final Widget child;

  static ArrowKeysState? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_ArrowKeysHere>()?.state;

  @override
  State<ArrowKeys> createState() => ArrowKeysState();
}

class ArrowKeysState extends State<ArrowKeys> with WidgetsBindingObserver {
  /// What has the focus and leaves the arrows alone: a field that is not typed into, a plot nobody took hold of.
  FocusNode? _resting;
  double _keyboard = 0;

  /// The last key was one that is held.
  bool _held = false;

  /// A key that did all it is to do, until it comes up.
  PhysicalKeyboardKey? _spent;

  /// The frames below, which know where the keys begin in them.
  final frames = <ArrowFrame>{};

  /// What a person saw the focus at last.
  WeakReference<FocusNode>? _last;

  bool get arrows => widget.arrows;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance
      ..addListener(_moved)
      ..addEarlyKeyEventHandler(_pastSlider);
  }

  @override
  void didUpdateWidget(ArrowKeys oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.arrows || widget.arrows || _resting == null) return;
    // Nothing else would open it: a field that has the focus is typed into where there is more than arrows.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = _fieldOf(_resting);
      if (mounted && !widget.arrows && field != null) _type(field);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FocusManager.instance
      ..removeListener(_moved)
      ..removeEarlyKeyEventHandler(_pastSlider);
    super.dispose();
  }

  void _moved() {
    final now = FocusManager.instance.primaryFocus;
    if (now != _resting) _resting = null;
    if (widget.arrows && now != null && !now.skipTraversal) {
      if (now is! FocusScopeNode) _last = WeakReference(now);
    }
  }

  @override
  void didChangeMetrics() {
    final before = _keyboard;
    _keyboard = View.of(context).viewInsets.bottom;
    final focused = FocusManager.instance.primaryFocus;
    if (!widget.arrows || before == 0 || _keyboard > 0) return;
    if (_fieldOf(focused) != null) {
      _resting = focused;
    }
  }

  static EditableTextState? _fieldOf(FocusNode? node) =>
      node?.context?.findAncestorStateOfType<EditableTextState>();

  static TraversalDirection? _directionOf(LogicalKeyboardKey key) =>
      switch (key) {
        LogicalKeyboardKey.arrowUp => TraversalDirection.up,
        LogicalKeyboardKey.arrowDown => TraversalDirection.down,
        LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
        LogicalKeyboardKey.arrowRight => TraversalDirection.right,
        _ => null,
      };

  /// Whether the field that has the focus has a use of its own for [event]. False where no field has it.
  bool keeps(KeyEvent event) {
    final focused = FocusManager.instance.primaryFocus;
    final field = _fieldOf(focused);
    if (field == null || focused == _resting) return false;
    final caret = field.textEditingValue.selection;
    return switch (_directionOf(event.logicalKey)) {
      TraversalDirection.up => field.widget.maxLines != 1 && caret.start > 0,
      TraversalDirection.down =>
        field.widget.maxLines != 1 &&
            caret.end < field.textEditingValue.text.length,
      _ => true,
    };
  }

  /// The rest of a held key does nothing to what has the focus now.
  void spend(KeyEvent held) => _spent = held.physicalKey;

  /// Whether the arrows go on past [node], which has the focus.
  bool restsAt(FocusNode node) => widget.arrows && node == _resting;

  /// Lets the arrows go on past [node], which has the focus, until OK.
  void letGo(FocusNode node) {
    if (widget.arrows) _resting = node;
  }

  /// A key for [node], within which arrows move something. OK takes hold of it, and lets go. Null for a key that is the thing's own;
  /// [KeyEventResult.ignored] for an arrow that goes on past it. With [enterIsIts], Enter does not let go.
  KeyEventResult? keyAt(
    FocusNode node,
    KeyEvent event, {
    bool enterIsIts = false,
  }) {
    if (!widget.arrows || event is KeyUpEvent) return null;
    final key = event.logicalKey;
    final rests = restsAt(node);
    if (isOk(key) && (rests || !enterIsIts || !_isEnter(key))) {
      if (event is KeyDownEvent) _resting = rests ? null : node;
      return KeyEventResult.handled;
    }
    return rests && _directionOf(key) != null ? KeyEventResult.ignored : null;
  }

  static bool _isEnter(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter;

  /// Gives [node] the focus as an arrow does.
  void rest(FocusNode node) {
    if (node == FocusManager.instance.primaryFocus) return;
    node.requestFocus();
    _arrived();
  }

  /// Moves the focus as an arrow does. False where nothing lies that way.
  bool go(TraversalDirection direction) {
    final from = FocusManager.instance.primaryFocus;
    if (from?.context == null) return false;
    if (!widget.arrows) return from!.focusInDirection(direction);
    final went = switch (from!) {
      final FocusScopeNode scope => _begin(scope, direction),
      _ => _beginIn(from, direction) || _leave(from, direction),
    };
    if (went && _next() != from) _arrived();
    return went;
  }

  bool _beginIn(FocusNode from, TraversalDirection direction) {
    if (!frames.any((frame) => frame.begins(from))) return false;
    // Text alone shows no focus, so the first arrow scrolls it already.
    if (_next() case final FocusScopeNode scope when scope.context != null) {
      scrollIn(scope.context!, direction);
    }
    return true;
  }

  /// From [scope], in which nothing a person sees has the focus.
  bool _begin(FocusScopeNode scope, TraversalDirection direction) {
    final last = _last?.target;
    if (last != null && _isOpen(last) && last.ancestors.contains(scope)) {
      last.requestFocus();
      return true;
    }
    if (_beginIn(scope, direction)) return true;
    final nodes = scope.traversalDescendants.toList();
    final seen = entryOf(nodes.where(isInView));
    if (seen != null) {
      seen.requestFocus();
      return true;
    }
    if (scrollIn(scope.context!, direction)) return true;
    if (!_held && _atEdge(scope, direction, (edge) => edge.after)) return true;
    if (entryOf(nodes) case final entry?) {
      entry.requestFocus();
      return true;
    }
    return !scrolls(scope.context!) &&
        !_isPopup(scope) &&
        frames.any((frame) => frame.lost());
  }

  bool _leave(FocusNode from, TraversalDirection direction) =>
      _atEdge(from, direction, (edge) => edge.before) ||
      _isFar(from, direction) && _scrollAround(from, direction) ||
      from.focusInDirection(direction) && _landed(from, direction) ||
      _scrollAround(from, direction) ||
      _scrollText(from, direction) ||
      _atEdge(from, direction, (edge) => edge.after);

  /// After a move within the scope of [from]: on into a scope it came to, past one with nothing in it, and back where a held arrow left the
  /// part.
  bool _landed(FocusNode from, TraversalDirection direction) {
    var to = _next();
    if (to is FocusScopeNode) {
      final empty = to;
      final next =
          entryOf(empty.traversalDescendants) ??
          (scrolls(empty.context!) ? empty : null) ??
          nearestTo(
            from.rect,
            from.nearestScope!.traversalDescendants.where(
              (node) =>
                  node != from &&
                  node != empty &&
                  !node.ancestors.contains(empty),
            ),
            direction,
          );
      if (next == null) {
        from.requestFocus();
        return false;
      }
      next.requestFocus();
      to = next;
    } else if (ModalRoute.of(to.context!)?.isCurrent == false) {
      // A page beneath the one that is seen is still there to be found.
      final next = nearestTo(
        from.rect,
        from.nearestScope!.traversalDescendants.where((node) => node != from),
        direction,
      );
      (next ?? from).requestFocus();
      if (next == null) return false;
      to = next;
    }
    if (_held && _partOf(from) != _partOf(to)) {
      from.requestFocus();
      return false;
    }
    return true;
  }

  Element? _partOf(FocusNode node) {
    Element? part;
    node.context?.visitAncestorElements((element) {
      if (element.widget is ArrowEdge) part = element;
      return part == null && element != context;
    });
    return part;
  }

  /// Asks each part that [from] is in, from the nearest out, where [direction] goes.
  bool _atEdge(
    FocusNode from,
    TraversalDirection direction,
    bool Function(TraversalDirection)? Function(ArrowEdge) which,
  ) {
    if (_held) return false;
    var went = false;
    from.context?.visitAncestorElements((element) {
      if (element.widget case final ArrowEdge edge) {
        went = which(edge)?.call(direction) ?? false;
      }
      return !went && element != context;
    });
    return went;
  }

  static bool _isPopup(FocusNode node) =>
      ModalRoute.of(node.context!) is PopupRoute;

  /// Goes to what lies that way beyond the scope that has the focus, in what is around it up to [within].
  bool goOut(TraversalDirection direction, {required FocusNode within}) {
    final from = FocusManager.instance.primaryFocus;
    if (from?.context == null || _isPopup(from!)) return false;
    final scopes = [
      if (from is FocusScopeNode) from,
      ...from.ancestors
          .takeWhile((node) => node != within)
          .whereType<FocusScopeNode>(),
    ];
    // Beyond the whole of a scope first: what lies over it, as a notice does, only where nothing else is that way.
    for (final whole in const [true, false]) {
      for (final (i, scope) in scopes.indexed) {
        final around = i + 1 < scopes.length ? scopes[i + 1] : within;
        final to = nearestTo(
          from.rect,
          around.traversalDescendants.where(
            (node) => !node.ancestors.contains(scope),
          ),
          direction,
          beyond: whole ? scope.rect : null,
        );
        if (to == null) continue;
        // A scope is entered where it was left.
        final into = to.ancestors
            .takeWhile((node) => node != around)
            .whereType<FocusScopeNode>()
            .lastOrNull;
        final last = into == null ? null : lastIn(into);
        (last != null && _isOpen(last) ? last : to).requestFocus();
        return true;
      }
    }
    return false;
  }

  static bool _isOpen(FocusNode node) => entryOf([node]) != null;

  // Text has nothing in it to go to, so arrows scroll it.

  /// Whether the next thing that way in the same scrollable is out of sight, with more than one step before it.
  bool _isFar(FocusNode from, TraversalDirection direction) {
    final around = Scrollable.maybeOf(from.context!);
    final view = around?.context.findRenderObject();
    if (around == null || view is! RenderBox || !_isAlong(around, direction)) {
      return false;
    }
    final next = nearestTo(
      from.rect,
      from.nearestScope!.traversalDescendants.where(
        (node) => node != from && Scrollable.maybeOf(node.context!) == around,
      ),
      direction,
    );
    if (next == null) return false;
    final seen = view.localToGlobal(Offset.zero) & view.size;
    return switch (direction) {
          TraversalDirection.up => seen.top - next.rect.bottom,
          TraversalDirection.down => next.rect.top - seen.bottom,
          TraversalDirection.left => seen.left - next.rect.right,
          TraversalDirection.right => next.rect.left - seen.right,
        } >
        _step(around.position);
  }

  static double _step(ScrollPosition position) =>
      position.viewportDimension / 3;

  static bool _isAlong(ScrollableState each, TraversalDirection direction) =>
      each.position.hasContentDimensions &&
      each.position is! PageMetrics &&
      each.position.physics.allowUserScrolling &&
      axisDirectionToAxis(each.axisDirection) ==
          switch (direction) {
            TraversalDirection.up || TraversalDirection.down => Axis.vertical,
            _ => Axis.horizontal,
          };

  /// Scrolls [each] a step that way. False at its end.
  static bool _scroll(ScrollableState each, TraversalDirection direction) {
    if (!_isAlong(each, direction)) return false;
    final position = each.position;
    final onward =
        axisDirectionIsReversed(each.axisDirection) !=
        (direction == TraversalDirection.down ||
            direction == TraversalDirection.right);
    final left = onward ? position.extentAfter : position.extentBefore;
    if (left < 1) return false;
    final step = math.min(left, _step(position));
    final to = position.pixels + (onward ? step : -step);
    // The margin of a list is no step of its own.
    if (left <= _margin) {
      position.jumpTo(to);
      return false;
    }
    if (MediaQuery.maybeDisableAnimationsOf(each.context) ?? false) {
      position.jumpTo(to);
    } else {
      unawaited(
        position.animateTo(
          to,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
        ),
      );
    }
    return true;
  }

  static const _margin = 40.0;

  bool _scrollAround(FocusNode from, TraversalDirection direction) {
    for (
      var each = Scrollable.maybeOf(from.context!);
      each != null;
      each = Scrollable.maybeOf(each.context)
    ) {
      if (_scroll(each, direction)) return true;
    }
    return false;
  }

  /// Text beside [from], in the same scope.
  bool _scrollText(FocusNode from, TraversalDirection direction) {
    final scope = from.nearestScope;
    if (scope?.context == null) return false;
    final taken = {
      for (final node in scope!.traversalDescendants)
        if (node is! FocusScopeNode) Scrollable.maybeOf(node.context!),
    };
    return scrollIn(scope.context!, direction, except: taken);
  }

  /// Scrolls what is scrolled below [context], the largest first.
  static bool scrollIn(
    BuildContext context,
    TraversalDirection direction, {
    Set<ScrollableState?> except = const {},
  }) =>
      _scrollables(context)
          .where((each) => !except.contains(each))
          .any((each) => _scroll(each, direction));

  /// Whether anything below [context] is longer than what is seen of it.
  static bool scrolls(BuildContext context) => _scrollables(context).any(
    (each) =>
        each.position.hasContentDimensions &&
        each.position is! PageMetrics &&
        each.position.maxScrollExtent - each.position.minScrollExtent > _margin,
  );

  static List<ScrollableState> _scrollables(BuildContext context) {
    final found = <(ScrollableState, double)>[];
    void look(Element element) {
      switch (element.widget) {
        case ExcludeFocus(excluding: true) || Offstage(offstage: true):
          return;
        case Scrollable():
          final box = element.findRenderObject();
          if (box is RenderBox && box.hasSize) {
            found.add((
              (element as StatefulElement).state as ScrollableState,
              box.size.width * box.size.height,
            ));
          }
      }
      element.visitChildren(look);
    }

    (context as Element).visitChildren(look);
    found.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final (each, _) in found) each];
  }

  /// What is to have the focus, which the manager gives it a moment later.
  static FocusNode _next() {
    FocusNode node = FocusManager.instance.rootScope;
    while (node is FocusScopeNode && node.focusedChild != null) {
      node = node.focusedChild!;
    }
    return node;
  }

  void _arrived() {
    if (!widget.arrows) return;
    final node = _next();
    // Without its token, and with a caret already, what is typed into asks for no keyboard as it gets the focus.
    node.consumeKeyboardToken();
    _resting = node;
    final field = _fieldOf(node);
    if (field == null) return;
    final value = field.textEditingValue;
    if (!value.selection.isValid) {
      field.widget.controller.selection = TextSelection.collapsed(
        offset: value.text.length,
      );
    }
  }

  /// A [Slider] takes all four arrows, and left and right are enough for it. `NavigationMode.directional` would say so too, and make
  /// all that is disabled or has `canRequestFocus: false` take the focus.
  KeyEventResult _pastSlider(KeyEvent event) {
    final direction = _directionOf(event.logicalKey);
    final at = FocusManager.instance.primaryFocus?.context;
    if (!widget.arrows ||
        event is KeyUpEvent ||
        at == null ||
        direction != TraversalDirection.up &&
            direction != TraversalDirection.down ||
        at.findAncestorWidgetOfExactType<Slider>() == null ||
        ArrowKeys.of(at) != this) {
      return KeyEventResult.ignored;
    }
    _held = event is KeyRepeatEvent;
    go(direction!);
    return KeyEventResult.handled;
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    _held = event is KeyRepeatEvent;
    if (event.physicalKey == _spent) {
      if (_held) return KeyEventResult.handled;
      _spent = null;
    }
    if (!widget.arrows || event is KeyUpEvent) return KeyEventResult.ignored;
    final focused = FocusManager.instance.primaryFocus;
    final field = _fieldOf(focused);
    if (field == null) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final resting = focused == _resting;
    final key = event.logicalKey;
    if (_directionOf(key) case final direction?) {
      if (keeps(event)) return KeyEventResult.ignored;
      // While typing, a held key stops at the end of the text.
      if (resting || event is KeyDownEvent) go(direction);
      return KeyEventResult.handled;
    }
    if (field.widget.readOnly) {
      final pressed = field.context
          .findAncestorWidgetOfExactType<TextField>()
          ?.onTap;
      if (!isOk(key) || pressed == null) return KeyEventResult.ignored;
      if (event is KeyDownEvent) pressed();
      return KeyEventResult.handled;
    }
    if (isOk(key) && (resting || !_isEnter(key))) {
      if (event is KeyDownEvent) _type(field);
      return KeyEventResult.handled;
    }
    final letter = event.character;
    if (!resting || letter == null || letter.isEmpty) {
      return KeyEventResult.ignored;
    }
    // Backspace and Delete are a character of their own on some systems.
    if (letter.codeUnitAt(0) case < 0x20 || 0x7f) return KeyEventResult.ignored;
    _type(field);
    final value = field.textEditingValue;
    final place = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    field.userUpdateTextEditingValue(
      value.replaced(place, letter),
      SelectionChangedCause.keyboard,
    );
    return KeyEventResult.handled;
  }

  void _type(EditableTextState field) {
    _resting = null;
    field.requestKeyboard();
  }

  @override
  Widget build(BuildContext context) => _ArrowKeysHere(
    state: this,
    child: Actions(
      actions: {DirectionalFocusIntent: _Going(this)},
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onKeyEvent: _key,
        child: widget.child,
      ),
    ),
  );
}

/// What knows where the keys begin, once nothing a person sees has the focus.
abstract interface class ArrowFrame {
  /// Gives the focus to something, where [from], which has it, is around the whole frame. False elsewhere.
  bool begins(FocusNode from);

  /// Gives it to anything there is: nothing in the part that has it can be come to or scrolled.
  bool lost();
}

/// A part of a screen, which a held arrow does not leave. It may say where an arrow goes that does.
class ArrowEdge extends StatelessWidget {
  const ArrowEdge({super.key, this.before, this.after, required this.child});

  /// Asked before anything else is looked for that way, and once nothing in the same scope lies there. True for one that gave
  /// the focus to something.
  final bool Function(TraversalDirection direction)? before, after;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// 1 where [direction] is toward the end of a line, -1 toward its start, 0 for up and down.
int alongOf(BuildContext context, TraversalDirection direction) {
  final ltr = Directionality.of(context) == TextDirection.ltr;
  return switch (direction) {
    TraversalDirection.right => ltr ? 1 : -1,
    TraversalDirection.left => ltr ? -1 : 1,
    _ => 0,
  };
}

class _Going extends DirectionalFocusAction {
  _Going(this.keys);

  final ArrowKeysState keys;

  @override
  void invoke(DirectionalFocusIntent intent) => keys.go(intent.direction);
}

class _ArrowKeysHere extends InheritedWidget {
  const _ArrowKeysHere({required this.state, required super.child});

  final ArrowKeysState state;

  @override
  bool updateShouldNotify(_ArrowKeysHere old) => false;
}
