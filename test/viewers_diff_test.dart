// A unified diff in a FileView: drawn as changes, search through folded and far lines, the source and the bound.
library;

import 'package:caney/diff.dart';
import 'package:caney/shell.dart' show ShellWords;
import 'package:caney/viewers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'shell/text_support.dart' hide chord;

Widget host(Widget child, {double width = 700, double height = 400}) =>
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

Finder shown(String words) => find.descendant(
  of: find.byType(CustomScrollView),
  matching: find.textContaining(words, findRichText: true),
);

Future<void> pump(WidgetTester tester, Widget view) async {
  await tester.pumpWidget(view);
  await tester.pumpAndSettle();
}

/// A hunk of [same] unchanged lines, one with [needle] in its middle, and a change after them.
String patch({int same = 40}) => [
  '--- a/x.dart',
  '+++ b/x.dart',
  '@@ -1,${same + 1} +1,${same + 1} @@',
  '-var first = 1;',
  '+var first = 2;',
  for (var i = 0; i < same ~/ 2; i++) ' // line $i',
  ' // the needle in the fold',
  for (var i = same ~/ 2 + 1; i < same; i++) ' // line $i',
  '',
].join('\n');

Future<void> search(WidgetTester tester, String words) async {
  await tester.tap(find.byTooltip(RegExp('^Find')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), words);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a patch is drawn as changes, with its source one press away', (
    tester,
  ) async {
    await pump(tester, host(FileView(name: 'x.patch', text: patch())));
    expect(find.byType(DiffView), findsOneWidget);
    expect(shown('var first = 2;'), findsOneWidget);
    expect(shown('@@'), findsNothing);
    await tester.tap(find.text('Source'));
    await tester.pumpAndSettle();
    expect(shown('@@ -1,41'), findsOneWidget);
  });

  testWidgets('a match in a folded run opens it and is brought into view', (
    tester,
  ) async {
    await pump(tester, host(FileView(name: 'x.diff', text: patch(same: 200))));
    expect(shown('needle'), findsNothing);
    await search(tester, 'needle');
    expect(find.text('1 of 1'), findsOneWidget);
    expect(shown('needle'), findsOneWidget);
    final row = tester.getRect(shown('needle'));
    expect(row.overlaps(tester.getRect(find.byType(CustomScrollView))), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the next match, far down, is gone to', (tester) async {
    final text = [
      '--- a/x.txt',
      '+++ b/x.txt',
      '@@ -0,0 +1,300 @@',
      for (var i = 0; i < 300; i++) '+row $i${i % 250 == 0 ? ' mark' : ''}',
      '',
    ].join('\n');
    await pump(tester, host(FileView(name: 'x.diff', text: text)));
    await search(tester, 'mark');
    expect(find.text('1 of 2'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();
    expect(shown('row 250 mark'), findsOneWidget);
  });

  testWidgets('copy all is the patch, and wrap can be turned off', (
    tester,
  ) async {
    final copies = Copies(tester);
    await pump(tester, host(FileView(name: 'x.patch', text: patch())));
    await tester.tap(find.byTooltip('Copy all'));
    await tester.pumpAndSettle();
    expect(copies.last, patch());
    expect(tester.widget<DiffView>(find.byType(DiffView)).wrap, isTrue);
    await tester.tap(find.byTooltip('Wrap long lines'));
    await tester.pumpAndSettle();
    expect(tester.widget<DiffView>(find.byType(DiffView)).wrap, isFalse);
  });

  testWidgets('a line opens the source, and a patch that is none is text', (
    tester,
  ) async {
    await pump(tester, host(FileView(name: 'x.patch', text: patch(), line: 3)));
    expect(find.byType(DiffView), findsNothing);
    expect(shown('@@ -1,41'), findsOneWidget);
    await pump(
      tester,
      host(const FileView(name: 'note.patch', text: 'sew it on\n')),
    );
    expect(find.byType(DiffView), findsNothing);
    expect(find.text('Changes'), findsNothing);
    expect(shown('sew it on'), findsOneWidget);
  });

  testWidgets('with a find open, Enter goes on and presses no line; after it '
      'the keys are at the match', (tester) async {
    final diff = readDiff(
      [
        '--- a/x.txt',
        '+++ b/x.txt',
        '@@ -0,0 +1,300 @@',
        for (var i = 0; i < 300; i++) '+row $i${i % 250 == 0 ? ' mark' : ''}',
        '',
      ].join('\n'),
    );
    final pressed = <String>[];
    final controller = FindController();
    addTearDown(controller.dispose);
    var open = false;
    late StateSetter set;
    await pump(
      tester,
      host(
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return Column(
              children: [
                if (open)
                  FindBar(
                    find: controller,
                    onClose: () => setState(() => open = false),
                  ),
                Expanded(
                  child: DiffView(
                    diff: diff,
                    find: controller,
                    onLine: (line) => pressed.add(line.text),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    // A line is pressed first, so that the lines have the focus to give back.
    await tester.tap(shown('row 2'));
    await tester.pumpAndSettle();
    expect(pressed, ['row 2']);
    set(() => open = true);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'mark');
    await tester.pumpAndSettle();
    expect(find.text('1 of 2'), findsOneWidget);
    for (final said in ['2 of 2', '1 of 2', '2 of 2']) {
      // Enter reaches a field as its input's action, and as a key.
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text(said), findsOneWidget);
    }
    expect(pressed, ['row 2']);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(FindBar), findsNothing);
    expect(shown('row 250 mark'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(pressed, ['row 2', 'row 250 mark']);
  });

  testWidgets('a diff past what is read says so, and has its source', (
    tester,
  ) async {
    final text = '--- a/x\n+++ b/x\n@@ -0,0 +1,30000 @@\n${'+row\n' * 30000}';
    await pump(tester, host(FileView(name: 'x.diff', text: text), width: 300));
    expect(
      find.textContaining(const ShellWords().diffCut.substring(0, 12)),
      findsOneWidget,
    );
    expect(find.text('Source'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
