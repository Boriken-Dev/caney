// SegmentedChoice: segments where all of them fit whole, a menu of the same where they do not; by pointer, keyboard and screen reader.
import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:caney/sign_in.dart' show contrastRatio;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';
import 'keys_in_use.dart';

const _options = [
  SegmentOption(value: 1, label: 'Table', icon: Icons.table_rows),
  SegmentOption(value: 2, label: 'Board of missions'),
  SegmentOption(value: 3, label: 'Tree', enabled: false, tooltip: 'No tree'),
];

class _Page extends StatefulWidget {
  const _Page({super.key, this.width, this.start = 1, this.compact = false});

  final double? width;
  final int? start;
  final bool compact;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  late int? chosen = widget.start;
  final told = <int>[];

  @override
  Widget build(BuildContext context) => Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: widget.width,
        child: Align(
          alignment: Alignment.topLeft,
          heightFactor: 1,
          child: SegmentedChoice<int>(
            label: 'Show',
            options: _options,
            selected: chosen,
            compact: widget.compact,
            onChanged: (value) => setState(() {
              told.add(value);
              chosen = value;
            }),
          ),
        ),
      ),
    ),
  );
}

_PageState _page(WidgetTester tester) => tester.state(find.byType(_Page));

Finder get _segments => find.byType(SegmentedButton<int>);
Finder get _button => find.byType(OutlinedButton);

void main() {
  setUp(keysInUse);

  testWidgets('a press chooses, the one chosen tells nothing again, and one '
      'that is off is not chosen', (tester) async {
    await tester.pumpWidget(host(const _Page()));
    expect(_segments, findsOneWidget);
    await tester.tap(find.text('Table'));
    await tester.tap(find.text('Tree'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(_page(tester).told, isEmpty);
    await tester.tap(find.text('Board of missions'));
    await tester.pumpAndSettle();
    expect(_page(tester).told, [2]);
  });

  for (final (scale, compact) in [(1.0, false), (1.0, true), (2.0, false)]) {
    testWidgets('no label is cut at any width, text at $scale, '
        'compact $compact', (tester) async {
      setSize(tester, 2400);
      await tester.pumpWidget(host(_Page(compact: compact), textScale: scale));
      final whole = {
        for (final each in _options)
          each.label: tester.getSize(find.text(each.label)).width,
      };
      var last = false, turns = 0;
      for (var width = 60.0; width < 2300; width += 20) {
        await tester.pumpWidget(
          host(
            _Page(width: width, compact: compact),
            textScale: scale,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'at $width');
        final segments = _segments.evaluate().isNotEmpty;
        if (segments != last) turns++;
        last = segments;
        if (!segments) continue;
        expect(tester.getSize(_segments).width, lessThanOrEqualTo(width));
        for (final each in _options) {
          expect(
            tester.getSize(find.text(each.label)).width,
            greaterThanOrEqualTo(whole[each.label]! - 0.1),
            reason: '${each.label} at $width',
          );
        }
      }
      expect((last, turns), (true, 1));
    });
  }

  testWidgets('where they do not fit, a menu says which is chosen and '
      'chooses, from the keyboard too', (tester) async {
    await tester.pumpWidget(host(const _Page(width: 200)));
    expect(_segments, findsNothing);
    expect(
      find.descendant(of: _button, matching: find.text('Table')),
      findsOneWidget,
    );
    await tester.tap(_button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tree'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(_page(tester).told, isEmpty);
    await tester.tap(find.text('Board of missions').last);
    await tester.pumpAndSettle();
    expect(_page(tester).told, [2]);
    expect(find.byType(RadioMenuButton<int>), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(RadioMenuButton<int>), findsNWidgets(3));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_page(tester).told, [2, 1]);
  });

  testWidgets('Tab and Space choose a segment', (tester) async {
    await tester.pumpWidget(host(const _Page()));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(_page(tester).told, [2]);
  });

  testWidgets('nothing chosen yet, or a value no option has', (tester) async {
    for (final start in [null, 9]) {
      for (final width in [null, 200.0]) {
        await tester.pumpWidget(
          host(_Page(key: UniqueKey(), start: start, width: width)),
        );
        expect(tester.takeException(), isNull);
        if (width != null) {
          expect(
            find.descendant(of: _button, matching: find.text('Show')),
            findsOneWidget,
          );
        }
      }
    }
  });

  testWidgets('a screen reader hears what is chosen among what', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(const _Page()));
    expect(find.bySemanticsLabel('Show'), findsOneWidget);
    for (final (name, chosen) in [
      ('Table', true),
      ('Board of missions', false),
    ]) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(name)),
        isSemantics(
          label: name,
          isInMutuallyExclusiveGroup: true,
          hasSelectedState: true,
          isSelected: chosen,
          hasTapAction: true,
        ),
      );
    }
    handle.dispose();
  });

  /// A choice with [selected] chosen, between a button above it and one below.
  Future<void> between(WidgetTester tester, Steering steering, int selected) =>
      tester.pumpWidget(
        ShellReachScope(
          reach: ShellReach(steering: steering),
          child: host(
            Material(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextButton(onPressed: () {}, child: const Text('Above')),
                  SegmentedChoice<int>(
                    label: 'Show',
                    options: _options,
                    selected: selected,
                    onChanged: (_) {},
                  ),
                  TextButton(onPressed: () {}, child: const Text('Below')),
                ],
              ),
            ),
          ),
        ),
      );

  /// The words on what has the focus.
  String at() {
    final words = <String>[];
    void visit(Element element) {
      if (element.widget case Text(:final data?)) words.add(data);
      element.visitChildren(visit);
    }

    (FocusManager.instance.primaryFocus!.context! as Element).visitChildren(
      visit,
    );
    return words.join(' ');
  }

  Future<void> send(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    bool shift = false,
  }) async {
    if (shift) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    }
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
  }

  for (final (name, steering, down, up, shift) in [
    (
      'Tab',
      Steering.pointer,
      LogicalKeyboardKey.tab,
      LogicalKeyboardKey.tab,
      true,
    ),
    (
      'an arrow',
      Steering.arrows,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowUp,
      false,
    ),
  ]) {
    testWidgets('is entered by $name at the chosen part, from above and from '
        'below', (tester) async {
      await between(tester, steering, 2);
      Focus.of(tester.element(find.text('Above'))).requestFocus();
      await tester.pump();
      await send(tester, down);
      expect(at(), 'Board of missions');
      Focus.of(tester.element(find.text('Below'))).requestFocus();
      await tester.pump();
      await send(tester, up, shift: shift);
      expect(at(), 'Board of missions');
      // Within it the keys go where they say.
      await send(
        tester,
        steering == Steering.arrows ? LogicalKeyboardKey.arrowLeft : up,
        shift: shift,
      );
      expect(at(), 'Table');
    });
  }

  testWidgets('is one piece for Tab beside a control as high as the page, '
      'whose row of reading is all of it', (tester) async {
    for (final chosen in [1, 2, 3]) {
      await tester.pumpWidget(
        host(
          Material(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextButton(
                          onPressed: () {},
                          child: const Text('Above'),
                        ),
                        SegmentedChoice<int>(
                          label: 'Show',
                          options: const [
                            SegmentOption(value: 1, label: 'One'),
                            SegmentOption(value: 2, label: 'Two'),
                            SegmentOption(value: 3, label: 'Three'),
                          ],
                          selected: chosen,
                          onChanged: (_) {},
                        ),
                        // It begins between the first part and the second.
                        Padding(
                          padding: const EdgeInsets.only(left: 60),
                          child: TextButton(
                            onPressed: () {},
                            child: const Text('Below'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                InkWell(
                  onTap: () {},
                  child: const SizedBox(
                    width: 100,
                    height: 500,
                    child: Text('Panel'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_segments, findsOneWidget);
      for (final shift in [false, true]) {
        Focus.of(tester.element(find.text('Above'))).requestFocus();
        await tester.pump();
        final met = <String>{};
        for (var i = 0; i < 10; i++) {
          await send(tester, LogicalKeyboardKey.tab, shift: shift);
          met.add(at());
        }
        expect(
          met,
          containsAll(['Above', 'Below', 'Panel']),
          reason: '$chosen chosen, ${shift ? 'backwards' : 'forwards'}',
        );
      }
    }
  });

  testWidgets('leaves the focus where an app puts it, and where the keys go '
      'if the chosen one is off', (tester) async {
    await between(tester, Steering.pointer, 2);
    Focus.of(tester.element(find.text('Table'))).requestFocus();
    await tester.pumpAndSettle();
    expect(at(), 'Table');

    await between(tester, Steering.pointer, 3);
    Focus.of(tester.element(find.text('Above'))).requestFocus();
    await tester.pump();
    await send(tester, LogicalKeyboardKey.tab);
    expect(at(), 'Table');
  });

  testWidgets('the icon and the words of the option with the focus read on '
      'its ground, chosen or not', (tester) async {
    for (final look in BasicLooks.all) {
      for (final side in Brightness.values) {
        for (final chosen in [1, 2]) {
          final why = '${look.id} ${side.name}, $chosen chosen';
          await tester.pumpWidget(
            MaterialApp(
              key: UniqueKey(),
              theme: look.theme(side),
              home: ShellReachScope(
                reach: const ShellReach.television(),
                child: _Page(start: chosen),
              ),
            ),
          );
          Focus.of(tester.element(find.text('Table'))).requestFocus();
          await tester.pumpAndSettle();
          final icon = tester.element(find.byIcon(Icons.table_rows));
          final focus = LookTokens.of(icon).focus;
          final ground = tester
              .widget<Material>(
                find
                    .ancestor(
                      of: find.text('Table'),
                      matching: find.byType(Material),
                    )
                    .first,
              )
              .color;
          expect(ground, focus, reason: why);
          for (final color in [
            IconTheme.of(icon).color!,
            DefaultTextStyle.of(tester.element(find.text('Table')))
                .style
                .color!,
          ]) {
            expect(
              contrastRatio(color, focus),
              greaterThanOrEqualTo(4.5),
              reason: why,
            );
          }
        }
      }
    }
  });

  testWidgets('a tooltip says why one is off', (tester) async {
    await tester.pumpWidget(host(const _Page()));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Tree')));
    addTearDown(mouse.removePointer);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('No tree'), findsOneWidget);
  });
}
