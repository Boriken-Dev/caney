// A text that comes in small pieces: the work of all of them together stays bounded, and the last one is always read.
@TestOn('vm')
library;

import 'package:caney/src/markdown/paced.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

String _repeated(String unit, int length) =>
    (unit * (length ~/ unit.length + 1)).substring(0, length);

/// Each shape of a text, made to a length.
final _shapes = <String, String Function(int length)>{
  'an ordinary answer': (length) => _repeated(
    '## Step\n\nSome words with `code` and a [link](https://example.org/x) in them.\n\n'
    '- one item\n- another item\n\n```\ncode line\n```\n\n',
    length,
  ),
  'one paragraph': (length) => _repeated('word ', length),
  'one list': (length) => _repeated('- item of some words\n', length),
  'an answer with a footnote': (length) =>
      'A claim.[^1]\n\n[^1]: A source.\n\n${_repeated('Some words here.\n\n', length)}'
          .substring(0, length),
  'a definition that grows': (length) =>
      '${'x [a]\n\n' * (length ~/ 10)}[a]: https://e.test/${'a' * length}'
          .substring(0, length),
};

void main() {
  for (final MapEntry(key: name, value: shape) in _shapes.entries) {
    testWidgets('$name, 20 characters at a time', (tester) async {
      for (final length in [100000, 200000]) {
        final text = shape(length);
        var reads = 0;
        final paced = PacedDocument(() => reads++);
        final watch = Stopwatch()..start();
        for (var at = 20; at < length; at += 20) {
          paced.update(text.substring(0, at));
          await tester.pump(const Duration(milliseconds: 20));
        }
        paced.update(text);
        await tester.pump(const Duration(seconds: 30));
        final spent = watch.elapsed;
        debugPrint(
          '$name, $length characters: ${spent.inMilliseconds} ms in all',
        );
        expect(paced.document.text, text);
        expect(paced.document.holding, isFalse);
        expect(spent, lessThan(const Duration(seconds: 100)));
        paced.dispose();
      }
    });
  }

  testWidgets('a short text is read at once, a long one by and by', (
    tester,
  ) async {
    var reads = 0;
    final paced = PacedDocument(() => reads++);
    paced.update('a');
    paced.update('a b');
    expect(paced.document.text, 'a b');
    final long = 'word ' * 4000;
    paced.update(long);
    expect(paced.document.text, long);
    paced.update('$long more');
    expect(paced.document.text, long, reason: 'not so soon again');
    await tester.pump(const Duration(seconds: 1));
    expect(paced.document.text, '$long more');
    expect(reads, greaterThan(0));
    // Another text is read at once.
    paced.update('other');
    expect(paced.document.text, 'other');
    paced.dispose();
  });

  testWidgets(
    'a definition is used once its line has ended, or the text stops',
    (tester) async {
      final paced = PacedDocument(() {});
      String html() => paced.document.parts
          .expand((part) => part.blocks)
          .map((node) => node.textContent)
          .join('|');
      paced.update('x [a]\n\n');
      paced.update('x [a]\n\n[a]: https://e.test/pa');
      expect(paced.document.holding, isTrue);
      expect(html(), startsWith('x [a]'));
      paced.update('x [a]\n\n[a]: https://e.test/path\n');
      expect(paced.document.holding, isFalse);
      expect(html(), startsWith('x a'));
      paced.update('y [b]\n\n[b]: https://e.test/');
      expect(html(), startsWith('y b'), reason: 'a text read anew is whole');
      paced.update('y [b]\n\n[b]: https://e.test/\n\nz [c]\n\n[c]: /c');
      expect(paced.document.holding, isTrue);
      await tester.pump(const Duration(seconds: 2));
      expect(paced.document.holding, isFalse);
      expect(html(), contains('z c'));
      paced.dispose();
    },
  );
}
