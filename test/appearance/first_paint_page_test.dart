// The grounds of an app's looks, as they are written into its web page for the first paint.
import 'dart:convert';
import 'dart:io';

import 'package:caney/appearance.dart';
import 'package:caney/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _page = '''
<!doctype html>
<html>
  <head>
    <meta charset="UTF-8">
    <script src="caney_mode.js"></script>
    <link rel="stylesheet" href="caney_splash.css">
  </head>
</html>
''';

String _hex(Color colour) =>
    '#${(colour.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// The list a browser reads from the page's meta, its attribute unescaped.
List<Object?> _listed(String page) {
  final content = RegExp(r"<meta name=\x22caney-looks\x22 content='([^']*)'>")
      .firstMatch(page)![1]!;
  return jsonDecode(
    content
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&'),
  ) as List<Object?>;
}

void main() {
  test('each look with its light and dark ground, in the app\'s order, before '
      'the script that reads them', () {
    final looks = [BasicLooks.paper, BasicLooks.neutral];
    final page = pageWithLookGrounds(_page, looks);
    expect(_listed(page), [
      for (final look in looks)
        [look.id, _hex(look.light.tokens.bg), _hex(look.dark.tokens.bg)],
    ]);
    expect(
      page.indexOf('caney-looks'),
      lessThan(page.indexOf('src="caney_mode.js"')),
    );
    // A line of its own, indented as the script's is, and nothing else changed.
    final added = page
        .split('\n')
        .where((line) => line.contains('caney-looks'));
    expect(added.single, startsWith('    <meta '));
    expect(page.replaceFirst('${added.single}\n', ''), _page);
  });

  test('written again it takes the place of what was there', () {
    final once = pageWithLookGrounds(_page, [BasicLooks.neutral]);
    expect(pageWithLookGrounds(once, [BasicLooks.neutral]), once);
    final other = pageWithLookGrounds(once, [BasicLooks.slate]);
    expect('caney-looks'.allMatches(other), hasLength(1));
    expect((_listed(other).single! as List).first, 'slate');
  });

  test('lines that end in CR LF stay so', () {
    final windows = _page.replaceAll('\n', '\r\n');
    final page = pageWithLookGrounds(windows, [BasicLooks.neutral]);
    expect(page.replaceAll('\r\n', ''), isNot(contains('\n')));
    expect(pageWithLookGrounds(page, [BasicLooks.neutral]), page);
  });

  test('an id cannot end the attribute or the element', () {
    final look = AppLook.fromSeed(
      "a'><script>&\"",
      'Odd',
      const Color(0xFF00695C),
    );
    final page = pageWithLookGrounds(_page, [look]);
    expect('<script'.allMatches(page), hasLength(1));
    expect((_listed(page).single! as List).first, look.id);
  });

  test('a page that loads no caney_mode.js, or no look, is the caller\'s '
      'mistake', () {
    expect(
      () => pageWithLookGrounds('<html></html>', [BasicLooks.neutral]),
      throwsArgumentError,
    );
    expect(() => pageWithLookGrounds(_page, []), throwsArgumentError);
  });

  test('the pages caney ships take it', () {
    for (final path in ['tool/web/index.html', 'tool/new_app/web/index.html']) {
      final page = File(path).readAsStringSync();
      expect(
        pageWithLookGrounds(page, BasicLooks.all),
        contains('caney-looks'),
        reason: path,
      );
    }
  });
}
