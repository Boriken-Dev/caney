@TestOn('browser')
library;

import 'package:caney/web.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

void main() {
  tearDown(() {
    web.document.querySelector('base')?.remove();
  });

  test('is the page\'s folder where there is no base tag', () {
    final base = servedBase()!;
    expect(base.path, endsWith('/'));
    expect(base.hasQuery, isFalse);
    expect(base.hasFragment, isFalse);
    expect(base.origin, Uri.base.origin);
  });

  test('follows the base tag, under a prefix', () {
    web.document.head!.append(
      (web.document.createElement('base') as web.HTMLBaseElement)
        ..href = '/some/prefix/?q=1#f',
    );
    expect(servedBase().toString(), '${Uri.base.origin}/some/prefix/');
  });

  test('takes a base tag that names a file for its folder', () {
    web.document.head!.append(
      (web.document.createElement('base') as web.HTMLBaseElement)
        ..href = '/some/prefix/index.html',
    );
    expect(servedBase().toString(), '${Uri.base.origin}/some/prefix/');
  });
}
