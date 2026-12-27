import 'package:caney/appearance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _words = WordPack(
  defaultLanguage: 'en',
  strings: {
    'en': {'app.title': 'Notes'},
    'es': {'app.title': 'Notas'},
  },
);

final _looks = [BasicLooks.neutral, BasicLooks.paper];

void main() {
  test('a choice goes to and from three strings, each empty for none', () {
    const none = AppearanceChoice();
    expect(none.toMap(), {'look': '', 'mode': '', 'language': ''});
    const some = AppearanceChoice(look: 'paper', mode: 'dark', language: 'es');
    expect(AppearanceChoice.fromMap(some.toMap()), some);
    expect(
      AppearanceChoice.fromMap({'look': 'x', 'mode': 4, 'other': 'y'}),
      const AppearanceChoice(look: 'x'),
    );
  });

  testWidgets('with nothing stored is the operator and the system', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('es', 'PR')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final appearance = Appearance(looks: _looks, words: _words);
    addTearDown(appearance.dispose);
    expect(appearance.look.id, 'neutral');
    expect(appearance.mode, ThemeMode.system);
    expect(appearance.languages, ['en', 'es']);
    expect(appearance.language, 'es-PR');
    expect(appearance.words('app.title'), 'Notas');
    appearance.choose(mode: ThemeMode.dark);
    expect(appearance.mode, ThemeMode.dark);
  });

  testWidgets('keeps what it does not know and shows the default', (
    tester,
  ) async {
    final appearance = Appearance(
      looks: _looks,
      words: _words,
      choice: const AppearanceChoice(
        look: 'from-a-server',
        mode: 'dim',
        language: 'fr',
      ),
    );
    addTearDown(appearance.dispose);
    expect(appearance.look.id, 'neutral');
    expect(appearance.mode, ThemeMode.system);
    // The system's, as if none were chosen.
    expect(appearance.language, 'en-US');
    expect(appearance.choice.toMap(), {
      'look': 'from-a-server',
      'mode': 'dim',
      'language': 'fr',
    });
    var heard = 0;
    appearance.addListener(() => heard++);
    // One that comes late takes the default's place.
    appearance.looks = [
      ..._looks,
      AppLook.fromSeed('from-a-server', 'Acme', const Color(0xFF00897B)),
    ];
    expect(appearance.look.label, 'Acme');
    expect(heard, 1);
  });

  testWidgets(
    'tells the app what the person chose, and takes it from outside',
    (tester) async {
      final kept = <Map<String, String>>[];
      final appearance = Appearance(
        looks: _looks,
        words: _words,
        onChanged: (choice) => kept.add(choice.toMap()),
      );
      addTearDown(appearance.dispose);
      var heard = 0;
      appearance.addListener(() => heard++);
      appearance.choose(look: 'paper', language: 'es');
      appearance.choose(look: 'paper');
      expect(kept, [
        {'look': 'paper', 'mode': '', 'language': 'es'},
      ]);
      appearance.choice = const AppearanceChoice(mode: 'light');
      appearance.choice = const AppearanceChoice(mode: 'light');
      expect((kept.length, heard), (1, 2));
      expect(
        (appearance.look.id, appearance.mode),
        ('neutral', ThemeMode.light),
      );
      appearance.choose(mode: ThemeMode.system);
      expect(kept.last['mode'], '');
    },
  );

  testWidgets('keeps what the organisation set', (tester) async {
    final appearance = Appearance(
      looks: _looks,
      choice: const AppearanceChoice(look: 'neutral', mode: 'light'),
      lockedLook: 'paper',
      lockedMode: ThemeMode.dark,
    );
    addTearDown(appearance.dispose);
    expect((appearance.look.id, appearance.mode), ('paper', ThemeMode.dark));
    appearance.choose(look: 'neutral', mode: ThemeMode.system);
    expect(appearance.choice.mode, 'light');
    appearance
      ..lockedLook = null
      ..lockedMode = null;
    expect((appearance.look.id, appearance.mode), ('neutral', ThemeMode.light));
  });

  testWidgets('brands the looks, and each once', (tester) async {
    final appearance = Appearance(
      looks: _looks,
      brand: const AppBrand(name: 'Acme', accent: '#004D40'),
    );
    addTearDown(appearance.dispose);
    expect(
      appearance.look.side(Brightness.light).tokens.accent,
      const Color(0xFF004D40),
    );
    final drawn = appearance.look.theme(Brightness.light);
    appearance.looks = _looks;
    expect(appearance.look.theme(Brightness.light), same(drawn));
    expect(appearance.words.brand!.name, 'Acme');
  });

  testWidgets('follows the system language while none is chosen', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [
      Locale('de'),
      Locale('es', 'MX'),
    ];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final appearance = Appearance(looks: _looks, words: _words);
    addTearDown(appearance.dispose);
    expect(appearance.language, 'es-MX');
    var heard = 0;
    appearance.addListener(() => heard++);
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'GB')];
    expect(appearance.language, 'en-GB');
    expect(heard, 1);
  });

  testWidgets('offers a reader the script of their region, and Norwegian', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    (String, String) read(Locale system, Map<String, String> titles) {
      tester.platformDispatcher.localesTestValue = [system];
      final appearance = Appearance(
        looks: _looks,
        words: WordPack(
          defaultLanguage: 'en',
          strings: {
            for (final MapEntry(key: language, value: title) in {
              'en': 'Notes',
              ...titles,
            }.entries)
              language: {'app.title': title},
          },
        ),
      );
      addTearDown(appearance.dispose);
      return (appearance.language, appearance.words('app.title'));
    }

    const taiwan = Locale('zh', 'TW');
    expect(read(taiwan, {'zh': '笔记', 'zh-Hant': '筆記'}), ('zh-TW', '筆記'));
    expect(read(taiwan, {'zh-Hant': '筆記'}), ('zh-TW', '筆記'));
    // A pack written by region is for who reads its script.
    const hongKong = Locale.fromSubtags(
      languageCode: 'zh',
      scriptCode: 'Hant',
      countryCode: 'HK',
    );
    expect(read(hongKong, {'zh-TW': '筆記'}), ('zh-TW', '筆記'));
    expect(read(const Locale('zh', 'CN'), {'zh-TW': '筆記'}), ('en', 'Notes'));
    expect(read(const Locale('nb', 'NO'), {'no': 'Notater'}), (
      'nb-NO',
      'Notater',
    ));
  });

  testWidgets("gives Flutter's own words the base language however it is "
      'written', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('de')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final appearance = Appearance(
      looks: _looks,
      words: const WordPack(
        defaultLanguage: 'pt_BR',
        strings: {
          'pt_BR': {'app.title': 'Notas'},
        },
      ),
    );
    addTearDown(appearance.dispose);
    expect(appearance.language, 'pt-BR');
    late Locale locale;
    await tester.pumpWidget(
      AppearanceBuilder(
        appearance: appearance,
        builder: (context, look) {
          locale = look.locale;
          return const SizedBox();
        },
      ),
    );
    expect(locale, const Locale('pt', 'BR'));
  });

  testWidgets('uses a pack however its languages are written', (tester) async {
    final appearance = Appearance(
      looks: _looks,
      words: const WordPack(
        strings: {
          'en': {'app.title': 'Notes'},
          'pt_BR': {'app.title': 'Notas'},
        },
      ),
    );
    addTearDown(appearance.dispose);
    expect(appearance.languages, ['en', 'pt-BR']);
    appearance.choose(language: appearance.languages.last);
    expect(appearance.words('app.title'), 'Notas');
  });

  testWidgets('refuses two looks of one id', (tester) async {
    final twin = AppLook.fromSeed('neutral', 'Twin', const Color(0xFF00897B));
    expect(() => Appearance(looks: [..._looks, twin]), throwsArgumentError);
    final appearance = Appearance(looks: _looks);
    addTearDown(appearance.dispose);
    expect(() => appearance.looks = [twin, ..._looks], throwsArgumentError);
    expect(appearance.looks, _looks);
  });

  testWidgets('keeps no look that is offered no more', (tester) async {
    final appearance = Appearance(
      looks: _looks,
      brand: const AppBrand(name: 'Acme', accent: '#00695C'),
    );
    addTearDown(appearance.dispose);
    final sent = () {
      final look = AppLook.fromSeed('sent', 'Sent', const Color(0xFF00897B));
      appearance.looks = [look];
      return WeakReference(look);
    }();
    appearance.looks = _looks;
    await tester.runAsync(() async {
      for (var round = 0; round < 400 && sent.target != null; round++) {
        // Enough to have the old objects collected.
        List.generate(64, (_) => List<int>.filled(1 << 14, 0));
        await Future<void>.delayed(Duration.zero);
      }
    });
    expect(sent.target, isNull);
  });

  testWidgets('offers the languages caney has where the app has no words', (
    tester,
  ) async {
    final appearance = Appearance(looks: _looks);
    addTearDown(appearance.dispose);
    expect(appearance.languages, ['en', 'es']);
    expect(() => appearance.looks = const [], throwsArgumentError);
  });
}
