import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The files of caney that [file] reaches on a computer.
Set<String> _reached(String file, [Set<String>? seen]) {
  final all = seen ?? {};
  if (!all.add(file)) return all;
  final here = Uri.parse(file);
  for (final line in RegExp(
    r"^(?:import|export)\s+'([^':]+)'",
    multiLine: true,
  ).allMatches(File(file).readAsStringSync())) {
    _reached(here.resolve(line[1]!).path, all);
  }
  return all;
}

void main() {
  test('input.dart brings the app\'s own touches, and no system\'s part', () {
    expect(
      _reached('lib/input.dart').where((it) => it.contains('/presence/')),
      unorderedEquals([
        'lib/src/presence/app_touches.dart',
        'lib/src/presence/flutter_touches.dart',
      ]),
    );
  });

  // A desktop or phone build reaches the shared files and the stub; a browser build reaches the shared files and the web one.
  test(
    'the files every platform reaches use neither dart:js_interop nor dart:io',
    () {
      for (final name in [
        'notify',
        'browser_notifier',
        'linux_notifier',
        'platform_stub',
        'windows_notifier',
      ]) {
        final text = File('lib/src/notify/$name.dart').readAsStringSync();
        expect(text, isNot(contains('dart:js_interop')), reason: name);
        expect(text, isNot(contains('dart:io')), reason: name);
        expect(text, isNot(contains('dart:ffi')), reason: name);
        expect(text, isNot(contains('package:web')), reason: name);
        expect(text, isNot(contains('package:dbus')), reason: name);
      }
    },
  );

  test('the web file uses neither dart:io, dart:ffi nor package:dbus', () {
    final text = File('lib/src/notify/platform_web.dart').readAsStringSync();
    expect(text, isNot(contains('dart:io')));
    expect(text, isNot(contains('dart:ffi')));
    expect(text, isNot(contains('package:dbus')));
  });

  test('notify.dart picks the web file only where js_interop exists', () {
    final text = File('lib/src/notify/notify.dart').readAsStringSync();
    expect(text, contains("if (dart.library.js_interop) 'platform_web.dart'"));
    expect(text, contains("if (dart.library.io) 'platform_io.dart'"));
  });
}
