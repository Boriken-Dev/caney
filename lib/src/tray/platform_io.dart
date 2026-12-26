import 'dart:io' show Platform;

import 'tray_system.dart';
import 'win32_tray.dart';

TraySystem? createTraySystem() {
  // `flutter test` puts nothing in the tray of whoever runs it.
  if (Platform.environment.containsKey('FLUTTER_TEST')) return null;
  if (Platform.isWindows) return Win32Tray();
  return null;
}
