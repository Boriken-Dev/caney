// The look tokens: the scheme's mapping, a theme's own tokens, lerp, copyWith, equality and the contrast check.
import 'package:caney/caney.dart';
import 'package:caney/testing.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const seeds = [
  Color(0xFFD32F2F),
  Color(0xFFF57C00),
  Color(0xFFFBC02D),
  Color(0xFF388E3C),
  Color(0xFF00897B),
  Color(0xFF1976D2),
  Color(0xFF512DA8),
  Color(0xFFC2185B),
];

ColorScheme scheme(Color seed, Brightness brightness) =>
    ColorScheme.fromSeed(seedColor: seed, brightness: brightness);

Future<LookTokens> tokensUnder(WidgetTester tester, ThemeData theme) async {
  late LookTokens found;
  await tester.pumpWidget(
    Theme(
      data: theme,
      child: Builder(
        builder: (context) {
          found = LookTokens.of(context);
          return const SizedBox();
        },
      ),
    ),
  );
  return found;
}

void main() {
  group('of', () {
    testWidgets('an app with no extension gets the scheme\'s tokens', (
      tester,
    ) async {
      final colors = scheme(seeds[5], Brightness.light);
      final look = await tokensUnder(tester, ThemeData(colorScheme: colors));
      expect(look.text, colors.onSurface);
      expect(look, LookTokens.fromScheme(colors));
    });

    testWidgets('a theme\'s own tokens win over the scheme', (tester) async {
      final own = LookTokens.fromScheme(scheme(seeds[0], Brightness.dark))
          .copyWith(accent: const Color(0xFF123456), radius: 3);
      final theme = ThemeData(
        colorScheme: scheme(seeds[5], Brightness.light),
        extensions: [own],
      );
      expect(await tokensUnder(tester, theme), own);
    });
  });

  group('fromScheme', () {
    for (final brightness in Brightness.values) {
      test('maps each colour, ${brightness.name}', () {
        final s = scheme(seeds[6], brightness);
        final look = LookTokens.fromScheme(s);
        expect(look.bg, s.surface);
        expect(look.surface, s.surfaceContainerLow);
        expect(look.raised, s.surfaceContainerHigh);
        expect(look.border, s.outlineVariant);
        expect(look.text, s.onSurface);
        expect(look.muted, s.onSurfaceVariant);
        expect(look.accent, s.primary);
        expect(look.onAccent, s.onPrimary);
        expect(look.danger, s.error);
        // success and warning are fixed greens and ambers chosen by brightness.
        expect(look.success, isNot(s.tertiary));
        expect(
          LookTokens.fromScheme(scheme(seeds[0], brightness)).success,
          look.success,
        );
        expect(
          LookTokens.fromScheme(scheme(seeds[0], brightness)).warning,
          look.warning,
        );
      });
    }

    test('the sizes default', () {
      final look = LookTokens.fromScheme(scheme(seeds[5], Brightness.light));
      expect(look.radius, 12);
      expect(look.controlRadius, 8);
      expect(look.gap, 16);
      expect(look.padding, 12);
      expect(look.density, VisualDensity.adaptivePlatformDensity);
    });

    test('success and warning differ between light and dark', () {
      final light = LookTokens.fromScheme(scheme(seeds[5], Brightness.light));
      final dark = LookTokens.fromScheme(scheme(seeds[5], Brightness.dark));
      expect(light.success, isNot(dark.success));
      expect(light.warning, isNot(dark.warning));
    });
  });

  group('lerp', () {
    final a = LookTokens.fromScheme(scheme(seeds[5], Brightness.light))
        .copyWith(density: VisualDensity.compact);
    final b = LookTokens.fromScheme(scheme(seeds[0], Brightness.dark)).copyWith(
      radius: 20,
      controlRadius: 4,
      gap: 8,
      padding: 20,
      density: VisualDensity.comfortable,
    );

    test('at 0 and 1 it is each end', () {
      expect(a.lerp(b, 0), a);
      expect(a.lerp(b, 1), b);
    });

    test('at 0.5 it is between', () {
      final mid = a.lerp(b, 0.5);
      expect(mid.radius, 16);
      expect(mid.controlRadius, 6);
      expect(mid.gap, 12);
      expect(mid.padding, 16);
      expect(mid.bg, Color.lerp(a.bg, b.bg, 0.5));
      expect(mid.accent, Color.lerp(a.accent, b.accent, 0.5));
      expect(mid.onAccent, Color.lerp(a.onAccent, b.onAccent, 0.5));
      expect(mid.density, VisualDensity.lerp(a.density, b.density, 0.5));
    });

    test('with null it returns this', () {
      expect(identical(a.lerp(null, 0.5), a), isTrue);
    });
  });

  group('copyWith and equality', () {
    final base = LookTokens.fromScheme(scheme(seeds[3], Brightness.light));

    test('changes one value and leaves the rest', () {
      final changed = base.copyWith(gap: 99);
      expect(changed.gap, 99);
      expect(changed.copyWith(gap: base.gap), base);
      expect(changed, isNot(base));
    });

    test('equal values are equal with the same hashCode', () {
      final same = LookTokens.fromScheme(scheme(seeds[3], Brightness.light));
      expect(same, base);
      expect(same.hashCode, base.hashCode);
      expect(base.copyWith(danger: const Color(0xFF000000)), isNot(base));
      expect(base.copyWith(density: VisualDensity.compact), isNot(base));
    });
  });

  group('checkContrast', () {
    test('names the pair of a low-contrast fixture', () {
      final base = LookTokens.fromScheme(scheme(seeds[5], Brightness.light));
      final low = base.copyWith(muted: base.bg);
      final lines = checkContrast(low);
      expect(lines, isNotEmpty);
      expect(lines.any((l) => l.contains('muted') && l.contains('bg')), isTrue);
      expect(lines.any((l) => l.contains('onAccent')), isFalse);
    });

    test('names onAccent on accent', () {
      final base = LookTokens.fromScheme(scheme(seeds[5], Brightness.light));
      final lines = checkContrast(base.copyWith(onAccent: base.accent));
      expect(lines.single, contains('onAccent'));
    });

    for (final brightness in Brightness.values) {
      for (final seed in seeds) {
        test('fromScheme passes, ${brightness.name} ${seed.toARGB32()}', () {
          final look = LookTokens.fromScheme(scheme(seed, brightness));
          expect(checkContrast(look), isEmpty);
        });
      }
    }
  });
}
