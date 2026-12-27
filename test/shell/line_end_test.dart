// What stands at the end of a first line where it fits there, and under the rest where it does not: a notice's action and the
// actions of a table's card.
import 'package:caney/look.dart';
import 'package:caney/shell.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget app(
  Widget child, {
  double width = 480,
  double scale = 1,
  bool rtl = false,
  bool finger = false,
}) => MaterialApp(
  theme: ThemeData(
    visualDensity: finger ? VisualDensity.standard : VisualDensity.compact,
    extensions: [
      LookTokens.fromScheme(ColorScheme.fromSeed(seedColor: Colors.teal))
          .copyWith(
            density: finger ? VisualDensity.standard : VisualDensity.compact,
          ),
    ],
  ),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: Directionality(
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  ),
);

/// The words a screen reader says, in its order.
List<String> read(WidgetTester tester, Finder inside) => [
  for (final node in tester.semantics.simulatedAccessibilityTraversal())
    if (node.label.isNotEmpty || node.tooltip.isNotEmpty)
      node.label.isEmpty ? node.tooltip : node.label,
];

bool sameLine(WidgetTester tester, Finder a, Finder b) {
  final one = tester.getRect(a), other = tester.getRect(b);
  return one.top < other.center.dy && other.center.dy < one.bottom;
}

void main() {
  group('a notice', () {
    late ShellNotices notices;
    var pressed = 0;
    setUp(() {
      pressed = 0;
      notices = ShellNotices();
    });
    tearDown(() => notices.dispose());

    Future<void> show(
      WidgetTester tester,
      String text, {
      String action = 'Undo',
      double width = 480,
      double scale = 1,
      bool rtl = false,
      bool finger = false,
      bool more = false,
    }) async {
      notices.show(
        text,
        kind: NoticeKind.error,
        action: NoticeAction(label: action, onPressed: () => pressed++),
      );
      if (more) notices.show('Another');
      await tester.pumpWidget(
        app(
          NoticeView(notices: notices),
          width: width,
          scale: scale,
          rtl: rtl,
          finger: finger,
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final finger in [false, true]) {
      for (final rtl in [false, true]) {
        testWidgets(
          'has its action on the line of a short text (finger: $finger, rtl: $rtl)',
          (tester) async {
            await show(tester, 'Deleted', finger: finger, rtl: rtl);
            final text = find.text('Deleted'), undo = find.text('Undo');
            expect(sameLine(tester, text, undo), isTrue);
            expect(
              tester.getCenter(text).dy,
              closeTo(tester.getCenter(undo).dy, 1),
            );
            final close = find.byIcon(Icons.close);
            final order = [
              tester.getCenter(text).dx,
              tester.getCenter(undo).dx,
              tester.getCenter(close).dx,
            ];
            expect(order[0] < order[1], !rtl);
            expect(order[1] < order[2], !rtl);
            await tester.tap(undo);
            expect(pressed, 1);
          },
        );
      }
    }

    testWidgets('has it under a text that needs the whole line, uncut', (
      tester,
    ) async {
      const long =
          'The run could not be saved, since the disk it is on has no room left for it';
      await show(tester, long);
      final undo = find.text('Undo');
      expect(sameLine(tester, find.text(long), undo), isFalse);
      // A text that can be selected has a pointer's region above its paragraph.
      final paragraph = find.descendant(
        of: find.text(long),
        matching: find.byType(RichText),
      );
      expect(
        tester.renderObject<RenderParagraph>(paragraph).didExceedMaxLines,
        isFalse,
      );
      await tester.tap(undo);
      expect(pressed, 1);
    });

    testWidgets(
      'has it under the text in a narrow window and with large letters',
      (tester) async {
        const text = 'Run not saved';
        await show(tester, text);
        expect(sameLine(tester, find.text(text), find.text('Undo')), isTrue);
        await show(tester, text, width: 230);
        expect(sameLine(tester, find.text(text), find.text('Undo')), isFalse);
        await show(tester, text, width: 420, scale: 2);
        expect(sameLine(tester, find.text(text), find.text('Undo')), isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'is read and tabbed through in one order, wherever the action is',
      (tester) async {
        final semantics = tester.ensureSemantics();
        for (final width in [480.0, 230.0]) {
          await show(tester, 'Run not saved', width: width, more: true);
          expect(
            sameLine(tester, find.text('Run not saved'), find.text('Undo')),
            width == 480,
          );
          expect(read(tester, find.byType(NoticeView)), [
            'Error: Run not saved',
            '1 more',
            'Undo',
            'Dismiss',
          ], reason: '$width');
          final tabbed = <double>[];
          for (var i = 0; i < 2; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
            tabbed.add(FocusManager.instance.primaryFocus!.rect.center.dx);
          }
          expect(
            tabbed[0],
            closeTo(tester.getCenter(find.text('Undo')).dx, 2),
            reason: '$width',
          );
          expect(
            tabbed[1],
            closeTo(tester.getCenter(find.byIcon(Icons.close)).dx, 2),
            reason: '$width',
          );
          FocusManager.instance.primaryFocus!.unfocus();
          notices
            ..dismiss()
            ..dismiss();
          await tester.pumpWidget(const SizedBox());
        }
        semantics.dispose();
      },
    );
  });

  group("a card's actions", () {
    Widget table({required String name, bool selects = true}) =>
        ItemTable<String>(
          rows: [name, 'Borealis'],
          rowId: (row) => row,
          cardsBelow: 2000,
          columns: [
            ItemColumn(id: 'name', label: 'Name', cell: (_, row) => Text(row)),
            ItemColumn(
              id: 'size',
              label: 'Size',
              cell: (_, _) => const Text('3 GB'),
            ),
            ItemColumn(
              id: 'do',
              label: 'Actions',
              actions: true,
              cell: (_, row) => ToolButton(
                icon: Icons.delete_outline,
                tooltip: 'Delete $row',
                onPressed: () {},
              ),
            ),
          ],
          selected: selects ? const {} : null,
          onSelected: selects ? (_) {} : null,
        );
    Finder delete(String name) => find.byTooltip('Delete $name');

    for (final finger in [false, true]) {
      for (final rtl in [false, true]) {
        for (final selects in [false, true]) {
          testWidgets(
            'are at the end of its first line (finger: $finger, rtl: $rtl, selects: $selects)',
            (tester) async {
              await tester.pumpWidget(
                app(
                  SizedBox(
                    height: 500,
                    child: table(name: 'Atlas', selects: selects),
                  ),
                  finger: finger,
                  rtl: rtl,
                ),
              );
              final title = tester.getRect(find.text('Atlas'));
              final button = tester.getRect(delete('Atlas'));
              expect(button.center.dy, closeTo(title.center.dy, 1));
              expect(button.center.dx > title.center.dx, !rtl);
              final field = tester.getRect(find.text('3 GB').first);
              expect(field.top, greaterThanOrEqualTo(button.bottom - .5));
              if (selects) {
                final box = tester.getRect(find.byType(Checkbox).at(1));
                expect(box.center.dy, closeTo(title.center.dy, 1));
              }
            },
          );
        }
      }
    }

    testWidgets(
      'are beside the checkbox and the title with large letters too',
      (tester) async {
        for (final finger in [false, true]) {
          await tester.pumpWidget(
            app(
              SizedBox(height: 500, child: table(name: 'Atlas')),
              scale: 2,
              finger: finger,
            ),
          );
          await tester.pumpAndSettle();
          final title = tester.getCenter(find.text('Atlas')).dy;
          expect(tester.getCenter(delete('Atlas')).dy, closeTo(title, 1));
          expect(
            tester.getCenter(find.byType(Checkbox).at(1)).dy,
            closeTo(title, 1),
          );
        }
      },
    );

    testWidgets(
      'have a line of their own under a title that needs the whole one',
      (tester) async {
        final long = 'A name with many words ' * 4;
        await tester.pumpWidget(
          app(
            SizedBox(height: 700, child: table(name: long)),
            width: 360,
            scale: 2,
          ),
        );
        expect(tester.takeException(), isNull);
        expect(
          tester.getRect(delete(long)).top,
          greaterThanOrEqualTo(tester.getRect(find.text('3 GB').first).bottom),
        );
      },
    );
  });
}
