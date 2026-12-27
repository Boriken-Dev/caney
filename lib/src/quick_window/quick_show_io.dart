import 'dart:io' show Platform;

import 'linux_quick_show.dart';
import 'macos_quick_show.dart';
import 'quick_show.dart';
import 'win32_quick_show.dart';

QuickShow createQuickShow() {
  // A test's windows are not of a system.
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return const NoQuickShow();
  }
  if (Platform.isWindows) return Win32QuickShow();
  if (Platform.isLinux) return LinuxQuickShow();
  if (Platform.isMacOS) return MacQuickShow();
  return const NoQuickShow();
}
