// A notice while the app draws over the whole frame: seen, pressed by the pointer, and reached by the keyboard.
import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

const _picture = ColoredBox(key: ValueKey('picture'), color: Color(0xFF102030));

Widget _frame(
  ShellLayout layout,
  ShellNotices notices, {
  Widget? over,
  ShellPanel? bottom,
}) => host(
  ShellFrame(
    layout: layout,
    notices: notices,
    sections: [section('a')],
    bottom: bottom,
    over: over,
  ),
);

void main() {
  for (final (what, over) in [
    ('nothing over the frame', null),
    ('a picture over all of it', _picture),
  ]) {
    testWidgets('a notice and its button, with $what', (tester) async {
      setSize(tester, 1400, 900);
      final layout = ShellLayout(store: MemoryLayoutStore());
      final notices = ShellNotices();
      addTearDown(notices.dispose);
      await tester.pumpWidget(_frame(layout, notices, over: over));
      var pressed = 0;
      notices.show(
        'The keys go to the other computer',
        action: NoticeAction(
          label: 'Give them back',
          onPressed: () => pressed++,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Give them back'));
      expect(pressed, 1, reason: 'by the pointer');
      pressed = 0;
      notices.show(
        'The keys go to the other computer',
        action: NoticeAction(
          label: 'Give them back',
          onPressed: () => pressed++,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('The keys go to the other computer').hitTestable(),
        findsOneWidget,
      );
      for (var n = 0; n < 40 && pressed == 0; n++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final focused = FocusManager.instance.primaryFocus?.context;
        if (focused != null &&
            find
                .descendant(
                  of: find.byType(NoticeView),
                  matching: find.byElementPredicate((e) => e == focused),
                )
                .evaluate()
                .isNotEmpty) {
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump();
        }
      }
      expect(pressed, 1, reason: 'by the keyboard');
    });
  }

  testWidgets('a notice over a picture follows the panel it stands on', (
    tester,
  ) async {
    setSize(tester, 1400, 900);
    final layout = ShellLayout(store: MemoryLayoutStore())
      ..setPanelOpen(PanelSlot.bottom, true);
    final notices = ShellNotices();
    addTearDown(notices.dispose);
    Widget app(Widget? over) => _frame(
      layout,
      notices,
      over: over,
      bottom: ShellPanel(
        title: 'Output',
        maxShare: 0.8,
        body: (_) => const Text('out'),
      ),
    );
    await tester.pumpWidget(app(null));
    notices.show('Kept', duration: ShellNotices.stays);
    for (final size in [200.0, 600.0, 300.0]) {
      layout.setPanelSize(PanelSlot.bottom, size);
      await tester.pumpWidget(app(null));
      await tester.pumpAndSettle();
      final at = tester.getRect(find.text('Kept'));
      await tester.pumpWidget(app(_picture));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Kept')), at, reason: '$size');
      layout.setPanelSize(PanelSlot.bottom, size + 40);
      await tester.pump();
      await tester.pump();
      expect(
        tester.getRect(find.text('Kept')).bottom,
        lessThan(at.bottom - 30),
        reason: 'the panel made larger under the picture',
      );
    }
  });

  testWidgets('a notice stays seen as a picture comes over it and goes', (
    tester,
  ) async {
    setSize(tester, 1400, 900);
    final layout = ShellLayout(store: MemoryLayoutStore());
    final notices = ShellNotices();
    addTearDown(notices.dispose);
    await tester.pumpWidget(_frame(layout, notices));
    notices.show('Kept', duration: ShellNotices.stays);
    await tester.pumpAndSettle();
    final at = tester.getRect(find.text('Kept'));
    for (final over in [_picture, null, _picture]) {
      await tester.pumpWidget(_frame(layout, notices, over: over));
      await tester.pumpAndSettle();
      expect(find.text('Kept').hitTestable(), findsOneWidget);
      expect(tester.getRect(find.text('Kept')), at);
    }
  });
}
