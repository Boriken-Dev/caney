// Texts made to hurt: each is drawn with no error and in bounded time, which is printed.
import 'package:caney/code.dart';
import 'package:caney/markdown.dart';
import 'package:caney/src/markdown/address.dart' show barred;
import 'package:caney/src/markdown/growing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

String _table(int rows, int columns) =>
    '${'|h' * columns}|\n${'|-' * columns}|\n${'${'|c' * columns}|\n' * rows}';

final _hostile = <String, String>{
  'an unclosed fence': 'a\n\n```\n${'# line of an open fence\n' * 5000}',
  '10,000 nested quotes': '${'>' * 10000} x',
  '2,000 nested list items': '${'- ' * 2000}x',
  'a table of 10,000 cells': _table(99, 100),
  'a table of 10,000 rows': _table(10000, 2),
  'a table of 10,000 columns': _table(1, 10000),
  'a link with a hidden character':
      '[pa\u202eypal](https://exa\u200bmple.org) <https://example.org/\u202e>',
  'a very long line': 'word ' * 40000,
  'a very long word': 'a' * 200000,
  'a very long line of code': '```dart\n${'a + ' * 40000}\n```',
  '5,000 links in a paragraph': '[a](https://example.org) ' * 5000,
  '5,000 links in a list': '- [a](https://example.org)\n' * 5000,
  'thousands of open brackets': '${'[' * 5000}${'[a](' * 5000}',
  'thousands of stars': '*a' * 10000,
  'thousands of footnotes':
      '${List.generate(1000, (i) => '[^$i]').join(' ')}\n\n${List.generate(1000, (i) => '[^$i]: x').join('\n')}',
  'characters that make no text': 'a\u0000b \ud800 \udc00 &#xd800; &#0;',
};

/// Each runs at a size and at twice it: what takes the square of the size fails at the second.
final _timed = <String, (int, void Function(int n))>{
  'spaces between words': (20000, (n) => plainMarkdown('a${' ' * n}b')),
  'tabs between words': (20000, (n) => plainMarkdown('a${'\t' * n}b')),
  'line ends in HTML': (20000, (n) => plainMarkdown('<a>\n\n${'<b>\n' * n}')),
  'braces after a fence': (10000, (n) => languageForInfo('${'}' * n}x')),
  'dots before a fence name': (10000, (n) => languageForInfo('${'{.' * n}x')),
  'spaces in a fence name': (10000, (n) => languageForInfo('a${' ,' * n}x')),
  'digits after a name in a script line': (
    10000,
    (n) => sniffLanguage('#!python${'1' * n}x'),
  ),
  'spaces after a brace': (10000, (n) => sniffLanguage('{${' ' * n}x')),
  'the start of a diff': (10000, (n) => sniffLanguage('--- ${'a' * n}')),
  'footnote marks with no end': (
    20000,
    (n) => GrowingDocument().update('[^${' ' * n}x [^a${'[^' * n}'),
  ),
  'coded characters in an address': (10000, (n) => barred('a${'%41' * n}%')),
  'short paragraphs': (17000, (n) => GrowingDocument().update('a\n\n' * n)),
  'the app\'s words, one of them never there': (
    20000,
    (n) => GrowingDocument().update('M-1 ' * n),
  ),
};

/// [run] ends within [seconds] one time of three: a computer busy with something else is slow now and then, what takes too
/// long is so each time.
Future<void> _within(
  int seconds,
  String what,
  Future<void> Function(int time) run,
) async {
  final limit = Duration(seconds: seconds);
  late Duration took;
  for (var time = 0; time < 3; time++) {
    final watch = Stopwatch()..start();
    await run(time);
    took = watch.elapsed;
    debugPrint('$what: ${took.inMilliseconds} ms');
    if (took < limit) return;
  }
  expect(took, lessThan(limit), reason: what);
}

void main() {
  for (final MapEntry(key: name, value: (size, run)) in _timed.entries) {
    test('$name takes time as it grows', () async {
      for (final n in [size, size * 2]) {
        await _within(3, '$name, $n', (_) async => run(n));
      }
    });
  }

  testWidgets('the app\'s words take time as the text grows', (tester) async {
    final words = [
      MarkdownWords(pattern: RegExp(r'M-\d'), address: (m) => 'app:${m[0]}'),
      MarkdownWords(pattern: RegExp('NEVER'), address: (_) => 'app:never'),
    ];
    for (final n in [5000, 10000]) {
      await _within(
        6,
        'the app\'s words, $n',
        (time) => tester.pumpWidget(
          page(
            MarkdownView('M-1 ' * n, words: words, scrolls: true),
            key: ValueKey((n, time)),
            bare: true,
          ),
        ),
      );
    }
  });

  for (final (name, make) in <(String, String Function(int))>[
    ('a list', (n) => '- an [item](https://example.org)\n' * n),
    ('a list in one item', (n) => '- one\n${'  - below\n' * n}'),
    ('a quote', (n) => '> a paragraph\n>\n' * n),
    (
      'the footnotes',
      (n) {
        final marks = [for (var i = 0; i < n; i++) '[^$i]'].join(' ');
        final notes = [for (var i = 0; i < n; i++) '[^$i]: note $i'].join('\n');
        return '$marks\n\n$notes';
      },
    ),
    ('a table of many rows', (n) => '| h |\n|---|\n${'| c |\n' * n}'),
  ]) {
    testWidgets('$name, however long, is built only where it is seen', (
      tester,
    ) async {
      for (final n in [5000, 10000]) {
        await _within(
          4,
          '$name, $n',
          (time) => tester.pumpWidget(
            page(
              MarkdownView(make(n), scrolls: true),
              key: ValueKey((n, time)),
              bare: true,
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(
          find.bySubtype<RichText>().evaluate().length,
          inExclusiveRange(0, name == 'the footnotes' ? 2000 : 600),
          reason: '$n',
        );
      }
    });
  }

  for (final (name, marker) in [('a quote', '> '), ('a list', '  ')]) {
    testWidgets('tables in $name are built only where they are seen', (
      tester,
    ) async {
      // Four tables of 990 cells.
      final table = [
        '${'|h' * 10}|',
        '${'|-' * 10}|',
        for (var i = 0; i < 98; i++) '${'|c' * 10}|',
      ].join('\n$marker');
      final head = marker == '> ' ? '> ' : '- item\n\n  ';
      final between = marker == '> ' ? '\n>\n' : '\n\n';
      await tester.pumpWidget(
        page(
          MarkdownView(
            List.filled(4, '$head$table').join(between),
            scrolls: true,
          ),
          bare: true,
        ),
      );
      expect(
        find.bySubtype<RichText>().evaluate().length,
        inExclusiveRange(900, 2500),
      );
    });
  }

  for (final MapEntry(key: name, value: text) in _hostile.entries) {
    testWidgets(name, (tester) async {
      final handle = tester.ensureSemantics();
      final watch = Stopwatch()..start();
      await tester.pumpWidget(
        page(
          MarkdownView(text, scrolls: true, code: codeColours()),
          bare: true,
        ),
      );
      final first = watch.elapsedMilliseconds;
      expect(tester.takeException(), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final keyed = watch.elapsedMilliseconds - first;
      await tester.pumpWidget(
        page(
          MarkdownView('$text more', scrolls: true, code: codeColours()),
          bare: true,
        ),
      );
      final grown = watch.elapsedMilliseconds - first - keyed;
      expect(tester.takeException(), isNull);
      debugPrint(
        '$name: ${text.length} chars, drawn in $first ms, a Tab $keyed ms, grown $grown ms',
      );
      expect(watch.elapsed, lessThan(const Duration(seconds: 60)));
      handle.dispose();
    });
  }
}
