// An app's own kinds in a FileView, added and taken away while a file is open, and the details of what nothing shows.
library;

import 'dart:convert';

import 'package:caney/shell.dart' show ShellMenuItem, ShellWords;
import 'package:caney/viewers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget host(Widget child) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 600, height: 400, child: child),
    ),
  ),
);

Future<void> pump(WidgetTester tester, Widget view) async {
  await tester.pumpWidget(view);
  await tester.pumpAndSettle();
}

Finder row(String words) => find.textContaining(words, findRichText: true);

FileKind own(String id, {bool opens = true}) => FileKind(
  id: id,
  label: (context) => 'Mine',
  shows: (file) => true,
  opens: (file) => opens,
  build: (context, file, viewing) => Text('mine: ${file.name}'),
);

void main() {
  final long = [for (var i = 1; i <= 500; i++) 'line $i.'].join('\n');
  final wrap = const ShellWords().viewWrap;

  testWidgets('a kind added or taken away leaves the file at its place', (
    tester,
  ) async {
    await pump(tester, host(FileView(name: 'a.txt', text: long)));
    await tester.drag(row('line 3.'), const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(row('line 3.'), findsNothing);
    // Where a row stands in the list: the bar above it may grow a switch.
    double place() =>
        tester.getTopLeft(row('line 60.')).dy -
        tester.getTopLeft(find.byType(CustomScrollView)).dy;
    final at = place();
    await pump(
      tester,
      host(FileView(name: 'a.txt', text: long, kinds: [own('mine')])),
    );
    // What is shown stays; the new kind is offered in the switch.
    expect(row('mine:'), findsNothing);
    expect(place(), at);
    await tester.tap(find.text('Mine'));
    await tester.pumpAndSettle();
    expect(find.text('mine: a.txt'), findsOneWidget);
    expect(find.byTooltip(wrap), findsNothing);
    await pump(tester, host(FileView(name: 'a.txt', text: long)));
    expect(row('line 1.'), findsOneWidget);
    expect(find.byTooltip(wrap), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a kind with the id of one shown takes its place, buttons too', (
    tester,
  ) async {
    await pump(tester, host(const FileView(name: 'a.txt', text: 'one')));
    expect(find.byTooltip(wrap), findsOneWidget);
    await pump(
      tester,
      host(FileView(name: 'a.txt', text: 'one', kinds: [own('text')])),
    );
    expect(find.text('mine: a.txt'), findsOneWidget);
    expect(find.byTooltip(wrap), findsNothing);
    await pump(tester, host(const FileView(name: 'a.txt', text: 'one')));
    expect(row('one'), findsOneWidget);
    expect(find.byTooltip(wrap), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a PDF is what it is and the actions, until a kind shows it', (
    tester,
  ) async {
    var opened = 0;
    final bytes = utf8.encode('%PDF-1.7\n%âãÏÓ\n1 0 obj');
    FileView view([List<FileKind> kinds = const []]) => FileView(
      name: 'paper.pdf',
      bytes: bytes,
      size: 3 * 1024 * 1024,
      kinds: kinds,
      actions: [ShellMenuItem(label: 'Open', onPressed: () => opened++)],
    );
    await pump(tester, host(view()));
    expect(find.text('paper.pdf'), findsOneWidget);
    expect(find.textContaining('application/pdf'), findsOneWidget);
    expect(find.textContaining('3 MiB'), findsOneWidget);
    // Nothing of its content is shown, so nothing is said to be shown in part.
    expect(find.textContaining('Read in part'), findsNothing);
    expect(row('obj'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Open'));
    expect(opened, 1);
    // An extension that arrives after the file was opened.
    await pump(tester, host(view([own('mine')])));
    expect(find.text('mine: paper.pdf'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
