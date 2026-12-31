import 'dart:convert';

import 'package:caney/licenses.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Bundle extends CachingAssetBundle {
  _Bundle(this.text);

  final String text;
  final asked = <String>[];

  @override
  Future<ByteData> load(String key) async {
    asked.add(key);
    return ByteData.sublistView(utf8.encode(text));
  }
}

void main() {
  tearDown(LicenseRegistry.reset);

  test('the file is read when the licences are, and not before', () async {
    final line = '-' * 80;
    // As a checkout with CRLF line endings has it.
    final bundle = _Bundle(
      'alpha\ngamma\n\nMIT License\n\nTerms.\n$line\nlibthing\n\nMore terms.\n'
          .replaceAll('\n', '\r\n'),
    );
    addLicenses('assets/native_notices.txt', bundle: bundle);
    expect(bundle.asked, isEmpty);

    final entries = await LicenseRegistry.licenses.toList();
    expect(bundle.asked, ['assets/native_notices.txt']);
    expect(entries.map((entry) => entry.packages.toList()), [
      ['alpha', 'gamma'],
      ['libthing'],
    ]);
    expect(entries.first.paragraphs.map((each) => each.text), [
      'MIT License',
      'Terms.',
    ]);
  });
}
