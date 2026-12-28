// What caney's shortcuts take of the keys: the presses whose repeats are theirs, and which handler has a key. caney's
// own: no library exports it.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The keys whose press a shortcut without repeats took. Their repeats reach nothing: not a shortcut that the key is
/// with the modifiers held now, and not what the action gave the focus to.
final _spent = <PhysicalKeyboardKey>{};

/// The focus manager that asks [_repeatOfSpent].
FocusManager? _asked;

final _back = _Back();

/// The repeats of [key] reach nothing until it comes up.
void spendKey(PhysicalKeyboardKey key) {
  _spent.add(key);
  final manager = FocusManager.instance;
  if (identical(_asked, manager)) return;
  _asked = manager;
  manager.addEarlyKeyEventHandler(_repeatOfSpent);
  WidgetsBinding.instance
    ..removeObserver(_back)
    ..addObserver(_back);
}

/// [key] was not taken after all.
void unspendKey(PhysicalKeyboardKey key) => _spent.remove(key);

/// Every early key handler is asked, also after one has taken the key: one that acts on a repeat asks this first.
bool isSpentRepeat(KeyEvent event) =>
    event is KeyRepeatEvent && _spent.contains(event.physicalKey);

KeyEventResult _repeatOfSpent(KeyEvent event) {
  // A key that comes up, or goes down again after a key-up that was not heard, is spent no more.
  if (event is! KeyRepeatEvent) _spent.remove(event.physicalKey);
  return isSpentRepeat(event) ? KeyEventResult.handled : KeyEventResult.ignored;
}

/// A key let go in another program is not heard, and its next press may be told as a repeat. Forgotten as the app is
/// back, not as it is left: a window of the app's own may be heard as the app left, with the key still held.
class _Back with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _spent.clear();
  }
}

/// Of each handler that `ShortcutTable.handler` made: whether it has an action for a key event.
final handlerAnswers = Expando<bool Function(KeyEvent)>();
