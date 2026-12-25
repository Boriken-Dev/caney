// Keeps what runs in a browser where `flutter test --platform chrome test/*_web_test.dart` finds it.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  Iterable<(String, String)> tests(String folder) => Directory(folder)
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('_test.dart'))
      .map(
        (file) => (file.path.replaceAll(r'\', '/'), file.readAsStringSync()),
      );

  test('a test for a browser alone is a _web_test.dart right in test/', () {
    for (final (path, source) in tests('test')) {
      if (source.contains(RegExp(r"^@TestOn\('browser'\)", multiLine: true))) {
        expect(path, matches(r'^test/[^/]+_web_test\.dart$'));
      }
    }
  });

  test('every shell test but the goldens is in shell_web_test.dart', () {
    final gathered = File('test/shell_web_test.dart').readAsStringSync();
    for (final (path, _) in tests('test/shell')) {
      if (path.endsWith('_golden_test.dart')) continue;
      final name = path.split('/').last.replaceFirst('_test.dart', '');
      expect(gathered, contains("group('$name', $name.main);"));
    }
  });
}
