// A text that grows draws, at every step, what the whole text draws, and builds again only what the last piece could change.
import 'dart:convert';
import 'dart:math';

import 'package:caney/markdown.dart';
import 'package:caney/src/markdown/growing.dart';
import 'package:caney/src/markdown/prepare.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import '../shell/text_support.dart';
import 'samples.dart';
import 'support.dart';

/// The blocks as HTML. Left out on both sides: the line break the parser puts before a block of HTML that follows another
/// one in the same reading, and what only the parser's own reading of a whole text adds to footnotes and the reader does
/// not draw, the ids of the references and the links back to them.
String _html(Iterable<md.Node> nodes) => md
    .renderToHtml([
      for (final node in nodes)
        node is md.Element
            ? node
            : md.Text(node.textContent.replaceFirst(RegExp(r'^\n'), '')),
    ])
    .replaceAll(
      RegExp(
        r' ?<a href="#fnref-[^"]*" class="footnote-backref">\u21a9'
        r'(<sup class="footnote-ref">\d+</sup>)?</a>',
      ),
      '',
    )
    .replaceAll(RegExp(r' id="fnref-[^"]*"'), '');

String _whole(String text) => _html(
  md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  ).parseLineList([for (final line in LineSplitter.split(text)) md.Line(line)]),
);

String _grownHtml(GrowingDocument grown) => _html(grown.blocks);

/// Where the last followed link led.
String? _followed;

/// The elements under [MarkdownView], in order, each with what it draws and where: two that draw the same are equal.
List<Object?> _drawn(WidgetTester tester) {
  final out = <Object?>[];
  void visit(Element element) {
    final of = element.widget;
    out.add('${of.runtimeType}');
    if (of is RichText) {
      out.add((of.textAlign, of.textDirection, of.textScaler, of.softWrap));
      of.text.visitChildren((span) {
        if (span is! TextSpan) return true;
        _followed = null;
        if (span.recognizer case final TapGestureRecognizer link) link.onTap!();
        out.add((span.text, span.style, _followed, span.semanticsLabel));
        return true;
      });
    }
    if (element is RenderObjectElement) {
      final object = element.renderObject;
      if (object is RenderBox) {
        out.add((object.localToGlobal(Offset.zero), object.size));
      }
      if (object is RenderDecoratedBox) out.add(object.decoration);
    }
    element.visitChildren(visit);
  }

  final element = tester.element(find.byType(MarkdownView));
  out.add((element.renderObject! as RenderBox).size);
  element.visitChildren(visit);
  return out;
}

/// What a screen reader is told, node by node in reading order.
List<Object?> _told(WidgetTester tester) {
  final out = <Object?>[];
  void visit(SemanticsNode node, int depth) {
    final data = node.getSemanticsData();
    out.add((
      depth,
      data.role,
      data.headingLevel,
      data.label,
      '${data.flagsCollection}',
      data.actions,
      data.rect,
    ));
    for (final child in node.debugListChildrenInOrder(
      DebugSemanticsDumpOrder.traversalOrder,
    )) {
      visit(child, depth + 1);
    }
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
    0,
  );
  return out;
}

void _expectSame(List<Object?> grown, List<Object?> whole, String reason) {
  if (listEquals(grown, whole)) return;
  final length = min(grown.length, whole.length);
  var at = 0;
  while (at < length && grown[at] == whole[at]) {
    at++;
  }
  String around(List<Object?> all) =>
      all.sublist(max(0, at - 6), min(all.length, at + 3)).join('\n');
  fail(
    '$reason\n--- grown, from its element $at:\n${around(grown)}\n--- whole:\n${around(whole)}',
  );
}

Widget _view(
  String text, {
  Key? key,
  bool lineBreaks = false,
  bool scrolls = false,
}) => page(
  MarkdownView(
    text,
    lineBreaks: lineBreaks,
    scrolls: scrolls,
    onLink: (context, address, label) => _followed = '$address $label',
    // Every address, so that no press of the comparison opens the dialog.
    followsAlso: (_) => true,
  ),
  key: key,
  bare: scrolls,
);

/// Closes what a press of [_drawn] on an address that never reaches the app has shown, such as one half written.
Future<void> _closeAddress(WidgetTester tester) async {
  await tester.pumpAndSettle();
  tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .popUntil((route) => route.isFirst);
  await tester.pumpAndSettle();
}

/// Feeds [text] in pieces of [size] and compares what is drawn, and told a screen reader, with the whole text's at every step.
Future<void> _grow(
  WidgetTester tester,
  String text,
  int size, {
  bool lineBreaks = false,
}) async {
  final handle = tester.ensureSemantics();
  final steps = <int, (List<Object?>, List<Object?>)>{};
  for (var at = size; ; at += size) {
    if (at > text.length) at = text.length;
    await tester.pumpWidget(
      _view(
        text.substring(0, at),
        key: const Key('grown'),
        lineBreaks: lineBreaks,
      ),
    );
    // As where the text stops here: a definition whose line has not ended is used after a pause.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    steps[at] = (_drawn(tester), _told(tester));
    await _closeAddress(tester);
    if (at == text.length) break;
  }
  for (final MapEntry(key: at, value: (drawn, told)) in steps.entries) {
    // A key of its own, so the text is read whole and nothing is left of the one before.
    await tester.pumpWidget(
      _view(text.substring(0, at), key: ValueKey(at), lineBreaks: lineBreaks),
    );
    await tester.pumpAndSettle();
    final after =
        'in pieces of $size, after "${text.substring(0, at).replaceAll('\n', r'\n')}"';
    _expectSame(drawn, _drawn(tester), 'drawn $after');
    _expectSame(told, _told(tester), 'told $after');
    await _closeAddress(tester);
  }
  handle.dispose();
}

void main() {
  group('a growing text is read as the whole one:', () {
    for (final MapEntry(key: name, value: text) in samples.entries) {
      test(name, () {
        for (final size in [1, 7, 40]) {
          final grown = GrowingDocument();
          for (var at = size; ; at += size) {
            if (at > text.length) at = text.length;
            grown.update(text.substring(0, at));
            expect(
              _grownHtml(grown),
              _whole(text.substring(0, at)),
              reason: 'pieces of $size, at $at',
            );
            if (at == text.length) break;
          }
        }
      });
    }

    // The parser's own reading draws the first of two marks in a row as text.
    test('footnote marks in a row', () {
      const text =
          'One[^a][^b] and![^b][^a][^c].\n\n[^a]: x\n[^b]: y\n\n'
          'more[^c][^d][^none]\n\n[^c]: z\n\n[^d]: w\n\nend[^d][^a][^a]';
      final whole = GrowingDocument()..update(text);
      expect(
        RegExp('class="footnote-ref"').allMatches(_grownHtml(whole)),
        hasLength(10),
      );
      for (final size in [1, 7, 40]) {
        final grown = GrowingDocument();
        for (var at = size; ; at += size) {
          if (at > text.length) at = text.length;
          grown.update(text.substring(0, at));
          final read = GrowingDocument()..update(text.substring(0, at));
          expect(
            _grownHtml(grown),
            _grownHtml(read),
            reason: 'pieces of $size, at $at',
          );
          if (at == text.length) break;
        }
      }
    });

    test('every sample in one text', () {
      final grown = GrowingDocument();
      for (var at = 13; ; at += 13) {
        if (at > everySample.length) at = everySample.length;
        grown.update(everySample.substring(0, at));
        expect(
          _grownHtml(grown),
          _whole(everySample.substring(0, at)),
          reason: 'at $at',
        );
        if (at == everySample.length) break;
      }
    });

    test('a definition used many times leads as far grown as whole', () {
      for (final (length, times) in [(100, 1100), (2000, 60)]) {
        final text =
            '[d]: https://e.test/${'a' * length}\n\n${'[x][d]\n\n' * times}';
        final grown = GrowingDocument();
        for (var at = 997; ; at += 997) {
          if (at > text.length) at = text.length;
          grown.update(text.substring(0, at));
          if (at == text.length) break;
        }
        expect(_grownHtml(grown), _whole(text), reason: '$length x $times');
      }
    });

    test('a late definition holds no more than the limit', () {
      final grown = GrowingDocument()..update('x [a]\n\n' * 2000);
      final watch = Stopwatch()..start();
      grown.update('${'x [a]\n\n' * 2000}[a]: /${'a' * 10000}\n');
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
      final held = RegExp('href="([^"]*)"')
          .allMatches(_grownHtml(grown))
          .fold(0, (sum, match) => sum + match[1]!.length);
      expect(held, lessThanOrEqualTo(100000));
    });

    test('random texts grown in random pieces are read as the whole', () {
      final pieces = [
        'a ',
        'b',
        '\n',
        '\n\n',
        '[x] ',
        '[y][x] ',
        '[y] ',
        '![x] ',
        '[x]: /x\n',
        '[y]: https://e.test/${'a' * 9000}\n',
        '[^n] ',
        '[^m] ',
        '[^N] ',
        '[^n]',
        '[^m]',
        '!',
        '[^n]: note\n',
        '[^m]: more [x] [^n]\n',
        '[^o]: unused\n',
        '- ',
        '  ',
        '> ',
        '```\n',
        '    ',
        '# ',
        '|',
        '---\n',
        '<p>\n',
        '**',
        '`',
        '1. ',
      ];
      final random = Random(7);
      for (var round = 0; round < 800; round++) {
        final text = [
          for (var i = random.nextInt(40); i > 0; i--)
            pieces[random.nextInt(pieces.length)],
        ].join();
        final grown = GrowingDocument();
        for (var at = 0; at < text.length;) {
          // Longer pieces for a longer text, or the long definition takes the time.
          at = min(
            text.length,
            at + 1 + random.nextInt(14 + text.length ~/ 30),
          );
          grown.update(text.substring(0, at));
        }
        grown.update(text);
        final whole = GrowingDocument()..update(text);
        expect(_grownHtml(grown), _grownHtml(whole), reason: jsonEncode(text));
      }
    });

    test('of two footnotes with one label, the first is drawn', () {
      for (final text in [
        'a[^n]\n\n[^n]: one\n[^n]: two\n\nend',
        'a[^n]\n\n[^n]: one\n\n[^n]: two\n\nend',
        'a[^n]\n\n[^n]: one\n[^n]: two',
      ]) {
        final grown = GrowingDocument()..update(text);
        expect(_grownHtml(grown), _whole(text), reason: jsonEncode(text));
      }
    });

    test('a definition in a quote or a list waits for its line to end', () {
      for (final text in [
        '> see [a]\n>\n> [a]:\n> https://e.test/pa',
        '> > see [a]\n> >\n> > [a]:\n> > https://e.test/pa',
        '- see [a]\n\n  [a]:\n  https://e.test/pa',
        '> [a]\n>\n> [a]: https://e.test/pa',
      ]) {
        final grown = GrowingDocument()..update(text, growing: true);
        expect(grown.holding, isTrue, reason: jsonEncode(text));
        expect(
          _grownHtml(grown),
          isNot(contains('href')),
          reason: jsonEncode(text),
        );
      }
    });

    test('a text that is replaced or shortened starts over', () {
      for (final (before, after) in [
        ('one\n\n[a]\n\n[a]: /x\n\nend', 'two\n\n[a]\n\nend'),
        ('one\n\ntwo\n\nthree', 'one\n\nt'),
        ('one\n\ntwo', ''),
        ('', 'one\n\ntwo'),
      ]) {
        final grown = GrowingDocument()
          ..update(before)
          ..update(after);
        expect(
          _grownHtml(grown),
          _whole(after),
          reason: 'from "$before" to "$after"',
        );
      }
    });

    test('a piece reads one part, or two when it closes one', () {
      final text = answer(6000);
      final grown = GrowingDocument();
      var before = 0;
      for (var at = 40; at < text.length; at += 40) {
        grown.update(text.substring(0, at));
        // A piece of 40 characters holds the start of at most a few blocks.
        expect(
          grown.partsRead - before,
          inInclusiveRange(1, 5),
          reason: 'at $at',
        );
        before = grown.partsRead;
      }
      grown.update(text.substring(0, grown.text.length));
      expect(
        grown.partsRead,
        before,
        reason: 'the same text is not read again',
      );
    });

    test('a definition reads again only the parts that name it', () {
      const text = 'names [a]\n\nnames nothing\n\nnames [b]\n\nend\n';
      final grown = GrowingDocument()..update(text);
      final parts = [...grown.parts];
      final before = grown.partsRead;
      grown.update('$text\n[a]: /x\n');
      expect(grown.parts[1], same(parts[1]));
      expect(grown.parts[2], same(parts[2]));
      expect(grown.parts[0], isNot(same(parts[0])));
      expect(
        grown.partsRead - before,
        3,
        reason: 'the one that names it, the one that was open and the new one',
      );
    });
  });

  group('a growing text is drawn as the whole one:', () {
    for (final MapEntry(key: name, value: text) in samples.entries) {
      testWidgets(name, (tester) async {
        await _grow(tester, text, 7);
      });
    }

    testWidgets('line breaks that stay', (tester) async {
      await _grow(
        tester,
        'see one\nand two\n\n- three\n\n- four\n\nlast',
        3,
        lineBreaks: true,
      );
    });
  });

  testWidgets('a closed block keeps its widgets as the text grows', (
    tester,
  ) async {
    const text = 'names [a]\n\nnames nothing\n\nnames [b]\n\nend\n';
    await tester.pumpWidget(_view(text));
    final plain = tester.widget(prose('names nothing'));
    final other = tester.widget(prose('names [b]'));
    await tester.pumpWidget(_view('$text\nmore\n\n[a]: /x\n'));
    expect(prose('names [a]'), findsNothing);
    expect(tester.widget(prose('names nothing')), same(plain));
    expect(tester.widget(prose('names [b]')), same(other));
  });

  group('a long block is cut where it stays as it grows:', () {
    List<String> stretches(String text) {
      final read = GrowingDocument()..update(text);
      return [
        for (final block in read.blocks)
          // The paragraph that refers to the footnotes changes as they are defined.
          if (block is! md.Element || block.tag != 'p')
            for (final slice in prepare(block, words: [], lineBreaks: false))
              slice.node.textContent,
      ];
    }

    for (final (name, head, line) in [
      ('a list', '', '- item\n'),
      ('a loose list', '', '- item\n\n  more\n\n'),
      ('a list in one item', '- one\n', '  - below\n'),
      ('a list in a quote', '', '> - item\n'),
      ('paragraphs in a quote', '', '> said\n>\n'),
      ('quotes and lists', '', '- item\n\n  > said\n  >\n  > - below\n\n'),
      ('a quote in a quote', '> first\n>\n', '> > said\n> >\n'),
      ('a table in a list', '', '- item\n\n  |h|\n  |-|\n${'  |c|\n' * 30}\n'),
      (
        'footnotes',
        '${[for (var i = 0; i < 200; i++) '[^$i]'].join(' ')}\n\n',
        '',
      ),
    ]) {
      test(name, () {
        var before = <String>[];
        for (var n = 1; n <= 200; n++) {
          final text = line.isEmpty
              ? head + [for (var i = 0; i < n; i++) '[^$i]: note\n'].join()
              : head + line * n;
          final now = stretches(text);
          expect(now.length, greaterThanOrEqualTo(before.length), reason: '$n');
          for (final (k, stretch) in before.indexed) {
            expect(
              now[k],
              k < before.length - 1 ? stretch : startsWith(stretch),
              reason: 'stretch $k at $n',
            );
          }
          before = now;
        }
        expect(before.length, greaterThan(1));
      });
    }

    for (final (name, quote) in [('a list', ''), ('a list in a quote', '> ')]) {
      testWidgets('$name keeps the focus on a link of it', (tester) async {
        String list(int items) => [
          for (var i = 1; i <= items; i++)
            '$quote- ${i == 60 ? '[sixty](https://e.test/60)' : 'item'}',
        ].join('\n');
        await tester.pumpWidget(_view(list(75)));
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        await tester.pumpWidget(_view(list(76)));
        await tester.pumpAndSettle();
        _followed = null;
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(_followed, 'https://e.test/60 sixty');
      });
    }

    testWidgets('a press on an item that gets more in it is kept', (
      tester,
    ) async {
      final text = '${'- item\n' * 99}- [last](https://e.test/last)';
      await tester.pumpWidget(_view(text));
      await tester.ensureVisible(prose('last'));
      await tester.pumpAndSettle();
      final press = await tester.startGesture(
        placeOfWords(tester, 'last').center,
      );
      _followed = null;
      await tester.pumpWidget(_view('$text\n  - a\n  - b'));
      await press.up();
      await tester.pump();
      expect(_followed, 'https://e.test/last last');
    });
  });

  testWidgets('the wait follows what a step took, up to some seconds', (
    tester,
  ) async {
    var now = DateTime(2026);
    var cost = const Duration(milliseconds: 100);
    final words = [
      MarkdownWords(
        pattern: RegExp('M'),
        address: (_) {
          now = now.add(cost);
          return 'app:m';
        },
      ),
    ];
    Widget view(String text) => page(MarkdownView(text, words: words));
    await withClock(Clock(() => now), () async {
      await tester.pumpWidget(view('M one'));
      await tester.pumpWidget(view('M one two'));
      await tester.pumpWidget(view('M one two three'));
      expect(shown(tester), ['M one two'], reason: 'that step was slow');
      await tester.pump(const Duration(milliseconds: 250));
      expect(shown(tester), ['M one two'], reason: 'a few times as long');
      cost = const Duration(milliseconds: 1800);
      await tester.pump(const Duration(seconds: 6));
      expect(shown(tester), ['M one two three']);
      await tester.pumpWidget(view('M one two three four'));
      expect(shown(tester), ['M one two three']);
      await tester.pump(const Duration(seconds: 5));
      expect(shown(tester), ['M one two three four'], reason: 'no longer');
    });
  });

  testWidgets('a half of a character at the end of a piece throws nothing', (
    tester,
  ) async {
    const text = 'a \u{1F600} and `\u{1F600}`\n\n```\n\u{1F600}\n```';
    for (var at = 1; at <= text.length; at++) {
      await tester.pumpWidget(_view(text.substring(0, at)));
      expect(tester.takeException(), isNull, reason: 'at $at');
    }
    expect(shown(tester), ['a \u{1F600} and \u{1F600}', '\u{1F600}']);
  });

  testWidgets('a link in a closed block is followed with the callback of now', (
    tester,
  ) async {
    final followed = <String>[];
    Widget view(String text, String name) => page(
      MarkdownView(
        text,
        onLink: (context, address, label) =>
            followed.add('$name $address $label'),
      ),
    );
    const text = '[open it](https://example.org/x)\n\nmiddle\n\nand';
    await tester.pumpWidget(view(text, 'old'));
    await tester.pumpWidget(view('$text more', 'new'));
    await tapWords(tester, 'open it');
    expect(followed, ['new https://example.org/x open it']);
  });

  for (final (name, middle, more, copied) in [
    ('as the text grows', '- item', ' grows.\n\nAnd on', 'item'),
    (
      'when a definition reads one of them again',
      '[item][a]',
      '\n\n[a]: /x\n',
      'item',
    ),
  ]) {
    testWidgets('what is selected in closed blocks stays selected $name', (
      tester,
    ) async {
      final copies = Copies(tester);
      final text =
          'First one.\n\n$middle\n\nSecond one.\n\nThird one.\n\nFourth';
      await tester.pumpWidget(_view(text));
      await dragOver(tester, prose('First one.'), prose('Second one.'));
      await tester.pumpWidget(_view('$text$more'));
      await tester.pumpAndSettle();
      await copyKeys(tester);
      expect(copies.last, 'First one.\n$copied\nSecond one.');
    });
  }

  testWidgets('a sideways scroll in a code block stays as the text grows', (
    tester,
  ) async {
    final long = 'x = ${'abc ' * 200}';
    ScrollPosition sideways() => tester
        .state<ScrollableState>(
          find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.right,
          ),
        )
        .position;
    for (final (open, more) in [
      ('', ' and more'),
      ('\n```\n\nafter', ' and more'),
      ('\n```\n\nafter', ' and a note[^1]\n\n[^1]: the note'),
    ]) {
      await tester.pumpWidget(_view('before\n\n```\n$long$open'));
      sideways().jumpTo(300);
      await tester.pump();
      await tester.pumpWidget(_view('before\n\n```\n$long$open$more'));
      await tester.pump(const Duration(seconds: 3));
      expect(sideways().pixels, 300);
      await tester.pumpWidget(const SizedBox());
    }
  });

  group('a long text', () {
    final many = [for (var i = 0; i < 2000; i++) 'paragraph $i'].join('\n\n');

    testWidgets('that scrolls builds only what is in view', (tester) async {
      await tester.pumpWidget(_view(many, scrolls: true));
      expect(prose('paragraph 0'), findsOneWidget);
      expect(prose('paragraph 1999'), findsNothing);
      expect(shown(tester).length, lessThan(100));
      final first = tester.widget(prose('paragraph 0'));
      await tester.pumpWidget(_view('$many\n\nmore', scrolls: true));
      expect(tester.widget(prose('paragraph 0')), same(first));
    });

    testWidgets('keeps its place as it grows', (tester) async {
      await tester.pumpWidget(_view(many, scrolls: true));
      await tester.drag(prose('paragraph 3'), const Offset(0, -400));
      await tester.pumpAndSettle();
      final at = tester.getTopLeft(prose('paragraph 20'));
      await tester.pumpWidget(_view('$many\n\nmore', scrolls: true));
      expect(tester.getTopLeft(prose('paragraph 20')), at);
    });

    testWidgets('as a sliver of an app\'s own list', (tester) async {
      await tester.pumpWidget(
        page(
          CustomScrollView(
            slivers: [
              const SliverToBoxAdapter(child: Text('above')),
              SliverMarkdown(many),
            ],
          ),
          bare: true,
        ),
      );
      expect(prose('paragraph 0'), findsOneWidget);
      expect(prose('paragraph 1999'), findsNothing);
      expect(shown(tester, find.byType(SliverMarkdown)).length, lessThan(100));
    });

    testWidgets('that does not scroll is all built', (tester) async {
      await tester.pumpWidget(_view(many));
      expect(prose('paragraph 1999'), findsOneWidget);
    });
  });
}
