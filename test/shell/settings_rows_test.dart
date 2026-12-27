// Rows of settings and a place with nothing in it: where the control goes, what is heard, what is off, and little room.
import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

Widget _in(double width, Widget child, {double textScale = 1}) => host(
  Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, child: child),
    ),
  ),
  textScale: textScale,
);

void main() {
  testWidgets('the control is at the end, under the words in a narrow row, and '
      'keeps what was typed', (tester) async {
    Widget row(double width) => _in(
      width,
      const SettingsRow(
        title: 'Name',
        description: 'What others see',
        control: SizedBox(width: 120, child: TextField()),
      ),
    );
    await tester.pumpWidget(row(600));
    await tester.enterText(find.byType(TextField), 'casa');
    expect(tester.getRect(find.byType(TextField)).right, 584);
    await tester.pumpWidget(row(300));
    expect(tester.getRect(find.byType(TextField)).left, 16);
    expect(
      tester.getRect(find.byType(TextField)).top,
      greaterThan(tester.getRect(find.text('What others see')).bottom),
    );
    expect(find.text('casa'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a choice that has no room at the end is a menu', (tester) async {
    Widget row(double width) => _in(
      width,
      SettingsRow(
        title: 'Theme',
        controlSaysTitle: true,
        control: SegmentedChoice<int>(
          label: 'Theme',
          options: const [
            SegmentOption(value: 0, label: 'As the system'),
            SegmentOption(value: 1, label: 'Light'),
            SegmentOption(value: 2, label: 'Dark'),
          ],
          selected: 0,
          onChanged: (_) {},
        ),
      ),
    );
    setSize(tester, 1400);
    await tester.pumpWidget(row(1300));
    expect(find.text('Dark'), findsOneWidget);
    await tester.pumpWidget(row(420));
    expect(find.text('Dark'), findsNothing);
    expect(find.text('As the system'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a switch is changed by a press on its row and heard as one', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final asked = <bool>[];
    Widget row(ValueChanged<bool>? onChanged) => _in(
      500,
      SettingsSwitch(
        title: 'Notices',
        description: 'While you are away',
        value: false,
        onChanged: onChanged,
      ),
    );
    await tester.pumpWidget(row(asked.add));
    await tester.tap(find.text('While you are away'));
    await tester.tap(find.byType(Switch));
    expect(asked, [true, true]);
    expect(
      tester.getSemantics(find.text('Notices')),
      isSemantics(
        label: 'Notices\nWhile you are away',
        hasToggledState: true,
        isToggled: false,
        isEnabled: true,
        hasEnabledState: true,
        hasTapAction: true,
      ),
    );
    await tester.pumpWidget(row(null));
    await tester.tap(find.text('Notices'), warnIfMissed: false);
    expect(asked, hasLength(2));
    handle.dispose();
  });

  testWidgets(
    'a row that is off takes no press and no focus; one whose value is '
    'fixed keeps its words',
    (tester) async {
      var pressed = 0;
      Widget row({bool enabled = true, bool controlEnabled = true}) => _in(
        500,
        SettingsRow(
          title: 'Key',
          enabled: enabled,
          controlEnabled: controlEnabled,
          note: TextButton(onPressed: () {}, child: const Text('Why')),
          control: TextButton(
            onPressed: () => pressed++,
            child: const Text('Change'),
          ),
        ),
      );
      for (final each in [row(enabled: false), row(controlEnabled: false)]) {
        await tester.pumpWidget(each);
        await tester.tap(find.text('Change'), warnIfMissed: false);
        expect(pressed, 0);
        expect(
          Focus.of(tester.element(find.text('Change'))).canRequestFocus,
          isFalse,
        );
      }
      expect(
        Focus.of(tester.element(find.text('Why'))).canRequestFocus,
        isTrue,
      );
      await tester.pumpWidget(row());
      await tester.tap(find.text('Change'));
      expect(pressed, 1);
    },
  );

  testWidgets('a group has a header and a line between two rows', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _in(
        500,
        const SettingsGroup(
          title: 'Account',
          children: [
            SettingsRow(title: 'One'),
            SettingsRow(title: 'Two', indented: true),
            SettingsRow(title: 'Three'),
          ],
        ),
      ),
    );
    expect(
      tester.getSemantics(find.text('Account')),
      isSemantics(isHeader: true),
    );
    expect(find.byType(Divider), findsNWidgets(2));
    expect(
      tester.getRect(find.text('Two')).left -
          tester.getRect(find.text('One')).left,
      24,
    );
    handle.dispose();
  });

  testWidgets('nothing to show: whole in a page, without its icon in a low '
      'panel, in any room', (tester) async {
    Widget empty(double width, double? height, {double textScale = 1}) => host(
      Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            height: height,
            child: EmptyState(
              icon: Icons.inbox_outlined,
              title: 'No runs yet',
              body: 'A run is a task an agent does by itself.',
              actions: [
                FilledButton(onPressed: () {}, child: const Text('Start one')),
                TextButton(onPressed: () {}, child: const Text('Learn more')),
              ],
            ),
          ),
        ),
      ),
      textScale: textScale,
    );
    await tester.pumpWidget(empty(700, 500));
    expect(find.byIcon(Icons.inbox_outlined), findsOneWidget);
    expect(tester.getCenter(find.text('No runs yet')).dx, 350);
    await tester.pumpWidget(empty(300, 150));
    expect(find.byIcon(Icons.inbox_outlined), findsNothing);
    for (final (width, height) in [(60.0, 40.0), (200.0, 0.0), (300.0, null)]) {
      await tester.pumpWidget(empty(width, height, textScale: 2));
      expect(tester.takeException(), isNull, reason: '$width $height');
    }
  });

  testWidgets('a remote passes a row with a button under text, down and up', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    Widget button(String name) =>
        TextButton(onPressed: () {}, child: Text(name));
    for (final width in const [900.0, 1200.0]) {
      tester.view.physicalSize = Size(width, 700);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(width),
          builder: (context, child) => ShellReachScope(
            reach: const ShellReach(steering: Steering.arrows),
            child: child!,
          ),
          home: Material(
            child: Column(
              children: [
                // Over the control, so that Down comes to it.
                Align(alignment: Alignment.centerRight, child: button('above')),
                SettingsGroup(
                  children: [
                    SettingsRow(
                      title: 'Theme',
                      // The button is lower than the control, and still beside it.
                      content: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Set on this computer'),
                          button('put back'),
                        ],
                      ),
                      control: button('control'),
                    ),
                  ],
                ),
                button('below'),
              ],
            ),
          ),
        ),
      );
      bool at(String name) =>
          Focus.of(tester.element(find.text(name))).hasPrimaryFocus;
      Future<List<bool>> walk(LogicalKeyboardKey key, String to) async {
        var pressed = false;
        for (var i = 0; i < 8 && !at(to); i++) {
          await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
          pressed |= at('put back');
        }
        return [at(to), pressed];
      }

      await walk(LogicalKeyboardKey.arrowDown, 'above');
      expect(await walk(LogicalKeyboardKey.arrowDown, 'below'), [
        true,
        true,
      ], reason: 'down at $width');
      expect(await walk(LogicalKeyboardKey.arrowUp, 'above'), [
        true,
        true,
      ], reason: 'up at $width');
    }
  });

  testWidgets('a problem is said as it appears, emptiness is not', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    for (final problem in [true, false]) {
      await tester.pumpWidget(
        host(
          Material(
            child: EmptyState(
              title: 'It could not be read.',
              body: 'The server did not answer.',
              problem: problem,
            ),
          ),
        ),
      );
      expect(
        find.semantics.byPredicate(
          (node) => node.getSemanticsData().flagsCollection.isLiveRegion,
        ),
        problem ? findsOne : findsNothing,
      );
    }
    handle.dispose();
  });
}
