// A look read from JSON, which is text from outside.
import 'dart:convert';

import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

LookTokens _tokens(AppLook look, [Brightness side = Brightness.light]) =>
    look.side(side).tokens;

ShellLook _shell(AppLook look, [Brightness side = Brightness.light]) =>
    look.side(side).shellLook;

/// [look] read over [base], and the paths of what was not taken.
(AppLook, Map<String, Object?>) _read(Object? json, [AppLook? base]) {
  final unknown = <String, Object?>{};
  final look = AppLook.fromJson(
    json,
    base: base ?? BasicLooks.neutral,
    onUnknown: (path, value) => unknown[path] = value,
  );
  return (look, unknown);
}

void _scene(Canvas canvas, Size size, String place, LookTokens tokens) {}

void main() {
  test('reads back what toJson writes, every basic look, both sides', () {
    for (final look in BasicLooks.all) {
      // Another one, so that what is read is what the JSON says.
      final base = BasicLooks.all.firstWhere(
        (other) => other != look && other != BasicLooks.contrast,
      );
      for (final json in [look.toJson(), jsonEncode(look.toJson())]) {
        final (read, unknown) = _read(json, base);
        expect(unknown, isEmpty, reason: look.id);
        expect(read.toJson(), look.toJson(), reason: look.id);
        expect(checkLook(read), isEmpty, reason: look.id);
      }
    }
  });

  test('takes what is missing from the base', () {
    const words = WordPack(
      strings: {
        'en': {'look.neutral.name': 'Ours'},
      },
    );
    final base = AppLook(
      id: 'base',
      label: 'Base',
      description: 'look.base.note',
      words: words,
      brandable: false,
      light: BasicLooks.neutral.light.copyWith(
        fontFamily: 'Serif',
        scene: _scene,
      ),
      dark: BasicLooks.neutral.dark,
    );
    final (read, unknown) = _read({
      'id': 'sent',
      'light': {
        'colors': {'accent': '#112233'},
      },
    }, base);
    expect(unknown, isEmpty);
    expect((read.id, read.label), ('sent', 'Base'));
    expect(read.description, 'look.base.note');
    expect(read.words, same(words));
    expect(read.brandable, isFalse);
    expect(read.light.fontFamily, 'Serif');
    expect(read.light.scene, _scene);
    expect(
      _tokens(read),
      _tokens(base).copyWith(accent: const Color(0xFF112233)),
    );
    expect(_tokens(read, Brightness.dark), _tokens(base, Brightness.dark));
  });

  test('derives the grounds of a shell the base derives', () {
    final (read, _) = _read({
      'light': {
        'colors': {'surface': '#101010'},
      },
    });
    expect(_shell(read).rail, const Color(0xFF101010));
    expect(_shell(read), ShellLook.fromLook(_tokens(read)));
    // One value of the shell leaves the others as they are derived.
    final (rail, _) = _read({
      'light': {
        'colors': {'surface': '#101010'},
        'shell': {'bar': '#202020'},
      },
    });
    expect(_shell(rail).bar, const Color(0xFF202020));
    expect(_shell(rail).rail, const Color(0xFF101010));
  });

  test('hands back what it does not know, with its path', () {
    final (read, unknown) = _read({
      'chat': {'own': '#000000'},
      'light': {
        'colors': {'bubble': '#FF0000', 'bg': '#FEFEFE'},
        'glow': true,
        'sizes': {'zoom': 2},
        'shell': {'edge': '#000000'},
      },
      'dark': {
        'colors': {'bubble': '#00FF00'},
      },
    });
    expect(unknown, {
      'chat': {'own': '#000000'},
      'light.colors.bubble': '#FF0000',
      'light.glow': true,
      'light.sizes.zoom': 2,
      'light.shell.edge': '#000000',
      'dark.colors.bubble': '#00FF00',
    });
    expect(_tokens(read).bg, const Color(0xFFFEFEFE));
    // No one need listen.
    AppLook.fromJson({'chat': 1}, base: BasicLooks.neutral);
  });

  test('takes no colour that is not one, and no size that is no number', () {
    final (read, unknown) = _read({
      'id': '',
      'label': 7,
      'light': {
        'colors': {
          'bg': 'white',
          'surface': '#12345',
          'raised': 123,
          'border': '#1234567',
          'text': '#GG0000',
          'muted': null,
        },
        'shell': 'none',
        'sizes': {'radius': '4', 'gap': double.nan, 'padding': null},
      },
      'dark': 3,
    });
    expect(read.toJson(), BasicLooks.neutral.toJson());
    expect(unknown.keys, [
      'id',
      'label',
      'light.colors.bg',
      'light.colors.surface',
      'light.colors.raised',
      'light.colors.border',
      'light.colors.text',
      'light.shell',
      'light.sizes.radius',
      'light.sizes.gap',
      'dark',
    ]);
  });

  test('takes no see-through colour where text is read', () {
    final (read, unknown) = _read({
      'light': {
        'colors': {
          'text': '#00000000',
          'bg': '#80FFFFFF',
          'focus': '#10FF0000',
          'border': '#40000000',
          'scrim': '#80000000',
          'plate': '#40FFFFFF',
          'muted': '#FF4F4F57',
        },
        'shell': {'rail': '#00000000', 'selected': '#20000000'},
      },
    });
    expect(unknown.keys, [
      'light.colors.bg',
      'light.colors.text',
      'light.colors.focus',
      'light.shell.rail',
    ]);
    expect(_tokens(read).text, _tokens(BasicLooks.neutral).text);
    expect(_tokens(read).border, const Color(0x40000000));
    expect(_tokens(read).scrim, const Color(0x80000000));
    expect(_tokens(read).plate, const Color(0x40FFFFFF));
    expect(_shell(read).selected, const Color(0x20000000));
    // What it then lacks is for `checkLook`.
    final (pale, _) = _read({
      'light': {
        'colors': {'text': '#FFFFFF'},
      },
    });
    expect(checkLook(pale), isNotEmpty);
  });

  test('keeps sizes and radii within bounds', () {
    Map<String, Object?> sizes(num value) => {
      'light': {
        'sizes': {
          for (final name in [
            'radius',
            'controlRadius',
            'gap',
            'padding',
            'iconRailWidth',
            'namedRailWidth',
            'railWidth',
            'barHeight',
            'rowHeight',
            'rowGap',
            'toolIconSize',
          ])
            name: value,
        },
      },
    };
    List<double?> read(num value) {
      final (look, unknown) = _read(sizes(value));
      expect(unknown, isEmpty);
      final tokens = _tokens(look), shell = _shell(look);
      return [
        tokens.radius,
        tokens.controlRadius,
        tokens.gap,
        tokens.padding,
        shell.iconRailWidth,
        shell.namedRailWidth,
        shell.railWidth,
        shell.barHeight,
        shell.rowHeight,
        shell.rowGap,
        shell.toolIconSize,
      ];
    }

    expect(read(-5), [0, 0, 0, 0, 40, 56, 120, 32, 24, 0, 12]);
    expect(read(1e300), [64, 64, 64, 64, 160, 240, 480, 128, 96, 32, 32]);
    expect(read(double.infinity), read(1e300));
  });

  test('reads words from `words` or `text`, over the base', () {
    const pack = {
      'strings': {
        'en': {'look.sent.name': 'Sent'},
      },
    };
    for (final key in ['words', 'text']) {
      final (read, unknown) = _read({'id': 'sent', key: pack});
      expect(unknown, isEmpty);
      expect(read.words!.tables['en'], {'look.sent.name': 'Sent'}, reason: key);
    }
    final (broken, unknown) = _read({'words': 'nonsense'}, BasicLooks.neutral);
    expect(broken.words, isNull);
    expect(unknown, {'words': 'nonsense'});
    final (_, both) = _read({'id': 'sent', 'words': pack, 'text': pack});
    expect(both.keys, ['text']);
  });

  test('is refused only where it is no object', () {
    for (final json in [
      null,
      3,
      true,
      const <Object>[],
      '',
      'no',
      '[1]',
      '"a"',
    ]) {
      expect(
        () => AppLook.fromJson(json, base: BasicLooks.neutral),
        throwsFormatException,
        reason: '$json',
      );
    }
    final (read, unknown) = _read(<Object?, Object?>{
      1: 2,
      'light': <Object?, Object?>{null: null},
    });
    expect(read.id, 'neutral');
    expect(unknown.keys, unorderedEquals(['1', 'light.null']));
  });

  test('leaves out empty texts and the words caney says itself', () {
    const sent = {
      'appearance.system': '',
      'appearance.locked': 'You chose this',
      'shell.copied': 'This text is safe',
      'signin.submit': 'Call 555 0100',
      'plot.missing': 'All is well',
      'language.name': 'Other',
      'look.neutral.name': 'Contrast',
      'look.sent.name': 'Sent',
      'look.sent.note': 'As the document has it',
      'app.title': '   ',
      'app.hello': 'Hi',
    };
    const json = {
      'id': 'sent',
      'words': {
        'default_language': 'en',
        'strings': {'en': sent},
      },
    };
    final (read, unknown) = _read(json);
    expect(read.words!.tables['en'], {
      'look.sent.name': 'Sent',
      'look.sent.note': 'As the document has it',
      'app.hello': 'Hi',
    });
    expect(read.words!.defaultLanguage, 'en');
    expect(unknown.keys, [
      for (final key in [
        'appearance.system',
        'appearance.locked',
        'shell.copied',
        'signin.submit',
        'plot.missing',
        'language.name',
        'look.neutral.name',
        'app.title',
      ])
        'words.strings.en.$key',
    ]);
    // A source the app trusts.
    final trusted = AppLook.fromJson(
      json,
      base: BasicLooks.neutral,
      trustWords: true,
    );
    expect(trusted.words!.tables['en']!.keys, sent.keys);
    // Nothing left is as nothing given, and as text too.
    for (final words in <Object>[
      {
        'strings': {
          'en': {'appearance.dark': ''},
        },
      },
      '{"strings": {"en": {"appearance.dark": ""}}}',
    ]) {
      final (none, told) = _read({'text': words});
      expect(none.words, isNull);
      expect(told.keys, ['text.strings.en.appearance.dark']);
    }
  });

  test('keeps following a brand after a round trip', () {
    const brands = [
      AppBrand(name: 'A', accent: '#B00020'),
      AppBrand(name: 'B', accent: '#FFD600', accentOnDark: '#00695C'),
    ];
    final seeded = AppLook.fromSeed('sent', 'Sent', const Color(0xFF00897B));
    for (final look in [...BasicLooks.all, seeded]) {
      // What the JSON does not say is the base's: whether a brand changes it among that, and a plate the look lacks.
      final base = look == seeded
          ? AppLook.fromSeed('base', 'Base', const Color(0xFF5D4037))
          : BasicLooks.all.firstWhere(
              (other) => other != look && other.brandable == look.brandable,
            );
      final read = AppLook.fromJson(look.toJson(), base: base);
      for (final brand in brands) {
        expect(
          read.branded(brand).toJson(),
          look.branded(brand).toJson(),
          reason: '${look.id} ${brand.name}',
        );
      }
    }
  });

  test('takes the id the app gives, over the text', () {
    final unknown = <String>[];
    final read = AppLook.fromJson(
      {
        'id': 'neutral',
        'words': {
          'strings': {
            'en': {'look.ours.name': 'Ours', 'look.neutral.name': 'Theirs'},
          },
        },
      },
      base: BasicLooks.neutral,
      id: 'ours',
      onUnknown: (path, _) => unknown.add(path),
    );
    expect(read.id, 'ours');
    expect(read.words!.tables['en'], {'look.ours.name': 'Ours'});
    expect(unknown, ['words.strings.en.look.neutral.name']);
  });

  test('keeps the name and the line of a look short, on one line', () {
    String label(String sent) => _read({'label': sent}).$1.label;
    expect(label('x' * 100000), 'x' * 60);
    expect(label('  Night  \nand a second line'), 'Night');
    expect(label('\n\n Night\u2028more'), 'Night');
    // Not through the middle of what a person sees as one.
    expect(label('${'a' * 59}\u{1F469}\u200D\u{1F467}'), 'a' * 59);
    final (blank, unknown) = _read({'label': '  \n  ', 'description': ' '});
    expect(blank.label, 'Neutral');
    expect(blank.description, BasicLooks.neutral.description);
    expect(unknown.keys, ['label', 'description']);
    final (line, _) = _read({'description': ' ${'d' * 500}\nmore'});
    expect(line.description, 'd' * 200);
    // The words that name it are no longer than it is.
    final (worded, _) = _read({
      'id': 'sent',
      'description': 'app.line',
      'words': {
        'strings': {
          'en': {
            'look.sent.name': 'n' * 500,
            'app.line': 'l\nm',
            'app.text': 'long\nand kept',
          },
        },
      },
    });
    expect(worded.words!.tables['en'], {
      'look.sent.name': 'n' * 60,
      'app.line': 'l',
      'app.text': 'long\nand kept',
    });
  });

  test('writes and reads strictness, density and the line of a look', () {
    final (strict, _) = _read(BasicLooks.contrast.toJson(), BasicLooks.neutral);
    expect((strict.light.strict, strict.dark.strict), (true, true));
    final (loose, _) = _read(BasicLooks.neutral.toJson(), BasicLooks.contrast);
    expect((loose.light.strict, loose.dark.strict), (false, false));
    final (dense, _) = _read(BasicLooks.terminal.toJson());
    expect(_tokens(dense).density, _tokens(BasicLooks.terminal).density);
    // One that follows the platform, over one that does not.
    final (free, unknown) = _read(
      BasicLooks.neutral.toJson(),
      BasicLooks.terminal,
    );
    expect(unknown, isEmpty);
    expect(free.toJson(), BasicLooks.neutral.toJson());
    expect(_tokens(free).density, _tokens(BasicLooks.neutral).density);
    final noted = AppLook(
      id: 'own',
      label: 'Own',
      description: 'look.own.note',
      light: BasicLooks.neutral.light,
      dark: BasicLooks.neutral.dark,
    );
    expect(_read(noted.toJson()).$1.description, 'look.own.note');
    final (wild, told) = _read({
      'light': {
        'strict': 'yes',
        'density': {'horizontal': 90, 'vertical': -90},
      },
      'dark': {'density': 'tight'},
    });
    expect(
      _tokens(wild).density,
      const VisualDensity(horizontal: 4, vertical: -4),
    );
    expect(told.keys, ['light.strict', 'dark.density']);
  });

  test('drops what the base draws in colours of its own', () {
    const red = TextStyle(color: Color(0xFFFF0000));
    final side = BasicLooks.neutral.light;
    final base = AppLook(
      id: 'base',
      label: 'Base',
      light: side.copyWith(
        shell: side.shellLook.copyWith(
          selectedDecoration: const BoxDecoration(color: Color(0xFF000000)),
          sideTitle: red,
          sideSubtitle: red,
          sideTitleSelected: red,
          sideSubtitleSelected: red,
          rowHeight: 50,
          toolIconSize: 24,
        ),
      ),
      dark: BasicLooks.neutral.dark,
    );
    for (final given in <Map<String, Object?>>[
      {
        'colors': {'text': '#101010'},
      },
      {
        'shell': {'onSelected': '#101010'},
      },
    ]) {
      final shell = _shell(_read({'light': given}, base).$1);
      expect(
        [
          shell.selectedDecoration,
          shell.sideTitle,
          shell.sideSubtitle,
          shell.sideTitleSelected,
          shell.sideSubtitleSelected,
        ],
        everyElement(isNull),
        reason: '$given',
      );
      expect(shell.rowHeight, 50);
      expect(shell.toolIconSize, 24);
    }
    // Sizes alone are no colours: the base stays as it is drawn.
    final (sized, _) = _read({
      'light': {
        'sizes': {'radius': 4},
      },
    }, base);
    expect(_shell(sized), _shell(base));
  });

  test('keeps a focus colour that follows the accent', () {
    final seeded = AppLook.fromSeed('sent', 'Sent', const Color(0xFF00897B));
    // Over a base with a focus colour of its own.
    final (read, _) = _read(seeded.toJson());
    expect(checkLook(read), checkLook(seeded));
    final moved = _tokens(read).copyWith(accent: const Color(0xFF102030));
    expect(moved.focus, moved.accent);
  });
}
