// The app's store is told the choice and the one before it, so it knows what of the three changed.
import 'package:caney/appearance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

typedef _Told = (AppearanceChoice choice, AppearanceChoice before);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Appearance appearance(
    List<_Told> told, {
    List<AppearanceChoice>? plain,
    AppearanceChoice choice = const AppearanceChoice(),
    String? lockedLanguage,
  }) {
    final appearance = Appearance(
      looks: BasicLooks.all,
      words: const WordPack(strings: {'en': {}, 'es': {}}),
      choice: choice,
      lockedLanguage: lockedLanguage,
      onChanged: plain?.add,
      onChangedFrom: (choice, before) => told.add((choice, before)),
    );
    addTearDown(appearance.dispose);
    return appearance;
  }

  test('each choice of the person\'s is told with the one before it', () {
    final told = <_Told>[];
    const first = AppearanceChoice(language: 'es');
    final it = appearance(told, choice: first);
    it.choose(look: 'paper');
    const second = AppearanceChoice(look: 'paper', language: 'es');
    expect(told, [(second, first)]);
    it.choose(mode: ThemeMode.dark, language: 'en');
    const third = AppearanceChoice(look: 'paper', mode: 'dark', language: 'en');
    expect(told.last, (third, second));
  });

  test('what changed nothing, and a choice made elsewhere, are not told; the '
      'one before is then that one', () {
    final told = <_Told>[];
    final it = appearance(told);
    it.choose();
    it.choose(look: '');
    const elsewhere = AppearanceChoice(look: 'slate');
    it.choice = elsewhere;
    expect(told, isEmpty);
    it.choose(mode: ThemeMode.light);
    expect(told, [
      (const AppearanceChoice(look: 'slate', mode: 'light'), elsewhere),
    ]);
  });

  test('what the organisation set stays as it was in both', () {
    final told = <_Told>[];
    final it = appearance(told, lockedLanguage: 'es');
    it.choose(language: 'en');
    expect(told, isEmpty);
    it.choose(language: 'en', look: 'paper');
    expect(told, [
      (const AppearanceChoice(look: 'paper'), const AppearanceChoice()),
    ]);
  });

  test('onChanged is told beside it, as before', () {
    final told = <_Told>[];
    final plain = <AppearanceChoice>[];
    appearance(told, plain: plain).choose(look: 'paper');
    expect(plain, [const AppearanceChoice(look: 'paper')]);
    expect(told, hasLength(1));
  });
}
