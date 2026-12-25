// ShortcutTable.bind: the chords an app keeps over a widget that takes every key, and BoundShortcuts.specOf, by which that widget knows
// them. The widget here stands for a view of another computer: it sends on every key it takes, down and up.
import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _specs = [
  ShortcutSpec(id: 'palette', what: 'Open the palette', keys: 'Ctrl+K'),
  ShortcutSpec(
    id: 'full',
    what: 'Full screen',
    keys: 'Ctrl+Shift+F11',
    reserved: true,
  ),
  ShortcutSpec(id: 'leave', what: 'Leave', keys: 'Ctrl+Alt+Q', reserved: true),
];

void main() {
  late List<String> fired;
  late List<String> sent;

  Future<BoundShortcuts> pump(
    WidgetTester tester, {
    Map<String, String> overrides = const {},
  }) async {
    fired = [];
    sent = [];
    final view = FocusNode(debugLabel: 'view');
    addTearDown(view.dispose);
    final shortcuts = ShortcutTable(_specs, overrides: overrides).bind({
      for (final spec in _specs) spec.id: () => fired.add(spec.id),
    }, leaveTo: (focused) => view.hasFocus);
    await tester.pumpWidget(
      MaterialApp(
        home: CallbackShortcuts(
          bindings: shortcuts.bindings,
          child: Focus(
            focusNode: view,
            onKeyEvent: (_, event) {
              if (shortcuts.specOf(event) != null) {
                return KeyEventResult.ignored;
              }
              final what = switch (event) {
                KeyDownEvent() => 'down',
                KeyRepeatEvent() => 'repeat',
                _ => 'up',
              };
              sent.add('$what ${event.logicalKey.keyLabel}');
              return KeyEventResult.handled;
            },
            child: const SizedBox(height: 40),
          ),
        ),
      ),
    );
    view.requestFocus();
    await tester.pump();
    return shortcuts;
  }

  testWidgets(
    'a reserved chord fires over a widget that takes every key, and the others reach the widget',
    (tester) async {
      await pump(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
      expect(fired, isEmpty);
      expect(sent, ['down Control Left', 'down K', 'up K']);
      sent.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.f11);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f11);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(fired, ['full']);
      expect(sent, ['down Shift Left', 'up Shift Left', 'up Control Left']);
    },
  );

  testWidgets(
    'a key is what it was when it went down, whatever the modifiers do before it comes up',
    (tester) async {
      await pump(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.f11);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.f11);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f11);
      expect(fired, ['full']);
      expect(sent.where((each) => each.contains('F11')), isEmpty);

      // The other way round: a key the widget had stays its own when the chord's modifiers come after it.
      sent.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.f11);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f11);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(sent.where((each) => each.contains('F11')), [
        'down F11',
        'up F11',
      ]);
      expect(fired, ['full']);
    },
  );

  testWidgets(
    'a key let go in another window leaves nothing behind: its next press is judged anew',
    (tester) async {
      final shortcuts = ShortcutTable(const [
        ShortcutSpec(id: 'full', what: 'Full screen', keys: 'F11'),
      ]).bind({'full': () {}});
      KeyDownEvent down(LogicalKeyboardKey logical) => KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.f11,
        logicalKey: logical,
        timeStamp: Duration.zero,
      );
      const up = KeyUpEvent(
        physicalKey: PhysicalKeyboardKey.f11,
        logicalKey: LogicalKeyboardKey.f11,
        timeStamp: Duration.zero,
      );
      expect(shortcuts.specOf(up), isNull, reason: 'no key-down was asked');
      expect(shortcuts.specOf(down(LogicalKeyboardKey.f11))?.id, 'full');
      // No key-up came. The same key means something else now.
      expect(shortcuts.specOf(down(LogicalKeyboardKey.keyA)), isNull);
      expect(shortcuts.specOf(up), isNull);
    },
  );

  testWidgets("a person's keys for a reserved shortcut take its place", (
    tester,
  ) async {
    await pump(tester, overrides: {'full': 'Ctrl+J'});
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.f11);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.f11);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(fired, ['full']);
    expect(sent.where((each) => each.contains('J')), isEmpty);
    expect(sent.where((each) => each.contains('F11')), ['down F11', 'up F11']);
  });

  testWidgets(
    'a character typed with AltGr is the widget, not a reserved chord',
    (tester) async {
      await pump(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altRight);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyQ, character: '@');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyQ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(fired, isEmpty);
      expect(sent, containsAllInOrder(['down Q', 'up Q']));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('two tables each answer for their own keys', (tester) async {
    final shortcuts = await pump(tester);
    final other = ShortcutTable(const [
      ShortcutSpec(id: 'other', what: 'Other', keys: 'F5'),
    ]).bind({'other': () {}});
    const f5 = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.f5,
      logicalKey: LogicalKeyboardKey.f5,
      timeStamp: Duration.zero,
    );
    expect(other.specOf(f5)?.id, 'other');
    expect(shortcuts.specOf(f5), isNull);
  });

  testWidgets(
    'bindings alone keeps a reserved chord too, and a table with none keeps the widget every key',
    (tester) async {
      Map<ShortcutActivator, VoidCallback> of(bool reserved) => ShortcutTable([
        ShortcutSpec(id: 'a', what: 'A', keys: 'Ctrl+K', reserved: reserved),
      ]).bindings({'a': () {}}, leaveTo: (_) => true);
      final view = FocusNode();
      addTearDown(view.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Focus(focusNode: view, child: const SizedBox()),
        ),
      );
      view.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      const down = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyK,
        logicalKey: LogicalKeyboardKey.keyK,
        timeStamp: Duration.zero,
      );
      expect(
        of(true).keys.single.accepts(down, HardwareKeyboard.instance),
        isTrue,
      );
      expect(
        of(false).keys.single.accepts(down, HardwareKeyboard.instance),
        isFalse,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    },
  );
}
