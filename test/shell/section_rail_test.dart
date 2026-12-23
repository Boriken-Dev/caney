// AppSection and SectionRail: icon and labelled rails, groups, entries at the foot, badges, keys, a list longer than the rail,
// right to left, text at twice its size and the colours of the look.
import 'package:caney/look.dart';
import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _library = SectionGroup(id: 'library', label: 'Library');
const _system = SectionGroup(id: 'system', label: 'System');

Widget _main(BuildContext context) => const SizedBox();

List<AppSection> _sections({ValueListenable<int>? badge}) => [
  AppSection(
    id: 'movies',
    label: 'Movies',
    icon: Icons.movie,
    group: _library,
    main: _main,
    badge: badge,
  ),
  AppSection(
    id: 'shows',
    label: 'Shows',
    icon: Icons.tv,
    group: _library,
    main: _main,
  ),
  AppSection(
    id: 'jobs',
    label: 'Jobs',
    icon: Icons.work,
    group: _system,
    main: _main,
  ),
  AppSection(
    id: 'settings',
    label: 'Settings',
    icon: Icons.settings,
    atFoot: true,
    main: _main,
  ),
];

Widget _app(
  Widget rail, {
  TextDirection? direction,
  double scale = 1,
  ThemeData? theme,
}) => MaterialApp(
  theme: theme,
  builder: (context, child) => Directionality(
    textDirection: direction ?? TextDirection.ltr,
    child: MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
  ),
  home: Scaffold(
    body: Row(
      children: [
        rail,
        const Expanded(child: SizedBox()),
      ],
    ),
  ),
);

Future<void> _show(
  WidgetTester tester,
  Widget rail, {
  Size size = const Size(800, 700),
  TextDirection? direction,
  double scale = 1,
  ThemeData? theme,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    _app(rail, direction: direction, scale: scale, theme: theme),
  );
}

SectionRail _rail({
  List<AppSection>? sections,
  String selected = 'movies',
  ValueChanged<String>? onSelect,
  bool labelled = false,
  Widget? head,
  Widget? foot,
}) => SectionRail(
  sections: sections ?? _sections(),
  selected: selected,
  onSelect: onSelect ?? (_) {},
  labelled: labelled,
  head: head,
  foot: foot,
);

Finder _entry(String id) => find.byKey(SectionRail.entryKey(id));

FocusNode _node(WidgetTester tester, String id) =>
    tester.widget<InkWell>(_entry(id)).focusNode!;

void main() {
  group('AppSection', () {
    test('needs an icon or a symbol', () {
      expect(
        () => AppSection(id: 'x', label: 'X', main: _main),
        throwsAssertionError,
      );
    });
  });

  group('the icon rail', () {
    testWidgets(
      'is 56 wide, names each section in a tooltip and to a screen reader, and puts the foot entry last',
      (tester) async {
        final handle = tester.ensureSemantics();
        await _show(tester, _rail());
        expect(tester.getSize(find.byType(SectionRail)).width, 56);
        for (final name in const ['Movies', 'Shows', 'Jobs', 'Settings']) {
          expect(
            find.byWidgetPredicate((w) => w is Tooltip && w.message == name),
            findsOneWidget,
          );
          expect(find.bySemanticsLabel(name), findsOneWidget);
        }
        expect(
          tester.getTopLeft(_entry('settings')).dy,
          greaterThan(tester.getTopLeft(_entry('jobs')).dy),
        );
        expect(tester.getBottomLeft(_entry('settings')).dy, greaterThan(600));
        handle.dispose();
      },
    );

    testWidgets(
      'says which entry is selected and tells the app which was chosen',
      (tester) async {
        final handle = tester.ensureSemantics();
        final chosen = <String>[];
        await _show(tester, _rail(selected: 'shows', onSelect: chosen.add));
        expect(
          tester.getSemantics(find.bySemanticsLabel('Shows')),
          isSemantics(
            label: 'Shows',
            isButton: true,
            isSelected: true,
            hasSelectedState: true,
            hasTapAction: true,
          ),
        );
        await tester.tap(_entry('jobs'));
        expect(chosen, ['jobs']);
        handle.dispose();
      },
    );

    testWidgets(
      'marks a change of group with a divider the screen reader names',
      (tester) async {
        await _show(tester, _rail());
        expect(find.bySemanticsLabel('System'), findsOneWidget);
        expect(find.text('System'), findsNothing);
      },
    );
  });

  group('the labelled rail', () {
    testWidgets(
      'is 226 wide, shows each label and a heading above each group',
      (tester) async {
        final handle = tester.ensureSemantics();
        await _show(tester, _rail(labelled: true));
        expect(tester.getSize(find.byType(SectionRail)).width, 226);
        for (final name in const ['Movies', 'Shows', 'Jobs', 'Settings']) {
          expect(find.text(name), findsOneWidget);
        }
        expect(find.text('LIBRARY'), findsOneWidget);
        expect(find.text('SYSTEM'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('LIBRARY')).dy,
          lessThan(tester.getTopLeft(find.text('Movies')).dy),
        );
        expect(
          tester.getTopLeft(find.text('SYSTEM')).dy,
          greaterThan(tester.getTopLeft(find.text('Shows')).dy),
        );
        expect(
          tester.getSemantics(find.text('LIBRARY')),
          isSemantics(label: 'Library', isHeader: true),
        );
        handle.dispose();
      },
    );

    testWidgets('has the app\'s head above and foot below, which stay put', (
      tester,
    ) async {
      await _show(
        tester,
        _rail(
          labelled: true,
          head: const Text('the head'),
          foot: const Text('the foot'),
        ),
      );
      expect(
        tester.getTopLeft(find.text('the head')).dy,
        lessThan(tester.getTopLeft(find.text('Movies')).dy),
      );
      expect(
        tester.getTopLeft(find.text('the foot')).dy,
        greaterThan(tester.getTopLeft(find.text('Settings')).dy),
      );
    });
  });

  group('badges', () {
    testWidgets(
      'show a count that follows the listenable, and nothing for zero',
      (tester) async {
        final handle = tester.ensureSemantics();
        final count = ValueNotifier(0);
        await _show(
          tester,
          _rail(sections: _sections(badge: count), labelled: true),
        );
        expect(find.text('3'), findsNothing);
        count.value = 3;
        await tester.pump();
        expect(find.text('3'), findsOneWidget);
        expect(find.bySemanticsLabel('Movies, 3 new'), findsOneWidget);
        count.value = 120;
        await tester.pump();
        expect(find.text('99+'), findsOneWidget);
        count.value = 0;
        await tester.pump();
        expect(find.text('99+'), findsNothing);
        handle.dispose();
      },
    );

    testWidgets('in the icon rail sit on the icon', (tester) async {
      final count = ValueNotifier(5);
      await _show(tester, _rail(sections: _sections(badge: count)));
      expect(find.text('5'), findsOneWidget);
      expect(
        tester.getCenter(find.text('5')).dx,
        greaterThan(tester.getCenter(find.byIcon(Icons.movie)).dx),
      );
    });
  });

  group('keys', () {
    testWidgets(
      'the arrows move through the entries, Home and End go to the ends',
      (tester) async {
        await _show(tester, _rail());

        Future<void> press(LogicalKeyboardKey key) async {
          await tester.sendKeyEvent(key);
          await tester.pump();
        }

        bool on(String id) => _node(tester, id).hasPrimaryFocus;

        _node(tester, 'movies').requestFocus();
        await tester.pump();
        expect(on('movies'), isTrue);
        await press(LogicalKeyboardKey.arrowDown);
        expect(on('shows'), isTrue);
        await press(LogicalKeyboardKey.arrowDown);
        await press(LogicalKeyboardKey.arrowDown);
        expect(
          on('settings'),
          isTrue,
          reason: 'the foot entry follows the others',
        );
        await press(LogicalKeyboardKey.arrowDown);
        expect(on('settings'), isTrue, reason: 'it stops at the end');
        await press(LogicalKeyboardKey.arrowUp);
        expect(on('jobs'), isTrue);
        await press(LogicalKeyboardKey.home);
        expect(on('movies'), isTrue);
        await press(LogicalKeyboardKey.end);
        expect(on('settings'), isTrue);
      },
    );

    testWidgets('Enter chooses the entry that has the focus', (tester) async {
      final chosen = <String>[];
      await _show(tester, _rail(onSelect: chosen.add));
      _node(tester, 'shows').requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(chosen, ['shows']);
    });

    testWidgets('Tab lands on the selected entry alone, not on every one', (
      tester,
    ) async {
      await _show(
        tester,
        _rail(
          selected: 'jobs',
          head: const TextField(key: Key('head field')),
        ),
      );
      await tester.tap(find.byKey(const Key('head field')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_node(tester, 'jobs').hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_node(tester, 'jobs').hasPrimaryFocus, isFalse);
      expect(_node(tester, 'settings').hasPrimaryFocus, isFalse);
    });

    testWidgets('a focused entry shows a ring', (tester) async {
      await _show(tester, _rail());
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      _node(tester, 'shows').requestFocus();
      await tester.pump();
      final ring = find.ancestor(
        of: _entry('shows'),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).border != null,
        ),
      );
      expect(ring, findsOneWidget);
    });
  });

  group('a list longer than the rail', () {
    List<AppSection> fifty() => [
      for (var i = 0; i < 50; i++)
        AppSection(
          id: 's$i',
          label: 'Library $i',
          icon: Icons.folder,
          main: _main,
        ),
    ];

    for (final labelled in [false, true]) {
      testWidgets(
        'scrolls at 400 high with its head and foot in place (labelled: $labelled)',
        (tester) async {
          await _show(
            tester,
            _rail(
              sections: fifty(),
              selected: 's0',
              labelled: labelled,
              head: const SizedBox(height: 40, child: Text('head')),
              foot: const SizedBox(height: 40, child: Text('foot')),
            ),
            size: const Size(800, 400),
          );
          expect(tester.takeException(), isNull);
          final head = tester.getTopLeft(find.text('head'));
          final foot = tester.getTopLeft(find.text('foot'));
          expect(foot.dy, greaterThan(300));
          await tester.drag(
            find.byType(SingleChildScrollView),
            const Offset(0, -3000),
          );
          await tester.pump();
          expect(tester.getTopLeft(find.text('head')), head);
          expect(tester.getTopLeft(find.text('foot')), foot);
          final last = tester.getRect(_entry('s49'));
          expect(last.bottom, lessThanOrEqualTo(foot.dy));
          expect(last.top, greaterThan(head.dy));
        },
      );
    }

    testWidgets('End reaches the last entry and brings it into view', (
      tester,
    ) async {
      await _show(
        tester,
        _rail(sections: fifty(), selected: 's0'),
        size: const Size(800, 400),
      );
      _node(tester, 's0').requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      expect(_node(tester, 's49').hasPrimaryFocus, isTrue);
      expect(tester.getRect(_entry('s49')).bottom, lessThanOrEqualTo(400));
      expect(tester.getRect(_entry('s49')).top, greaterThanOrEqualTo(0));
    });

    testWidgets('opens with the selected entry in view', (tester) async {
      await _show(
        tester,
        _rail(sections: fifty(), selected: 's40'),
        size: const Size(800, 400),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(_entry('s40')).bottom, lessThanOrEqualTo(400));
      expect(tester.getRect(_entry('s40')).top, greaterThanOrEqualTo(0));
    });

    List<AppSection> grouped() => [
      for (var i = 0; i < 50; i++)
        AppSection(
          id: 's$i',
          label: 'Library $i',
          icon: Icons.folder,
          group: i < 25 ? _library : _system,
          main: _main,
        ),
    ];
    double offset(WidgetTester tester) => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(SectionRail),
            matching: find.byType(Scrollable),
          ),
        )
        .position
        .pixels;

    testWidgets(
      'opens on the first entry with its heading shown and no scroll bar',
      (tester) async {
        await _show(
          tester,
          _rail(sections: grouped(), selected: 's0', labelled: true),
          size: const Size(800, 400),
          theme: ThemeData(platform: TargetPlatform.windows),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(offset(tester), 0);
        expect(tester.getRect(find.text('LIBRARY')).top, greaterThan(0));
        // The bar's thumb fades in with a scroll, and there was none.
        final painted = tester.widget<CustomPaint>(
          find.descendant(
            of: find.byType(SectionRail),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is CustomPaint && w.foregroundPainter is ScrollbarPainter,
            ),
          ),
        );
        final fade = (painted.foregroundPainter! as ScrollbarPainter)
            .fadeoutOpacityAnimation;
        expect(fade.value, 0);
      },
    );

    testWidgets('an entry in view does not move when it is chosen', (
      tester,
    ) async {
      Widget rail(String selected) =>
          _rail(sections: grouped(), selected: selected, labelled: true);
      await _show(tester, rail('s0'), size: const Size(800, 400));
      await tester.pumpAndSettle();
      final before = tester.getRect(_entry('s4'));
      await tester.pumpWidget(_app(rail('s4')));
      await tester.pumpAndSettle();
      expect(tester.getRect(_entry('s4')), before);
    });

    testWidgets('one out of view comes in by the nearer edge, clear of it', (
      tester,
    ) async {
      Widget rail(String selected) =>
          _rail(sections: grouped(), selected: selected, labelled: true);
      await _show(tester, rail('s0'), size: const Size(800, 400));
      await tester.pumpWidget(_app(rail('s20')));
      await tester.pumpAndSettle();
      expect(tester.getRect(_entry('s20')).bottom, closeTo(392, .5));
      await tester.pumpWidget(_app(rail('s10')));
      await tester.pumpAndSettle();
      expect(tester.getRect(_entry('s10')).top, closeTo(8, .5));
      await tester.pumpWidget(_app(rail('s0')));
      await tester.pumpAndSettle();
      expect(offset(tester), 0);
    });
  });

  group('right to left', () {
    testWidgets(
      'the icon comes before the label on the right, and the badge is at the left',
      (tester) async {
        final count = ValueNotifier(4);
        await _show(
          tester,
          _rail(sections: _sections(badge: count), labelled: true),
          direction: TextDirection.rtl,
        );
        final icon = tester.getCenter(find.byIcon(Icons.movie)).dx;
        final label = tester.getCenter(find.text('Movies')).dx;
        final badge = tester.getCenter(find.text('4')).dx;
        expect(icon, greaterThan(label));
        expect(badge, lessThan(label));
        expect(
          tester.getTopLeft(find.byType(SectionRail)).dx,
          greaterThan(400),
          reason: 'the rail is at the start, the right',
        );
      },
    );
  });

  group('text at twice its size', () {
    for (final labelled in [false, true]) {
      testWidgets('does not overflow (labelled: $labelled)', (tester) async {
        final count = ValueNotifier(12);
        await _show(
          tester,
          _rail(
            sections: [
              AppSection(
                id: 'long',
                label: 'A section with a long, long name indeed',
                icon: Icons.movie,
                group: const SectionGroup(
                  id: 'g',
                  label: 'A group with a long name',
                ),
                badge: count,
                main: _main,
              ),
              ..._sections(),
            ],
            selected: 'long',
            labelled: labelled,
          ),
          scale: 2,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the look', () {
    testWidgets('a custom LookTokens colours the rail and the selected entry', (
      tester,
    ) async {
      final base = ColorScheme.fromSeed(seedColor: Colors.teal);
      final tokens = LookTokens.fromScheme(base).copyWith(
        surface: const Color(0xFF123456),
        accent: const Color(0xFFFF8800),
      );
      await _show(
        tester,
        _rail(),
        theme: ThemeData(colorScheme: base, extensions: [tokens]),
      );
      final railMaterial = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(SectionRail),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(railMaterial.color, const Color(0xFF123456));
      final selected = tester.widget<Material>(
        find
            .ancestor(of: _entry('movies'), matching: find.byType(Material))
            .first,
      );
      expect(selected.color, ShellLook.fromLook(tokens).selected);
    });

    testWidgets('a ShellLook of its own wins', (tester) async {
      const own = ShellLook(
        rail: Color(0xFF00AA00),
        bar: Color(0xFF00AA00),
        selected: Color(0xFFAA00AA),
        onSelected: Color(0xFFFFFFFF),
      );
      await _show(tester, _rail(), theme: ThemeData(extensions: const [own]));
      final railMaterial = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(SectionRail),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(railMaterial.color, own.rail);
    });

    const edge = BoxDecoration(
      borderRadius: BorderRadius.all(Radius.circular(10)),
      gradient: LinearGradient(colors: [Color(0xFF332200), Color(0xFF221100)]),
      border: Border.fromBorderSide(BorderSide(color: Color(0xFFCCAA00))),
      boxShadow: [BoxShadow(color: Color(0x66CCAA00), blurRadius: 10)],
    );
    const drawn = ShellLook(
      rail: Color(0xFF000000),
      bar: Color(0xFF000000),
      selected: Color(0xFFAA00AA),
      onSelected: Color(0xFFFFFFFF),
      selectedDecoration: edge,
      selectedIcon: Color(0xFFCCAA00),
      railPadding: EdgeInsets.fromLTRB(12, 16, 12, 20),
      rowHeight: 40,
      rowGap: 4,
    );

    for (final labelled in [false, true]) {
      testWidgets(
        'the selected entry is drawn as the look says (labelled: $labelled)',
        (tester) async {
          await _show(
            tester,
            _rail(labelled: labelled),
            theme: ThemeData(extensions: const [drawn]),
          );
          Finder box(String id) => find.ancestor(
            of: _entry(id),
            matching: find.byWidgetPredicate(
              (w) => w is DecoratedBox && w.decoration == edge,
            ),
          );
          expect(box('movies'), findsOneWidget);
          expect(box('shows'), findsNothing);
          final ink = tester.widget<Material>(
            find
                .ancestor(of: _entry('movies'), matching: find.byType(Material))
                .first,
          );
          expect(ink.color, Colors.transparent);
          expect(ink.borderRadius, edge.borderRadius);
          Color? icon(IconData data) =>
              IconTheme.of(tester.element(find.byIcon(data))).color;
          expect(icon(Icons.movie), drawn.selectedIcon);
          expect(icon(Icons.tv), isNot(drawn.selectedIcon));
          if (labelled) {
            expect(
              tester.widget<Text>(find.text('Movies')).style?.color,
              drawn.onSelected,
            );
          }
        },
      );

      testWidgets(
        'rows and the room around them are the look\'s (labelled: $labelled)',
        (tester) async {
          await _show(
            tester,
            _rail(labelled: labelled),
            theme: ThemeData(extensions: const [drawn]),
          );
          final movies = tester.getRect(_entry('movies'));
          final shows = tester.getRect(_entry('shows'));
          final settings = tester.getRect(_entry('settings'));
          expect(movies.height, 40);
          expect(shows.top - movies.top, 44);
          expect(movies.left, 12);
          expect(settings.left, 12);
          expect(
            movies.right,
            (labelled ? drawn.railWidth : drawn.iconRailWidth) - 12,
          );
          if (labelled) {
            expect(tester.getRect(find.text('LIBRARY')).top, 16 + 14);
          }
        },
      );
    }

    testWidgets('rows are 48 apart and 6 from the edge unless told otherwise', (
      tester,
    ) async {
      await _show(tester, _rail(labelled: true));
      final movies = tester.getRect(_entry('movies'));
      expect(movies.height, 44);
      expect(tester.getRect(_entry('shows')).top - movies.top, 48);
      expect(movies.left, 6);
      expect(tester.getRect(find.text('LIBRARY')).left, 18);
    });
  });
}
