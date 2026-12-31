import 'package:caney/markdown.dart';
import 'package:caney/shell.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'text_support.dart';

final _desktop = TargetPlatformVariant.only(TargetPlatform.windows);

Widget _page(Widget child) => MaterialApp(home: Scaffold(body: child));

Future<String?> _copy(WidgetTester tester, Copies copies) async {
  await copyKeys(tester);
  return copies.last;
}

void main() {
  for (final (name, follows) in [
    ('followed', true),
    ('left where it is', false),
  ]) {
    for (final (what, from, to, wanted) in [
      ('in it', 'first words', 'second words', 'first words\nsecond words'),
      (
        'from the row before into it',
        'row 38',
        'second words',
        'row 38\nfirst words\nsecond words',
      ),
      ('in the paragraph that grows', 'go', 'go', 'go'),
      ('a word of it taken by two clicks', 'go', 'go', 'go'),
    ]) {
      testWidgets('what is chosen stays as the last row grows, $name, $what', (
        tester,
      ) async {
        final copies = Copies(tester);
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        final oneParagraph = from == 'go';
        var more = 0;
        late StateSetter grow;
        String said() => oneParagraph
            ? ['first words', 'go${' and on' * more}'].join('\n\n')
            : [
                'first words',
                'second words',
                'third words',
                for (var i = 0; i < more; i++) 'more words $i',
              ].join('\n\n');
        await tester.pumpWidget(
          _page(
            SelectableTextArea(
              child: StatefulBuilder(
                builder: (context, set) {
                  grow = set;
                  return ListView.builder(
                    controller: scroll,
                    itemCount: 40,
                    itemBuilder: (context, at) =>
                        at < 39 ? Text('row $at') : MarkdownView(said()),
                  );
                },
              ),
            ),
          ),
        );
        Future<void> follow() async {
          scroll.jumpTo(scroll.position.maxScrollExtent);
          await tester.pumpAndSettle();
        }

        await tester.pumpAndSettle();
        await follow();
        await follow();
        Finder words(String text) =>
            find.textContaining(text, findRichText: true);
        if (what.endsWith('two clicks')) {
          final line = tester.getRect(words('go').last);
          final at = Offset(line.left + 5, line.center.dy);
          await tester.tapAt(at, kind: PointerDeviceKind.mouse);
          await tester.pump(const Duration(milliseconds: 80));
          await tester.tapAt(at, kind: PointerDeviceKind.mouse);
          await tester.pumpAndSettle();
        } else if (oneParagraph) {
          // The first word of the line alone.
          final line = tester.getRect(words('go').last);
          final held = await tester.startGesture(
            Offset(line.left + 1, line.center.dy),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
          await held.moveBy(const Offset(27, 0));
          await tester.pump();
          await held.up();
          await tester.pumpAndSettle();
        } else {
          await dragOver(tester, words(from), words(to));
        }
        expect(await _copy(tester, copies), wanted);
        for (var i = 0; i < 90; i++) {
          grow(() => more++);
          await tester.pump(const Duration(milliseconds: 33));
          if (follows) scroll.jumpTo(scroll.position.maxScrollExtent);
        }
        await tester.pumpAndSettle();
        expect(await _copy(tester, copies), wanted);
      }, variant: _desktop);
    }
  }
}
