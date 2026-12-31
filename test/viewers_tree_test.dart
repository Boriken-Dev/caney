// JSON, YAML and TOML in a FileView: a tree with the chosen value and its place, search, what is not read, and the
// bounds.
library;

import 'package:caney/shell.dart' show ItemTree;
import 'package:caney/viewers.dart';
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

Finder row(String words) => find.textContaining(words, findRichText: true);

Future<void> press(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

const json = '''
{"name": "atlas", "ports": [80, 443], "on": true,
 "deep": {"er": {"needle": "found\\nhere"}}}
''';

void main() {
  testWidgets('a JSON is a tree, with its source one press away', (
    tester,
  ) async {
    final copies = Copies(tester);
    await pump(tester, host(const FileView(name: 'a.json', text: json)));
    expect(find.byType(ItemTree<Object>, skipOffstage: false), findsNothing);
    expect(row('name: "atlas"'), findsOneWidget);
    expect(row('ports: [ 2 ]'), findsOneWidget);
    expect(row('443'), findsNothing);
    await press(tester, row('name: "atlas"'));
    expect(find.text(r'$.name'), findsOneWidget);
    await press(tester, find.byTooltip('Copy the value'));
    expect(copies.last, 'atlas');
    await press(tester, row('ports: [ 2 ]'));
    await press(tester, find.byTooltip('Copy the value'));
    expect(copies.last, '[\n  80,\n  443\n]');
    await press(tester, find.text('Source'));
    expect(row('{"name"'), findsOneWidget);
  });

  testWidgets('search opens what a match is in', (tester) async {
    await pump(tester, host(const FileView(name: 'a.json', text: json)));
    await press(tester, find.byTooltip(RegExp('^Find')));
    await tester.enterText(find.byType(TextField), 'needle');
    await tester.pumpAndSettle();
    expect(find.text('1 of 1'), findsOneWidget);
    expect(row('needle: "found ⏎ here"'), findsOneWidget);
    expect(find.text(r'$.deep.er.needle'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('YAML and TOML are trees too', (tester) async {
    await pump(
      tester,
      host(
        const FileView(name: 'a.yaml', text: 'name: atlas\nports:\n  - 80\n'),
      ),
    );
    expect(row('name: "atlas"'), findsOneWidget);
    expect(row('ports: [ 1 ]'), findsOneWidget);
    await pump(
      tester,
      host(
        const FileView(
          name: 'b.toml',
          text: 'title = "atlas"\n[server]\nport = 80\n',
        ),
      ),
    );
    expect(row('title: "atlas"'), findsOneWidget);
    expect(row('server: { 1 }'), findsOneWidget);
  });

  testWidgets('what does not read says why, and a cut one is its text', (
    tester,
  ) async {
    await pump(
      tester,
      host(const FileView(name: 'a.yaml', text: 'a: b\n  c: [\n')),
    );
    expect(row('Not read as YAML'), findsOneWidget);
    await press(tester, find.text('Show the source'));
    expect(row('c: ['), findsOneWidget);
    // A JSON with comments opens as its source.
    await pump(
      tester,
      host(const FileView(name: 'b.json', text: '{\n  // why\n}\n')),
    );
    expect(row('// why'), findsOneWidget);
    await pump(
      tester,
      host(const FileView(name: 'c.json', text: '{"a": [1, 2', cut: true)),
    );
    expect(row('{"a": [1, 2'), findsOneWidget);
    expect(find.text('Tree'), findsNothing);
  });

  testWidgets('a small YAML that stands for very many values is its source', (
    tester,
  ) async {
    final text = StringBuffer('a0: &a0 [x, x, x, x, x, x, x, x, x, x]\n');
    for (var n = 1; n <= 12; n++) {
      text.writeln('a$n: &a$n [${List.filled(10, '*a${n - 1}').join(', ')}]');
    }
    await pump(tester, host(FileView(name: 'a.yaml', text: '$text')));
    expect(find.textContaining('Too large'), findsOneWidget);
    await press(tester, find.text('Show the source'));
    expect(row('a0: &a0'), findsOneWidget);
    // Fewer are a tree as any other.
    const few = 'a: &a [1, 2]\nb: [*a, *a]\n';
    await pump(tester, host(const FileView(name: 'b.yaml', text: few)));
    expect(row('b: [ 2 ]'), findsOneWidget);
  });

  testWidgets('a long list and a deep file say what is left out', (
    tester,
  ) async {
    final long = '[${List.filled(5000, 1).join(',')}]';
    await pump(tester, host(FileView(name: 'a.json', text: long), width: 300));
    expect(find.textContaining('Not all of this file'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final deep = '${'{"a":' * 3000}1${'}' * 3000}';
    await pump(tester, host(FileView(name: 'b.json', text: deep)));
    expect(find.textContaining('Not all of this file'), findsOneWidget);
    await press(tester, find.byTooltip(RegExp('^Find')));
    await tester.enterText(find.byType(TextField), 'a');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
