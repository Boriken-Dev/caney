import 'dart:io' show Platform;
import 'dart:ui' show Offset, VoidCallback;

import 'package:flutter/foundation.dart';

import 'win32_files.dart';
import 'window_file.dart';
import 'windows_hub.dart';

// Windows takes drops through OLE; macOS, Linux and the phones hear nothing here, and pastes are a browser's alone.

WindowsFiles? _files;
bool _chosen = false;

WindowsFiles? get _windows {
  if (!_chosen) {
    _chosen = true;
    if (Platform.isWindows) {
      _files = WindowsFiles(drops: Win32DropSystem());
    }
  }
  return _files;
}

/// Puts [files] in place of the platform's drops; null goes back to the platform's.
@visibleForTesting
set windowsFilesForTesting(WindowsFiles? files) {
  _files = files;
  _chosen = files != null;
}

/// Hears the files dropped on the window the view [viewId] is drawn in. [hit] says where on the hit-test path the area is at a
/// point of the view's own coordinates, or null when it is not on it.
VoidCallback listenFileDrops(
  int? viewId, {
  required int? Function(Offset where) hit,
  required void Function(List<WindowFile> files) onFiles,
  required void Function(bool over) onOver,
}) =>
    _windows?.listenDrops(viewId, hit: hit, onFiles: onFiles, onOver: onOver) ??
    () {};

/// Only a browser delivers a paste; nothing listens here.
VoidCallback listenFilePastes(
  int? viewId, {
  required bool Function() focused,
  required int Function() depth,
  required bool alsoWithText,
  required void Function(List<WindowFile> files) onFiles,
}) => () {};
