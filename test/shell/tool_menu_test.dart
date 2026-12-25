// ToolButton and ToolMenu: their size by the density, the keys of a menu, an entry that acts in the click itself, entries that come late.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _page(Widget child, {VisualDensity density = VisualDensity.compact}) =>
    MaterialApp(
      theme: ThemeData(
        extensions: [
          LookTokens.fromScheme(ColorScheme.fromSeed(seedColor: Colors.teal))
              .copyWith(density: density),
        ],
      ),
      home: Scaffold(
        body: Column(
          children: [
            const TextField(),
            Align(alignment: Alignment.topLeft, child: child),
          ],
        ),
      ),
    );

void main() {
  testWidgets('28 a side for a pointer, 40 for a finger', (tester) async {
    for (final (density, side) in [
      (VisualDensity.compact, 28.0),
      (VisualDensity.standard, 40.0),
    ]) {
      await tester.pumpWidget(
        _page(
          ToolButton(icon: Icons.add, tooltip: 'Add', onPressed: () {}),
          density: density,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(IconButton)), Size.square(side));
    }
  });

  for (final still in [true, false]) {
    testWidgets(
      'an entry acts in the click itself, and the keyboard is where it '
      'was unless the entry moves it (animations: ${!still})',
      (tester) async {
        var ran = 0;
        final work = FocusNode(), other = FocusNode();
        addTearDown(work.dispose);
        addTearDown(other.dispose);
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              size: const Size(800, 600),
              disableAnimations: still,
            ),
            child: _page(
              Row(
                children: [
                  Focus(focusNode: work, child: const Text('work')),
                  Focus(focusNode: other, child: const Text('other')),
                  ToolMenu(
                    icon: Icons.more_horiz,
                    tooltip: 'More',
                    items: () => [
                      ShellMenuItem(label: 'Open', onPressed: () => ran++),
                      ShellMenuItem(label: 'Go', onPressed: other.requestFocus),
                      const ShellMenuItem(label: 'Off', onPressed: null),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
        Future<void> press(Finder finder) =>
            tester.tap(finder, kind: PointerDeviceKind.mouse);
        work.requestFocus();
        await tester.pumpAndSettle();
        await press(find.byTooltip('More'));
        await tester.pumpAndSettle();
        await press(find.text('Off'));
        await tester.pumpAndSettle();
        expect(find.text('Open'), findsOneWidget, reason: 'one off stays');
        await press(find.text('Open'));
        expect(ran, 1, reason: 'before a frame');
        await tester.pumpAndSettle();
        expect(find.text('Open'), findsNothing);
        expect(work.hasPrimaryFocus, isTrue);

        await press(find.byTooltip('More'));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(work.hasPrimaryFocus, isTrue, reason: 'Escape');

        await press(find.byTooltip('More'));
        await tester.pumpAndSettle();
        await press(find.text('Go'));
        await tester.pumpAndSettle();
        expect(other.hasPrimaryFocus, isTrue);
      },
    );
  }

  testWidgets('the keyboard opens it, goes along its entries, chooses, and '
      'Escape closes it', (tester) async {
    final ran = <String>[];
    await tester.pumpWidget(
      _page(
        ToolMenu(
          icon: Icons.more_horiz,
          tooltip: 'More',
          items: () => [
            for (final name in ['one', 'two', 'three'])
              ShellMenuItem(label: name, onPressed: () => ran.add(name)),
          ],
        ),
      ),
    );
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.tab);
    await press(LogicalKeyboardKey.tab);
    await press(LogicalKeyboardKey.enter);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.enter);
    expect(ran, ['two']);
    expect(find.text('two'), findsNothing);
    await press(LogicalKeyboardKey.enter);
    expect(find.text('two'), findsOneWidget, reason: 'the button has it again');
    await press(LogicalKeyboardKey.escape);
    expect(find.text('two'), findsNothing);
  });

  testWidgets('an answer to a press that is over is dropped', (tester) async {
    final asked = <Completer<List<ShellMenuItem>>>[];
    await tester.pumpWidget(
      _page(
        ToolMenu(
          icon: Icons.add,
          tooltip: 'New',
          items: () => (asked..add(Completer())).last.future,
        ),
      ),
    );
    await tester.tap(find.byTooltip('New'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New'));
    await tester.pumpAndSettle();
    asked.last.complete([const ShellMenuItem(label: 'new', onPressed: null)]);
    await tester.pumpAndSettle();
    asked.first.complete([const ShellMenuItem(label: 'old', onPressed: null)]);
    await tester.pumpAndSettle();
    expect(find.text('new'), findsOneWidget);
    expect(find.text('old'), findsNothing);
  });

  testWidgets('a menu that is gone while it is open takes nothing with it', (
    tester,
  ) async {
    await tester.pumpWidget(
      _page(ToolMenu(icon: Icons.add, tooltip: 'New', items: () => const [])),
    );
    await tester.tap(find.byTooltip('New'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing here'), findsOneWidget);
    await tester.pumpWidget(_page(const SizedBox()));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(tester.takeException(), isNull);
  });
}
