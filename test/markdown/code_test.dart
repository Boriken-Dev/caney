// Code in colours: how a line is read, and what a code block takes from the look.
import 'package:caney/appearance.dart';
import 'package:caney/caney.dart';
import 'package:caney/code.dart';
import 'package:caney/markdown.dart';
import 'package:caney/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Every kind of text on [line] in [language], as `text:kind`.
List<String> _kinds(String language, String line, [LexState state = 0]) {
  final (spans, _) = lexLine(languageForInfo(language)!, line, state);
  return [
    for (final span in spans)
      '${line.substring(span.start, span.end)}:${span.kind.name}',
  ];
}

void main() {
  group('the lexer', () {
    test('sorts a line into keywords, literals, numbers, strings, comments and types', () {
      expect(_kinds('rust', 'let x: Option<u8> = None; // none'), [
        'let:keyword',
        'Option:type',
        'u8:type',
        'None:literal',
        '// none:comment',
      ]);
      expect(_kinds('dart', "final a = 'it\\'s' + 3.5;"), [
        'final:keyword',
        "'it\\'s':string",
        '3.5:number',
      ]);
      expect(_kinds('python', '@app.route("/")'), ['@app:meta', '"/":string']);
      expect(_kinds('json', '{"a": [1, true, null], "b": "c"}'), [
        '"a":type',
        '1:number',
        'true:literal',
        'null:literal',
        '"b":type',
        '"c":string',
      ]);
      expect(_kinds('yaml', 'name: value # note'), [
        'name:type',
        '# note:comment',
      ]);
      expect(_kinds('toml', 'port = 8080'), ['port:type', '8080:number']);
      expect(_kinds('html', '<a href="x">'), ['a:keyword', '"x":string']);
      expect(_kinds('sql', 'SELECT id FROM t'), [
        'SELECT:keyword',
        'FROM:keyword',
      ]);
    });

    test('carries a block comment and a multiline string to the next line', () {
      final c = languageForInfo('c')!;
      final (first, open) = lexLine(c, 'int a; /* one', 0);
      expect(first.last.kind, CodeKind.comment);
      final (second, shut) = lexLine(c, 'two */ int b;', open);
      expect(second.first.kind, CodeKind.comment);
      expect(shut, 0);
      expect(_kinds('c', 'two */ int b;', open), [
        'two */:comment',
        'int:type',
      ]);

      final python = languageForInfo('python')!;
      final (_, inside) = lexLine(python, 'x = """start', 0);
      expect(inside, isNot(0));
      expect(
        lexLine(python, 'still inside', inside).$1.single.kind,
        CodeKind.string,
      );
      expect(lexLine(python, 'end""" + y', inside).$2, 0);
    });

    test('does not read a lifetime as a string, or a digit in a name', () {
      expect(_kinds('rust', "fn f<'a>(x: &'a str)"), [
        'fn:keyword',
        'str:type',
      ]);
      expect(_kinds('dart', 'var x2 = 7;'), ['var:keyword', '7:number']);
    });

    test(
      'names the language from a fence, a path or what the text starts with',
      () {
        expect(languageForInfo('rust')?.id, 'rust');
        expect(languageForInfo('{.py}')?.id, 'python');
        expect(languageForInfo('language-ts title="x"')?.id, 'typescript');
        expect(languageForInfo('JSON')?.id, 'json');
        expect(languageForInfo('klingon'), isNull);
        expect(languageForInfo(''), isNull);
        expect(languageForPath('/a/b/main.rs')?.id, 'rust');
        expect(languageForPath(r'C:\a\Dockerfile')?.id, 'shell');
        expect(languageForPath('notes.xyz'), isNull);
        expect(languageForPath('.gitignore')?.id, 'shell');
        expect(sniffLanguage('#!/usr/bin/env python3\nprint(1)')?.id, 'python');
        expect(sniffLanguage('#!/bin/bash\nls')?.id, 'shell');
        expect(sniffLanguage('{"a": 1}')?.id, 'json');
        expect(sniffLanguage('<?xml version="1.0"?><a/>')?.id, 'xml');
        expect(sniffLanguage('--- a/x\n+++ b/x\n@@ -1 +1 @@\n')?.id, 'diff');
        expect(sniffLanguage('just some words'), isNull);
      },
    );
  });

  test('a Lua block comment is one', () {
    final lua = languageForInfo('lua')!;
    final (spans, after) = lexLine(lua, 'x = 1 --[[ note ]] y = 2');
    expect(
      spans.where((span) => span.kind == CodeKind.comment).toList().join(),
      'CodeKind.comment[6,18)',
    );
    expect(after, 0);
    final (_, open) = lexLine(lua, '--[[ starts');
    final (inside, closed) = lexLine(lua, 'ends ]] z = 3', open);
    expect(inside.first.toString(), 'CodeKind.comment[0,7)');
    expect(closed, 0);
  });

  group('a code block', () {
    const rust = 'fn main() {\n    let x = 42; // answer\n    f("hi");\n}';
    const message =
        '```rust\n$rust\n```\n\n```\n{"a": 1}\n```\n\n```klingon\nfn nothing 7\n```';

    Widget view(MarkdownCode code, {ThemeData? theme}) =>
        page(MarkdownView(message, code: code), theme: theme);

    testWidgets('is coloured from each side of the look', (tester) async {
      for (final side in Brightness.values) {
        final theme = BasicLooks.neutral.theme(side);
        await tester.pumpWidget(view(codeColours(), theme: theme));
        await tester.pumpAndSettle();
        final look = theme.extension<LookTokens>()!;
        expect(styleOf(tester, 'fn').color, look.accent);
        expect(styleOf(tester, '42').color, look.warning);
        expect(styleOf(tester, '"hi"').color, look.success);
        expect(styleOf(tester, '// answer').color, look.muted);
        expect(styleOf(tester, '// answer').fontStyle, FontStyle.italic);
        // A block that names no language is read by how it begins.
        expect(styleOf(tester, '1').color, look.warning);
        // A language nobody knows is plain.
        expect(shown(tester).last, 'fn nothing 7');
        expect(styleOf(tester, 'fn nothing 7').color, look.text);
      }
    });

    testWidgets('keeps its text, line by line', (tester) async {
      await tester.pumpWidget(view(codeColours()));
      expect(shown(tester).first, rust);
    });

    testWidgets('takes an app\'s colours for the kinds it names', (
      tester,
    ) async {
      const red = Color(0xffaa0000);
      await tester.pumpWidget(
        view(codeColours(colors: const {CodeKind.keyword: red})),
      );
      expect(styleOf(tester, 'fn').color, red);
      expect(styleOf(tester, 'let').color, red);
      expect(styleOf(tester, '42').color, isNot(red));
    });

    testWidgets('is plain past the limit', (tester) async {
      await tester.pumpWidget(view(codeColours(maxChars: 20)));
      expect(styleOf(tester, rust).color, isNotNull);
      // The short one is still coloured.
      final look = LookTokens.of(tester.element(find.byType(MarkdownView)));
      expect(styleOf(tester, '1').color, look.warning);
    });

    test(
      'is the same colouring asked twice, so that no block is built anew',
      () {
        expect(codeColours(), codeColours());
        expect(codeColours(maxChars: 5), codeColours(maxChars: 5));
        expect(codeColours(maxChars: 5), isNot(codeColours()));
        const colors = {CodeKind.keyword: Color(0xff000000)};
        expect(codeColours(colors: colors), codeColours(colors: {...colors}));
      },
    );
  });

  group('the looks', () {
    testWidgets('every part is read on both sides of every look', (
      tester,
    ) async {
      for (final look in BasicLooks.all) {
        for (final side in Brightness.values) {
          for (final high in [false, true]) {
            final theme = look.theme(side, highContrast: high);
            await tester.pumpWidget(
              page(
                MarkdownView(
                  'text [link](https://example.org) `inline`\n\n> quoted\n\n| h |\n|--|\n| c |\n\n'
                  '```dart\n@meta class A { // note\n  var b = "s" + 1 + true; }\n```\n\n```diff\n+a\n-b\n```',
                  code: codeColours(),
                ),
                theme: theme,
              ),
            );
            await tester.pumpAndSettle();
            final where = '${look.id} ${side.name}${high ? ' high' : ''}';
            final tokens = theme.extension<LookTokens>()!;
            expect(checkContrast(tokens), isEmpty, reason: where);
            final seen = <String>[];
            expect(_unread(tester, theme, seen), isEmpty, reason: where);
            expect(seen, containsAll(['link', 'quoted']), reason: where);
          }
        }
      }
    });
  });
}

/// The pieces of text drawn under 4.5:1 on what is behind them.
List<String> _unread(WidgetTester tester, ThemeData theme, List<String> seen) {
  final lines = <String>[];
  for (final element
      in find
          .descendant(
            of: find.byType(MarkdownView),
            matching: find.bySubtype<RichText>(),
          )
          .evaluate()) {
    if (element.findAncestorWidgetOfExactType<Icon>() != null) continue;
    Color? ground;
    element.visitAncestorElements((above) {
      ground = switch (above.widget) {
        DecoratedBox(decoration: BoxDecoration(:final color?)) => color,
        ColoredBox(:final color) => color,
        Material(:final color?) => color,
        _ => null,
      };
      return ground == null;
    });
    final under = ground ?? theme.scaffoldBackgroundColor;
    void visit(InlineSpan span, TextStyle above) {
      if (span is! TextSpan) return;
      final style = above.merge(span.style);
      final text = span.text;
      if (text != null && text.trim().isNotEmpty) {
        seen.add(text);
        final on = style.backgroundColor == null
            ? under
            : Color.alphaBlend(style.backgroundColor!, under);
        final ratio = _ratio(Color.alphaBlend(style.color!, on), on);
        if (ratio < 4.5) lines.add('"$text": ${ratio.toStringAsFixed(2)}');
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child, style);
      }
    }

    visit((element.widget as RichText).text, const TextStyle());
  }
  return lines;
}

double _ratio(Color a, Color b) {
  final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
  return x > y ? x / y : y / x;
}
