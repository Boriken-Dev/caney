// What an app asks of the frame at its edges: a section with no entry, the step of a divider, the panel's buttons chosen one by one
// and naming their keys, a panel that never leaves the window, a panel that fills the work area with its bar and focus, the
// palette's first results of many, and AltGr.
import 'package:caney/caney.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

const _words = ShellWords();

ShellLayout _layout() {
  final layout = ShellLayout();
  addTearDown(layout.dispose);
  return layout;
}

AppSection _unlisted(String id) => AppSection(
  id: id,
  label: 'Section $id',
  icon: Icons.circle_outlined,
  listed: false,
  main: (_) => Counter(id),
);

Finder _counter(String name) =>
    find.byWidgetPredicate((w) => w is Counter && w.name == name);

Finder _tip(String text) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == text);

/// A bar with a state and a field of its own.
class _Bar extends StatefulWidget {
  const _Bar(this.controls);

  final Widget controls;

  @override
  State<_Bar> createState() => _BarState();
}

class _BarState extends State<_Bar> {
  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Expanded(child: Text('tabs')),
      widget.controls,
    ],
  );
}

void main() {
  group('a section with no entry', () {
    for (final (width, form) in [
      (1400.0, ShellForm.labelledRail),
      (1000.0, ShellForm.iconRail),
      (390.0, ShellForm.phone),
    ]) {
      testWidgets('is shown by its id and selects none ($form)', (
        tester,
      ) async {
        setSize(tester, width);
        final layout = _layout();
        await tester.pumpWidget(
          host(
            ShellFrame(
              sections: [_unlisted('new'), section('a'), section('b')],
              layout: layout,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(formOf(tester), form);
        expect(
          _counter('a'),
          findsOneWidget,
          reason: 'the first with an entry',
        );
        expect(_counter('new'), findsNothing);
        layout.select('new');
        await tester.pumpAndSettle();
        expect(_counter('new'), findsOneWidget);
        expect(find.text('Section new'), findsNothing);
        expect(find.byKey(SectionRail.entryKey('new')), findsNothing);
        expect(find.text(_words.more), findsNothing);
        final chosen = find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.selected == true,
        );
        expect(chosen, findsNothing);
        layout.select('b');
        await tester.pumpAndSettle();
        expect(chosen, findsOneWidget);
      });
    }

    testWidgets('leaves one listed section without a rail', (tester) async {
      setSize(tester, 1400);
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: [section('a'), _unlisted('new')],
            layout: _layout(),
          ),
        ),
      );
      expect(find.byType(SectionRail), findsNothing);
    });

    testWidgets('does not light More on a phone', (tester) async {
      setSize(tester, 390);
      final layout = _layout();
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: [
              for (final id in ['a', 'b', 'c', 'd']) section(id),
              _unlisted('new'),
            ],
            phoneBarCount: 2,
            layout: layout,
          ),
        ),
      );
      Color? more() => tester.widget<Text>(find.text(_words.more)).style?.color;
      final quiet = more();
      layout.select('new');
      await tester.pumpAndSettle();
      expect(more(), quiet);
      layout.select('d');
      await tester.pumpAndSettle();
      expect(more(), isNot(quiet));
    });
  });

  testWidgets('an arrow key moves a divider by the frame\'s step', (
    tester,
  ) async {
    setSize(tester, 1400);
    final layout = _layout()..setPanelOpen(PanelSlot.right, true);
    await tester.pumpWidget(
      host(
        ShellFrame(
          sections: threeSections(),
          layout: layout,
          dividerStep: 40,
          right: ShellPanel(title: 'Chat', body: (_) => const Counter('chat')),
        ),
      ),
    );
    final dividers = find.byType(ResizeDivider);
    expect(dividers, findsNWidgets(2));
    Future<void> press(Finder divider, LogicalKeyboardKey key) async {
      tester
          .widget<Focus>(
            find.descendant(of: divider, matching: find.byType(Focus)).first,
          )
          .focusNode!
          .requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(key);
      await tester.pump();
    }

    final chat = find.byWidgetPredicate(
      (w) => w is ResizeDivider && w.label == _words.resizePanel('Chat'),
    );
    final side = find.byWidgetPredicate(
      (w) => w is ResizeDivider && w.label == _words.resizeSide,
    );
    await press(chat, LogicalKeyboardKey.arrowLeft);
    expect(layout.panelSize(PanelSlot.right), 400);
    await press(side, LogicalKeyboardKey.arrowRight);
    expect(layout.sideWidth('a'), 320);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(side, LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(layout.sideWidth('a'), 480);
  });

  group('the panel\'s buttons', () {
    Future<void> show(
      WidgetTester tester,
      Widget Function(BuildContext, Widget)? header, {
      bool windowed = true,
    }) async {
      setSize(tester, 1400);
      final windows = FakeWindows();
      addTearDown(windows.dispose);
      await tester.pumpWidget(
        host(
          ShellFrame(
            sections: threeSections(),
            layout: _layout()..setPanelOpen(PanelSlot.right, true),
            right: ShellPanel(
              title: 'Chat',
              header: header,
              windowed: windowed,
              body: (_) => const Counter('chat'),
            ),
          ),
          windows: windows,
        ),
      );
    }

    testWidgets(
      'are a menu, fill and close unless told otherwise; the menu has '
      'the window and the placements',
      (tester) async {
        await show(tester, null);
        for (final tip in [
          _words.panelMenu,
          _words.panelFocus,
          _words.panelClose,
        ]) {
          expect(_tip(tip), findsOneWidget);
        }
        expect(_tip(_words.panelWindow), findsNothing);
        await openPanelMenu(tester);
        expect(panelWindowEntry, findsOneWidget);
        for (final each in [null, PanelPlacement.side, PanelPlacement.sheet]) {
          expect(find.text(_words.panelPlacement(each)), findsOneWidget);
        }
      },
    );

    testWidgets(
      'of the window and of the placements are there when asked for',
      (tester) async {
        await show(
          tester,
          (_, _) => const LayoutControls(
            slot: PanelSlot.right,
            buttons: {LayoutButton.window, LayoutButton.place},
          ),
        );
        expect(_tip(_words.panelWindow), findsOneWidget);
        expect(_tip(_words.panelPlace), findsOneWidget);
        expect(_tip(_words.panelMenu), findsNothing);
      },
    );

    testWidgets('are those the app names, with the keys it bound', (
      tester,
    ) async {
      await show(
        tester,
        (_, _) => const LayoutControls(
          slot: PanelSlot.right,
          buttons: {LayoutButton.fill, LayoutButton.close},
          shortcuts: {LayoutButton.close: 'Ctrl+J', LayoutButton.place: 'F2'},
        ),
      );
      expect(_tip('${_words.panelClose} (Ctrl+J)'), findsOneWidget);
      expect(_tip(_words.panelFocus), findsOneWidget);
      expect(_tip(_words.panelWindow), findsNothing);
      expect(find.byIcon(Icons.view_quilt_outlined), findsNothing);
      expect(
        find.descendant(
          of: find.byType(LayoutControls),
          matching: find.byType(IconButton),
        ),
        findsNWidgets(2),
      );
    });

    testWidgets('have no window for a panel that stays', (tester) async {
      await show(tester, null, windowed: false);
      expect(_tip(_words.panelWindow), findsNothing);
      expect(_tip(_words.panelClose), findsOneWidget);
      final frame = ShellFrame.of(tester.element(_counter('chat')));
      expect(frame.canOpenWindows, isTrue);
      expect(frame.canOpenWindow(PanelSlot.right), isFalse);
      frame.openWindow(PanelSlot.right);
      await tester.pump();
      expect(frame.placement(PanelSlot.right), PanelPlacement.side);
    });
  });

  for (final placement in [PanelPlacement.side, PanelPlacement.sheet]) {
    testWidgets(
      'a panel that fills the work area keeps its bar, its body and the focus (${placement.name})',
      (tester) async {
        setSize(tester, 1400);
        final typing = FocusNode();
        addTearDown(typing.dispose);
        await tester.pumpWidget(
          host(
            ShellFrame(
              sections: threeSections(),
              layout: _layout()
                ..setPanelPlacement(PanelSlot.right, placement)
                ..setPanelOpen(PanelSlot.right, true),
              right: ShellPanel(
                title: 'Chat',
                header: (_, controls) => _Bar(controls),
                body: (_) => Column(
                  children: [
                    TextField(focusNode: typing),
                    const Expanded(child: Counter('chat')),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final bar = tester.state(find.byType(_Bar));
        final body = counter(tester, 'chat');
        typing.requestFocus();
        await tester.pump();
        final frame = ShellFrame.of(tester.element(_counter('chat')));
        for (final focus in [PanelFocus.right, PanelFocus.none]) {
          frame.setFocus(focus);
          await tester.pumpAndSettle();
          expect(frame.focus, focus);
          expect(tester.state(find.byType(_Bar)), same(bar));
          expect(counter(tester, 'chat'), same(body));
          expect(typing.hasPrimaryFocus, isTrue, reason: '$focus');
        }
        // The button that was pressed keeps the focus as well.
        await tester.tap(find.byIcon(Icons.open_in_full));
        await tester.pumpAndSettle();
        expect(tester.state(find.byType(_Bar)), same(bar));
      },
    );
  }

  testWidgets('the palette says how many match beyond those it lists', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        Scaffold(
          body: CommandPalette(
            limit: 20,
            items: [
              // The best match is in the last group: cut before the rows are grouped, it stays.
              for (var i = 0; i < 142; i++)
                CommandItem(label: 'An item $i', group: 'Many', run: () {}),
              CommandItem(label: 'Item', group: 'One', run: () {}),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('First 20 of 143 results'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'item');
    await tester.pump();
    expect(find.text('First 20 of 143 results'), findsOneWidget);
    expect(find.text('Item'), findsOneWidget);
    expect(find.text('One'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'item 14');
    await tester.pump();
    expect(find.text('4 results'), findsOneWidget);
  });

  testWidgets(
    'a character typed with AltGr fires no chord of Control and Alt',
    (tester) async {
      var fired = 0;
      final table = ShortcutTable(const [
        ShortcutSpec(id: 'euro', what: 'Something', keys: 'Ctrl+Alt+E'),
      ]);
      await tester.pumpWidget(
        host(
          CallbackShortcuts(
            bindings: table.bindings({'euro': () => fired++}),
            child: const Focus(autofocus: true, child: SizedBox()),
          ),
        ),
      );
      await tester.pump();
      Future<void> type(LogicalKeyboardKey alt, String? character) async {
        await simulateKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await simulateKeyDownEvent(alt);
        await simulateKeyDownEvent(
          LogicalKeyboardKey.keyE,
          character: character,
        );
        await simulateKeyUpEvent(LogicalKeyboardKey.keyE);
        await simulateKeyUpEvent(alt);
        await simulateKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
      }

      await type(LogicalKeyboardKey.altRight, '€');
      expect(fired, 0);
      await type(LogicalKeyboardKey.altLeft, '€');
      expect(fired, 1);
      // A right Alt that types nothing of its own, which some browsers give as the key's letter.
      await type(LogicalKeyboardKey.altRight, 'e');
      await type(LogicalKeyboardKey.altRight, null);
      expect(fired, 3);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets('a side row is in the look\'s own text styles', (tester) async {
    const look = ShellLook(
      rail: Color(0xFFFFFFFF),
      bar: Color(0xFFFFFFFF),
      selected: Color(0xFFDDDDDD),
      onSelected: Color(0xFF000011),
      sideTitle: TextStyle(fontSize: 13),
      sideSubtitle: TextStyle(color: Color(0xFF222222), fontSize: 11),
      sideTitleSelected: TextStyle(color: Color(0xFFAA0000)),
    );
    Future<(TextStyle, TextStyle)> styles(
      List<ShellLook> looks, {
      required bool selected,
    }) async {
      await tester.pumpWidget(
        host(
          Material(
            child: SideRow(
              title: 'Title',
              subtitle: 'Second',
              selected: selected,
              onTap: () {},
            ),
          ),
          theme: ThemeData(colorSchemeSeed: Colors.indigo, extensions: looks),
        ),
      );
      await tester.pumpAndSettle();
      TextStyle of(String text) =>
          tester.renderObject<RenderParagraph>(find.text(text)).text.style!;
      return (of('Title'), of('Second'));
    }

    var (title, second) = await styles([look], selected: false);
    expect((title.fontSize, second.fontSize), (13, 11));
    expect(second.color, const Color(0xFF222222));
    (title, second) = await styles([look], selected: true);
    expect((title.fontSize, second.fontSize), (13, 11));
    expect(title.color, const Color(0xFFAA0000));
    expect(second.color, look.onSelected, reason: 'the selected colour');
    final context = tester.element(find.byType(SideRow));
    (title, second) = await styles([], selected: false);
    final theme = Theme.of(context).textTheme;
    expect(title.fontSize, theme.bodyLarge!.fontSize);
    expect(second.fontSize, theme.bodySmall!.fontSize);
    expect(title.color, LookTokens.of(context).text);
    expect(second.color, LookTokens.of(context).muted);
  });

  testWidgets('the frame\'s dividers are found by key', (tester) async {
    setSize(tester, 1400);
    await tester.pumpWidget(
      host(
        ShellFrame(
          sections: threeSections(),
          layout: _layout()
            ..setPanelOpen(PanelSlot.right, true)
            ..setPanelOpen(PanelSlot.bottom, true),
          right: ShellPanel(title: 'Chat', body: (_) => const Counter('chat')),
          bottom: ShellPanel(title: 'Log', body: (_) => const Counter('log')),
        ),
      ),
    );
    for (final key in [
      ShellFrame.sideDividerKey,
      ShellFrame.panelDividerKey(PanelSlot.right),
      ShellFrame.panelDividerKey(PanelSlot.bottom),
    ]) {
      expect(tester.widget(find.byKey(key)), isA<ResizeDivider>());
    }
  });

  for (final (width, asked) in [
    (390.0, 200.0),
    (390.0, 600.0),
    (1000.0, 200.0),
    (1000.0, 2000.0),
    (1400.0, 500.0),
    (1400.0, 2000.0),
  ]) {
    testWidgets(
      'a closed panel keeps the size it is shown at ($width wide, $asked asked)',
      (tester) async {
        setSize(tester, width);
        final layout = _layout()..setPanelOpen(PanelSlot.right, true);
        await tester.pumpWidget(
          host(
            ShellFrame(
              sections: threeSections(),
              layout: layout,
              right: ShellPanel(
                title: 'Chat',
                size: asked,
                maxShare: .6,
                body: (_) => const Counter('chat'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final chat = counter(tester, 'chat');
        final shown = chat.size.width;
        layout.setPanelOpen(PanelSlot.right, false);
        await tester.pumpAndSettle();
        expect(chat.mounted, isTrue);
        expect(chat.size.width, shown);
      },
    );
  }
}
