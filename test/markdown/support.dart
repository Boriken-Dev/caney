// What the tests of the Markdown reader share.
import 'package:caney/caney.dart';
import 'package:caney/markdown.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// [child] as a part of an app, on a page that scrolls unless [bare].
Widget page(
  Widget child, {
  Key? key,
  bool bare = false,
  ThemeData? theme,
  TextDirection? direction,
  Steering? steering,
  double? width,
}) {
  Widget body = bare ? child : SingleChildScrollView(child: child);
  if (width != null) {
    body = Center(
      child: SizedBox(width: width, child: body),
    );
  }
  return MaterialApp(
    theme: theme,
    debugShowCheckedModeBanner: false,
    builder: (context, app) {
      var built = app!;
      if (direction != null) {
        built = Directionality(textDirection: direction, child: built);
      }
      if (steering != null) {
        built = ShellReachScope(
          reach: ShellReach(steering: steering),
          child: built,
        );
      }
      return built;
    },
    home: Scaffold(
      body: KeyedSubtree(key: key, child: body),
    ),
  );
}

/// The text of every paragraph drawn below [of] that has words, an icon's glyph left out, in the order of the tree.
List<String> shown(WidgetTester tester, [Finder? of]) => [
  for (final element
      in find
          .descendant(
            of: of ?? find.byType(MarkdownView),
            matching: find.byWidgetPredicate((widget) => widget is RichText),
          )
          .evaluate())
    if (element.findAncestorWidgetOfExactType<Icon>() == null)
      (element.widget as RichText).text.toPlainText(
        includeSemanticsLabels: false,
      ),
];

/// The paragraph that draws [text], or has it in it.
Finder prose(Pattern text) => find.byWidgetPredicate(
  (widget) =>
      widget is RichText &&
      widget.text.toPlainText(includeSemanticsLabels: false).contains(text),
  description: 'a paragraph with "$text"',
);

/// The style [text] is drawn in, as its spans give it to one another.
TextStyle styleOf(WidgetTester tester, String text) {
  TextStyle? found;
  bool visit(InlineSpan span, TextStyle above) {
    final style = span.style == null ? above : above.merge(span.style);
    if (span is TextSpan) {
      if (span.text == text) {
        found = style;
        return false;
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        if (!visit(child, style)) return false;
      }
    }
    return true;
  }

  for (final rich in tester.widgetList<RichText>(
    find.byWidgetPredicate((widget) => widget is RichText),
  )) {
    if (!visit(rich.text, const TextStyle())) break;
  }
  expect(found, isNotNull, reason: 'a span with the text "$text"');
  return found!;
}

/// Taps the middle of the first [words] in a paragraph.
Future<void> tapWords(WidgetTester tester, String words) async {
  await tester.tapAt(placeOfWords(tester, words).center);
  await tester.pump();
}

/// Where the first [words] in a paragraph are on the screen.
Rect placeOfWords(WidgetTester tester, String words) {
  final paragraph = tester.renderObject<RenderParagraph>(prose(words).first);
  final at = paragraph.text
      .toPlainText(includeSemanticsLabels: false)
      .indexOf(words);
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: at, extentOffset: at + words.length),
  );
  return boxes.first.toRect().shift(paragraph.localToGlobal(Offset.zero));
}
