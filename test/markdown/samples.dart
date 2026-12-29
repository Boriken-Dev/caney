// Texts with what makes a block depend on what is written after it, or on what came before.

final samples = <String, String>{
  'paragraphs': 'First paragraph,\non two lines.\n\nSecond, with **bold**, `code` and a [link](https://example.org/x).\n\n\n\nThird.',
  'the copied sample': 'First paragraph.\n\nSecond paragraph.\n\n```\ncode a\ncode b\n```\n\n- item one\n- item two\n\n1. step',
  'an image and a link': '![the secret](https://evil.example/?d=secret) [a link](https://example.org/x)\n\nafter',
  'headings':
      '# One\n\ntext\n## Two\nmore\n\nSetext\n===\n\nAnother\n---\n\nlast\n',
  'a tight list, then loose':
      'Before\n\n- one\n- two\n- three\n\n- four\n\nAfter',
  'a loose list with paragraphs':
      '- one\n\n  still one\n\n- two\n\n      code in two\n\n  end\n\nAfter',
  'numbers across a blank line': '1. one\n2. two\n\n3. three\n\ntext\n\n4. four\n5. five\n\n1) other\n2) marker',
  'numbers around a fence': '1. one\n\n   ```sh\n   run\n\n   it\n   ```\n\n2. two\n\n```\nnot in the list\n```\n\n3. three',
  'tasks': '- [ ] to do\n- [x] done\n\n  more of it\n\ntext',
  'nested lists': '- a\n  - b\n    1. c\n\n       d\n    2. e\n  - f\n- g\n\n* h\n\n+ i\n\n  > quoted\n\nend',
  'a table': 'Before\n\n| a | b |\n|:--|--:|\n| 1 | `2` |\n| 3 |\n\nAfter | it\n\n|---|\n\nend\n\n|---|---|\n\nx',
  'a table a line makes': 'a | b\n\nc | d\n--|--\n1 | 2\ntext\n\nend',
  'a closed fence': 'Before\n\n```dart\nfinal a = 1;\n\nfinal b = 2;\n```\n\nAfter\n\n~~~\n```\n\n~~~\n\nend',
  'an open fence': 'Before\n\n```\n# not a heading\n\n- not a list\n\n[a]: /not-a-reference\n\n[a]',
  'indented code':
      'Before\n\n    code\n\n\n    more\n\n  text\n\n\tcode\n\nend',
  'quotes': '> one\n> two\nlazy\n\n> three\n>\n> > nested\n> > - list\n>\n> back\n\nafter\n\n> ```\n> open\n\nout',
  'HTML': '<div>\nin\n\nout **bold**\n\n<!-- a\n\ncomment -->\nnext\n\n<script>\n\nx\n\n</script>\n\ntext <b>inline</b>\n\n<br/>\n\nend',
  'open HTML': 'text\n\n<!-- never\n\nclosed\n\n- one',
  'rules': 'a\n\n---\n\n- b\n\n---\n\n* * *\n\nc\n***\nd',
  'a reference defined later':
      'See [the page][p], [p] and [Other].\n\n- in a list [p]\n\n> in a quote [other]\n\n| a |\n|---|\n| [p] |\n\nnone here\n\n'
      '[p]: https://example.org/page "Its title"\n\nmore [p]\n\n[other]: <https://example.org/o>\n[p]: /second-is-not-used\n\nend [p][other]',
  'a reference defined far below': '[p]\n\n${'x\n\n' * 40}[p]: /far\n\nend',
  'a reference that grows': '[b] first\n\n[a]: /x\n[b]: /a/path/that/goes/on/and/on/for/more/than/a/piece\n\nend [b]',
  'lines that begin as a table or a definition':
      'x\n\n[a]: b | c\n|---|\n\n[a]\n---|---\n\nend',
  'a reference that is none in the end':
      'a [x] b\n\ntext\n\n[x]: /to this is text\n\nend',
  'a reference defined in a quote':
      '[q] first\n\n> [q]: /in-a-quote\n\n- [r]: /in-a-list\n\n[r]',
  'footnotes': 'One[^a] and two[^b].\n\nThree[^a].\n\n[^b]: The *second*.\n\n    More of it.\n\n[^a]: The first.\n\nend[^b]',
  'Windows lines': 'one\r\ntwo\r\n\r\n- a\r\n\r\n- b\r\n\r\nend\r\n',
  'old Mac lines': 'one\rtwo\r\r- a\r\r- b\r\rend\r',
  'spaces on blank lines': 'one\n  \n- a\n \t \n  b\n\t\nend',
  'emphasis over lines': '**bold\nstill**\n\n**not\n\nclosed** _a_ ~~gone~~ https://example.org.\n\n\\*plain\\* &amp; &copy;',
};

/// The samples in one text: an open block and the footnotes, which are drawn at the end of all of it, stay out.
final everySample = [
  for (final MapEntry(:key, :value) in samples.entries)
    if (!key.startsWith('an open') &&
        !key.startsWith('open') &&
        key != 'footnotes')
      value,
].join('\n\n');

/// Markdown with a paragraph, a list, a table, a fence and a quote in it, as long as wanted.
String answer(int length) {
  final text = StringBuffer();
  for (var i = 1; text.length < length; i++) {
    text.write(
      '## Step $i\n\nChange `file_$i.dart` so that **it** holds, as [the page](https://example.org/$i) says, and run it again.\n\n'
      '- first of $i\n- second, with `code`\n\n1. one\n\n2. two\n\n| name | value |\n|---|---|\n| a | $i |\n\n'
      '```dart\nfinal a = $i;\n\nprint(a);\n```\n\n> Mind the *gap*.\n\n',
    );
  }
  return text.toString();
}
