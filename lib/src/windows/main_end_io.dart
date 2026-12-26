import 'dart:io' show Platform;
import 'dart:ui' show PlatformDispatcher;

import '../files/win32_files.dart'
    show Win32OleCalls, WindowEnd, retireRunnerOf, topLevelWindowOf;
import '../main_view.dart';

WindowEnd? _end;
void Function()? _ending;

/// Lets an app on Windows' stock runner end by a call: `exitApplication`, or the closing of a main window made in Dart. The runner takes the
/// engine's view down then while its own window is still there, and goes on handing that window's messages to the view: the first one that
/// came (`WM_PARENTNOTIFY`, `WM_ERASEBKGND`) reached a view that was gone, and the process died of it with 0xC000041D, before the other
/// windows had closed. False where there is no such view.
bool guardMainEnd() {
  if (_end != null) return true;
  final id = PlatformDispatcher.instance.implicitView?.viewId;
  if (!Platform.isWindows || id == null) return false;
  final window = topLevelWindowOf(id);
  if (window == 0) return false;
  final view = Win32OleCalls().viewWindow(window);
  _end = WindowEnd(view, () {
    mainIsGoing = true;
    retireRunnerOf(view);
    _ending?.call();
  });
  return true;
}

/// Calls [ending] just before the view of a stock runner is destroyed, however the app ends but for `exit()`: on Windows the closing of the
/// runner's window ends it unasked while another window of it is open. The answer stops it; null where there is no such view, or the app is
/// told of its end otherwise.
void Function()? watchMainEnd(void Function() ending) {
  if (!guardMainEnd()) return null;
  _ending = ending;
  return () => _ending = null;
}
