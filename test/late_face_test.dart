// A font that comes after text in it was drawn, as a page's monospace face may: what caney measured of the text is
// measured again. Roboto of the Flutter that runs the test stands for the face, as its letters are not as wide as those of
// the test's own font.
import 'dart:io';
import 'dart:ui' show loadFontFromList;

import 'package:caney/diff.dart';
import 'package:caney/secret.dart';
import 'package:caney/src/page_face.dart';
import 'package:caney/terminal.dart';
import 'package:caney/viewers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('what was measured is measured again, and the terminal asks again '
      'whether its font is here', (tester) async {
    final said = <String>[];
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) => said.add('$message');
    addTearDown(() => debugPrint = print);

    final screen = TerminalScreen(onInput: (_) {})
      ..fixedSize = (columns: 20, rows: 5);
    addTearDown(screen.dispose);
    Widget app(Key key) => MaterialApp(
      home: Scaffold(
        body: Column(
          key: key,
          children: [
            SizedBox(height: 120, child: TerminalScreenView(screen)),
            SizedBox(
              height: 120,
              child: DiffView(
                diff: compareTexts('one\n', 'two\n'),
                wrap: false,
              ),
            ),
            SizedBox(
              height: 100,
              child: FileView(name: 'a.dart', text: 'var one = 1;\n'),
            ),
            SizedBox(
              height: 100,
              child: FileView(name: 'a.csv', text: 'iiiiiiiiii,b\n1,2\n'),
            ),
            SecretText(
              id: 'a',
              name: 'Password',
              fetch: () async => 'iiiiiiiiiiii',
            ),
          ],
        ),
      ),
    );

    /// Where the things that stand by a measure are.
    List<Object> places() => [
      tester.getSize(
        find
            .descendant(
              of: find.byType(TerminalScreenView),
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      ),
      tester
          .widgetList<SizedBox>(
            find.descendant(
              of: find.byType(TerminalScreenView),
              matching: find.byType(SizedBox),
            ),
          )
          .map((each) => each.width)
          .toList(),
      for (final type in [DiffView, FileView])
        for (final box in tester.renderObjectList<RenderBox>(
          find.descendant(
            of: find.byType(type),
            matching: find.byType(RichText),
          ),
        ))
          box.localToGlobal(Offset.zero) & box.size,
      tester.getSize(find.byType(SecretText)),
    ];

    pageFaceComing = true;
    await tester.pumpWidget(app(const ValueKey(1)));
    // The secret is seen, so that its letters are drawn.
    await tester.tap(
      find
          .descendant(
            of: find.byType(SecretText),
            matching: find.byType(IconButton),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(said.where((each) => each.contains('terminal')), isEmpty);
    final before = places();

    final roboto = File(
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
    ).readAsBytesSync();
    await tester.runAsync(
      () =>
          loadFontFromList(Uint8List.fromList(roboto), fontFamily: 'monospace'),
    );
    pageFaceComing = false;
    await tester.binding.handleSystemMessage(<String, dynamic>{
      'type': 'fontsChange',
    });
    await tester.pumpAndSettle();

    // Roboto is no monospace face, so the terminal says so now that it can tell.
    expect(said.where((each) => each.contains('terminal')), hasLength(1));
    final after = places();
    expect(after, isNot(before));

    await tester.pumpWidget(app(const ValueKey(2)));
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .descendant(
            of: find.byType(SecretText),
            matching: find.byType(IconButton),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(after, places());
  });
}
