// What the reader draws of each kind of block, what is copied from it and what a screen reader is told of it.
import 'dart:ui' show CheckedState, PointerDeviceKind;

import 'package:caney/caney.dart';
import 'package:caney/markdown.dart';
import 'package:caney/src/markdown/room.dart';
import 'package:caney/src/markdown/scope.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../shell/text_support.dart';
import 'support.dart';

Future<void> _show(
  WidgetTester tester,
  String text, {
  ThemeData? theme,
  double? width,
  TextDirection? direction,
}) => tester.pumpWidget(
  page(MarkdownView(text), theme: theme, width: width, direction: direction),
);

List<SemanticsData> _nodes(WidgetTester tester) {
  final nodes = <SemanticsData>[];
  void visit(SemanticsNode node) {
    nodes.add(node.getSemanticsData());
    for (final child in node.debugListChildrenInOrder(
      DebugSemanticsDumpOrder.traversalOrder,
    )) {
      visit(child);
    }
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return nodes;
}

SemanticsData _node(WidgetTester tester, String label) =>
    _nodes(tester).singleWhere((data) => data.label == label);

/// The scroll bars of the reader's own blocks: a desktop's page has one too.
Finder _bars() => find.descendant(
  of: find.byType(MarkdownView),
  matching: find.byType(Scrollbar),
);

void main() {
  group('blocks:', () {
    testWidgets('headings are larger than the body, each level as it is', (
      tester,
    ) async {
      await _show(
        tester,
        '# one\n\n## two\n\n### three\n\n#### four\n\n##### five\n\n###### six\n\nbody',
      );
      final sizes = [
        for (final words in [
          'one',
          'two',
          'three',
          'four',
          'five',
          'six',
          'body',
        ])
          styleOf(tester, words).fontSize!,
      ];
      expect(sizes[0], greaterThan(sizes[1]));
      expect(sizes[1], greaterThan(sizes[2]));
      expect(sizes[0], greaterThan(sizes[6]));
      expect(styleOf(tester, 'six').fontWeight, FontWeight.w600);
    });

    testWidgets('emphasis, struck text and code are in their styles', (
      tester,
    ) async {
      await _show(tester, '*slanted* **heavy** ~~gone~~ `written`');
      expect(shown(tester), ['slanted heavy gone written']);
      expect(styleOf(tester, 'slanted').fontStyle, FontStyle.italic);
      expect(styleOf(tester, 'heavy').fontWeight, FontWeight.bold);
      expect(styleOf(tester, 'gone').decoration, TextDecoration.lineThrough);
      expect(styleOf(tester, 'written').fontFamily, 'monospace');
    });

    testWidgets('a line break in a paragraph is a space, or stays', (
      tester,
    ) async {
      await tester.pumpWidget(page(const MarkdownView('one\ntwo  \nthree')));
      expect(shown(tester), ['one two\nthree']);
      await tester.pumpWidget(
        page(const MarkdownView('one\ntwo', lineBreaks: true)),
      );
      expect(shown(tester), ['one\ntwo']);
    });

    testWidgets('HTML is shown as the text it is', (tester) async {
      await _show(
        tester,
        'a <b>bold</b>\n\n<script>\nalert(1)\n</script>\n\n<img src="x">',
      );
      expect(shown(tester), [
        'a <b>bold</b>',
        '<script>\nalert(1)\n</script>',
        '<img src="x">',
      ]);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('lists are nested, numbered from their start and marked', (
      tester,
    ) async {
      await _show(tester, '- a\n  - b\n- c\n\n7. seven\n8. eight');
      expect(shown(tester), [
        '•',
        'a',
        '–',
        'b',
        '•',
        'c',
        '7.',
        'seven',
        '8.',
        'eight',
      ]);
      expect(
        tester.getTopLeft(prose('b')).dx,
        greaterThan(tester.getTopLeft(prose('a')).dx),
      );
    });

    testWidgets('a task shows whether it is done', (tester) async {
      await _show(tester, '- [ ] to do\n- [x] done\n\n  and more\n- plain');
      expect(find.byIcon(Icons.check_box_outline_blank), findsOneWidget);
      expect(find.byIcon(Icons.check_box_outlined), findsOneWidget);
      expect(shown(tester), ['to do', 'done', 'and more', '•', 'plain']);
    });

    testWidgets('a quote has a bar at its start side', (tester) async {
      for (final direction in TextDirection.values) {
        // A paragraph runs the way of its own letters: words of each way.
        final (outside, inside, deepest) = direction == TextDirection.ltr
            ? ('out', 'in', 'deeper')
            : (
                '\u05D7\u05D5\u05E5',
                '\u05D1\u05EA\u05D5\u05DA',
                '\u05E2\u05DE\u05D5\u05E7',
              );
        await _show(
          tester,
          '$outside\n\n> $inside\n> > $deepest',
          direction: direction,
        );
        final out = tester.getRect(prose(outside));
        final quoted = tester.getRect(prose(inside));
        final deeper = tester.getRect(prose(deepest));
        if (direction == TextDirection.ltr) {
          expect(quoted.left, greaterThan(out.left));
          expect(deeper.left, greaterThan(quoted.left));
        } else {
          expect(quoted.right, lessThan(out.right));
          expect(deeper.right, lessThan(quoted.right));
        }
      }
    });

    testWidgets('a table wider than the view scrolls sideways', (tester) async {
      final header = [for (var i = 0; i < 12; i++) 'column $i'].join(' | ');
      final rule = [for (var i = 0; i < 12; i++) '---'].join('|');
      final row = [for (var i = 0; i < 12; i++) 'value $i'].join(' | ');
      await _show(tester, '| $header |\n|$rule|\n| $row |', width: 320);
      expect(tester.takeException(), isNull);
      final before = tester.getTopLeft(prose('column 0')).dx;
      await tester.drag(prose('column 0'), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(prose('column 0')).dx, lessThan(before - 100));
    });

    testWidgets('a narrow table is as wide as its words', (tester) async {
      await _show(tester, '| a | b |\n|--|--|\n| 1 | 2 |', width: 600);
      expect(tester.getSize(find.byType(Table)).width, lessThan(200));
    });

    // Each bar makes layers, which every frame of a growing text pays for.
    testWidgets('only a block wider than its place has a scroll bar', (
      tester,
    ) async {
      const table = '\n\n|a|\n|-|\n|b|';
      await _show(tester, '```\nshort\n```$table', width: 320);
      await tester.pumpAndSettle();
      expect(_bars(), findsNothing);
      await _show(tester, '```\n${'long ' * 40}\n```$table', width: 320);
      await tester.pumpAndSettle();
      expect(_bars(), findsOneWidget);
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('the bar of a block that grew wide is dragged by the mouse', (
      tester,
    ) async {
      await _show(tester, '```\nshort\n', width: 320);
      await tester.pumpAndSettle();
      await _show(tester, '```\nshort\n${'long ' * 40}', width: 320);
      await tester.pumpAndSettle();
      final position = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(MarkdownView),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      final thumb = tester.getRect(_bars()).bottomLeft + const Offset(20, -3);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(thumb);
      await tester.pumpAndSettle();
      await mouse.down(thumb);
      await mouse.moveBy(const Offset(60, 0));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(0));
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('what is selected in a block stays as its place narrows', (
      tester,
    ) async {
      final copies = Copies(tester);
      Widget view(double width) => page(
        const SelectionArea(
          child: MarkdownView('```\nshort line and quite some more of it\n```'),
        ),
        width: width,
      );
      await tester.pumpWidget(view(700));
      await tester.pumpAndSettle();
      final words = placeOfWords(tester, 'short');
      final held = await tester.startGesture(
        Offset(words.left + 1, words.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await held.moveTo(Offset(words.right - 1, words.center.dy));
      await tester.pump();
      await held.up();
      await tester.pumpAndSettle();
      await tester.pumpWidget(view(200));
      await tester.pumpAndSettle();
      await copyKeys(tester);
      expect(copies.last, 'short');
    });

    testWidgets('a table of thousands of cells is written as lines', (
      tester,
    ) async {
      final text = '| a | b |\n|--|--|\n${'| *c* | d |\n' * 1500}';
      await tester.pumpWidget(
        page(MarkdownView(text, scrolls: true), bare: true),
      );
      expect(find.byType(Table), findsNothing);
      expect(shown(tester).single, startsWith('a | b\nc | d\nc | d\n'));
    });

    testWidgets('footnotes are numbered and drawn at the end', (tester) async {
      await _show(tester, 'one[^b] two[^a]\n\n[^a]: second\n[^b]: first');
      expect(shown(tester), ['one1 two2', '1.', 'first', '2.', 'second']);
    });

    for (final (name, text, drawn) in [
      ('two in a row are two', 'one[^a][^b]', 'one12'),
      ('three in a row are three', 'one[^a][^b][^c]', 'one123'),
      ('four, one of them again', 'one[^a][^b][^a][^c]', 'one1213'),
      ('two after an exclamation mark', 'one![^a][^b]', 'one!12'),
      ('one before a mark of nothing', 'one[^a][^z]', 'one1[^z]'),
      ('one after a mark of nothing', 'one[^z][^a][^b]', 'one[^z]12'),
      ('two in emphasis', '*[^a][^b]* **x[^c][^a]**', '12 x31'),
    ]) {
      testWidgets('footnote marks: $name', (tester) async {
        await _show(tester, '$text\n\n[^a]: first\n[^b]: second\n[^c]: third');
        expect(shown(tester).first, drawn);
      });
    }

    testWidgets('a rule is a line across', (tester) async {
      await _show(tester, 'a\n\n---\n\nb', width: 500);
      expect(tester.getSize(find.byType(Divider)).width, 500);
    });
  });

  group('narrow and long:', () {
    Future<void> narrow(
      WidgetTester tester,
      String text, {
      required double width,
      double scale = 1,
    }) => tester.pumpWidget(
      page(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: MarkdownView(text),
          ),
        ),
        width: width,
      ),
    );

    for (final (name, text, width, scale) in [
      (
        'long numbers',
        '999999999. one\n           999999999. two\n                      999999999. deepest words',
        360.0,
        1.0,
      ),
      (
        'many levels',
        [for (var i = 0; i < 12; i++) '${'  ' * i}- deepest words $i']
            .join('\n'),
        160.0,
        2.0,
      ),
      ('many quotes', '${'>' * 12} deepest words', 160.0, 2.0),
    ]) {
      testWidgets('words keep a width under $name', (tester) async {
        await narrow(tester, text, width: width, scale: scale);
        expect(tester.takeException(), isNull);
        final words = tester.getSize(prose(RegExp(r'deepest words( 11)?$')));
        expect(words.width, greaterThanOrEqualTo(64));
      });
    }

    testWidgets('numbers and task boxes are drawn at every level', (
      tester,
    ) async {
      await narrow(
        tester,
        [for (var i = 0; i < 11; i++) '${'  ' * i}- [x] level $i'].join('\n'),
        width: 700,
      );
      expect(find.byIcon(Icons.check_box_outlined), findsNWidgets(11));
      await narrow(
        tester,
        [for (var i = 0; i < 11; i++) '${'   ' * i}1. level $i'].join('\n'),
        width: 700,
      );
      expect(shown(tester).where((text) => text == '1.'), hasLength(11));
    });

    testWidgets('a long list keeps its items as it grows', (tester) async {
      final items = [for (var i = 1; i <= 400; i++) '$i. item $i'].join('\n');
      Widget view(String text) =>
          page(MarkdownView(text, scrolls: true), bare: true);
      await tester.pumpWidget(view(items));
      final third = prose(RegExp(r'^item 3$'));
      final first = tester.widget(third);
      expect(shown(tester).length, lessThan(200));
      await tester.pumpWidget(view('$items\n401. one more'));
      await tester.pump(const Duration(seconds: 3));
      expect(tester.widget(third), same(first));
      // The numbers go on where a list is cut.
      await tester.scrollUntilVisible(prose('item 120'), 400);
      expect(shown(tester), containsAllInOrder(['119.', 'item 119', '120.']));
    });
  });

  group('a long block in stretches:', () {
    String items(String marker, String between) =>
        [for (var i = 1; i <= 160; i++) '${marker}item $i.'].join(between);
    final notes =
        '${[for (var i = 1; i <= 160; i++) '[^$i]'].join(' ')}\n\n'
        '${[for (var i = 1; i <= 160; i++) '[^$i]: item $i.'].join('\n')}';

    for (final (name, text) in [
      ('a tight list in a loose item', '- head\n\n${items('  - ', '\n')}'),
      ('a tight list in a quote', items('> - ', '\n')),
      ('a loose list in a tight item', '- head\n${items('  - ', '\n\n')}'),
      ('paragraphs in a quote', items('> ', '\n>\n')),
      ('the footnotes', notes),
    ]) {
      testWidgets('$name steps over a seam as within', (tester) async {
        await tester.pumpWidget(page(MarkdownView(text)));
        final tops = [
          for (var i = 1; i <= 160; i++) placeOfWords(tester, 'item $i.').top,
        ];
        expect({
          for (var i = 1; i < tops.length; i++)
            (tops[i] - tops[i - 1]).roundToDouble(),
        }, hasLength(1));
        // A quote's bar goes on through each seam.
        final bars = [
          for (final element in find.byType(Quoted).evaluate())
            element.renderObject! as RenderBox,
        ];
        for (var i = 1; i < bars.length; i++) {
          expect(
            bars[i].localToGlobal(Offset.zero).dy,
            bars[i - 1].localToGlobal(Offset(0, bars[i - 1].size.height)).dy,
          );
        }
      });
    }
  });

  testWidgets(
    'a place of scrolling is kept under no name that holds the text',
    (tester) async {
      for (final view in <Widget>[
        const MarkdownView('```\nx\n```'),
        const CustomScrollView(slivers: [SliverMarkdown('```\nx\n```')]),
      ]) {
        await tester.pumpWidget(page(view, bare: true));
        final scope = tester.widget<ReaderScope>(find.byType(ReaderScope));
        expect(scope.place.runtimeType, Object);
      }
    },
  );

  group('code:', () {
    const code = 'if (a) {\n    b();\n\n}';

    testWidgets('a block keeps its text and copies it with its button', (
      tester,
    ) async {
      final copies = Copies(tester);
      await _show(tester, '```dart\n$code\n```');
      expect(shown(tester), [code]);
      await tester.tap(find.byTooltip('Copy the code'));
      await tester.pump();
      expect(copies.all, [code]);
      expect(find.byTooltip('Copied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.byTooltip('Copy the code'), findsOneWidget);
    });

    testWidgets('a long line scrolls sideways and does not wrap', (
      tester,
    ) async {
      await _show(tester, '```\n${'word ' * 100}end\n```', width: 300);
      final text = tester.getSize(prose('word word'));
      expect(text.width, greaterThan(1000));
      expect(text.height, lessThan(30));
      final before = tester.getTopLeft(prose('word word')).dx;
      // The middle of the line is far outside the view.
      await tester.dragFrom(
        tester.getTopLeft(prose('word word')) + const Offset(150, 8),
        const Offset(-100, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(prose('word word')).dx, lessThan(before - 50));
    });

    testWidgets('has no button where the app wants none', (tester) async {
      await tester.pumpWidget(
        page(const MarkdownView('```\nx\n```', copyCode: false)),
      );
      expect(find.byType(IconButton), findsNothing);
    });

    testWidgets('is coloured by what the app gives', (tester) async {
      final asked = <(String, String?)>[];
      await tester.pumpWidget(
        page(
          MarkdownView(
            '```dart\nvar a;\n```\n\n    indented\n\nand `inline`',
            code: (context, code, info, style) {
              asked.add((code, info));
              return TextSpan(
                text: code,
                style: const TextStyle(color: Color(0xffff0000)),
              );
            },
          ),
        ),
      );
      expect(asked, [('var a;', 'dart'), ('indented', null)]);
      expect(styleOf(tester, 'var a;').color, const Color(0xffff0000));
      expect(styleOf(tester, 'var a;').fontFamily, 'monospace');
    });

    testWidgets('is read left to right in a text that goes the other way', (
      tester,
    ) async {
      await _show(
        tester,
        'x\n\n```\na = 1;\n```',
        direction: TextDirection.rtl,
      );
      expect(
        tester.renderObject<RenderParagraph>(prose('a = 1;')).textDirection,
        TextDirection.ltr,
      );
    });
  });

  group('pictures:', () {
    testWidgets('a picture is its words, and nothing is fetched', (
      tester,
    ) async {
      await _show(
        tester,
        '![a chart](https://example.org/c.png) ![](https://example.org/d.png)',
      );
      expect(shown(tester), ['a chart Picture']);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('the app draws one it gives leave for', (tester) async {
      final asked = <(String, String)>[];
      await tester.pumpWidget(
        page(
          MarkdownView(
            '![one](app:one) ![two](app:two)',
            picture: (context, address, alt) {
              asked.add((address, alt));
              return alt == 'one'
                  ? const SizedBox(key: Key('drawn'), width: 20, height: 20)
                  : null;
            },
          ),
        ),
      );
      expect(asked, [('app:one', 'one'), ('app:two', 'two')]);
      expect(find.byKey(const Key('drawn')), findsOneWidget);
      expect(shown(tester).single, contains('two'));
    });
  });

  group('right to left:', () {
    testWidgets('a paragraph takes the direction of its first strong letter', (
      tester,
    ) async {
      for (final ambient in TextDirection.values) {
        await _show(
          tester,
          '12. \u05d0\u05d1\n\n\u0645\u0631\u062d\u0628\u0627 words\n\n"words" \u05d0\n\n123',
          direction: ambient,
        );
        TextDirection of(String text) =>
            tester.renderObject<RenderParagraph>(prose(text)).textDirection;
        expect(of('\u05d0\u05d1'), TextDirection.rtl);
        expect(of('\u0645\u0631\u062d\u0628\u0627'), TextDirection.rtl);
        expect(of('"words"'), TextDirection.ltr);
        expect(of('123'), ambient);
      }
    });
  });

  group('copying:', () {
    testWidgets('a block a line, cells by tab, marks left out, code as it is', (
      tester,
    ) async {
      final copies = Copies(tester);
      await _show(
        tester,
        '# Title\n\nSome **words**\nhere.\n\n- one\n- [x] two\n\n3. three\n\n'
        '| a | b |\n|--|--|\n| c | d |\n\n```\n  x\n\ty\n\nz\n```\n\n> said\n\n---\n\n<b>',
      );
      await dragOver(tester, prose('Title'), prose('<b>'));
      await copyKeys(tester);
      expect(
        copies.last,
        'Title\nSome words here.\none\ntwo\nthree\na\tb\nc\td\n  x\n\ty\n\nz\nsaid\n<b>',
      );
    });

    testWidgets('nothing where the app wants no text selected', (tester) async {
      final copies = Copies(tester);
      await tester.pumpWidget(
        page(
          const SelectableTextArea(
            child: MarkdownView('words', selectableText: false),
          ),
        ),
      );
      expect(await dragCopy(tester, copies, prose('words')), isNull);
    });

    testWidgets('in the area above where there is one', (tester) async {
      final copies = Copies(tester);
      await tester.pumpWidget(
        page(
          const SelectableTextArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text('above'), MarkdownView('below')],
            ),
          ),
        ),
      );
      expect(
        await dragCopy(tester, copies, find.text('above'), prose('below')),
        'above\nbelow',
      );
    });
  });

  test('plainMarkdown is the words shown, a block to a line', () {
    expect(
      plainMarkdown(
        '# A *title*\n\nand [a link](https://example.org) ![alt](x)\nmore\n\n- [x] one\n- two\n\n'
        '| a | b |\n|--|--|\n| c | d |\n\n```\ncode\n```\n\n<i>x</i>\n\nn[^1]\n\n[^1]: note\u200b',
      ),
      'A title\nand a link alt more\none\ntwo\na\tb\nc\td\ncode\n<i>x</i>\nn1\nnote<U+200B>',
    );
  });

  group('a screen reader hears', () {
    testWidgets('headings with their level', (tester) async {
      final handle = tester.ensureSemantics();
      await _show(tester, '# one\n\n### three\n\nbody');
      expect(_node(tester, 'one').headingLevel, 1);
      expect(_node(tester, 'one').flagsCollection.isHeader, isTrue);
      expect(_node(tester, 'three').headingLevel, 3);
      expect(_node(tester, 'body').headingLevel, 0);
      handle.dispose();
    });

    testWidgets('lists, their items, and whether a task is done', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _show(tester, '- a\n- b\n\n- [x] done\n- [ ] not');
      final roles = [for (final data in _nodes(tester)) data.role];
      expect(roles.where((role) => role == SemanticsRole.list), hasLength(1));
      expect(
        roles.where((role) => role == SemanticsRole.listItem),
        hasLength(4),
      );
      final checked = [
        for (final data in _nodes(tester))
          if (data.flagsCollection.isChecked != CheckedState.none)
            data.flagsCollection.isChecked,
      ];
      expect(checked, [CheckedState.isTrue, CheckedState.isFalse]);
      handle.dispose();
    });

    testWidgets('a table as rows', (tester) async {
      final handle = tester.ensureSemantics();
      await _show(tester, '| a | b |\n|--|--|\n| c | d |');
      final roles = [for (final data in _nodes(tester)) data.role];
      expect(roles, contains(SemanticsRole.table));
      expect(roles.where((role) => role == SemanticsRole.row), hasLength(2));
      expect(
        roles.where((role) => role == SemanticsRole.columnHeader),
        hasLength(2),
      );
      expect(roles.where((role) => role == SemanticsRole.cell), hasLength(2));
      handle.dispose();
    });

    testWidgets('a footnote\'s number as one', (tester) async {
      final handle = tester.ensureSemantics();
      await _show(tester, 'one[^a]\n\n[^a]: note');
      expect(
        _nodes(tester).map((data) => data.label).join('\n'),
        contains('Footnote 1'),
      );
      handle.dispose();
    });
  });

  group('the look:', () {
    testWidgets('a theme\'s style is taken, and the app\'s own over it', (
      tester,
    ) async {
      final theme = ThemeData(
        extensions: const [
          MarkdownStyle(
            body: TextStyle(fontSize: 30),
            code: TextStyle(fontSize: 11),
            headings: [TextStyle(fontSize: 50)],
            blockGap: 40,
          ),
        ],
      );
      await _show(tester, '# a\n\nb\n\n`c`', theme: theme);
      expect(styleOf(tester, 'a').fontSize, 50);
      expect(styleOf(tester, 'b').fontSize, 30);
      expect(styleOf(tester, 'c').fontSize, 11);
      expect(
        tester.getTopLeft(prose('c')).dy - tester.getBottomLeft(prose('b')).dy,
        40,
      );
      await tester.pumpWidget(
        page(
          const MarkdownView(
            'b',
            style: MarkdownStyle(body: TextStyle(fontSize: 12)),
          ),
          theme: theme,
        ),
      );
      expect(styleOf(tester, 'b').fontSize, 12);
    });

    test('a style is a theme extension', () {
      const a = MarkdownStyle(body: TextStyle(fontSize: 10), blockGap: 4);
      const b = MarkdownStyle(body: TextStyle(fontSize: 20), blockGap: 8);
      expect(a.lerp(b, .5).body!.fontSize, 15);
      expect(a.lerp(b, .5).blockGap, 6);
      expect(a.copyWith(blockGap: 2).body, a.body);
      expect(a.copyWith(), a);
      expect(a.copyWith().hashCode, a.hashCode);
    });
  });
}
