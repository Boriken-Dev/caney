@TestOn('vm')
library;

import 'package:caney/src/web/served_base.dart';
import 'package:caney/web.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('is null off the web', () {
    expect(servedBase(), isNull);
  });

  group('the base address of a document', () {
    String base(String address) => servedBaseOf(Uri.parse(address)).toString();

    test('ends in a slash, kept as the base tag wrote it', () {
      expect(base('https://a.test/app/'), 'https://a.test/app/');
      expect(base('https://a.test/'), 'https://a.test/');
    });

    test('is the folder of a page that has no base tag', () {
      expect(base('https://a.test/app/index.html'), 'https://a.test/app/');
      expect(base('https://a.test'), 'https://a.test/');
    });

    test('has no query or fragment', () {
      expect(base('https://a.test/app/?x=1#y'), 'https://a.test/app/');
      expect(
        base('https://a.test:8080/a/b.html?x#y'),
        'https://a.test:8080/a/',
      );
    });
  });
}
