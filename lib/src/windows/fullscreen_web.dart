import 'dart:async';
import 'dart:js_interop';
import 'dart:ui' show Display;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import '../web/view_document_web.dart' show documentOfView;
import 'window_fullscreen.dart';

final _ofViews = <int, _DocumentFullscreen>{};

/// The full screen of the page or browser window [context] is drawn in, one object for each view while its document is there.
WindowFullscreen? documentFullscreenOf(BuildContext context) {
  _ofViews.removeWhere((view, _) => documentOfView(view) == null);
  final view = View.of(context).viewId;
  final document = documentOfView(view);
  if (document == null || !document.fullscreenEnabled) return null;
  return _ofViews[view] ??= _DocumentFullscreen(document);
}

final class _DocumentFullscreen extends ChangeNotifier
    implements WindowFullscreen {
  _DocumentFullscreen(this._document);

  final web.Document _document;
  late final JSFunction _changed = ((web.Event _) => notifyListeners()).toJS;

  @override
  bool get value => _document.fullscreenElement != null;

  // The document is listened to only while somebody listens here, so a view that is gone holds nothing.
  @override
  void addListener(VoidCallback listener) {
    if (!hasListeners) {
      _document.addEventListener('fullscreenchange', _changed);
    }
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _document.removeEventListener('fullscreenchange', _changed);
    }
  }

  @override
  void request(bool on, {Display? display}) {
    if (on == value) return;
    final asked = on
        ? _document.documentElement?.requestFullscreen()
        : _document.exitFullscreen();
    // A refusal (no gesture, a frame without the permission) leaves the state as it is.
    if (asked != null) {
      unawaited(asked.toDart.then((_) {}, onError: (Object _) {}));
    }
  }
}
