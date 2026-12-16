// The web bootstrap is one file, shipped for apps to copy, and the browser test's page uses the same text.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'the browser test page starts the engine as the shipped bootstrap does',
    () {
      final shipped = File('tool/web/flutter_bootstrap.js').readAsStringSync();
      final page = File('tool/browser_test/app/web/flutter_bootstrap.js')
          .readAsStringSync();
      expect(page, shipped);
    },
  );

  test('the bootstrap leaves what WindowsHost reads', () {
    final shipped = File('tool/web/flutter_bootstrap.js').readAsStringSync();
    for (final name in ['caneyMultiView', 'caneyMainView', 'caneyApp']) {
      expect(shipped, contains('window.$name'));
    }
    final reader = File('lib/src/windows/web_views.dart').readAsStringSync();
    for (final name in ['caneyMultiView', 'caneyMainView', 'caneyApp']) {
      expect(reader, contains("'$name'"));
    }
  });
}
