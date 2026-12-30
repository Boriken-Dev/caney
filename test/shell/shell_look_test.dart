// ShellLook and ShellWords: the theme's own values, the derivation from LookTokens, lerp and equality, the words a scope replaces,
// and the rule that the shell imports only Flutter, material_ui and caney's own look and windows libraries (with what
// selecting and copying text takes, and the other side of the look, which `PictureFrame` draws over a picture), and what
// keeps a browser's menu away from the app's.
import 'dart:io';

import 'package:caney/look.dart';
import 'package:caney/shell.dart';
import 'package:caney/sign_in.dart' show contrastRatio;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<ShellLook> lookUnder(WidgetTester tester, ThemeData theme) async {
  late ShellLook found;
  await tester.pumpWidget(
    Theme(
      data: theme,
      child: Builder(
        builder: (context) {
          found = ShellLook.of(context);
          return const SizedBox();
        },
      ),
    ),
  );
  return found;
}

class _Spanish extends ShellWords {
  const _Spanish();
  @override
  String get sections => 'Secciones';
}

void main() {
  group('ShellLook', () {
    test(
      'the rail is 56 and 226 wide and the bar 56 high unless told otherwise',
      () {
        final look = ShellLook.fromLook(
          LookTokens.fromScheme(ColorScheme.fromSeed(seedColor: Colors.teal)),
        );
        expect(look.iconRailWidth, 56);
        expect(look.railWidth, 226);
        expect(look.barHeight, 56);
      },
    );

    test('fromLook takes the grounds from the tokens', () {
      final tokens = LookTokens.fromScheme(
        ColorScheme.fromSeed(seedColor: Colors.indigo),
      );
      final look = ShellLook.fromLook(tokens);
      expect(look.rail, tokens.surface);
      expect(look.bar, tokens.surface);
      expect(look.onSelected, tokens.text);
    });

    test(
      'the selected entry reads at 4.5:1 for every seed, light and dark',
      () {
        for (final seed in Colors.primaries) {
          for (final brightness in Brightness.values) {
            final look = ShellLook.fromLook(
              LookTokens.fromScheme(
                ColorScheme.fromSeed(seedColor: seed, brightness: brightness),
              ),
            );
            expect(
              contrastRatio(look.onSelected, look.selected),
              greaterThanOrEqualTo(4.5),
              reason: '$seed $brightness',
            );
          }
        }
      },
    );

    testWidgets(
      'of finds the theme\'s own, else derives it from the theme\'s tokens',
      (tester) async {
        const own = ShellLook(
          rail: Color(0xFF111111),
          bar: Color(0xFF222222),
          selected: Color(0xFF333333),
          onSelected: Color(0xFFFFFFFF),
        );
        final theme = ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
        );
        expect(
          await lookUnder(tester, theme.copyWith(extensions: [own])),
          same(own),
        );
        final tokens = LookTokens.fromScheme(theme.colorScheme)
            .copyWith(surface: const Color(0xFFAA0000));
        expect(
          (await lookUnder(tester, theme.copyWith(extensions: [tokens]))).rail,
          const Color(0xFFAA0000),
        );
        expect(
          (await lookUnder(tester, theme)).rail,
          LookTokens.fromScheme(theme.colorScheme).surface,
        );
      },
    );

    test('copyWith, lerp and equality go by value', () {
      const a = ShellLook(
        rail: Color(0xFF000000),
        bar: Color(0xFF000000),
        selected: Color(0xFF000000),
        onSelected: Color(0xFFFFFFFF),
      );
      final b = a.copyWith(railWidth: 300, rail: const Color(0xFFFFFFFF));
      expect(b.railWidth, 300);
      expect(b.iconRailWidth, 56);
      expect(a, a.copyWith());
      expect(a.hashCode, a.copyWith().hashCode);
      expect(a, isNot(b));
      expect(a.lerp(b, 1), b);
      expect(a.lerp(b, 0), a);
      expect(a.lerp(null, .5), a);
      expect(a.lerp(b, .5).railWidth, closeTo(263, .001));
      final c = a.copyWith(
        selectedDecoration: const BoxDecoration(color: Color(0xFF123456)),
        selectedIcon: const Color(0xFF654321),
        railPadding: const EdgeInsets.all(16),
        rowHeight: 40,
        rowGap: 0,
        toolIconSize: 24,
      );
      expect(c, isNot(a));
      expect(c, c.copyWith());
      expect(a.lerp(c, 1), c);
      expect(a.rowHeight, isNull);
      expect(a.lerp(c, .4).rowHeight, isNull);
      expect(c.lerp(c.copyWith(rowHeight: 44), .5).rowHeight, 42);
      expect(a.lerp(c, .4).toolIconSize, isNull);
      expect(c.lerp(c.copyWith(toolIconSize: 28), .5).toolIconSize, 26);
      expect(
        a.lerp(c, .5).railPadding,
        const EdgeInsets.fromLTRB(11, 12, 11, 12),
      );
      expect(
        a.lerp(c, .5).selectedIcon,
        Color.lerp(a.onSelected, c.selectedIcon, .5),
      );
      expect(a.lerp(b, .5).selectedIcon, isNull);
    });
  });

  group('ShellWords', () {
    testWidgets('are English until a scope gives others', (tester) async {
      late ShellWords seen;
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            seen = ShellWords.of(context);
            return const SizedBox();
          },
        ),
      );
      expect(seen.sections, 'Sections');
      expect(seen.badge(1), '1 new');
      expect(seen.badge(7), '7 new');
      await tester.pumpWidget(
        ShellWordsScope(
          words: const _Spanish(),
          child: Builder(
            builder: (context) {
              seen = ShellWords.of(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(seen.sections, 'Secciones');
    });
  });

  test('the shell imports only Flutter, material_ui, clock, caney_core and caney\'s look and windows, '
      'and for a picture\'s frame the look\'s other side and what catches a pointer', () {
    final allowed = RegExp(
      r"^import '(dart:[a-z_]+|package:(flutter|material_ui|cupertino_ui|caney|caney_core|clock)/[^']*|[^:']+)'",
    );
    for (final file in Directory('lib/src/shell').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      for (final line in file.readAsLinesSync()) {
        if (!line.startsWith('import ')) continue;
        expect(allowed.hasMatch(line), isTrue, reason: '${file.path}: $line');
        if (line.contains("'package:caney/")) {
          expect(
            RegExp(r'package:caney/(look|windows)\.dart').hasMatch(line),
            isTrue,
            reason: '${file.path}: $line',
          );
        }
        if (line.contains("'../")) {
          expect(
            RegExp(
              r"'\.\./(\.\./(look|windows)|windows/(frames|page_address)|look/contrast|web/(browser_menu|picture_catch|reload_page)|files/calls|text_marks|selected_lines|odd_address|appearance/in_force)\.dart'",
            ).hasMatch(line),
            isTrue,
            reason: '${file.path}: $line',
          );
        }
      }
    }
  }, testOn: 'vm');
}
