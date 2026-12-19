// A vector background of the sign-in screen: the recolouring of its sentinel colours, an asset and a string, the cache, the fade and a
// drawing that cannot be read.
import 'package:caney/caney.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_support.dart';

String hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

Future<void> pump(
  WidgetTester tester,
  SignInBackground background, {
  ThemeMode mode = ThemeMode.light,
  bool disableAnimations = false,
}) => pumpSignIn(
  tester,
  methods: const [passwordMethod],
  callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
  background: background,
  mode: mode,
  disableAnimations: disableAnimations,
);

void main() {
  group('recolourSvg', () {
    test('replaces each sentinel by its colour, whatever its case', () {
      final out = recolourSvg(sentinelSvg, {
        '#a00001': const Color(0xFF112233),
        '#a00002': const Color(0xFF445566),
      });
      expect(out, contains('fill="#112233"'));
      expect(out, contains('fill="#445566"'));
      expect(out, isNot(contains('#a00001')));
      expect(out.toLowerCase(), isNot(contains('#a00002')));
    });

    test('leaves other colours and unnamed sentinels as drawn', () {
      final out = recolourSvg(sentinelSvg, {
        '#a00001': const Color(0xFF112233),
      });
      expect(out, contains('#123456'));
      expect(out, contains('#a00003'));
    });

    test('is one pass: a colour that is another sentinel stays', () {
      final out = recolourSvg('<a fill="#a00001"/><b fill="#a00002"/>', {
        '#a00001': const Color(0xFFA00002),
        '#a00002': const Color(0xFF000000),
      });
      expect(out, '<a fill="#a00002"/><b fill="#000000"/>');
    });

    test('does not match the start of a longer colour', () {
      expect(
        recolourSvg('<a fill="#a000011"/>', {
          '#a00001': const Color(0xFF000000),
        }),
        '<a fill="#a000011"/>',
      );
    });

    test('with no colours the text is returned as it is', () {
      expect(
        identical(recolourSvg(sentinelSvg, const {}), sentinelSvg),
        isTrue,
      );
    });
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF6750A4),
      brightness: mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
    );

    testWidgets('an SVG string is drawn in the ${mode.name} scheme', (
      tester,
    ) async {
      await pump(
        tester,
        SignInBackground.svgString(sentinelSvg, colours: sentinelColours),
        mode: mode,
      );
      await settleSvg(tester);
      final themed = Theme.of(tester.element(find.byType(SignInScreen)));
      final text = drawnSvg(tester);
      expect(
        find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_RawPictureVectorGraphicWidget',
        ),
        findsOneWidget,
      );
      expect(text, contains(hex(themed.colorScheme.primaryContainer)));
      expect(text, contains(hex(themed.colorScheme.tertiary)));
      expect(text, contains(hex(themed.colorScheme.secondary)));
      expect(text, contains('#123456'));
      expect(text.toLowerCase(), isNot(contains('#a0000')));
      expect(scheme.brightness, themed.colorScheme.brightness);
    });
  }

  testWidgets('light and dark draw different colours from one drawing', (
    tester,
  ) async {
    final background = SignInBackground.svgString(
      sentinelSvg,
      colours: sentinelColours,
    );
    await pump(tester, background);
    await settleSvg(tester);
    final light = drawnSvg(tester);
    await pump(tester, background, mode: ThemeMode.dark);
    await settleSvg(tester);
    expect(drawnSvg(tester), isNot(light));
  });

  testWidgets('an SVG asset is read from its bundle, faded in', (tester) async {
    await pump(
      tester,
      SignInBackground.svgAsset(
        'art/backdrop.svg',
        bundle: TextBundle({'art/backdrop.svg': sentinelSvg}),
        colours: sentinelColours,
      ),
    );
    await settleSvg(tester);
    final scheme = Theme.of(tester.element(find.byType(SignInScreen)))
        .colorScheme;
    expect(drawnSvg(tester), contains(hex(scheme.primaryContainer)));
    expect(
      find.byKey(const ValueKey('sign-in-background-fade')),
      findsOneWidget,
    );
  });

  testWidgets('an asset of a package is named by its package', (tester) async {
    await pump(
      tester,
      SignInBackground.svgAsset(
        'art/backdrop.svg',
        package: 'brand',
        bundle: TextBundle({'packages/brand/art/backdrop.svg': sentinelSvg}),
        colours: sentinelColours,
      ),
    );
    await settleSvg(tester);
    expect(find.byType(SvgPicture), findsOneWidget);
  });

  testWidgets('reduced motion skips the fade', (tester) async {
    await pump(
      tester,
      SignInBackground.svgAsset(
        'art/backdrop.svg',
        bundle: TextBundle({'art/backdrop.svg': sentinelSvg}),
        colours: sentinelColours,
      ),
      disableAnimations: true,
    );
    await settleSvg(tester);
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(find.byKey(const ValueKey('sign-in-background-fade')), findsNothing);
  });

  testWidgets('the text is recoloured on a theme change, not on a rebuild', (
    tester,
  ) async {
    SignInBackground make() => SignInBackground.svgString(
      sentinelSvg,
      colours: {
        for (final e in sentinelColours.entries) e.key: (s) => e.value(s),
      },
    );
    await pump(tester, make());
    await settleSvg(tester);
    final first = drawnSvg(tester);
    // A new background with new closures, the same scheme: the same string.
    await pump(tester, make());
    await tester.pump();
    expect(identical(drawnSvg(tester), first), isTrue);
    await pump(tester, make(), mode: ThemeMode.dark);
    await tester.pumpAndSettle();
    expect(drawnSvg(tester), isNot(first));
  });

  testWidgets('the panel, scrim and tint apply as for a raster picture', (
    tester,
  ) async {
    await pump(
      tester,
      SignInBackground.svgString(
        sentinelSvg,
        colours: sentinelColours,
        tint: const Color(0x33FF0000),
        scrim: 0.5,
        panelOpacity: 0.1,
      ),
    );
    await settleSvg(tester);
    final scrim = find.byWidgetPredicate(
      (w) =>
          w is ColoredBox &&
          w.color == const Color(0xFFFFFFFF).withValues(alpha: 0.5),
    );
    expect(scrim, findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is ColoredBox && w.color == const Color(0x33FF0000),
      ),
      findsOneWidget,
    );
    final scheme = Theme.of(tester.element(find.byType(SignInScreen)))
        .colorScheme;
    final raised = panelOpacityFor(
      surface: scheme.surface,
      text: scheme.onSurface,
      opacity: 0.1,
    );
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).color ==
                scheme.surface.withValues(alpha: raised),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a malformed SVG leaves the gradient', (tester) async {
    const gradient = SignInGradient(
      light: [Color(0xFFEEEEEE), Color(0xFFCCCCCC)],
      dark: [Color(0xFF222222), Color(0xFF000000)],
    );
    await pump(
      tester,
      SignInBackground.svgString('<svg><rect', gradient: gradient),
    );
    await settleSvg(tester);
    expect(tester.takeException(), isNull);
    expect(
      find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_RawPictureVectorGraphicWidget',
      ),
      findsNothing,
    );
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).gradient != null,
      ),
      findsOneWidget,
    );
    expect(submitButton(), findsOneWidget);
  });

  testWidgets('an asset that is not there leaves the gradient', (tester) async {
    await pump(
      tester,
      SignInBackground.svgAsset('missing.svg', bundle: TextBundle(const {})),
    );
    await settleSvg(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(SvgPicture), findsNothing);
    expect(submitButton(), findsOneWidget);
  });
}
