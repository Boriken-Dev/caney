// What the reader asks of the parser: a version that does not hang on a short table.
@TestOn('vm')
library;

import 'dart:io';

import 'package:caney/markdown.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('no version of the parser that hangs on a short table is allowed', () {
    final found = RegExp(
      r'^  markdown: \^(\d+)\.(\d+)',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync())!;
    final version = int.parse(found[1]!) * 1000 + int.parse(found[2]!);
    expect(version, greaterThanOrEqualTo(7004));
    for (final repeats in [16, 32]) {
      final watch = Stopwatch()..start();
      plainMarkdown('a|b\n${'-  |  ' * repeats}x');
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    }
  });
}
