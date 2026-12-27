import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Map<String, WordSymbol> app = const {},
  Map<String, WordSymbol> look = const {},
}) => tester.pumpWidget(
  MaterialApp(
    home: AppWordsScope(
      words: AppWords(
        'en',
        app: WordPack(symbols: app),
        look: WordPack(symbols: look),
      ),
      child: Scaffold(body: Center(child: child)),
    ),
  ),
);

void main() {
  testWidgets('draws a glyph, and the look over the app', (tester) async {
    await _pump(
      tester,
      const AppSymbol('prompt'),
      app: const {'prompt': WordSymbol.glyph('>')},
    );
    expect(find.text('>'), findsOneWidget);
    await _pump(
      tester,
      const AppSymbol('send'),
      app: const {'prompt': WordSymbol.glyph('>')},
      look: const {
        'prompt': WordSymbol.glyph(r'$'),
        'send': WordSymbol.like('prompt'),
      },
    );
    expect(find.text(r'$'), findsOneWidget);
    expect(tester.getSize(find.byType(AppSymbol)), const Size(24, 24));
  });

  testWidgets('draws an icon and a painter', (tester) async {
    await _pump(
      tester,
      const AppSymbol('send', size: 30),
      app: const {'send': IconSymbol(Icons.send)},
    );
    expect(tester.widget<Icon>(find.byType(Icon)).icon, Icons.send);
    expect(tester.getSize(find.byType(AppSymbol)), const Size(30, 30));
    Size? given;
    Color? drawn;
    await _pump(
      tester,
      const AppSymbol('send', size: 18, color: Color(0xFF102030)),
      app: {
        'send': PaintedSymbol((canvas, size, color) {
          given = size;
          drawn = color;
        }),
      },
    );
    expect(given, const Size(18, 18));
    expect(drawn, const Color(0xFF102030));
  });

  testWidgets('takes no room where nothing draws it', (tester) async {
    await _pump(tester, const AppSymbol('nothing'));
    expect(tester.getSize(find.byType(AppSymbol)), Size.zero);
    await _pump(tester, const AppSymbol('nothing', icon: Icons.add));
    expect(find.byIcon(Icons.add), findsOneWidget);
  });

  testWidgets('is read out only where it is said what', (tester) async {
    final semantics = tester.ensureSemantics();
    const glyph = {'prompt': WordSymbol.glyph('>')};
    await _pump(tester, const AppSymbol('prompt'), app: glyph);
    expect(find.bySemanticsLabel('>'), findsNothing);
    await _pump(
      tester,
      const AppSymbol('prompt', semanticsLabel: 'Prompt'),
      app: glyph,
    );
    expect(find.bySemanticsLabel('Prompt'), findsOneWidget);
    semantics.dispose();
  });
}
