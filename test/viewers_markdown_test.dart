// A Markdown file in a FileView: drawn, its headings to jump by, a section and a line to open at, search, the person's
// choice of how to see it, and the bound.
library;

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

/// [words] as the view below the bar draws them.
Finder shown(String words) => find.descendant(
  of: find.byType(CustomScrollView),
  matching: find.textContaining(words, findRichText: true),
);

bool inView(WidgetTester tester, String words) {
  if (shown(words).evaluate().isEmpty) return false;
  final row = tester.getRect(shown(words).first);
  final view = tester.getRect(find.byType(CustomScrollView));
  return row.overlaps(view);
}

String document([String last = '']) => [
  '# The plan',
  '',
  'What it is about.',
  '',
  for (var i = 1; i <= 40; i++) ...['Paragraph number $i of the start.', ''],
  '## Usage and `keys`',
  '',
  'Press the needle key.',
  '',
  for (var i = 1; i <= 40; i++) ...['Paragraph number $i of the middle.', ''],
  '## Usage and `keys`',
  '',
  'A second needle here.',
  '',
  last,
].join('\n');

Future<void> pump(WidgetTester tester, Widget view) async {
  await tester.pumpWidget(view);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a Markdown file is drawn, with its source one press away', (
    tester,
  ) async {
    final chosen = <String>[];
    await pump(
      tester,
      host(
        FileView(
          name: 'plan.md',
          text: document(),
          onChoose: (type, kind) => chosen.add('$type $kind'),
        ),
      ),
    );
    expect(shown('The plan'), findsOneWidget);
    expect(shown('# The plan'), findsNothing);
    await tester.tap(find.text('Source'));
    await tester.pumpAndSettle();
    expect(shown('# The plan'), findsOneWidget);
    expect(chosen, ['text/markdown text']);
  });

  testWidgets('a choice the app kept is how a file opens', (tester) async {
    await pump(
      tester,
      host(
        FileView(
          name: 'plan.md',
          text: document(),
          chosen: (type) => type == 'text/markdown' ? 'text' : null,
        ),
      ),
    );
    expect(shown('# The plan'), findsOneWidget);
  });

  testWidgets('the contents list the headings, and go to one', (tester) async {
    await pump(tester, host(FileView(name: 'plan.md', text: document())));
    await tester.tap(find.byTooltip('Contents'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Usage and keys').last);
    await tester.pumpAndSettle();
    expect(inView(tester, 'A second needle'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a section is opened at, and another in the file shown already', (
    tester,
  ) async {
    Widget view(String? section) =>
        host(FileView(name: 'plan.md', text: document(), section: section));
    await pump(tester, view('usage-and-keys'));
    expect(inView(tester, 'Press the needle'), isTrue);
    await pump(tester, view('The plan'));
    expect(inView(tester, 'What it is about'), isTrue);
    await pump(tester, view('#usage-and-keys-1'));
    final list = tester.getRect(find.byType(CustomScrollView));
    expect(inView(tester, 'A second needle'), isTrue);
    // Near the end of the file the last block is at the foot, with no room left under it.
    expect(
      tester.getRect(shown('A second needle')).bottom,
      greaterThan(list.bottom - 40),
    );
  });

  testWidgets(
    'a line opens the source there, and the buttons stay at another',
    (tester) async {
      Widget view(int? line) =>
          host(FileView(name: 'plan.md', text: document(), line: line));
      await pump(tester, view(null));
      await pump(tester, view(1));
      expect(shown('# The plan'), findsOneWidget);
      await pump(tester, view(87));
      expect(inView(tester, '## Usage and `keys`'), isTrue);
      expect(find.byTooltip('Wrap long lines'), findsOneWidget);
      expect(find.byTooltip('Contents'), findsNothing);
    },
  );

  testWidgets('a long file is searched as it is drawn', (tester) async {
    final long = document(
      [for (var i = 0; i < 2000; i++) 'More words of the end $i.\n'].join('\n'),
    );
    await pump(tester, host(FileView(name: 'plan.md', text: long)));
    await tester.tap(find.byTooltip(RegExp('^Find')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'needle');
    await tester.pumpAndSettle();
    expect(find.text('1 of 2'), findsOneWidget);
    expect(inView(tester, 'Press the needle'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();
    expect(find.text('2 of 2'), findsOneWidget);
    expect(inView(tester, 'A second needle'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('words split by a line break of the source are found', (
    tester,
  ) async {
    await pump(
      tester,
      host(const FileView(name: 'a.md', text: 'one two\nthree **fo**ur\n')),
    );
    await tester.tap(find.byTooltip(RegExp('^Find')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'two three four');
    await tester.pumpAndSettle();
    expect(find.text('1 of 1'), findsOneWidget);
  });

  testWidgets('a short file keeps a selection over all of it, and copies it', (
    tester,
  ) async {
    final copies = Copies(tester);
    await pump(tester, host(FileView(name: 'plan.md', text: document())));
    await tester.tap(find.byTooltip('Copy all'));
    await tester.pumpAndSettle();
    expect(copies.last, document());
    // All of its blocks are built, those far below the view too.
    expect(
      find.textContaining('A second needle', findRichText: true),
      findsNothing,
      reason: 'not painted',
    );
    expect(
      find.textContaining(
        'A second needle',
        findRichText: true,
        skipOffstage: false,
      ),
      findsOneWidget,
    );
  });

  testWidgets('a file too large to draw says so, and gives the source', (
    tester,
  ) async {
    final large = '# Large\n\n${'some words of a large file\n\n' * 25000}';
    await pump(tester, host(FileView(name: 'a.md', text: large)));
    expect(
      find.text('Too large or too deep to show as Markdown'),
      findsOneWidget,
    );
    await tester.tap(find.text('Show the source'));
    await tester.pumpAndSettle();
    expect(shown('# Large'), findsOneWidget);
  });

  testWidgets('300 wide fits', (tester) async {
    await pump(
      tester,
      host(FileView(name: 'plan.md', text: document()), width: 300),
    );
    expect(tester.takeException(), isNull);
  });
}
