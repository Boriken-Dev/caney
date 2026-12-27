// The settings page and a dialog in each basic look, its light side at the left and its dark one at the right. Text is drawn
// in the test font (Ahem), so the pictures show layout and colour, not letterforms. Regenerate with
// `flutter test test/appearance/appearance_golden_test.dart --update-goldens`.
//
// On Windows, where the pictures were drawn: Linux and macOS round the edges of the test font's letters otherwise.
@TestOn('windows')
library;

import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Dialog extends StatelessWidget {
  const _Dialog();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Remove the file'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('It cannot be undone.'),
        const TextField(decoration: InputDecoration(labelText: 'Its name')),
        const SizedBox(height: 8),
        Row(
          children: [
            Checkbox(value: true, onChanged: (_) {}),
            Switch(value: true, onChanged: (_) {}),
          ],
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () {}, child: const Text('Cancel')),
      OutlinedButton(onPressed: () {}, child: const Text('Keep')),
      FilledButton(onPressed: () {}, child: const Text('Remove')),
    ],
  );
}

void main() {
  for (final look in BasicLooks.all) {
    testWidgets(look.id, (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(880, 900);
      addTearDown(tester.view.reset);
      final appearance = Appearance(
        // Two looks, side by side, leave the dialog its room.
        looks: [
          look,
          if (look == BasicLooks.neutral)
            BasicLooks.paper
          else
            BasicLooks.neutral,
        ],
        // Both of caney's languages, for a language row.
        words: const WordPack(strings: {'en': {}, 'es': {}}),
        choice: AppearanceChoice(look: look.id),
      );
      addTearDown(appearance.dispose);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Row(
            children: [
              for (final brightness in Brightness.values.reversed)
                SizedBox(
                  width: 440,
                  child: Theme(
                    data: look.theme(brightness),
                    child: Builder(
                      builder: (context) => Material(
                        color: LookTokens.of(context).bg,
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: AppearanceSettings(appearance: appearance),
                            ),
                            const Expanded(child: _Dialog()),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/${look.id}.png'),
      );
    });
  }
}
