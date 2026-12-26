import 'dart:io' show Platform;
import 'dart:ui' show PlatformDispatcher;

import '../files/win32_files.dart' show WindowEnd, topLevelWindowOf;

/// Calls [ending] just before the window a stock runner made is destroyed, which on Windows ends the app unasked while another window of it
/// is open. The answer stops it; null where there is no such window, or the app is told of its end otherwise.
void Function()? watchMainEnd(void Function() ending) {
  final view = PlatformDispatcher.instance.implicitView?.viewId;
  if (!Platform.isWindows || view == null) return null;
  final window = topLevelWindowOf(view);
  return window == 0 ? null : WindowEnd(window, ending).stop;
}
