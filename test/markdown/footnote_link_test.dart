// A link whose text holds a footnote mark is a link still, with the mark in it.
import 'package:caney/markdown.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  final followed = <(String, String)>[];
  setUp(followed.clear);

  for (final (name, text, drawn) in [
    ('one mark', '[x[^c]](https://e.org/y)', 'x1'),
    ('two marks', '[x[^c][^a]](https://e.org/y)', 'x12'),
    ('a mark and then words', '[x[^c] z](https://e.org/y)', 'x1 z'),
    ('a mark alone', '[[^c]](https://e.org/y)', '1'),
    ('a reference link', '[x[^c]][r]\n\n[r]: https://e.org/y', 'x1'),
  ]) {
    testWidgets(name, (tester) async {
      await tester.pumpWidget(
        page(
          MarkdownView(
            '$text\n\n[^a]: first\n[^c]: third',
            onLink: (_, address, label) => followed.add((address, label)),
          ),
        ),
      );
      expect(shown(tester).first, drawn);
      await tester.tapOnText(find.textRange.ofSubstring(drawn[0]).first);
      await tester.pumpAndSettle();
      expect(followed.map((it) => it.$1), ['https://e.org/y']);
    });
  }
}
