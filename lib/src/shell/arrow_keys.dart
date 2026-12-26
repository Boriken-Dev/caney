import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'reach.dart';

/// What a remote does in the text fields below it, an app's own among them.
///
/// Reached by an arrow a field is as a button is: no keyboard comes onto the screen, and every arrow goes on. OK, or a letter of
/// a keyboard, begins to type. From then on left and right are the caret's, and so are up and down in a text of several lines
/// until its start or its end. Once the keyboard on the screen is closed the field is as it was before.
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
  /// The field that has the focus and is not typed into.
  FocusNode? _resting;
  double _keyboard = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addListener(_moved);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FocusManager.instance.removeListener(_moved);
    super.dispose();
  }

  void _moved() {
    if (FocusManager.instance.primaryFocus != _resting) _resting = null;
  }

  @override
  void didChangeMetrics() {
    final before = _keyboard;
    _keyboard = View.of(context).viewInsets.bottom;
    final focused = FocusManager.instance.primaryFocus;
    if (before > 0 && _keyboard == 0 && _fieldOf(focused) != null) {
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

  /// Gives [node] the focus as an arrow does.
  void rest(FocusNode node) {
    if (node == FocusManager.instance.primaryFocus) return;
    node.requestFocus();
    _arrived();
  }

  /// Moves the focus as an arrow does. False where nothing lies that way.
  bool go(TraversalDirection direction) {
    final from = FocusManager.instance.primaryFocus;
    if (from == null || !from.focusInDirection(direction)) return false;
    if (_next() != from) _arrived();
    return true;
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
    final field = _fieldOf(node);
    if (field == null) return;
    // Without its token, and with a caret already, the field asks for no keyboard as it gets the focus.
    node.consumeKeyboardToken();
    final value = field.textEditingValue;
    if (!value.selection.isValid) {
      field.widget.controller.selection = TextSelection.collapsed(
        offset: value.text.length,
      );
    }
    _resting = node;
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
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
    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (isOk(key) && (resting || !enter)) {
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
