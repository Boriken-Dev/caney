// Making or showing a native window draws a frame before the call returns (Windows), which Flutter's scheduler cannot do inside
// another frame.
import 'dart:async';

import 'package:flutter/scheduler.dart';

/// Whether a frame is being drawn now.
bool get inFrame =>
    SchedulerBinding.instance.schedulerPhase != SchedulerPhase.idle;

/// Runs [work] as soon as the frame being drawn is over; only for where [inFrame] says one is.
void afterFrame(void Function() work) {
  final scheduler = SchedulerBinding.instance;
  // A microtask of the last part of a frame runs once the frame has ended.
  if (scheduler.schedulerPhase == SchedulerPhase.postFrameCallbacks) {
    scheduleMicrotask(work);
  } else {
    scheduler.addPostFrameCallback((_) => scheduleMicrotask(work));
  }
}
