// What the shell's pieces measure for a pointer and for a finger, and that what lies in one line is as high.
import 'package:caney/look.dart';
import 'package:caney/shell.dart';
import 'package:caney/src/shell/count_pill.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> pumpDense(
  WidgetTester tester,
  Widget child, {
  bool finger = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        extensions: [
          LookTokens.fromScheme(
            ColorScheme.fromSeed(seedColor: Colors.teal),
          ).copyWith(
            density: finger ? VisualDensity.standard : VisualDensity.compact,
          ),
        ],
      ),
      home: Scaffold(body: child),
    ),
  );
  await tester.pumpAndSettle();
}

double sizeOfText(WidgetTester tester, String text) => tester
    .renderObject<RenderParagraph>(
      find.descendant(of: find.text(text), matching: find.byType(RichText)),
    )
    .text
    .style!
    .fontSize!;

void main() {
  Widget pane() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 240,
        child: SidePane(
          title: 'Plans',
          body: Column(
            children: [
              SideRow(title: 'Survey', subtitle: 'Running', onTap: () {}),
            ],
          ),
        ),
      ),
      Expanded(
        child: TabStrip(
          label: 'Views',
          tabs: const [ShellTab(id: 'a', label: 'Log')],
          selected: 'a',
          onSelect: (_) {},
        ),
      ),
    ],
  );

  testWidgets(
    'for a pointer the title of a side pane is a line as high as a tab strip',
    (tester) async {
      await pumpDense(tester, pane());
      expect(
        tester.getTopLeft(find.byType(Divider)).dy,
        tester.getSize(find.byType(TabStrip)).height,
      );
      expect(sizeOfText(tester, 'Plans'), 14);
      expect(sizeOfText(tester, 'Survey'), 14);

      await pumpDense(tester, pane(), finger: true);
      expect(sizeOfText(tester, 'Plans'), 22);
      expect(sizeOfText(tester, 'Survey'), 16);
      expect(
        tester.getSize(find.byType(SideRow)).height,
        greaterThanOrEqualTo(48),
      );
    },
  );

  Widget table({double cardsBelow = 0}) => ItemTable<String>(
    rows: const ['Atlas', 'Borealis'],
    rowId: (row) => row,
    cardsBelow: cardsBelow,
    columns: [
      ItemColumn(id: 'name', label: 'Name', cell: (_, row) => Text(row)),
    ],
    selected: const {'Atlas'},
    onSelected: (_) {},
  );

  testWidgets(
    'a row of a table is 32 high for a pointer and 48 with a checkbox for a finger',
    (tester) async {
      double pitch() =>
          tester.getCenter(find.text('Borealis')).dy -
          tester.getCenter(find.text('Atlas')).dy;
      await pumpDense(tester, table());
      expect(pitch(), 32);
      await pumpDense(tester, table(), finger: true);
      expect(pitch(), greaterThanOrEqualTo(48));
    },
  );

  testWidgets(
    'the ground of a selected row reaches the edges the header reaches',
    (tester) async {
      await pumpDense(tester, table());
      final ground = find.ancestor(
        of: find.text('Atlas'),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Material &&
              widget.color ==
                  ShellLook.of(tester.element(find.text('Atlas'))).selected,
        ),
      );
      expect(tester.getRect(ground).left, 0);
      expect(tester.getRect(ground).right, 800);
      expect(
        tester.getTopLeft(find.text('Atlas')).dx,
        tester.getTopLeft(find.text('Name')).dx,
      );
    },
  );

  testWidgets('the checkbox of a card is at the height of its title', (
    tester,
  ) async {
    for (final finger in [false, true]) {
      await pumpDense(tester, table(cardsBelow: 1000), finger: finger);
      expect(
        tester.getCenter(find.byType(Checkbox).at(1)).dy,
        closeTo(tester.getCenter(find.text('Atlas')).dy, 1.5),
        reason: 'finger: $finger',
      );
    }
  });

  testWidgets(
    'for a pointer the detail of a command is beside its label, and both are cut',
    (tester) async {
      final items = [
        CommandItem(label: 'Open', detail: 'A file', run: () {}),
        CommandItem(label: 'Label ' * 30, detail: 'Detail ' * 30, run: () {}),
      ];
      Widget palette() => Center(
        child: SizedBox(width: 320, child: CommandPalette(items: items)),
      );
      await pumpDense(tester, palette());
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.text('A file')).dx,
        greaterThan(tester.getTopRight(find.text('Open')).dx),
      );
      await pumpDense(tester, palette(), finger: true);
      expect(
        tester.getTopLeft(find.text('A file')).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.text('Open')).dy),
      );
    },
  );

  testWidgets(
    'the words of the palette\'s field are at the height of its icon',
    (tester) async {
      for (final finger in [false, true]) {
        await pumpDense(
          tester,
          Center(
            child: SizedBox(width: 320, child: CommandPalette(items: const [])),
          ),
          finger: finger,
        );
        expect(
          tester.getCenter(find.text(const ShellWords().paletteHint)).dy,
          closeTo(tester.getCenter(find.byIcon(Icons.search)).dy, 1),
          reason: 'finger: $finger',
        );
      }
    },
  );

  testWidgets('a tool that is on has a ground', (tester) async {
    Color? ground(bool selected) => tester
        .widget<Material>(
          find
              .ancestor(
                of: find.byIcon(selected ? Icons.check : Icons.close),
                matching: find.byType(Material),
              )
              .first,
        )
        .color;
    await pumpDense(
      tester,
      Row(
        children: [
          for (final on in [true, false])
            ToolButton(
              icon: on ? Icons.check : Icons.close,
              tooltip: on ? 'On' : 'Off',
              selected: on,
              onPressed: () {},
            ),
        ],
      ),
    );
    final look = ShellLook.of(tester.element(find.byType(Row).first));
    expect(ground(true), look.selected);
    expect(ground(false), isNot(look.selected));
  });

  testWidgets(
    'a shortcut of the person\'s own is written as the others, in a row as high',
    (tester) async {
      const specs = [
        ShortcutSpec(id: 'find', what: 'Find', keys: 'Mod+K'),
        ShortcutSpec(id: 'save', what: 'Save', keys: 'Mod+S'),
        ShortcutSpec(id: 'fold', what: 'Fold', keys: 'Mod+B'),
      ];
      const overrides = {'save': 'Mod+Shift+S'};
      expect(
        ShortcutTable(specs, overrides: overrides).keys('save'),
        'Ctrl+Shift+S',
      );
      await pumpDense(
        tester,
        ListView(
          children: [
            ShortcutSettings(
              table: ShortcutTable(specs, overrides: overrides),
              onChanged: (_) {},
            ),
          ],
        ),
      );
      double at(String what) => tester.getCenter(find.text(what)).dy;
      expect(at('Fold') - at('Save'), closeTo(at('Save') - at('Find'), .01));
    },
  );

  testWidgets(
    'the outline of a choice is one colour, also around an option that is off',
    (tester) async {
      await pumpDense(
        tester,
        Center(
          child: SegmentedChoice<int>(
            label: 'Range',
            options: const [
              SegmentOption(value: 1, label: 'Day'),
              SegmentOption(value: 2, label: 'Year', enabled: false),
            ],
            selected: 1,
            onChanged: (_) {},
          ),
        ),
      );
      final style = tester
          .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
          .style!;
      expect(
        style.side!.resolve({WidgetState.disabled}),
        style.side!.resolve({}),
      );
    },
  );

  testWidgets('no divider is above the first group of a narrow rail', (
    tester,
  ) async {
    AppSection section(String id, String group) => AppSection(
      id: id,
      label: id,
      icon: Icons.circle,
      group: SectionGroup(id: group, label: group),
      main: (_) => const SizedBox(),
    );
    await pumpDense(
      tester,
      SectionRail(
        sections: [section('a', 'one'), section('b', 'two')],
        selected: 'a',
        onSelect: (_) {},
      ),
    );
    expect(find.byType(Divider), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(Divider)).dy,
      greaterThan(tester.getCenter(find.byIcon(Icons.circle).first).dy),
    );
  });

  AppSection plain(String id) => AppSection(
    id: id,
    label: id,
    icon: Icons.circle,
    main: (_) => const SizedBox(),
  );

  testWidgets(
    'a rail entry is 35 high for a pointer and 44 for a finger, or as the app says',
    (tester) async {
      Widget rail({required bool labelled}) => Align(
        alignment: Alignment.topLeft,
        child: SectionRail(
          sections: [plain('a'), plain('b')],
          selected: 'a',
          onSelect: (_) {},
          labelled: labelled,
        ),
      );
      double high() =>
          tester.getSize(find.byKey(SectionRail.entryKey('a'))).height;
      for (final labelled in [true, false]) {
        await pumpDense(tester, rail(labelled: labelled));
        expect(high(), 35, reason: 'labelled: $labelled');
        await pumpDense(tester, rail(labelled: labelled), finger: true);
        expect(high(), 44, reason: 'labelled: $labelled');
        await pumpDense(
          tester,
          Builder(
            builder: (context) => Theme(
              data: Theme.of(context).copyWith(
                extensions: [
                  LookTokens.of(context),
                  ShellLook.of(context).copyWith(rowHeight: 52),
                ],
              ),
              child: rail(labelled: labelled),
            ),
          ),
        );
        expect(high(), 52, reason: 'labelled: $labelled');
      }
    },
  );

  testWidgets(
    'a compact choice is lower than the other for a pointer, in both its forms',
    (tester) async {
      Widget choice({required bool compact, required double width}) => Center(
        child: SizedBox(
          width: width,
          child: SegmentedChoice<int>(
            label: 'Range',
            compact: compact,
            options: const [
              SegmentOption(value: 1, label: 'Day'),
              SegmentOption(value: 2, label: 'Week'),
            ],
            selected: 1,
            onChanged: (_) {},
          ),
        ),
      );
      Future<double> high({
        required bool compact,
        required double width,
        bool finger = false,
      }) async {
        await pumpDense(
          tester,
          choice(compact: compact, width: width),
          finger: finger,
        );
        // The outline as it is drawn, without what a finger may miss it by.
        final button = find.byWidgetPredicate(
          (widget) =>
              widget is SegmentedButton<int> || widget is OutlinedButton,
        );
        return tester
            .getSize(
              find
                  .descendant(of: button, matching: find.byType(Material))
                  .first,
            )
            .height;
      }

      for (final width in [400.0, 80.0]) {
        expect(await high(compact: true, width: width), 28, reason: '$width');
        expect(
          await high(compact: false, width: width),
          greaterThanOrEqualTo(32),
          reason: '$width',
        );
        expect(
          await high(compact: true, width: width, finger: true),
          32,
          reason: '$width, as it was for a finger',
        );
      }
    },
  );

  testWidgets('the title of a dialog is a step smaller for a pointer', (
    tester,
  ) async {
    const dialog = ShellDialog(title: 'Rename', body: Text('What it says'));
    await pumpDense(tester, dialog);
    expect(sizeOfText(tester, 'Rename'), 16);
    await pumpDense(tester, dialog, finger: true);
    expect(sizeOfText(tester, 'Rename'), 22);
  });

  testWidgets(
    'a count leaves its icon to be seen in the narrow rail, with large letters too',
    (tester) async {
      final count = ValueNotifier(12);
      addTearDown(count.dispose);
      for (final finger in [false, true]) {
        final hidden = <double>[];
        for (final scale in [1.0, 2.0]) {
          await pumpDense(
            tester,
            MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Align(
                alignment: Alignment.topLeft,
                child: SectionRail(
                  sections: [
                    AppSection(
                      id: 'a',
                      label: 'a',
                      icon: Icons.circle,
                      badge: count,
                      main: (_) => const SizedBox(),
                    ),
                    plain('b'),
                  ],
                  selected: 'a',
                  onSelect: (_) {},
                  labelled: false,
                ),
              ),
            ),
            finger: finger,
          );
          hidden.add(
            tester.getRect(find.byType(CountPill)).bottom -
                tester.getRect(find.byIcon(Icons.circle).first).top,
          );
        }
        expect(hidden.first, lessThan(12), reason: 'finger: $finger');
        expect(
          hidden.last,
          closeTo(hidden.first, 1),
          reason: 'finger: $finger',
        );
      }
    },
  );
}
