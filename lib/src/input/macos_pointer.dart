import 'dart:ffi';

import 'package:flutter/widgets.dart';

import 'pointer_lock.dart';

/// What of macOS [MacPointer] needs, none of which asks the person for a permission.
abstract interface class MacPointerCalls {
  /// Whether the mouse moves the pointer on the screen.
  void associate(bool on);

  /// The motion since it was last asked for, in points.
  (int, int) lastDelta();
}

/// The lock on macOS: the pointer stays where it is while the mouse goes on telling its motion.
final class MacPointer implements PointerHold {
  MacPointer(this.calls);

  final MacPointerCalls calls;
  ValueChanged<Offset>? _onMotion;

  @override
  bool get available => true;

  @override
  void lock(
    int viewId,
    Rect area, {
    required ValueChanged<bool> onLocked,
    required ValueChanged<Offset> onMotion,
  }) {
    calls.associate(false);
    calls.lastDelta();
    _onMotion = onMotion;
    onLocked(true);
  }

  @override
  void pointerEvent() {
    final onMotion = _onMotion;
    if (onMotion == null) return;
    final (x, y) = calls.lastDelta();
    if (x != 0 || y != 0) onMotion(Offset(x.toDouble(), y.toDouble()));
  }

  @override
  void release() {
    if (_onMotion == null) return;
    _onMotion = null;
    calls.associate(true);
  }
}

/// CoreGraphics over `dart:ffi`.
final class CoreGraphicsPointer implements MacPointerCalls, Finalizable {
  static final _process = DynamicLibrary.process();
  static final _associate = _process
      .lookupFunction<Int32 Function(Uint32), int Function(int)>(
        'CGAssociateMouseAndMouseCursorPosition',
      );
  static final _lastDelta = _process
      .lookupFunction<
        Void Function(Pointer<Int32>, Pointer<Int32>),
        void Function(Pointer<Int32>, Pointer<Int32>)
      >('CGGetLastMouseDelta');
  static final _malloc = _process
      .lookupFunction<
        Pointer<Void> Function(IntPtr),
        Pointer<Void> Function(int)
      >('malloc');

  // As the isolate ends (a hot restart) the pointer is given back: a finalizer's token is the argument, 1 for true.
  static final _atEnd = NativeFinalizer(
    _process.lookup<NativeFinalizerFunction>(
      'CGAssociateMouseAndMouseCursorPosition',
    ),
  );

  late final _deltas = _malloc(8).cast<Int32>();

  @override
  void associate(bool on) {
    _atEnd.detach(this);
    if (!on) {
      _atEnd.attach(this, Pointer<Void>.fromAddress(1), detach: this);
    }
    _associate(on ? 1 : 0);
  }

  @override
  (int, int) lastDelta() {
    _lastDelta(_deltas, _deltas + 1);
    return (_deltas[0], _deltas[1]);
  }
}
