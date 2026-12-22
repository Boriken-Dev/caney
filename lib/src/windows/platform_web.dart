import 'package:flutter/widgets.dart';

import 'app_windows.dart';
import 'seam.dart';
import 'web_copies.dart';
import 'web_fallback.dart';
import 'web_views.dart';

export 'web_copies.dart'
    show
        closeCopyWindow,
        connectWindowLink,
        copyOpenerGone,
        currentWindowLaunch,
        prepareCopyWindow;

// What a browser does: windows that are views of the running app when the page started in multi-view mode and Flutter's windowing
// is on, else the fallback, a second copy of the app in each window.

BrowserViewWindows? _factory;

/// The windows this page opens for [mode].
AppWindows createAppWindows(WebWindowMode mode) {
  final factory = _factory ??= BrowserViewWindows.ofPage();
  final fallback = webFallbackFor(
    mode: mode,
    multiView: factory != null,
    pageReason: webViewsReason,
    windowing: windowingEnabled,
  );
  if (fallback == null) {
    installWebWindowingOwner(factory!);
    return FlutterWindows();
  }
  if (mode == WebWindowMode.views) return InlineWindows(webFallback: fallback);
  final copies = CopyWindows();
  return (copies.available ? copies : InlineWindows())..webFallback = fallback;
}

/// Runs [app], which already has its windows: in multi-view mode the page's own view is added by the bootstrap and drawn here.
void startApp(Widget app) {
  if (webMultiView) {
    // Before the bootstrap adds the page's view, whose engine subscribes to the ratio's changes once.
    WindowRatio.install();
    return runWidget(MainView(child: app));
  }
  runApp(app);
}

/// A browser has no window of the managed kind: its windows are views the engine adds.
bool get nativeWindows => false;
