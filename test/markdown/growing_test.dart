// A text that grows draws, at every step, what the whole text draws, and builds again only what the last piece could change.
import 'dart:convert';
import 'dart:math';

import 'package:caney/markdown.dart';
import 'package:caney/src/markdown/growing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import '../shell/text_support.dart';
import 'samples.dart';
import 'support.dart';

/// The blocks as HTML. The parser puts a line break before a block of HTML that follows another one in the same reading,
/// which is left out on both sides.
String _html(Iterable<md.Node> nodes) => md.renderToHtml([
  for (final node in nodes)
    node is md.Element
        ? node
        : md.Text(node.textContent.replaceFirst(RegExp(r'^\n'), '')),
]);

String _whole(String text) => _html(
  md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  ).parseLineList([for (final line in LineSplitter.split(text)) md.Line(line)]),
);

String _grownHtml(GrowingDocument grown) =>
    _html([for (final part in grown.parts) ...part.blocks]);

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
    await tester.pumpAndSettle();
    steps[at] = (_drawn(tester), _told(tester));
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
    for (final open in ['', '\n```\n\nafter']) {
      await tester.pumpWidget(_view('before\n\n```\n$long$open'));
      sideways().jumpTo(300);
      await tester.pump();
      await tester.pumpWidget(_view('before\n\n```\n$long$open and more'));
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
