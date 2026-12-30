// ChoiceStrip.several: choices that switch on and off by themselves.
import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<ValueNotifier<Set<String>>> _pump(WidgetTester tester) async {
  final chosen = ValueNotifier({'b'});
  addTearDown(chosen.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            ValueListenableBuilder(
              valueListenable: chosen,
              builder: (context, set, _) => ChoiceStrip<String>.several(
                label: 'Show',
                options: const [
                  SegmentOption(value: 'a', label: 'Alpha'),
                  SegmentOption(value: 'b', label: 'Beta'),
                  SegmentOption(value: 'c', label: 'Gamma'),
                ],
                chosen: set,
                onChanged: (next) => chosen.value = next,
              ),
            ),
            TextButton(onPressed: () {}, child: const Text('after')),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return chosen;
}

Finder _choice(String label) => find.widgetWithText(TextButton, label);

void main() {
  testWidgets('each switches by itself', (tester) async {
    final semantics = tester.ensureSemantics();
    final chosen = await _pump(tester);
    await tester.tap(_choice('Alpha'));
    await tester.pumpAndSettle();
    expect(chosen.value, {'a', 'b'});
    await tester.tap(_choice('Beta'));
    await tester.pumpAndSettle();
    expect(chosen.value, {'a'});
    expect(
      tester.getSemantics(_choice('Alpha')),
      isSemantics(
        hasToggledState: true,
        isToggled: true,
        isInMutuallyExclusiveGroup: false,
      ),
    );
    expect(
      tester.getSemantics(_choice('Beta')),
      isSemantics(hasToggledState: true, isToggled: false),
    );
    semantics.dispose();
  });

  testWidgets('one stop for Tab; arrows move, Space switches', (tester) async {
    final chosen = await _pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    // Tab began at the chosen one.
    expect(chosen.value, {'b', 'c'});
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(chosen.value, {'b', 'c'});
  });
}
