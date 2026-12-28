// Rows of settings and a place with nothing in it: where the control goes, what is heard, what is off, and little room.
import 'package:caney/shell.dart';
import 'package:caney/src/shell/focus_ring.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';
import 'keys_in_use.dart';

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

  testWidgets('a row the app gives onTap is pressed anywhere, by OK too, and '
      'heard as one button', (tester) async {
    final handle = tester.ensureSemantics();
    var pressed = 0;
    await tester.pumpWidget(
      _in(
        500,
        SettingsGroup(
          children: [
            SettingsRow(
              title: 'Account',
              description: 'Signed in',
              value: const Text('Ana'),
              autofocus: true,
              onTap: () => pressed++,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = tester.getRect(find.byType(SettingsRow));
    await tester.tapAt(row.topLeft + const Offset(20, 3));
    await tester.tapAt(row.bottomRight - const Offset(20, 3));
    await tester.tap(find.text('Account'));
    await tester.tap(find.text('Ana'));
    expect(pressed, 4);
    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
    expect(pressed, 6);
    expect(
      tester.getSemantics(find.text('Account')),
      isSemantics(
        label: 'Account\nSigned in\nAna',
        isButton: true,
        hasTapAction: true,
        isFocusable: true,
        isFocused: true,
        isEnabled: true,
        hasEnabledState: true,
      ),
    );
    // Marked, after a key.
    final ring = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(FocusRing),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect((ring.decoration as BoxDecoration).border, isNotNull);
    handle.dispose();
  });

  testWidgets('a pressed row that is off takes no press and no focus', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var pressed = 0;
    await tester.pumpWidget(
      _in(
        500,
        SettingsRow(
          title: 'Account',
          enabled: false,
          onTap: () => pressed++,
          after: [
            IconButton(
              tooltip: 'Forget',
              onPressed: () => pressed++,
              icon: const Icon(Icons.delete),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('Account'), warnIfMissed: false);
    await tester.tap(find.byIcon(Icons.delete), warnIfMissed: false);
    expect(pressed, 0);
    for (final of in [find.text('Account'), find.byIcon(Icons.delete)]) {
      expect(Focus.of(tester.element(of)).canRequestFocus, isFalse);
    }
    expect(
      tester.getSemantics(find.text('Account')),
      isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
    );
    handle.dispose();
  });

  for (final direction in TextDirection.values) {
    testWidgets('arrows go from a row to the buttons after it, and on to the '
        'next row, ${direction.name}', (tester) async {
      final handle = tester.ensureSemantics();
      final did = <String>[];
      Widget row(String name) => SettingsRow(
        title: name,
        onTap: () => did.add(name),
        after: [
          IconButton(
            tooltip: 'edit $name',
            onPressed: () => did.add('edit $name'),
            icon: Icon(Icons.edit, semanticLabel: null, key: Key('edit $name')),
          ),
          IconButton(
            tooltip: 'drop $name',
            onPressed: () => did.add('drop $name'),
            icon: Icon(Icons.delete, key: Key('drop $name')),
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => Directionality(
            textDirection: direction,
            child: ShellReachScope(
              reach: const ShellReach(steering: Steering.arrows),
              child: child!,
            ),
          ),
          home: Material(
            child: Column(
              children: [
                SettingsGroup(children: [row('one'), row('two')]),
              ],
            ),
          ),
        ),
      );
      keysInUse();
      final toEnd = direction == TextDirection.ltr
          ? LogicalKeyboardKey.arrowRight
          : LogicalKeyboardKey.arrowLeft;
      final toStart = direction == TextDirection.ltr
          ? LogicalKeyboardKey.arrowLeft
          : LogicalKeyboardKey.arrowRight;
      // What a press of OK does once the arrows got there.
      Future<String> at(List<LogicalKeyboardKey> keys) async {
        for (final key in [...keys, LogicalKeyboardKey.select]) {
          await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
        }
        return did.last;
      }

      const down = LogicalKeyboardKey.arrowDown,
          up = LogicalKeyboardKey.arrowUp;
      expect(await at([down]), 'one');
      expect(await at([toEnd]), 'edit one');
      expect(await at([toEnd]), 'drop one');
      expect(await at([down]), 'drop two');
      expect(await at([toStart]), 'edit two');
      expect(await at([toStart]), 'two');
      expect(await at([up]), 'one');
      expect(await at([down]), 'two');

      // Each is its own to a screen reader, and the row says no more than it is.
      expect(
        tester.getSemantics(find.text('one')),
        isSemantics(label: 'one', isButton: true, hasTapAction: true),
      );
      expect(
        tester.getSemantics(find.byKey(const Key('drop one'))),
        isSemantics(tooltip: 'drop one', isButton: true, hasTapAction: true),
      );
      // At the end of the row, which a press on them leaves alone.
      final title = tester.getCenter(find.text('one')).dx;
      final edit = tester.getCenter(find.byKey(const Key('edit one'))).dx;
      expect(edit > title, direction == TextDirection.ltr);
      did.clear();
      await tester.tap(find.byKey(const Key('edit one')));
      expect(did, ['edit one']);
      handle.dispose();
    });

    testWidgets('a value stays at the end of its row however narrow, '
        '${direction.name}', (tester) async {
      for (final (width, scale) in [(600.0, 1.0), (240.0, 1.0), (240.0, 2.0)]) {
        await tester.pumpWidget(
          host(
            Material(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: const SettingsRow(
                    title: 'Language of the pages',
                    value: Text('Spanish'),
                  ),
                ),
              ),
            ),
            textScale: scale,
            direction: direction,
          ),
        );
        expect(tester.takeException(), isNull);
        final row = tester.getRect(find.byType(SettingsRow));
        final value = tester.getRect(find.text('Spanish'));
        final title = tester.getRect(find.text('Language of the pages'));
        if (direction == TextDirection.ltr) {
          expect(value.right, row.right - 16, reason: '$width');
          expect(title.right, lessThanOrEqualTo(value.left));
        } else {
          expect(value.left, row.left + 16, reason: '$width');
          expect(title.left, greaterThanOrEqualTo(value.right));
        }
        expect(value.center.dy, closeTo(title.center.dy, .5));
      }
    });
  }

  testWidgets('a row nothing presses takes no focus, and is heard with its '
      'value', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _in(500, const SettingsRow(title: 'Version', value: Text('1.2'))),
    );
    expect(
      find.descendant(
        of: find.byType(SettingsRow),
        matching: find.byType(Focus),
      ),
      findsNothing,
    );
    expect(find.byType(InkWell), findsNothing);
    expect(
      tester.getSemantics(find.text('Version')),
      isSemantics(label: 'Version\n1.2', isButton: false),
    );
    handle.dispose();
  });

  for (final (name, direction, scale) in [
    ('left to right', TextDirection.ltr, 1.0),
    ('right to left, large text', TextDirection.rtl, 2.0),
  ]) {
    testWidgets(
      'where arrows may steer a row is at least 56 high, its words in '
      'the middle, and nothing moves as a remote turns it ($name)',
      (tester) async {
        var pressed = 0;
        Widget rows(Steering steering) => host(
          ShellReachScope(
            reach: ShellReach(steering: steering),
            child: Material(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 600,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SettingsRow(title: 'Version'),
                      SettingsRow(title: 'Account', onTap: () => pressed++),
                      SettingsSwitch(
                        title: 'Notices',
                        value: false,
                        onChanged: (_) {},
                      ),
                      SettingsRow(
                        title: 'Devices',
                        after: [
                          TextButton(
                            onPressed: () {},
                            child: const Text('Add'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          textScale: scale,
          direction: direction,
        );
        const titles = ['Version', 'Account', 'Notices', 'Devices'];
        List<Rect> places() => [
          for (final row in tester.widgetList(find.byType(SettingsRow)))
            tester.getRect(find.byWidget(row)),
        ];

        await tester.pumpWidget(rows(Steering.pointer));
        await tester.pumpAndSettle();
        final byPointer = places();
        if (scale == 1) {
          expect(byPointer.first.height, lessThan(56));
        }

        for (final steering in [Steering.arrows, Steering.automatic]) {
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(rows(steering));
          await tester.pumpAndSettle();
          final said = places();
          for (final (i, row) in said.indexed) {
            expect(
              row.height,
              greaterThanOrEqualTo(56),
              reason: '$steering $i',
            );
            expect(
              tester.getCenter(find.text(titles[i])).dy,
              closeTo(row.center.dy, .5),
              reason: '$steering $i',
            );
          }
          // Pressed anywhere in its height, and marked all over it.
          await tester.tapAt(Offset(said[1].center.dx, said[1].bottom - 2));
          await tester.pumpAndSettle();
        }
        expect(pressed, 2);
        final automatic = places();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(places(), automatic);
        await tester.tapAt(const Offset(700, 500));
        await tester.pumpAndSettle();
        expect(places(), automatic);
        expect(tester.takeException(), isNull);
      },
    );
  }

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
