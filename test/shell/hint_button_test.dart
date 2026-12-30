// HintButton: an "i" beside a name that opens the sentence explaining it.
import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _text = 'A host runs the jobs you give it.';

Future<void> _pump(WidgetTester tester) => tester.pumpWidget(
  const MaterialApp(
    home: Scaffold(
      body: Row(
        children: [
          Text('Hosts'),
          HintButton(about: 'Hosts', text: _text),
        ],
      ),
    ),
  ),
);

void main() {
  testWidgets('a button with a name opens the sentence', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);
    expect(find.text(_text), findsNothing);
    final button = find.byTooltip('About Hosts');
    expect(tester.getSemantics(button), isSemantics(isButton: true));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text(_text), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text(_text), findsNothing);
    semantics.dispose();
  });

  testWidgets('the keys open and close it', (tester) async {
    await _pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text(_text), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text(_text), findsNothing);
  });
}
