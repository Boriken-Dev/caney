// What a screen reader meets in the frame: the rail, the side pane, the strips, the bars and the panels beside the main view, in every
// form; what lies under a sheet hidden from it; and a panel that closes, opens and moves while the reader is on.
import 'package:caney/caney.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

ShellLayout _layout() {
  final layout = ShellLayout();
  addTearDown(layout.dispose);
  return layout;
}

/// The labels a screen reader meets, in the tree the platform is sent.
List<String> _heard(WidgetTester tester) {
  final labels = <String>[];
  void visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    if (data.label.isNotEmpty) labels.add(data.label);
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return labels;
}

ShellPanel _scrolling(String name) => ShellPanel(
  title: 'Panel $name',
  body: (_) => ListView(
    children: [
      for (var i = 0; i < 40; i++)
        ListTile(title: Text('$name line $i'), onTap: () {}),
    ],
  ),
);

Widget _frame(ShellLayout layout) => ShellFrame(
  sections: threeSections(),
  layout: layout,
  topBar: const SizedBox(height: 48, child: Text('the top bar')),
  strips: const [Text('a strip')],
  statusBar: const Text('the status bar'),
  dock: const Text('the dock'),
  right: _scrolling('right'),
  bottom: _scrolling('bottom'),
);

void main() {
  for (final (width, form) in [
    (1400.0, ShellForm.labelledRail),
    (1000.0, ShellForm.iconRail),
    (700.0, ShellForm.drawer),
    (390.0, ShellForm.phone),
  ]) {
    testWidgets('everything in the frame is read out ($form)', (tester) async {
      final handle = tester.ensureSemantics();
      setSize(tester, width);
      await tester.pumpWidget(host(_frame(_layout())));
      await tester.pumpAndSettle();
      expect(formOf(tester), form);
      final heard = _heard(tester);
      final beside =
          form == ShellForm.labelledRail || form == ShellForm.iconRail;
      for (final label in [
        'the top bar',
        'a strip',
        'a 0',
        'the dock',
        'the status bar',
        if (form != ShellForm.drawer) ...['Section a', 'Section b'],
        if (beside) ...['Side a', 'Row 0 of a'],
      ]) {
        expect(heard, contains(contains(label)), reason: '$label in $heard');
      }
      handle.dispose();
    });
  }

  testWidgets('a route pushed in the main view leaves the rest read out', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    setSize(tester, 1400);
    await tester.pumpWidget(host(_frame(_layout())));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(Counter).first)).push(
      MaterialPageRoute<void>(
        builder: (_) => const Material(child: Text('a page')),
      ),
    );
    await tester.pumpAndSettle();
    final heard = _heard(tester);
    expect(heard, contains('a page'));
    expect(heard, isNot(contains('a 0')), reason: 'under the page');
    expect(heard, contains(contains('Section b')));
    expect(heard, contains(contains('the top bar')));
    handle.dispose();
  });

  testWidgets('nothing under a sheet is read out', (tester) async {
    final handle = tester.ensureSemantics();
    setSize(tester, 1000);
    final layout = _layout()..setPanelOpen(PanelSlot.right, true);
    await tester.pumpWidget(host(_frame(layout)));
    await tester.pumpAndSettle();
    final heard = _heard(tester);
    expect(heard, contains(contains('right line 0')));
    for (final label in ['Section a', 'a 0', 'the top bar', 'Side a']) {
      expect(heard, isNot(contains(contains(label))));
    }
    handle.dispose();
  });

  for (final width in [1400.0, 1000.0, 390.0]) {
    for (final slot in PanelSlot.values) {
      testWidgets(
        'a panel that scrolls closes, opens and moves with a reader on ($width, ${slot.name})',
        (tester) async {
          final handle = tester.ensureSemantics();
          setSize(tester, width);
          final layout = _layout()..setPanelOpen(slot, true);
          await tester.pumpWidget(host(_frame(layout)));
          await tester.pumpAndSettle();
          final line = find.text('${slot.name} line 3');
          await tester.drag(line, const Offset(0, -120));
          await tester.pumpAndSettle();
          final at = tester.getTopLeft(line);
          final state = tester.state(
            find.ancestor(of: line, matching: find.byType(Scrollable)).first,
          );
          for (var round = 0; round < 2; round++) {
            layout.setPanelOpen(slot, false);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(
              _heard(tester),
              isNot(contains(contains('${slot.name} line'))),
            );
            layout.setPanelOpen(slot, true);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(_heard(tester), contains(contains('${slot.name} line 3')));
            expect(tester.getTopLeft(line), at);
          }
          for (final placement in [
            PanelPlacement.side,
            PanelPlacement.sheet,
            PanelPlacement.fullScreen,
            null,
          ]) {
            layout.setPanelPlacement(slot, placement);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: '$placement');
          }
          expect(
            tester.state(
              find.ancestor(of: line, matching: find.byType(Scrollable)).first,
            ),
            same(state),
          );
          handle.dispose();
        },
      );
    }
  }

  testWidgets('the window changes its width with a reader on', (tester) async {
    final handle = tester.ensureSemantics();
    setSize(tester, 1400);
    final layout = _layout()..setPanelOpen(PanelSlot.bottom, true);
    Widget list(String name) => Material(
      child: ListView(
        children: [
          for (var i = 0; i < 40; i++)
            ListTile(title: Text('$name line $i'), onTap: () {}),
        ],
      ),
    );
    await tester.pumpWidget(
      host(
        ShellFrame(
          sections: [
            for (final id in ['a', 'b'])
              AppSection(
                id: id,
                label: 'Section $id',
                icon: Icons.circle_outlined,
                main: (_) => list('main $id'),
                side: (_) => list('side $id'),
              ),
          ],
          layout: layout,
          bottom: _scrolling('bottom'),
          dock: SizedBox(height: 60, child: list('dock')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final width in <double>[1000, 700, 390, 700, 1400, 390, 1400]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$width');
      layout.togglePanel(PanelSlot.bottom);
      layout.select(layout.section == 'b' ? 'a' : 'b');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$width');
    }
    final heard = _heard(tester);
    expect(heard, contains(contains('side ${layout.section} line 0')));
    expect(heard, contains(contains('main ${layout.section} line 0')));
    handle.dispose();
  });

  testWidgets(
    'a panel fills the work area and gives it back with a reader on',
    (tester) async {
      final handle = tester.ensureSemantics();
      setSize(tester, 1400);
      final layout = _layout()..setPanelOpen(PanelSlot.right, true);
      await tester.pumpWidget(host(_frame(layout)));
      await tester.pumpAndSettle();
      for (final focus in [
        PanelFocus.right,
        PanelFocus.none,
        PanelFocus.main,
      ]) {
        ShellFrame.of(tester.element(find.text('right line 0')))
            .setFocus(focus);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$focus');
        expect(_heard(tester), contains(contains('Section b')));
      }
      handle.dispose();
    },
  );
}
