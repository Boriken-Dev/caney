// A test runs with assertions, where Flutter's own description of an activator says its keys, and a release build does not:
// it is the empty string there, so nothing may tell chords apart by it.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('nothing tells chords apart by their debug text', () {
    // An activator of caney's own hands on the description, which is what it is for.
    final handsOn = RegExp(
      r'String debugDescribeKeys\(\) => inner\.debugDescribeKeys\(\);',
    );
    final found = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final (at, line) in file.readAsLinesSync().indexed)
            if (line.contains('.debugDescribeKeys()') &&
                !handsOn.hasMatch(line))
              '${file.path.replaceAll(r'\', '/')}:${at + 1}',
    ];
    expect(found, isEmpty);
  });
}
