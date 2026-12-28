// When the focus is marked, and the ring that marks it: one rule for every piece and every steering. caney's own: no
// library exports it.
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../look.dart';
import 'reach.dart' show isOk;

/// A widget that draws a mark by [focusMarked]: built again as that changes while the focus is in it, as Flutter's
/// buttons and switches are.
abstract interface class ShowsFocusMark {}

/// Told as the mark comes or goes, for what builds less than a whole widget for it.
final Listenable focusMarkChanges = _changes;
final _changes = _Changes();

class _Changes extends ChangeNotifier {
  void tell() => notifyListeners();
}

/// Whether what has the focus is to be marked: while keys are in use, so not after a touch, and not where a pointer
/// brought the focus and no key has moved or found it since. What asks as it is built [ShowsFocusMark].
bool get focusMarked {
  watchFocus();
  _follow();
  return !_withheld &&
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
}

/// The ring of what has the focus, [width] wide in [color], while it is [focusMarked]; null where none is drawn.
BorderSide? focusSide(
  Set<WidgetState> states,
  Color color,
  double width, {
  double strokeAlign = BorderSide.strokeAlignInside,
}) {
  watchFocus();
  return width > 0 && states.contains(WidgetState.focused) && focusMarked
      ? BorderSide(color: color, width: width, strokeAlign: strokeAlign)
      : null;
}

/// The focus colour for a ring on a ground that may be the accent itself, where that of text is taken.
Color focusOnAccent(LookTokens look) =>
    look.focus == look.accent ? look.text : look.focus;

/// The keys that do nothing alone.
final modifierKeys = <LogicalKeyboardKey>{
  LogicalKeyboardKey.controlLeft,
  LogicalKeyboardKey.controlRight,
  LogicalKeyboardKey.metaLeft,
  LogicalKeyboardKey.metaRight,
  LogicalKeyboardKey.altLeft,
  LogicalKeyboardKey.altRight,
  LogicalKeyboardKey.altGraph,
  LogicalKeyboardKey.shiftLeft,
  LogicalKeyboardKey.shiftRight,
  LogicalKeyboardKey.capsLock,
  LogicalKeyboardKey.fn,
};

/// The keys that move the focus, or that a person looks for it with, besides those that press it ([isOk]).
final _finding = <LogicalKeyboardKey>{
  LogicalKeyboardKey.tab,
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.home,
  LogicalKeyboardKey.end,
  LogicalKeyboardKey.pageUp,
  LogicalKeyboardKey.pageDown,
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.escape,
  LogicalKeyboardKey.contextMenu,
};

bool isTouch(PointerDeviceKind kind) =>
    kind == PointerDeviceKind.touch ||
    kind == PointerDeviceKind.stylus ||
    kind == PointerDeviceKind.invertedStylus;

FocusManager? _watched;
bool _routed = false;

/// What had the focus when [_withheld] was last decided.
FocusNode? _at;

/// No mark: after a touch, or for a focus that a pointer brought.
bool _withheld = false;

/// The person's last press or move was a pointer's.
bool _pointing = false;

/// Flutter has just taken a key for keys being in use.
bool _turned = false;

/// Starts to follow the person's keys and pointer, once: what takes a press has this asked before it.
void watchFocus() {
  final manager = FocusManager.instance;
  if (identical(manager, _watched)) return;
  _watched = manager
    ..addListener(_follow)
    ..addHighlightModeListener(_turns)
    ..addEarlyKeyEventHandler(_key);
  _at = null;
  _withheld = _pointing = _turned = false;
  if (!_routed) {
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
    _routed = true;
  }
}

/// A key has moved or found the focus, so it is marked.
void focusFound() {
  _follow();
  _pointing = false;
  if (!_withheld) return;
  _withheld = false;
  _again();
}

void _follow() {
  final now = FocusManager.instance.primaryFocus;
  if (identical(now, _at)) return;
  _at = now;
  _withheld = _pointing;
}

void _pointer(PointerEvent event) {
  if (event is! PointerDownEvent && event is! PointerHoverEvent) return;
  // A focus that came before this is not the pointer's.
  _follow();
  _pointing = true;
  if (event is PointerDownEvent && isTouch(event.kind) && !_withheld) {
    _withheld = true;
    _again();
  }
}

void _turns(FocusHighlightMode mode) {
  // Only what Flutter took for itself: a strategy that says keys was set, not typed.
  _turned =
      mode == FocusHighlightMode.traditional &&
      _watched!.highlightStrategy == FocusHighlightStrategy.automatic;
  _again();
}

KeyEventResult _key(KeyEvent event) {
  final turned = _turned;
  _turned = false;
  if (event is KeyUpEvent) return KeyEventResult.ignored;
  final key = event.logicalKey;
  if (isOk(key) || _finding.contains(key)) {
    focusFound();
    return KeyEventResult.ignored;
  }
  _follow();
  // Any other may still bring a focus somewhere, as an app's shortcut does.
  if (!modifierKeys.contains(key)) _pointing = false;
  // For Flutter any key is one in use; a mark does not come by this one.
  if (turned) _withheld = true;
  return KeyEventResult.ignored;
}

/// Builds again what is around the focus and draws a mark of it.
void _again() {
  _changes.tell();
  final at = _watched?.primaryFocus?.context;
  if (at is! Element || !at.mounted) return;
  at.visitAncestorElements((element) {
    if (element.widget
        case ShowsFocusMark() ||
            ButtonStyleButton() ||
            SegmentedButton() ||
            Switch()) {
      element.markNeedsBuild();
    }
    return true;
  });
}
