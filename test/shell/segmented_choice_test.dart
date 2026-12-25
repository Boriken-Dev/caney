// SegmentedChoice: segments where all of them fit whole, a menu of the same where they do not; by pointer, keyboard and screen reader.
import 'package:caney/shell.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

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

  testWidgets('a tooltip says why one is off', (tester) async {
    await tester.pumpWidget(host(const _Page()));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Tree')));
    addTearDown(mouse.removePointer);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('No tree'), findsOneWidget);
  });
}
