// A CSV or TSV file in a FileView: its cells read, one current with its whole value, keys, search and the bounds.
library;

import 'package:caney/src/viewers/table_text.dart';
import 'package:caney/viewers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'shell/text_support.dart' hide chord;

Widget host(Widget child, {double width = 600, double height = 400}) =>
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

Future<void> pump(WidgetTester tester, Widget view) async {
  await tester.pumpWidget(view);
  await tester.pumpAndSettle();
}

Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// The cell a screen reader hears as [label].
Finder cell(String label) => find.bySemanticsLabel(label);

void main() {
  test('cells are read with their quotes, line ends and separator', () {
    expect(readTable('a,"b,""c""\nd",\r\ne,f,g', ',').rows, [
      ['a', 'b,"c"\nd', ''],
      ['e', 'f', 'g'],
    ]);
    expect(readTable('a;b\n1;2\n', ';').rows, [
      ['a', 'b'],
      ['1', '2'],
    ]);
    expect(readTable('"open,and\nnever shut', ',').rows, [
      ['open,and\nnever shut'],
    ]);
    expect(csvSeparator('"a,b";c;d\n'), ';');
    expect(csvSeparator('a\tb\n'), '\t');
    expect(csvSeparator('one\n'), ',');
  });

  test('a table is read to a bound of cells and of columns', () {
    final long = readTable('a,b\n' * 100, ',', most: 10);
    expect(long.rows, hasLength(5));
    expect(long.cutRows, isTrue);
    final wide = readTable('a,b,c,d\ne,f,g,h\n', ',', columns: 2);
    expect(wide.rows, [
      ['a', 'b'],
      ['e', 'f'],
    ]);
    expect(wide.cutColumns, isTrue);
  });

  testWidgets('a CSV is a table, with its source one press away', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      host(const FileView(name: 'a.csv', text: 'name,size\nalpha,3\nbeta,4\n')),
    );
    expect(cell('name: alpha'), findsOneWidget);
    expect(cell('size: 4'), findsOneWidget);
    await tester.tap(find.text('Source'));
    await tester.pumpAndSettle();
    expect(find.textContaining('alpha,3', findRichText: true), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a cell is current by a press and by the arrows, and copied', (
    tester,
  ) async {
    final copies = Copies(tester);
    final semantics = tester.ensureSemantics();
    final long = 'x' * 500;
    await pump(
      tester,
      host(FileView(name: 'a.csv', text: 'name,note\nalpha,"$long"\nbeta,b\n')),
    );
    await tester.tap(cell('name: alpha'));
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowRight);
    // Cut in the cell, whole below.
    expect(find.text(long), findsOneWidget);
    await copyKeys(tester);
    expect(copies.last, long);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await copyKeys(tester);
    expect(copies.last, 'b');
    await tester.tap(find.byTooltip('Copy all'));
    await tester.pumpAndSettle();
    expect(copies.last, 'name,note\nalpha,"$long"\nbeta,b\n');
    semantics.dispose();
  });

  testWidgets('a match far down and far across is brought into view', (
    tester,
  ) async {
    final text = [
      [for (var c = 0; c < 30; c++) 'head$c'].join('\t'),
      for (var r = 1; r < 500; r++)
        [for (var c = 0; c < 30; c++) r == 400 && c == 25 ? 'needle' : 'v$r']
            .join('\t'),
    ].join('\n');
    await pump(tester, host(FileView(name: 'a.tsv', text: text)));
    await tester.tap(find.byTooltip(RegExp('^Find')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'needle');
    await tester.pumpAndSettle();
    expect(find.text('1 of 1'), findsOneWidget);
    final found = find.text('needle').first;
    expect(found, findsOneWidget);
    final at = tester.getRect(found);
    expect(const Rect.fromLTWH(0, 0, 600, 400).contains(at.center), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a table of a million cells says how much of it is shown', (
    tester,
  ) async {
    final text = '${'a,' * 99}a\n' * 10000;
    await pump(tester, host(FileView(name: 'a.csv', text: text), width: 300));
    expect(find.text('The table shows the first 1999 rows'), findsOneWidget);
    await tester.tap(find.text('Show the source'));
    await tester.pumpAndSettle();
    expect(find.text('The table shows the first 1999 rows'), findsNothing);
    await pump(
      tester,
      host(FileView(name: 'b.csv', text: '${'h,' * 200}h\n1,2\n'), width: 300),
    );
    expect(find.text('Only the first 100 columns are shown'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
