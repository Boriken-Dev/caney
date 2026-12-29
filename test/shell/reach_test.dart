// ShellReach: what an app says once of a television, and what caney's pieces and the app's own make of it.
import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:caney/src/shell/focus_ring.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'keys_in_use.dart';

/// The width of the ring around [inside], or null for none.
double? _ringAround(WidgetTester tester, Finder inside) {
  final accent = LookTokens.of(tester.element(inside)).accent;
  for (final box in tester.widgetList<DecoratedBox>(
    find.ancestor(of: inside, matching: find.byType(DecoratedBox)),
  )) {
    final decoration = box.decoration;
    if (box.position != DecorationPosition.foreground ||
        decoration is! BoxDecoration) {
      continue;
    }
    final border = decoration.border;
    if (border is Border && border.top.color == accent) return border.top.width;
  }
  return null;
}

void main() {
  /// An app with [reach] said where it belongs, above the Navigator, or with nothing said.
  Widget app(ShellReach? reach, Widget home, {double text = 1}) => MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        padding: const EdgeInsets.only(top: 24),
        viewPadding: const EdgeInsets.only(top: 24),
        textScaler: TextScaler.linear(text),
      ),
      child: reach == null
          ? child!
          : ShellReachScope(reach: reach, child: child!),
    ),
    home: Material(child: home),
  );

  test('a television is said in one word, and changed by its parts', () {
    const television = ShellReach.television();
    expect(television.steering, Steering.arrows);
    expect(television.copyWith(), television);
    expect(television.copyWith(ring: 6), isNot(television));
    expect(television.copyWith(ring: 6).margin, television.margin);
    expect(const ShellReach().margin, EdgeInsets.zero);
  });

  testWidgets('with a pointer the app\'s own action for an arrow is asked, and '
      'what is below keeps its state when the arrows are all there is', (
    tester,
  ) async {
    var asked = 0;
    Widget app(Steering steering) => MaterialApp(
      actions: {
        ...WidgetsApp.defaultActions,
        DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
          onInvoke: (_) => asked++,
        ),
      },
      builder: (_, child) => ShellReachScope(
        reach: ShellReach(steering: steering),
        child: child!,
      ),
      home: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(
            TraversalDirection.down,
          ),
        },
        child: Material(
          child: StatefulBuilder(
            builder: (context, setState) => TextButton(
              autofocus: true,
              onPressed: () {},
              child: const Text('here'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(app(Steering.pointer));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(asked, 1);
    final state = tester.state(find.byType(StatefulBuilder));
    await tester.pumpWidget(app(Steering.arrows));
    await tester.pump();
    expect(tester.state(find.byType(StatefulBuilder)), same(state));
    // With arrows alone they are the scope's, which knows the parts of a screen.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(asked, 1);
  });

  testWidgets('with nothing said nothing is different', (tester) async {
    late BuildContext at;
    Widget home() => Builder(
      builder: (context) {
        at = context;
        return const SizedBox();
      },
    );
    await tester.pumpWidget(app(null, home()));
    final plain = MediaQuery.of(at);
    expect(ShellReach.of(at), const ShellReach());
    await tester.pumpWidget(app(const ShellReach(), home()));
    expect(MediaQuery.of(at), plain);
  });

  testWidgets(
    'the margin and the text reach a page and a dialog alike, over what the person chose',
    (tester) async {
      late BuildContext at;
      late MediaQueryData inDialog;
      await tester.pumpWidget(
        app(
          const ShellReach.television().copyWith(text: 1.5),
          Builder(
            builder: (context) {
              at = context;
              return const SizedBox();
            },
          ),
          text: 2,
        ),
      );
      void isFar(MediaQueryData media) {
        expect(media.padding, const EdgeInsets.fromLTRB(48, 27 + 24, 48, 27));
        expect(media.viewPadding, media.padding);
        expect(media.textScaler.scale(10), 30);
      }

      isFar(MediaQuery.of(at));
      showDialog<void>(
        context: at,
        useSafeArea: false,
        builder: (context) {
          inDialog = MediaQuery.of(context);
          return const SizedBox();
        },
      );
      await tester.pump();
      isFar(inDialog);
    },
  );

  testWidgets('saying something else keeps the state of what is below', (
    tester,
  ) async {
    const field = TextField(key: ValueKey('typed'));
    await tester.pumpWidget(app(const ShellReach(), field));
    await tester.enterText(find.byType(TextField), 'kept');
    await tester.pumpWidget(app(const ShellReach.television(), field));
    expect(find.text('kept'), findsOneWidget);
  });

  testWidgets(
    'a remote goes from button to button in a page that scrolls, and presses',
    (tester) async {
      final pressed = <String>[];
      Widget button(String name) => SizedBox(
        height: 300,
        child: TextButton(
          autofocus: name == 'one',
          onPressed: () => pressed.add(name),
          child: Text(name),
        ),
      );
      await tester.pumpWidget(
        app(
          const ShellReach.television(),
          SingleChildScrollView(
            primary: true,
            child: Column(
              children: [button('one'), button('two'), button('three')],
            ),
          ),
        ),
      );
      await tester.pump();
      for (final key in [
        LogicalKeyboardKey.select,
        LogicalKeyboardKey.arrowDown,
        // A browser tells no such key to a test.
        kIsWeb ? LogicalKeyboardKey.select : LogicalKeyboardKey.gameButtonA,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.select,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }
      expect(pressed, ['one', 'two', 'three']);
    },
  );

  testWidgets('the arrows in a field stay the field\'s', (tester) async {
    final text = TextEditingController(text: 'abc');
    addTearDown(text.dispose);
    await tester.pumpWidget(
      app(
        const ShellReach.television(),
        Row(
          children: [
            TextButton(onPressed: () {}, child: const Text('beside')),
            Expanded(child: TextField(controller: text, autofocus: true)),
          ],
        ),
      ),
    );
    await tester.pump();
    text.selection = const TextSelection.collapsed(offset: 3);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    expect(field.widget.focusNode.hasPrimaryFocus, isTrue);
    // In a browser the caret is moved by the page's own field, which a test has not.
    if (!kIsWeb) expect(text.selection.baseOffset, 2);
  });

  group('the ring', () {
    /// The width of the ring drawn around the tool button, or null for none.
    Future<double?> ring(
      WidgetTester tester,
      ShellReach? reach,
      FocusHighlightStrategy strategy,
    ) async {
      final before = FocusManager.instance.highlightStrategy;
      FocusManager.instance.highlightStrategy = strategy;
      addTearDown(() => FocusManager.instance.highlightStrategy = before);
      await tester.pumpWidget(
        app(
          reach,
          Center(
            child: ToolButton(
              icon: Icons.tv,
              tooltip: 'Watch',
              onPressed: () {},
            ),
          ),
        ),
      );
      final inside = tester.element(find.byIcon(Icons.tv));
      Focus.of(inside).requestFocus();
      await tester.pump();
      return _ringAround(tester, find.byIcon(Icons.tv));
    }

    testWidgets('is as it was with a pointer', (tester) async {
      expect(
        await ring(tester, null, FocusHighlightStrategy.alwaysTraditional),
        2,
      );
      expect(
        await ring(tester, null, FocusHighlightStrategy.alwaysTouch),
        null,
      );
    });

    testWidgets('begins marked under arrows, is wider, goes at a touch and '
        'comes back at the next key', (tester) async {
      const far = ShellReach.television();
      expect(await ring(tester, far, FocusHighlightStrategy.alwaysTouch), 4);
      Future<double?> after(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        return _ringAround(tester, find.byIcon(Icons.tv));
      }

      await tester.tapAt(const Offset(10, 500));
      await tester.pumpAndSettle();
      expect(_ringAround(tester, find.byIcon(Icons.tv)), null);
      // The one button: the key moves nothing, and it is the ring that changes.
      expect(await after(LogicalKeyboardKey.arrowDown), 4);
      await tester.tapAt(const Offset(10, 500));
      await tester.pumpAndSettle();
      expect(_ringAround(tester, find.byIcon(Icons.tv)), null);
      expect(await after(LogicalKeyboardKey.select), 4);
      // A mouse is no touch.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(10, 500));
      addTearDown(mouse.removePointer);
      await mouse.down(const Offset(10, 500));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(_ringAround(tester, find.byIcon(Icons.tv)), 4);
    });

    testWidgets('is there when the focus came before it', (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      Widget button({required bool ringed}) {
        final button = TextButton(
          focusNode: focus,
          onPressed: () {},
          child: const Text('Watch'),
        );
        return app(
          const ShellReach.television(),
          Center(
            child: ringed
                ? FocusRing(radius: BorderRadius.zero, child: button)
                : button,
          ),
        );
      }

      await tester.pumpWidget(button(ringed: false));
      focus.requestFocus();
      await tester.pumpAndSettle();
      await tester.pumpWidget(button(ringed: true));
      await tester.pumpAndSettle();
      expect(focus.hasPrimaryFocus, isTrue);
      expect(_ringAround(tester, find.text('Watch')), 4);
    });

    testWidgets('is around an entry of a menu', (tester) async {
      keysInUse();
      await tester.pumpWidget(
        app(
          const ShellReach.television(),
          Center(
            child: ToolMenu(
              icon: Icons.more_vert,
              tooltip: 'More',
              items: () => [
                ShellMenuItem(label: 'First', onPressed: () {}),
                ShellMenuItem(label: 'Second', onPressed: () {}),
              ],
            ),
          ),
        ),
      );
      double? around(String entry) {
        final side = switch (tester
            .widget<Material>(
              find
                  .ancestor(
                    of: find.text(entry),
                    matching: find.byType(Material),
                  )
                  .first,
            )
            .shape) {
          final OutlinedBorder shape => shape.side,
          _ => BorderSide.none,
        };
        return side.style == BorderStyle.none ? null : side.width;
      }

      Focus.of(tester.element(find.byIcon(Icons.more_vert))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final first = around('First');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect((first, around('First')), (4, null));
      expect(around('Second'), 4);
    });
  });

  testWidgets(
    'Flutter\'s own widgets show the focus while any scope has arrows alone, '
    'until a touch, and again after a key',
    (tester) async {
      final manager = FocusManager.instance;
      final before = manager.highlightStrategy;
      addTearDown(() => manager.highlightStrategy = before);
      manager.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
      Widget two(Steering one, Steering? other) => MaterialApp(
        home: Column(
          children: [
            for (final steering in [one, ?other])
              ShellReachScope(
                reach: ShellReach(steering: steering),
                child: const SizedBox(),
              ),
          ],
        ),
      );
      await tester.pumpWidget(two(Steering.pointer, null));
      expect(manager.highlightMode, FocusHighlightMode.touch);
      await tester.pumpWidget(two(Steering.arrows, Steering.arrows));
      expect(manager.highlightMode, FocusHighlightMode.traditional);
      await tester.tapAt(const Offset(10, 500));
      await tester.pump();
      expect(manager.highlightMode, FocusHighlightMode.touch);
      // A letter is Flutter's to judge.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      expect(manager.highlightMode, FocusHighlightMode.touch);
      for (final key in [
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.select,
        // A test in a browser cannot send a pad's button.
        if (!kIsWeb) LogicalKeyboardKey.gameButtonA,
        LogicalKeyboardKey.tab,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pump();
        expect(manager.highlightMode, FocusHighlightMode.traditional);
        await tester.tapAt(const Offset(10, 500));
        await tester.pump();
        expect(manager.highlightMode, FocusHighlightMode.touch);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpWidget(two(Steering.arrows, null));
      expect(manager.highlightMode, FocusHighlightMode.traditional);
      await tester.pumpWidget(two(Steering.pointer, null));
      expect(manager.highlightMode, FocusHighlightMode.touch);
      // With no such scope a key lights nothing here.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      expect(manager.highlightStrategy, FocusHighlightStrategy.alwaysTouch);
    },
  );

  testWidgets('a scope with arrows alone comes, changes and goes over a screen '
      'whose buttons are there already', (tester) async {
    final manager = FocusManager.instance;
    final before = manager.highlightStrategy;
    addTearDown(() => manager.highlightStrategy = before);
    manager.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
    Widget screen(Steering? steering) => MaterialApp(
      home: Material(
        child: Column(
          children: [
            ListTile(title: const Text('There'), onTap: () {}),
            if (steering != null)
              ShellReachScope(
                reach: ShellReach(steering: steering),
                child: ListTile(title: const Text('New'), onTap: () {}),
              ),
          ],
        ),
      ),
    );
    const touch = FocusHighlightMode.touch;
    const always = FocusHighlightMode.traditional;
    for (final (steering, mode) in [
      (null, touch),
      (Steering.arrows, always),
      (Steering.pointer, touch),
      (Steering.arrows, always),
      (null, touch),
    ]) {
      await tester.pumpWidget(screen(steering));
      expect(tester.takeException(), isNull, reason: '$steering');
      expect(manager.highlightMode, mode, reason: '$steering');
    }
    // One goes as another comes, in one frame.
    await tester.pumpWidget(screen(Steering.arrows));
    await tester.pumpWidget(
      KeyedSubtree(key: UniqueKey(), child: screen(Steering.arrows)),
    );
    expect(tester.takeException(), isNull);
    expect(manager.highlightMode, always);
  });

  group('the settings by arrows', () {
    Widget settings(ShellReach reach) => app(
      reach,
      Column(
        children: [
          SettingsGroup(
            children: [
              SettingsRow(
                title: 'Theme',
                control: SegmentedChoice<int>(
                  label: 'Theme',
                  options: const [
                    SegmentOption(value: 1, label: 'System'),
                    SegmentOption(value: 2, label: 'Light'),
                    SegmentOption(value: 3, label: 'Dark'),
                  ],
                  selected: 1,
                  onChanged: (_) {},
                ),
              ),
              SettingsSwitch(title: 'Names', value: false, onChanged: (_) {}),
              SettingsRow(
                title: 'Find',
                control: FilledButton(
                  onPressed: () {},
                  child: const Text('A wide button of a row'),
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: () {}, child: const Text('Below')),
          ),
        ],
      ),
    );

    String at(WidgetTester tester) {
      final context = FocusManager.instance.primaryFocus!.context!;
      if (context.findAncestorWidgetOfExactType<Switch>() != null) {
        return 'the switch';
      }
      return tester
          .widget<Text>(
            find
                .descendant(
                  of: find.byElementPredicate((each) => each == context),
                  matching: find.byType(Text),
                )
                .first,
          )
          .data!;
    }

    testWidgets('no row is passed by, wherever its control is', (tester) async {
      keysInUse();
      await tester.pumpWidget(settings(const ShellReach.television()));
      Focus.of(tester.element(find.text('System'))).requestFocus();
      await tester.pump();
      final way = <String>[at(tester)];
      for (final key in [
        for (var i = 0; i < 3; i++) LogicalKeyboardKey.arrowDown,
        for (var i = 0; i < 3; i++) LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowRight,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pump();
        way.add(at(tester));
      }
      expect(way, [
        'System',
        'the switch',
        'A wide button of a row',
        'Below',
        'A wide button of a row',
        'the switch',
        // The choice is come to at its chosen part.
        'System',
        'Light',
        'the switch',
        'System',
        'Light',
      ]);
    });

    testWidgets('a button, a switch and an option show from afar that they '
        'have the focus', (tester) async {
      Future<BuildContext> focus(String text) async {
        final context = tester.element(find.text(text));
        Focus.of(context).requestFocus();
        await tester.pumpAndSettle();
        return context;
      }

      for (final far in [true, false]) {
        await tester.pumpWidget(
          settings(far ? const ShellReach.television() : const ShellReach()),
        );
        if (!far) await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        for (final text in ['A wide button of a row', 'Below']) {
          await focus(text);
          final button = tester.widget<Material>(
            find
                .ancestor(of: find.text(text), matching: find.byType(Material))
                .first,
          );
          expect(
            (button.shape! as OutlinedBorder).side.width,
            far ? 4 : isNot(4),
            reason: '$text, from afar: $far',
          );
        }
        final option = await focus('Light');
        // Filled for whoever uses keys, with a pointer too.
        expect(
          DefaultTextStyle.of(option).style.color,
          LookTokens.of(option).onAccent,
        );
        final track = Theme.of(tester.element(find.byType(Switch)))
            .switchTheme
            .trackOutlineWidth;
        expect(track?.resolve({WidgetState.focused}), far ? 4 : null);
        expect(track?.resolve({}), null);
      }
    });
  });

  group("a remote's marks are in the look's focus colour", () {
    Future<void> show(WidgetTester tester, ThemeData theme) =>
        tester.pumpWidget(
          MaterialApp(
            theme: theme,
            builder: (context, child) => ShellReachScope(
              reach: const ShellReach.television(),
              child: child!,
            ),
            home: Material(
              child: Column(
                children: [
                  FilledButton(onPressed: () {}, child: const Text('Filled')),
                  TextButton(onPressed: () {}, child: const Text('Plain')),
                  SegmentedChoice<int>(
                    label: 'Mode',
                    options: const [
                      SegmentOption(value: 1, label: 'System'),
                      SegmentOption(value: 2, label: 'Light'),
                    ],
                    selected: 1,
                    onChanged: (_) {},
                  ),
                  Switch(value: false, onChanged: (_) {}),
                ],
              ),
            ),
          ),
        );

    Material of(WidgetTester tester, String text) => tester.widget<Material>(
      find.ancestor(of: find.text(text), matching: find.byType(Material)).first,
    );

    Future<BorderSide> ringOn(WidgetTester tester, String text) async {
      Focus.of(tester.element(find.text(text))).requestFocus();
      await tester.pumpAndSettle();
      return (of(tester, text).shape! as OutlinedBorder).side;
    }

    Color? trackRing(WidgetTester tester) =>
        Theme.of(tester.element(find.byType(Switch)))
            .switchTheme
            .trackOutlineColor
            ?.resolve({WidgetState.focused});

    testWidgets('where an app gives one', (tester) async {
      const focus = Color(0xFF00695C);
      final tokens = LookTokens.fromScheme(ThemeData().colorScheme)
          .copyWith(focus: focus);
      await show(tester, ThemeData(extensions: [tokens]));
      expect((await ringOn(tester, 'Filled')).color, focus);
      expect((await ringOn(tester, 'Plain')).color, focus);
      expect(trackRing(tester), focus);
      await ringOn(tester, 'Light');
      expect(of(tester, 'Light').color, focus);
      expect(
        DefaultTextStyle.of(tester.element(find.text('Light'))).style.color,
        const Color(0xFFFFFFFF),
      );
    });

    testWidgets('and in the accent where it gives none, as before', (
      tester,
    ) async {
      final tokens = LookTokens.fromScheme(ThemeData().colorScheme);
      await show(tester, ThemeData(extensions: [tokens]));
      // The ground of a filled button is the accent itself.
      expect((await ringOn(tester, 'Filled')).color, tokens.text);
      expect((await ringOn(tester, 'Plain')).color, tokens.accent);
      expect(trackRing(tester), tokens.text);
      await ringOn(tester, 'Light');
      expect(of(tester, 'Light').color, tokens.accent);
    });

    testWidgets('and inside an outline that an app has outside its button', (
      tester,
    ) async {
      for (final align in [BorderSide.strokeAlignOutside, 2.0]) {
        await show(
          tester,
          ThemeData(
            textButtonTheme: TextButtonThemeData(
              style: ButtonStyle(
                side: WidgetStatePropertyAll(
                  BorderSide(
                    color: const Color(0xFFCC0000),
                    strokeAlign: align,
                  ),
                ),
              ),
            ),
          ),
        );
        final ring = await ringOn(tester, 'Plain');
        expect(
          ring.strokeAlign,
          BorderSide.strokeAlignInside,
          reason: '$align',
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('and keeps the gap a look leaves around a filled button', (
      tester,
    ) async {
      await show(tester, BasicLooks.neutral.theme(Brightness.light));
      final ring = await ringOn(tester, 'Filled');
      expect(ring.width, 4);
      expect(ring.strokeAlign, greaterThan(BorderSide.strokeAlignOutside));
    });
  });

  group('a held OK presses once where arrows steer', () {
    Future<void> hold(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(key);
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyRepeatEvent(key);
        await tester.pump();
      }
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();
    }

    Widget steered(
      Steering steering,
      Widget child, {
      TextDirection direction = TextDirection.ltr,
    }) => MaterialApp(
      builder: (context, inner) => Directionality(
        textDirection: direction,
        child: ShellReachScope(
          reach: ShellReach(steering: steering),
          child: inner!,
        ),
      ),
      home: Material(child: child),
    );

    for (final steering in [Steering.arrows, Steering.automatic]) {
      for (final direction in TextDirection.values) {
        testWidgets(
          'Flutter buttons press once for held select, enter, numpadEnter and '
          'gameButtonA (${steering.name}, ${direction.name})',
          (tester) async {
            var pressed = 0;
            await tester.pumpWidget(
              steered(
                steering,
                Center(
                  child: TextButton(
                    autofocus: true,
                    onPressed: () => pressed++,
                    child: const Text('Go'),
                  ),
                ),
                direction: direction,
              ),
            );
            await tester.pumpAndSettle();
            if (steering == Steering.automatic) {
              // First press turns automatic to arrows and only marks.
              await tester.sendKeyEvent(LogicalKeyboardKey.select);
              await tester.pumpAndSettle();
              expect(pressed, 0);
            }
            final keys = [
              LogicalKeyboardKey.select,
              LogicalKeyboardKey.enter,
              LogicalKeyboardKey.numpadEnter,
              if (!kIsWeb) LogicalKeyboardKey.gameButtonA,
            ];
            for (var i = 0; i < keys.length; i++) {
              await hold(tester, keys[i]);
              expect(pressed, i + 1, reason: '${keys[i]}');
            }
            // A fresh press after release presses again.
            await tester.sendKeyEvent(LogicalKeyboardKey.select);
            await tester.pumpAndSettle();
            expect(pressed, keys.length + 1);
          },
        );
      }
    }

    testWidgets(
      'a held OK on a button that opens a dialog presses nothing in it',
      (tester) async {
        var confirmed = 0;
        await tester.pumpWidget(
          steered(
            Steering.arrows,
            Builder(
              builder: (context) => Center(
                child: TextButton(
                  autofocus: true,
                  onPressed: () => showShellDialog<void>(
                    context,
                    builder: (context) => ShellDialog(
                      title: 'Ask',
                      body: const Text('?'),
                      actions: [
                        TextButton(
                          autofocus: true,
                          onPressed: () {
                            confirmed++;
                            Navigator.pop(context);
                          },
                          child: const Text('Yes'),
                        ),
                      ],
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await hold(tester, LogicalKeyboardKey.select);
        expect(find.byType(ShellDialog), findsOneWidget);
        expect(confirmed, 0);
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        expect(confirmed, 1);
      },
    );

    testWidgets(
      'a release lost with the app lets the next press press once, not repeat',
      (tester) async {
        var pressed = 0;
        await tester.pumpWidget(
          steered(
            Steering.arrows,
            Center(
              child: TextButton(
                autofocus: true,
                onPressed: () => pressed++,
                child: const Text('Go'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
        await tester.pump();
        expect(pressed, 1);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        // Released in another program: the next press arrives as a repeat.
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
        await tester.pump();
        expect(pressed, 2);
        // Holding that press still presses once.
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
        await tester.pump();
        expect(pressed, 2);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
        await tester.pump();
      },
    );

    testWidgets(
      'repeats reach a text field\'s Enter, ShortcutSpec(repeats: true), a '
      'widget with keys of its own, and a row\'s menu',
      (tester) async {
        // A text field's Enter is left unconsumed for the text input on repeats too.
        await tester.pumpWidget(
          steered(
            Steering.arrows,
            const TextField(autofocus: true, maxLines: 3),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          await tester.sendKeyDownEvent(LogicalKeyboardKey.enter),
          isFalse,
        );
        for (var i = 0; i < 4; i++) {
          expect(
            await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter),
            isFalse,
            reason: 'repeat $i',
          );
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        // ShortcutSpec(repeats: true) keeps its repeats.
        await tester.pumpWidget(const SizedBox());
        var shortcutCount = 0;
        final table = ShortcutTable([
          ShortcutSpec(
            id: 'ok',
            what: 'OK',
            also: {LogicalKeyboardKey.select},
            repeats: true,
          ),
        ]);
        await tester.pumpWidget(
          steered(
            Steering.arrows,
            Focus(
              canRequestFocus: false,
              onKeyEvent: table.handler({
                'ok': () {
                  shortcutCount++;
                  return true;
                },
              }),
              child: TextButton(
                autofocus: true,
                onPressed: () {},
                child: const Text('Go'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await hold(tester, LogicalKeyboardKey.select);
        expect(shortcutCount, 5);

        // A widget with keys of its own keeps its repeats.
        await tester.pumpWidget(const SizedBox());
        var ownCount = 0;
        await tester.pumpWidget(
          steered(
            Steering.arrows,
            Focus(
              autofocus: true,
              onKeyEvent: (_, event) {
                if (event is! KeyUpEvent &&
                    event.logicalKey == LogicalKeyboardKey.select) {
                  ownCount++;
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: const Text('Own'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await hold(tester, LogicalKeyboardKey.select);
        expect(ownCount, 5);

        // A held OK still opens a row's menu.
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          steered(
            Steering.arrows,
            ItemTable<String>(
              rows: const ['one'],
              rowId: (row) => row,
              cardsBelow: 0,
              onOpen: (_) {},
              menu: (_) => [ShellMenuItem(label: 'Rename', onPressed: () {})],
              columns: [
                ItemColumn(
                  id: 'name',
                  label: 'Name',
                  cell: (_, row) => Text(row),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        await hold(tester, LogicalKeyboardKey.select);
        expect(find.text('Rename'), findsOneWidget);
      },
    );

    testWidgets(
      'with a pointer, Flutter\'s buttons keep repeating as Flutter has it',
      (tester) async {
        var pressed = 0;
        await tester.pumpWidget(
          steered(
            Steering.pointer,
            Center(
              child: TextButton(
                autofocus: true,
                onPressed: () => pressed++,
                child: const Text('Go'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await hold(tester, LogicalKeyboardKey.enter);
        expect(pressed, 5);
      },
    );

    // As `hold`, with the screen settled at each step, so that the repeats
    // come to what the press opened.
    Future<void> holdOn(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(key);
      await tester.pumpAndSettle();
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyRepeatEvent(key);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();
    }

    // Under automatic steering, turned by an OK before what is tried.
    Future<void> arrive(
      WidgetTester tester,
      Steering steering,
      Widget home,
    ) async {
      await tester.pumpWidget(steered(steering, home));
      await tester.pumpAndSettle();
      if (steering == Steering.automatic) {
        await tester.sendKeyEvent(
          LogicalKeyboardKey.channelUp,
          // A stand-in: a browser tells a test no key of this name.
          physicalKey: PhysicalKeyboardKey.f22,
        );
        await tester.pumpAndSettle();
      }
      if (FocusManager.instance.primaryFocus is FocusScopeNode) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
    }

    void ask(BuildContext context, VoidCallback yes) => showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        actions: [
          TextButton(autofocus: true, onPressed: yes, child: const Text('Yes')),
        ],
      ),
    );

    Widget go(VoidCallback? open) => TextButton(
      autofocus: true,
      onPressed: open ?? () {},
      child: const Text('Go'),
    );

    const select = LogicalKeyboardKey.select;
    const enter = LogicalKeyboardKey.enter;
    final openers = <String, Widget Function(VoidCallback open)>{
      'a TextButton': go,
      'ItemTable.onOpen': (open) => ItemTable<String>(
        rows: const ['a', 'b'],
        rowId: (row) => row,
        current: 'a',
        onOpen: (_) => open(),
        columns: [
          ItemColumn(id: 'n', label: 'Name', cell: (_, row) => Text(row)),
        ],
      ),
      'ShortcutTable.handler above a button': (open) => Focus(
        canRequestFocus: false,
        onKeyEvent:
            ShortcutTable([
              ShortcutSpec(id: 'o', what: 'Open', also: {select}),
            ]).handler({
              'o': () {
                open();
                return true;
              },
            }),
        child: go(null),
      ),
      'CallbackShortcuts without repeats': (open) => CallbackShortcuts(
        bindings: {const SingleActivator(select, includeRepeats: false): open},
        child: const Focus(autofocus: true, child: Text('Go')),
      ),
      'the app\'s own Shortcuts to ActivateIntent': (open) => Shortcuts(
        shortcuts: const {SingleActivator(select): ActivateIntent()},
        child: go(open),
      ),
    };

    for (final steering in [Steering.arrows, Steering.automatic]) {
      for (final MapEntry(key: name, value: opener) in openers.entries) {
        testWidgets(
          'a held OK presses nothing in what $name opened (${steering.name})',
          (tester) async {
            var yes = 0;
            await arrive(
              tester,
              steering,
              Builder(
                builder: (context) => opener(() => ask(context, () => yes++)),
              ),
            );
            await holdOn(tester, select);
            expect(find.text('Yes'), findsOneWidget);
            expect(yes, 0);
            await tester.sendKeyEvent(select);
            await tester.pumpAndSettle();
            expect(yes, 1);
          },
        );
      }

      testWidgets(
        'a held A of a pad presses nothing in what a MenuItemButton opened '
        '(${steering.name})',
        (tester) async {
          var yes = 0;
          await arrive(
            tester,
            steering,
            Builder(
              builder: (context) => MenuAnchor(
                menuChildren: [
                  MenuItemButton(
                    autofocus: true,
                    onPressed: () => ask(context, () => yes++),
                    child: const Text('Item'),
                  ),
                ],
                builder: (_, menu, _) => go(menu.open),
              ),
            ),
          );
          await tester.sendKeyEvent(select);
          await tester.pumpAndSettle();
          await holdOn(tester, LogicalKeyboardKey.gameButtonA);
          expect(find.text('Yes'), findsOneWidget);
          expect(yes, 0);
        },
        // A browser tells no such key to a test.
        skip: kIsWeb,
      );

      testWidgets('an Enter held on a CommandPalette that closes presses nothing under it '
          '(${steering.name})', (tester) async {
        var ran = 0, under = 0;
        await arrive(tester, steering, Center(child: go(() => under++)));
        showDialog<void>(
          context: tester.element(find.text('Go')),
          builder: (context) => Dialog(
            child: CommandPalette(
              items: [CommandItem(label: 'Run', run: () => ran++)],
              onClose: () => Navigator.pop(context),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await holdOn(tester, enter);
        expect(ran, 1);
        expect(under, 0);
      });

      testWidgets(
        'an Enter held on PictureFrame.onKey that opens a list presses nothing '
        'in it (${steering.name})',
        (tester) async {
          final layers = PictureLayers();
          addTearDown(layers.dispose);
          var item = 0;
          final table = ShortcutTable([
            ShortcutSpec(id: 'list', what: 'List', also: {enter}),
          ]);
          await arrive(
            tester,
            steering,
            PictureFrame(
              layers: layers,
              start: PictureStart.picture,
              picture: const ColoredBox(color: Colors.black),
              bottom: const Text('bar'),
              onKey: table.handler({
                'list': () {
                  layers.open('l');
                  return true;
                },
              }),
              lists: {
                'l': PictureList(
                  edge: PictureEdge.end,
                  builder: (_) => TextButton(
                    autofocus: true,
                    onPressed: () => item++,
                    child: const Text('item'),
                  ),
                ),
              },
            ),
          );
          await holdOn(tester, enter);
          expect(layers.openList, 'l');
          expect(item, 0);
        },
      );
    }
  });
}
