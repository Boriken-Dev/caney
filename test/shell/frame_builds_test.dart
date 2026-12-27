// What a ShellFrame builds again: nothing of a section while a divider is dragged, and a widget that reads the frame only when what it can
// read has changed.
import 'package:caney/caney.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

int _main = 0, _side = 0, _panel = 0, _bar = 0;

/// Reads the frame, as an app's top bar does.
class _Bar extends StatelessWidget {
  const _Bar();

  @override
  Widget build(BuildContext context) {
    final frame = ShellFrame.of(context);
    _bar++;
    return Text('${frame.form.name} ${frame.section} ${frame.focus.name}');
  }
}

Widget _app(ShellLayout layout, {String title = 'Chat'}) => host(
  ShellFrame(
    layout: layout,
    topBar: const _Bar(),
    sections: [
      AppSection(
        id: 'a',
        label: 'A',
        icon: Icons.circle,
        main: (_) {
          _main++;
          return const Text('main');
        },
        side: (_) {
          _side++;
          return const Text('side');
        },
      ),
      section('b'),
    ],
    right: ShellPanel(
      title: title,
      body: (_) {
        _panel++;
        return const Text('panel');
      },
    ),
  ),
);

ShellLayout _layout() {
  final layout = ShellLayout()..setPanelOpen(PanelSlot.right, true);
  addTearDown(layout.dispose);
  return layout;
}

void main() {
  for (final (name, divider, by) in [
    ('side pane', ShellFrame.sideDividerKey, 10.0),
    ('right panel', ShellFrame.panelDividerKey(PanelSlot.right), -10.0),
  ]) {
    testWidgets('a drag of the $name builds nothing of the app again, and '
        'its size is told at each step and kept', (tester) async {
      setSize(tester, 1400);
      final layout = _layout();
      await tester.pumpWidget(_app(layout));
      await tester.pumpAndSettle();
      final before = tester.getCenter(find.byKey(divider)).dx;
      var told = 0;
      layout.addListener(() => told++);
      _main = _side = _panel = _bar = 0;
      final drag = await tester.startGesture(
        tester.getCenter(find.byKey(divider)),
        kind: PointerDeviceKind.mouse,
      );
      for (var i = 0; i < 8; i++) {
        await drag.moveBy(Offset(by, 0));
        await tester.pump();
      }
      expect((_main, _side, _panel, _bar), (0, 0, 0, 0));
      await drag.up();
      await tester.pumpAndSettle();
      expect(_main, lessThan(2), reason: 'its end is one build');
      final after = tester.getCenter(find.byKey(divider)).dx;
      expect((after - before).abs(), greaterThan(50));
      expect(told, greaterThan(5));

      // Built again for another reason, it is where the person left it.
      await tester.pumpWidget(_app(layout, title: 'Notes'));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.byKey(divider)).dx, after);
    });

    testWidgets('the $name goes back on the screen as its size is cleared '
        'right after a drag', (tester) async {
      setSize(tester, 1400);
      final layout = _layout();
      await tester.pumpWidget(_app(layout));
      await tester.pumpAndSettle();
      double at() => tester.getCenter(find.byKey(divider)).dx;
      final before = at();
      for (final clear in [
        () {
          layout.setSideWidth('a', null);
          layout.setPanelSize(PanelSlot.right, null);
        },
        () {
          layout.reset();
          layout.setPanelOpen(PanelSlot.right, true);
        },
      ]) {
        final drag = await tester.startGesture(
          tester.getCenter(find.byKey(divider)),
          kind: PointerDeviceKind.mouse,
        );
        for (var i = 0; i < 8; i++) {
          await drag.moveBy(Offset(by, 0));
          await tester.pump();
        }
        await drag.up();
        await tester.pumpAndSettle();
        expect((at() - before).abs(), greaterThan(50));
        clear();
        await tester.pumpAndSettle();
        expect(at(), before);
      }
    });
  }

  testWidgets('a widget that reads the frame is built when what it reads '
      'changed', (tester) async {
    setSize(tester, 1400);
    final layout = _layout();
    await tester.pumpWidget(_app(layout));
    await tester.pumpAndSettle();
    expect(find.text('labelledRail a none'), findsOneWidget);
    _bar = 0;
    setSize(tester, 1390);
    await tester.pumpAndSettle();
    expect(_bar, 0, reason: 'a few pixels change nothing it can read');
    layout.select('b');
    await tester.pumpAndSettle();
    expect(find.text('labelledRail b none'), findsOneWidget);
    setSize(tester, 1000);
    await tester.pumpAndSettle();
    expect(find.text('iconRail b none'), findsOneWidget);
    ShellFrame.of(tester.element(find.byType(_Bar))).setFocus(PanelFocus.main);
    await tester.pumpAndSettle();
    expect(find.text('iconRail b main'), findsOneWidget);
  });

  testWidgets('a menu of a section that opens and closes builds no section', (
    tester,
  ) async {
    setSize(tester, 1000);
    var built = 0;
    final layout = ShellLayout();
    addTearDown(layout.dispose);
    await tester.pumpWidget(
      host(
        ShellFrame(
          layout: layout,
          sections: [
            AppSection(
              id: 'a',
              label: 'A',
              icon: Icons.circle,
              main: (_) {
                built++;
                return Center(
                  child: ToolMenu(
                    icon: Icons.more_horiz,
                    tooltip: 'More',
                    items: () => [
                      ShellMenuItem(label: 'Stop', onPressed: () {}),
                    ],
                  ),
                );
              },
            ),
            section('b'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final before = built;

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Stop'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Stop'), findsNothing);
    expect(built, before);
  });
}
