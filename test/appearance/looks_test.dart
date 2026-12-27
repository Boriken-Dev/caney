import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:caney/src/shell/focus_ring.dart';
import 'package:caney/terminal.dart' show TerminalLook;
import 'package:caney/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Accents that read badly on a light ground, a dark one, or both.
const _hard = {
  'yellow': '#FFFF00',
  'near black': '#050505',
  'near white': '#FAFAFA',
  'the brand': '#9A5B1E',
};

LookTokens _tokens(AppLook look, Brightness side, {bool high = false}) =>
    look.theme(side, highContrast: high).extension<LookTokens>()!;

double _ratio(Color a, Color b) {
  final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
  return x > y ? x / y : y / x;
}

class _Wallpaper extends ThemeExtension<_Wallpaper> {
  const _Wallpaper(this.on);

  final bool on;

  @override
  _Wallpaper copyWith() => this;

  @override
  _Wallpaper lerp(_Wallpaper? other, double t) => this;
}

LookSide _side(Brightness side, {List<ThemeExtension<dynamic>>? extensions}) =>
    BasicLooks.neutral.side(side).copyWith(extensions: extensions);

void main() {
  group('the basic looks', () {
    test('are five, each with its own id', () {
      expect(
        [for (final look in BasicLooks.all) look.id],
        ['neutral', 'paper', 'slate', 'terminal', 'contrast'],
      );
    });

    for (final look in BasicLooks.all) {
      final minimum = look.id == 'contrast' ? 7.0 : 4.5;
      test('${look.id} reads at $minimum:1 on both sides', () {
        expect(checkLook(look, minimum: minimum), isEmpty);
      });

      test('${look.id} has a focus colour of its own', () {
        for (final side in Brightness.values) {
          final tokens = _tokens(look, side);
          expect(tokens.focus, isNot(tokens.accent), reason: side.name);
          expect(
            HSLColor.fromColor(tokens.focus).hue,
            isNot(closeTo(HSLColor.fromColor(tokens.accent).hue, 30)),
            reason: side.name,
          );
        }
      });

      for (final MapEntry(key: name, value: accent) in _hard.entries) {
        test('${look.id} reads with $name as the accent', () {
          final branded = look.branded(AppBrand(name: 'x', accent: accent));
          expect(checkLook(branded, minimum: minimum), isEmpty);
        });
      }
    }
  });

  group('a brand', () {
    test('keeps an accent that reads and moves one that does not', () {
      const brand = AppBrand(
        name: 'x',
        accent: '#123A8C',
        accentOnDark: '#20306A',
      );
      final look = BasicLooks.neutral.branded(brand);
      expect(_tokens(look, Brightness.light).accent, const Color(0xFF123A8C));
      final dark = _tokens(look, Brightness.dark);
      expect(dark.accent, isNot(const Color(0xFF20306A)));
      expect(_ratio(dark.accent, dark.bg), greaterThanOrEqualTo(4.5));
      expect(_ratio(dark.onAccent, dark.accent), greaterThanOrEqualTo(4.5));
      expect(
        HSLColor.fromColor(dark.accent).hue,
        closeTo(HSLColor.fromColor(const Color(0xFF20306A)).hue, 4),
      );
    });

    test('leaves the terminal and high contrast as they are', () {
      const brand = AppBrand(name: 'x', accent: '#FF00FF');
      expect(BasicLooks.terminal.branded(brand), same(BasicLooks.terminal));
      expect(BasicLooks.contrast.branded(brand), same(BasicLooks.contrast));
      expect(
        _tokens(
          BasicLooks.neutral.branded(brand),
          Brightness.light,
          high: true,
        ),
        _tokens(BasicLooks.contrast, Brightness.light).copyWith(
          radius: _tokens(BasicLooks.neutral, Brightness.light).radius,
          controlRadius: _tokens(
            BasicLooks.neutral,
            Brightness.light,
          ).controlRadius,
          gap: _tokens(BasicLooks.neutral, Brightness.light).gap,
          padding: _tokens(BasicLooks.neutral, Brightness.light).padding,
          density: _tokens(BasicLooks.neutral, Brightness.light).density,
        ),
      );
    });

    test('with no accent changes nothing', () {
      expect(
        BasicLooks.paper.branded(const AppBrand(name: 'x')),
        same(BasicLooks.paper),
      );
    });

    test("makes the sign-in screen's brand, its accent left to the look", () {
      final mark = MemoryImage(Uint8List(0));
      final brand = AppBrand(name: 'Acme', accent: '#FF00FF', mark: mark);
      final signIn = brand.signIn();
      expect(signIn.name, 'Acme');
      expect(signIn.mark, same(mark));
      expect(signIn.accent, isNull);
      expect(
        () => const AppBrand(name: 'x', mark: 4).signIn(),
        throwsArgumentError,
      );
    });
  });

  group('a theme', () {
    test('is made once for a look and a side', () {
      final look = BasicLooks.slate;
      expect(look.theme(Brightness.light), same(look.theme(Brightness.light)));
      expect(
        look.theme(Brightness.light),
        isNot(same(look.theme(Brightness.dark))),
      );
      expect(
        look.theme(Brightness.dark, highContrast: true),
        same(look.theme(Brightness.dark, highContrast: true)),
      );
    });

    test('draws what Flutter draws from the tokens', () {
      for (final side in Brightness.values) {
        final theme = BasicLooks.paper.theme(side);
        final tokens = theme.extension<LookTokens>()!;
        expect(theme.brightness, side);
        expect(theme.colorScheme.primary, tokens.accent);
        expect(theme.colorScheme.surface, tokens.bg);
        expect(theme.colorScheme.onSurface, tokens.text);
        expect(theme.scaffoldBackgroundColor, tokens.bg);
        expect(theme.dividerTheme.color, tokens.border);
        expect(theme.dialogTheme.backgroundColor, tokens.surface);
        expect(theme.cardTheme.color, tokens.surface);
        expect(theme.popupMenuTheme.color, tokens.raised);
        expect(theme.bottomSheetTheme.backgroundColor, tokens.surface);
        expect(theme.snackBarTheme.backgroundColor, tokens.raised);
        expect(theme.datePickerTheme.backgroundColor, tokens.surface);
        expect(theme.sliderTheme.activeTrackColor, tokens.accent);
        expect(theme.dataTableTheme.dataTextStyle?.color, tokens.text);
        final filled = theme.filledButtonTheme.style!;
        expect(filled.backgroundColor!.resolve({}), tokens.accent);
        expect(filled.foregroundColor!.resolve({}), tokens.onAccent);
        expect(
          filled.foregroundColor!.resolve({WidgetState.disabled}),
          tokens.muted.withValues(alpha: .5),
        );
        expect(
          filled.side!.resolve({WidgetState.focused})!.color,
          tokens.focus,
        );
        expect(theme.disabledColor, tokens.muted.withValues(alpha: .5));
      }
    });

    test('takes its font, and what refine changes', () {
      expect(
        BasicLooks.terminal
            .theme(Brightness.dark)
            .textTheme
            .bodyMedium!
            .fontFamily,
        'monospace',
      );
      final look = AppLook(
        id: 'own',
        label: 'Own',
        light: _side(Brightness.light),
        dark: _side(Brightness.dark),
        refine: (theme, side, {required highContrast}) =>
            theme.copyWith(splashFactory: NoSplash.splashFactory),
      );
      expect(
        look.theme(Brightness.light).splashFactory,
        NoSplash.splashFactory,
      );
    });

    test('tells refine that it is in high contrast', () {
      final asked = <(Brightness, bool)>[];
      final look = AppLook(
        id: 'own',
        label: 'Own',
        light: _side(Brightness.light),
        dark: _side(Brightness.dark),
        refine: (theme, side, {required highContrast}) {
          asked.add((side, highContrast));
          return theme;
        },
      );
      look.theme(Brightness.light);
      look.theme(Brightness.dark, highContrast: true);
      expect(asked, [(Brightness.light, false), (Brightness.dark, true)]);
      expect(
        look.branded(const AppBrand(name: 'x', accent: '#004D40')).refine,
        same(look.refine),
      );
    });

    test('from a seed reads on both sides', () {
      for (final seed in const [
        Color(0xFF2F5D8A),
        Color(0xFFFFFF00),
        Color(0xFF808080),
        Color(0xFFB3261E),
      ]) {
        expect(
          checkLook(AppLook.fromSeed('s', 'S', seed)),
          isEmpty,
          reason: '$seed',
        );
      }
    });
  });

  group('high contrast', () {
    final look = AppLook(
      id: 'own',
      label: 'Own',
      light: LookSide(
        tokens: _side(Brightness.light).tokens,
        extensions: const [_Wallpaper(true)],
        scene: (canvas, size, place, tokens) {},
        highContrast: const LookContrast(extensions: [_Wallpaper(false)]),
      ),
      dark: _side(Brightness.dark, extensions: const [_Wallpaper(true)]),
    );

    test("gives the look's sizes in high contrast colours", () {
      final high = _tokens(BasicLooks.terminal, Brightness.dark, high: true);
      final contrast = _tokens(BasicLooks.contrast, Brightness.dark);
      expect(high.text, contrast.text);
      expect(high.bg, contrast.bg);
      expect(high.radius, _tokens(BasicLooks.terminal, Brightness.dark).radius);
    });

    test('keeps the plate', () {
      const plate = Color(0xFF808080);
      final look = AppLook(
        id: 'own',
        label: 'Own',
        light: LookSide(
          tokens: _side(Brightness.light).tokens.copyWith(plate: plate),
        ),
        dark: _side(Brightness.dark),
      );
      expect(_tokens(look, Brightness.light, high: true).plate, plate);
    });

    test("takes the side's own for it, else its usual extensions", () {
      bool wallpaper(Brightness side, bool high) =>
          look.theme(side, highContrast: high).extension<_Wallpaper>()!.on;
      expect(wallpaper(Brightness.light, false), isTrue);
      expect(wallpaper(Brightness.light, true), isFalse);
      expect(wallpaper(Brightness.dark, true), isTrue);
    });
  });

  group('the check', () {
    final tokens = _side(Brightness.light).tokens;
    List<String> of(LookTokens light, {LookContrast? contrast}) => checkLook(
      AppLook(
        id: 'own',
        label: 'Own',
        light: LookSide(tokens: light, highContrast: contrast),
        dark: _side(Brightness.dark),
      ),
    );

    test('asks 7:1 of high contrast', () {
      expect(
        of(tokens, contrast: LookContrast(tokens: tokens)),
        contains(
          matches(r'^own light high contrast: .*: \d\.\d\d:1, below 7:1$'),
        ),
      );
    });

    test('looks at a selected row under the pointer', () {
      expect(
        of(tokens.copyWith(accent: const Color(0xFF2456C4))),
        contains(
          startsWith('own light: accent on the selected row under the pointer'),
        ),
      );
    });

    test('names a focus colour that looks like the accent', () {
      for (final focus in [tokens.accent, const Color(0xFF2657C2)]) {
        expect(
          of(tokens.copyWith(accent: const Color(0xFF2253BF), focus: focus)),
          contains('own light: focus looks like the accent'),
          reason: '$focus',
        );
      }
      // None of its own: the ring is told by its shape.
      expect(
        of(
          const LookTokens(
            bg: Color(0xFFFFFFFF),
            surface: Color(0xFFF4F4F5),
            raised: Color(0xFFFFFFFF),
            border: Color(0xFFD4D4D8),
            text: Color(0xFF18181B),
            muted: Color(0xFF4F4F57),
            accent: Color(0xFF00267A),
            onAccent: Color(0xFFFFFFFF),
            success: Color(0xFF1B6B2F),
            warning: Color(0xFF804900),
            danger: Color(0xFFB3261E),
          ),
        ),
        isNot(contains('own light: focus looks like the accent')),
      );
    });

    test("is passed by a brand in the look's own focus colour", () {
      for (final look in BasicLooks.all.where((look) => look.brandable)) {
        for (final side in Brightness.values) {
          final focus = _tokens(look, side).focus;
          final hex = '#${(focus.toARGB32() & 0xFFFFFF).toRadixString(16)}';
          final branded = look.branded(
            AppBrand(name: 'x', accent: hex, accentOnDark: hex),
          );
          expect(checkLook(branded), isEmpty, reason: '${look.id} $side');
        }
      }
    });

    test('names the ground where no accent can read on all', () {
      final light = _side(Brightness.light);
      final look = AppLook(
        id: 'own',
        label: 'Own',
        light: light.copyWith(
          shell: light.shellLook.copyWith(rail: const Color(0xFF101014)),
        ),
        dark: _side(Brightness.dark),
      ).branded(const AppBrand(name: 'x', accent: '#2456C4'));
      expect(_tokens(look, Brightness.light).accent, const Color(0xFF2456C4));
      expect(
        checkLook(look),
        contains(startsWith('own light: accent on rail: ')),
      );
    });

    test('names the side, the pair and by how much', () {
      final tokens = _side(Brightness.light).tokens;
      final lines = checkLook(
        AppLook(
          id: 'bad',
          label: 'Bad',
          light: LookSide(
            tokens: tokens.copyWith(
              muted: const Color(0xFFBBBBBB),
              focus: const Color(0xFFEEEEEE),
              onScrim: const Color(0xFF000000),
            ),
            extensions: const [_Wallpaper(true)],
          ),
          dark: LookSide(tokens: tokens),
        ),
      );
      expect(
        lines,
        containsAll([
          matches(r'^bad light: muted on bg: \d\.\d\d:1, below 4\.5:1$'),
          matches(r'^bad light: focus on bg: \d\.\d\d:1, below 3:1$'),
          matches(r'^bad light: onScrim on a scrim over white: '),
          matches(r'^bad dark: the ground is light'),
          matches(r'^bad: the light side alone has _Wallpaper$'),
        ]),
      );
    });
  });

  test('writes itself as plain values, in a fixed order', () {
    final look = AppLook(
      id: 'own',
      label: 'Own',
      light: const LookSide(
        tokens: LookTokens(
          bg: Color(0xFFFFFFFF),
          surface: Color(0xFFEEEEEE),
          raised: Color(0xFFFFFFFF),
          border: Color(0x1F000000),
          text: Color(0xFF111111),
          muted: Color(0xFF444444),
          accent: Color(0xFF0033AA),
          onAccent: Color(0xFFFFFFFF),
          success: Color(0xFF006611),
          warning: Color(0xFF664400),
          danger: Color(0xFF990000),
        ),
        shell: ShellLook(
          rail: Color(0xFFEEEEEE),
          bar: Color(0xFFDDDDDD),
          selected: Color(0x330033AA),
          onSelected: Color(0xFF111111),
          rowHeight: 40,
        ),
      ),
      dark: _side(Brightness.dark),
    );
    final json = look.toJson();
    expect(json.keys, ['id', 'label', 'light', 'dark']);
    expect((json['light']! as Map).keys, ['colors', 'shell', 'sizes']);
    expect((json['light']! as Map)['colors'], {
      'bg': '#FFFFFF',
      'surface': '#EEEEEE',
      'raised': '#FFFFFF',
      'border': '#1F000000',
      'text': '#111111',
      'muted': '#444444',
      'accent': '#0033AA',
      'onAccent': '#FFFFFF',
      'success': '#006611',
      'warning': '#664400',
      'danger': '#990000',
      'focus': '#0033AA',
      'scrim': '#B3000000',
      'onScrim': '#FFFFFF',
    });
    expect((json['light']! as Map)['shell'], {
      'rail': '#EEEEEE',
      'bar': '#DDDDDD',
      'selected': '#330033AA',
      'onSelected': '#111111',
    });
    expect((json['light']! as Map)['sizes'], {
      'radius': 12,
      'controlRadius': 8,
      'gap': 16,
      'padding': 12,
      'iconRailWidth': 56,
      'namedRailWidth': 88,
      'railWidth': 226,
      'barHeight': 56,
      'rowHeight': 40,
      'rowGap': 4,
    });
    expect(((json['light']! as Map)['colors'] as Map).keys.first, 'bg');
  });

  testWidgets('the focus ring is drawn in the focus colour', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: BasicLooks.neutral.theme(Brightness.light),
        home: FocusRing(
          radius: BorderRadius.zero,
          child: Focus(
            focusNode: node,
            child: const SizedBox.square(dimension: 9),
          ),
        ),
      ),
    );
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    node.requestFocus();
    await tester.pumpAndSettle();
    final box = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byType(FocusRing),
        matching: find.byType(DecoratedBox),
      ),
    );
    expect(
      ((box.decoration as BoxDecoration).border! as Border).top.color,
      _tokens(BasicLooks.neutral, Brightness.light).focus,
    );
  });

  group('a scene', () {
    final painted = <(String, Color)>[];
    final look = AppLook(
      id: 'own',
      label: 'Own',
      light: _side(Brightness.light).copyWith(
        scene: (canvas, size, place, tokens) => painted.add((place, tokens.bg)),
      ),
      dark: _side(Brightness.dark),
    );

    testWidgets('is drawn under the child, and is nothing else', (
      tester,
    ) async {
      painted.clear();
      var taps = 0;
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          theme: look.theme(Brightness.light),
          home: LookScene(
            place: 'home',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              child: const Center(child: Text('over')),
            ),
          ),
        ),
      );
      expect(painted.single, ('home', _side(Brightness.light).tokens.bg));
      await tester.tapAt(const Offset(5, 5));
      expect(taps, 1);
      expect(
        find.ancestor(
          of: find.byType(CustomPaint),
          matching: find.byType(RepaintBoundary),
        ),
        findsWidgets,
      );
      expect(
        find.ancestor(
          of: find.byType(CustomPaint),
          matching: find.byType(ExcludeSemantics),
        ),
        findsWidgets,
      );
      semantics.dispose();
    });

    testWidgets('is not there where the look has none', (tester) async {
      painted.clear();
      await tester.pumpWidget(
        MaterialApp(
          theme: look.theme(Brightness.dark),
          home: const LookScene(place: 'home', child: Text('over')),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(LookScene),
          matching: find.byType(CustomPaint),
        ),
        findsNothing,
      );
      expect(painted, isEmpty);
    });
  });

  group('the other side of a look', () {
    Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
      MaterialApp(
        theme: BasicLooks.paper.theme(Brightness.light),
        home: Scaffold(body: child),
      ),
    );

    testWidgets('is given to what is below, its dialogs too', (tester) async {
      late BuildContext below;
      await pump(
        tester,
        LookSideOf(
          brightness: Brightness.dark,
          child: Builder(
            builder: (context) {
              below = context;
              return const Text('film');
            },
          ),
        ),
      );
      final dark = BasicLooks.paper.theme(Brightness.dark);
      expect(Theme.of(below).colorScheme, dark.colorScheme);
      expect(
        DefaultTextStyle.of(below).style.color,
        dark.extension<LookTokens>()!.text,
      );
      late BuildContext inDialog;
      showDialog<void>(
        context: below,
        builder: (context) {
          inDialog = context;
          return const AlertDialog(title: Text('over the film'));
        },
      ).ignore();
      await tester.pumpAndSettle();
      expect(Theme.of(inDialog).brightness, Brightness.dark);
      expect(LookTokens.of(inDialog).bg, dark.extension<LookTokens>()!.bg);
    });

    testWidgets("sets the system's marks for its ground", (tester) async {
      await pump(
        tester,
        const LookSideOf(brightness: Brightness.dark, child: SizedBox.expand()),
      );
      final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find.descendant(
          of: find.byType(LookSideOf),
          matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
        ),
      );
      expect(region.value.statusBarIconBrightness, Brightness.light);
    });

    test('has system marks that follow the ground, not the mode', () {
      final over = systemMarksOver(const Color(0xFF101010));
      expect(over.statusBarIconBrightness, Brightness.light);
      expect(over.statusBarBrightness, Brightness.dark);
      expect(over.systemNavigationBarIconBrightness, Brightness.light);
      expect(
        systemMarksOver(const Color(0xFFFAFAFA)).statusBarIconBrightness,
        Brightness.dark,
      );
    });

    testWidgets('can be another look in the same mode', (tester) async {
      late BuildContext below;
      await pump(
        tester,
        LookSideOf(
          look: BasicLooks.terminal,
          child: Builder(
            builder: (context) {
              below = context;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(
        Theme.of(below).colorScheme,
        BasicLooks.terminal.theme(Brightness.light).colorScheme,
      );
    });
  });

  group("a terminal's colours", () {
    test('read at what its side asks, on the ground and under its text', () {
      for (final look in BasicLooks.all) {
        for (final side in Brightness.values) {
          for (final high in const [false, true]) {
            final strict = high || look == BasicLooks.contrast;
            final terminal = look
                .theme(side, highContrast: high)
                .extension<TerminalLook>()!;
            final where = '${look.id} ${side.name} high: $high colour';
            if (side == Brightness.light) {
              expect(terminal.foreground, const Color(0xFF000000));
            }
            for (final (at, color) in terminal.colors.indexed) {
              if (at == 0 && side == Brightness.dark) continue;
              expect(
                _ratio(color, terminal.background),
                greaterThanOrEqualTo(strict ? 7 : 4.5),
                reason: '$where $at',
              );
              // A program lays its default text on the colours too.
              if (side == Brightness.dark || at == 0 || at == 8) continue;
              expect(
                _ratio(terminal.foreground, color),
                greaterThanOrEqualTo(strict ? 2.9 : 4.2),
                reason: 'text on $where $at',
              );
            }
          }
        }
      }
    });

    test('are from the look, and read on its ground', () {
      for (final look in BasicLooks.all) {
        for (final side in Brightness.values) {
          final theme = look.theme(side);
          final terminal = theme.extension<TerminalLook>()!;
          final tokens = theme.extension<LookTokens>()!;
          expect(terminal.background, tokens.bg);
          if (side == Brightness.dark) {
            expect(terminal.foreground, tokens.text);
          }
          expect(terminal.cursor, tokens.accent);
          expect(terminal.colors, hasLength(16));
          for (final (at, color) in terminal.colors.indexed) {
            // Black on a dark ground is what programs lay under text.
            if (at == 0 && side == Brightness.dark) continue;
            expect(
              _ratio(color, terminal.background),
              greaterThanOrEqualTo(4.5),
              reason: '${look.id} ${side.name} colour $at',
            );
          }
        }
      }
    });

    test("are the app's own where a side gives them", () {
      final look = AppLook(
        id: 'own',
        label: 'Own',
        light: _side(Brightness.light, extensions: const [TerminalLook.dark]),
        dark: _side(Brightness.dark),
      );
      expect(
        look.theme(Brightness.light).extension<TerminalLook>(),
        TerminalLook.dark,
      );
    });
  });
}
