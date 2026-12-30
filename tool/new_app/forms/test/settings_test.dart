import 'package:caney/appearance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:new_app/look.dart';
import 'package:new_app/settings.dart';

import 'memory_store.dart';

void main() {
  late Map<String, String> kept;
  setUp(() => kept = {});
  Settings open() {
    final settings = Settings(MemoryStore(kept, 'settings'));
    addTearDown(settings.dispose);
    return settings;
  }

  test('a save keeps what another tab chose before it', () async {
    final here = open(), there = open();
    var told = 0;
    there.addListener(() => told++);
    const chosen = AppearanceChoice(look: 'paper', mode: 'dark');
    await here.keepAppearance(chosen);
    there.take();
    there.take();
    expect((there.appearance, told), (chosen, 1));
    final draft = there.draft()..setValue('names', true);
    addTearDown(draft.dispose);
    await there.saveForm(draft);
    final next = open();
    expect((next.appearance, next.names), (chosen, true));
  });

  test('a file that does not read leaves the settings as they begin', () {
    kept['settings'] = '{"appearance": 3, "keys": 4}';
    expect(open().appearance, const AppearanceChoice());
  });

  test('an old unset field stays unset', () {
    kept['settings'] = '{"names": true, "person": null}';
    final draft = open().draft();
    addTearDown(draft.dispose);
    expect(draft.check(), isEmpty);
    expect(draft.holds('person'), isFalse);
  });

  testWidgets('the form refuses invalid text and keeps a valid save', (
    tester,
  ) async {
    final settings = open();
    final appearance = Appearance(
      looks: looks,
      words: words,
      onChanged: settings.keepAppearance,
    );
    addTearDown(appearance.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: appearance.look.theme(Brightness.light),
        home: Material(child: SettingsPage(settings, appearance)),
      ),
    );
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('General settings'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Ana' * 20);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter at most 40 characters.'), findsOneWidget);
    expect(kept['settings'], isNot(contains('Ana')));

    await tester.enterText(find.byType(TextField), 'Ana');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    final saved = open();
    expect(saved.appearance.mode, 'dark');
    final draft = saved.draft();
    addTearDown(draft.dispose);
    expect(draft.read('person'), 'Ana');
  });
}
