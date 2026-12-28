// An ItemTable scrolled far at once: it builds about what it lands on, whatever the count of rows, and what the person sees does not move
// when a height that was guessed is measured, when rows come or go above it, or while the scroll bar is pulled.
import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

Future<void> _changeSteering(WidgetTester tester, Steering steering) =>
    tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => ShellReachScope(
          reach: ShellReach(steering: steering),
          child: child!,
        ),
        home: const _Page(count: 100),
      ),
    );

/// Rows of many heights: every third is unfolded, and some have a cell of several lines.
class _Page extends StatefulWidget {
  const _Page({required this.count, this.selects = false});

  final int count;
  final bool selects;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  late List<int> rows = [for (var i = 0; i < widget.count; i++) i];
  Set<String> selected = {};
  final open = <int>{};
  int built = 0;

  void change(VoidCallback set) => setState(set);

  @override
  Widget build(BuildContext context) => Material(
    child: ItemTable<int>(
      rows: rows,
      rowId: (row) => '$row',
      onOpen: widget.selects ? null : (_) {},
      selected: widget.selects ? selected : null,
      onSelected: widget.selects
          ? (now) => setState(() => selected = now)
          : null,
      below: (_, row) => row % 3 == 0 || open.contains(row)
          ? SizedBox(
              height: 30.0 + row % 7 * 11,
              width: 60,
              child: open.contains(row) ? const Text('unfolded') : null,
            )
          : null,
      columns: [
        ItemColumn(
          id: 'name',
          label: 'Name',
          cell: (_, row) {
            built++;
            return Text('Run $row');
          },
        ),
        ItemColumn(
          id: 'note',
          label: 'Note',
          cell: (_, row) => SizedBox(height: 20.0 + row % 5 * 9, width: 40),
        ),
      ],
    ),
  );
}

final _list = find.byType(CustomScrollView);

_PageState _page(WidgetTester tester) => tester.state(find.byType(_Page));

ScrollPosition _position(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(of: _list, matching: find.byType(Scrollable)),
    )
    .position;

/// Each row that is drawn whole in the list, and where its name is in it.
Map<int, double> _seen(WidgetTester tester) {
  final list = tester.getRect(_list);
  return {
    for (final element in find.textContaining('Run ').evaluate())
      if (tester.getRect(find.byWidget(element.widget)) case final at
          when at.top >= list.top && at.bottom <= list.bottom)
        int.parse((element.widget as Text).data!.substring(4)):
            at.top - list.top,
  };
}

/// Those [now] that were seen [before] have moved by [by], and there is at least one.
void _moved(Map<int, double> before, Map<int, double> now, double by) {
  final both = before.keys.where(now.containsKey);
  expect(both, isNotEmpty, reason: '$before, then $now');
  for (final row in both) {
    expect(now[row]! - before[row]!, closeTo(by, .5), reason: 'row $row');
  }
}

/// The rows seen follow each other in the order the page has.
void _inOrder(WidgetTester tester) {
  final rows = _page(tester).rows;
  final seen = _seen(tester);
  final places = [for (final row in seen.keys) rows.indexOf(row)]..sort();
  expect(places, isNotEmpty);
  expect(places.last - places.first, places.length - 1);
  for (var i = 1; i < places.length; i++) {
    expect(seen[rows[places[i]]], greaterThan(seen[rows[places[i - 1]]]!));
  }
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'turning from pointer to arrows keeps the lazy table and its rows',
    (tester) async {
      await _changeSteering(tester, Steering.pointer);
      await tester.pumpAndSettle();
      _position(tester).jumpTo(1600);
      await tester.pumpAndSettle();
      final seen = _seen(tester);
      expect(seen, isNotEmpty);
      final row = tester.element(find.text('Run ${seen.keys.first}'));
      await _changeSteering(tester, Steering.arrows);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.element(find.text('Run ${seen.keys.first}')), same(row));
      expect(_seen(tester).keys, contains(seen.keys.first));
    },
  );

  for (final (what, width, scale, direction) in [
    ('in columns', 900.0, 1.0, TextDirection.ltr),
    // Hundreds of frames each, which take minutes in a browser.
    if (!kIsWeb) ...[
      ('as cards', 400.0, 1.0, TextDirection.ltr),
      ('right to left, with text at 200%', 900.0, 2.0, TextDirection.rtl),
      ('as cards with text at 200%', 400.0, 2.0, TextDirection.rtl),
    ],
  ]) {
    group(what, () {
      Future<void> pump(
        WidgetTester tester,
        int count, {
        bool selects = false,
      }) async {
        setSize(tester, width, 700);
        await tester.pumpWidget(
          host(
            _Page(count: count, selects: selects),
            textScale: scale,
            direction: direction,
          ),
        );
        await tester.pumpAndSettle();
      }

      for (final count in [10000, 100000]) {
        testWidgets('a jump among $count rows builds what it lands on', (
          tester,
        ) async {
          await pump(tester, count);
          final position = _position(tester);
          final page = _page(tester);
          Future<void> jump(double to) async {
            page.built = 0;
            position.jumpTo(to);
            await tester.pumpAndSettle();
            expect(page.built, inInclusiveRange(1, 120), reason: 'to $to');
            expect(tester.takeException(), isNull);
            _inOrder(tester);
          }

          await jump(position.maxScrollExtent / 2);
          expect(
            _seen(tester).keys.first,
            inInclusiveRange(count * .45, count * .55),
          );
          await jump(position.maxScrollExtent);
          expect(_seen(tester), contains(count - 1));
          expect(position.pixels, closeTo(position.maxScrollExtent, .01));
          await jump(position.maxScrollExtent / 4);
          await jump(0);
          expect(_seen(tester).keys.first, 0);
          expect(_seen(tester)[0], lessThan(60));
        });
      }

      testWidgets('what is seen moves as the person scrolls and no more', (
        tester,
      ) async {
        await pump(tester, 10000);
        final position = _position(tester);
        for (final start in [.5, .9, .02]) {
          position.jumpTo(position.maxScrollExtent * start);
          await tester.pumpAndSettle();
          // Up first: those rows were never measured.
          for (final by in [
            for (var i = 0; i < 40; i++) -90.0,
            for (var i = 0; i < 80; i++) 70.0,
          ]) {
            final before = _seen(tester);
            position.jumpTo(position.pixels + by);
            await tester.pump();
            _moved(before, _seen(tester), -by);
          }
        }
      });

      testWidgets('it goes all the way up from where it landed', (
        tester,
      ) async {
        await pump(tester, 400);
        final position = _position(tester);
        position.jumpTo(position.maxScrollExtent / 2);
        await tester.pumpAndSettle();
        var steps = 0;
        while (position.pixels > 0 && steps++ < 400) {
          final before = _seen(tester);
          final by = position.pixels < 90 ? position.pixels : 90.0;
          position.jumpTo(position.pixels - by);
          await tester.pump();
          _moved(before, _seen(tester), by);
        }
        expect(_seen(tester).keys.first, 0);
      });

      testWidgets(
        'rows that come and go above leave what is seen where it is',
        (tester) async {
          await pump(tester, 10000);
          final position = _position(tester);
          final page = _page(tester);
          position.jumpTo(position.maxScrollExtent / 2);
          await tester.pumpAndSettle();
          final before = _seen(tester);
          page.change(
            () => page.rows = [for (var i = -40; i < 0; i++) i, ...page.rows],
          );
          await tester.pumpAndSettle();
          _moved(before, _seen(tester), 0);
          page.change(() => page.rows = page.rows.sublist(300));
          await tester.pumpAndSettle();
          _moved(before, _seen(tester), 0);
          _inOrder(tester);

          // One in view goes: those under it come up, the others stay.
          final gone = _seen(tester).keys.elementAt(2);
          final (above, below) = (
            _seen(tester)[gone - 1]!,
            _seen(tester)[gone]!,
          );
          page.change(() => page.rows = [...page.rows]..remove(gone));
          await tester.pumpAndSettle();
          expect(_seen(tester)[gone - 1], closeTo(above, .5));
          expect(_seen(tester)[gone + 1], lessThan(below + 40));

          // At the top a new first row is seen.
          position.jumpTo(0);
          await tester.pumpAndSettle();
          page.change(() => page.rows = [-99, ...page.rows]);
          await tester.pumpAndSettle();
          expect(_seen(tester).keys.first, -99);
        },
      );

      testWidgets('another order while far down is drawn from there', (
        tester,
      ) async {
        await pump(tester, 10000, selects: true);
        final position = _position(tester);
        final page = _page(tester);
        position.jumpTo(position.maxScrollExtent * .3);
        await tester.pumpAndSettle();
        final row = _seen(tester).keys.elementAt(1);
        await tester.tap(find.text('Run $row'));
        await tester.pumpAndSettle();
        expect(page.selected, {'$row'});
        page.built = 0;
        page.change(() => page.rows = [...page.rows.reversed]);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(page.built, lessThan(120));
        _inOrder(tester);
        expect(
          page.rows.indexOf(_seen(tester).keys.first),
          inInclusiveRange(2500, 3500),
          reason: 'the place in the table, not the row',
        );
        // One that leaves a few neighbours together is another order too.
        page.change(
          () => page.rows = [
            for (var part = 0; part < 7; part++)
              ...page.rows.where((row) => row % 8 % 7 == part),
          ],
        );
        await tester.pumpAndSettle();
        _inOrder(tester);
        expect(
          page.rows.indexOf(_seen(tester).keys.first),
          inInclusiveRange(2500, 3500),
        );
        page.change(() => page.rows = [for (var i = 9999; i >= 0; i--) i]);
        await tester.pumpAndSettle();
        // The keyboard is at its row still, which is far off now.
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(_seen(tester), contains(row - 1));
        await _key(tester, LogicalKeyboardKey.arrowUp);
        await _key(tester, LogicalKeyboardKey.space);
        expect(page.selected, isEmpty);
        _inOrder(tester);
      });

      testWidgets('the keyboard goes far and back to its row', (tester) async {
        await pump(tester, 100000, selects: true);
        final page = _page(tester);
        await tester.tap(find.text('Run 1'));
        await tester.pumpAndSettle();
        page.built = 0;
        await _key(tester, LogicalKeyboardKey.end);
        expect(_seen(tester), contains(99999));
        expect(page.built, lessThan(200));
        for (var i = 0; i < 25; i++) {
          final at = _seen(tester);
          await _key(tester, LogicalKeyboardKey.arrowUp);
          expect(_seen(tester), contains(99998 - i));
          _moved(at, _seen(tester), _movedBy(at, _seen(tester)));
        }
        _position(tester).jumpTo(0);
        await tester.pumpAndSettle();
        expect(_seen(tester).keys.first, 0);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(_seen(tester), contains(99975));
        await _key(tester, LogicalKeyboardKey.home);
        expect(_seen(tester).keys.first, 0);
        expect(page.selected, {'1'});
      });

      testWidgets('what unfolds in view pushes down what is under it', (
        tester,
      ) async {
        await pump(tester, 10000);
        final position = _position(tester);
        position.jumpTo(position.maxScrollExtent / 2);
        await tester.pumpAndSettle();
        final before = _seen(tester);
        final row = before.keys.where((each) => each % 3 != 0).elementAt(1);
        final page = _page(tester);
        page.change(() => page.open.add(row));
        await tester.pumpAndSettle();
        final now = _seen(tester);
        for (final each in before.keys.where((each) => each <= row)) {
          expect(now[each], closeTo(before[each]!, .5));
        }
        expect(find.text('unfolded'), findsOneWidget);
        expect(now[row + 1] ?? 9999, greaterThan(before[row + 1]! + 29));
      });

      testWidgets('the scroll bar follows the hand', (tester) async {
        await pump(tester, 10000);
        final position = _position(tester);
        final page = _page(tester);
        final list = tester.getRect(_list);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        final x = direction == TextDirection.ltr
            ? list.right - 5
            : list.left + 5;
        await mouse.addPointer(location: Offset(x, list.top + 6));
        addTearDown(mouse.removePointer);
        // The bar is there once the list was scrolled.
        position.jumpTo(1);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await mouse.down(Offset(x, list.top + 6));
        await tester.pump();
        // The room the thumb goes through, of which the hand is at `down`.
        final room = list.height - 48; // The least length of a thumb.
        for (final step in [3.0, -3.0]) {
          for (
            var down = step > 0 ? 0.0 : 480.0;
            down >= 0 && down <= 480;
            down += step
          ) {
            page.built = 0;
            await mouse.moveTo(Offset(x, list.top + 6 + down));
            await tester.pump();
            expect(page.built, lessThan(120));
            expect(
              position.pixels / position.maxScrollExtent * room,
              closeTo(down, 6),
            );
          }
        }
        await mouse.moveTo(Offset(x, list.bottom + 80));
        await tester.pump();
        await mouse.up();
        await tester.pumpAndSettle();
        expect(_seen(tester), contains(9999));
        expect(tester.takeException(), isNull);
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

      testWidgets(
        'a table made again where it was scrolled to builds what is there',
        (tester) async {
          setSize(tester, width, 700);
          final bucket = PageStorageBucket();
          Widget page({required bool shown}) => host(
            PageStorage(
              bucket: bucket,
              child: shown
                  ? const KeyedSubtree(
                      key: PageStorageKey('table'),
                      child: _Page(count: 10000),
                    )
                  : const SizedBox(),
            ),
            textScale: scale,
            direction: direction,
          );
          await tester.pumpWidget(page(shown: true));
          _position(tester).jumpTo(_position(tester).maxScrollExtent / 2);
          await tester.pumpAndSettle();
          await tester.pumpWidget(page(shown: false));
          await tester.pumpWidget(page(shown: true));
          await tester.pumpAndSettle();
          expect(_page(tester).built, lessThan(200));
          expect(_seen(tester).keys.first, greaterThan(2000));
          _inOrder(tester);
        },
      );

      testWidgets('a fling up over rows that were never seen comes to rest', (
        tester,
      ) async {
        await pump(tester, 10000);
        final position = _position(tester);
        position.jumpTo(position.maxScrollExtent / 2);
        await tester.pumpAndSettle();
        final first = _seen(tester).keys.first;
        await tester.fling(_list, const Offset(0, 300), 5000);
        await tester.pumpAndSettle();
        expect(
          _seen(tester).keys.first,
          inInclusiveRange(first - 200, first - 10),
        );
        _inOrder(tester);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the row at the top stays there as the window is resized', (
        tester,
      ) async {
        await pump(tester, 10000);
        final position = _position(tester);
        position.jumpTo(position.maxScrollExtent / 2);
        await tester.pumpAndSettle();
        final first = _seen(tester).keys.first;
        for (final other in [width - 60, 1300.0, 500.0, width]) {
          setSize(tester, other, 700);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          _inOrder(tester);
          expect(
            _seen(tester).keys.first,
            inInclusiveRange(first - 2, first + 2),
          );
        }
      });
    });
  }

  testWidgets('rows of no height, and none at all, end every layout', (
    tester,
  ) async {
    setSize(tester, 900, 700);
    var rows = [for (var i = 0; i < 400; i++) i];
    var height = 0.0;
    late StateSetter set;
    await tester.pumpWidget(
      host(
        Material(
          child: StatefulBuilder(
            builder: (context, setState) {
              set = setState;
              return ItemTable<int>(
                rows: rows,
                rowId: (row) => '$row',
                onOpen: (_) {},
                minRowHeight: 0,
                padding: EdgeInsets.zero,
                columns: [
                  ItemColumn(
                    id: 'name',
                    label: 'Name',
                    cell: (_, row) => height == 0
                        ? null
                        : SizedBox(height: row.isEven ? height : 0, width: 9),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    Future<void> goAbout() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      for (final key in [
        LogicalKeyboardKey.end,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.home,
        LogicalKeyboardKey.end,
      ]) {
        await _key(tester, key);
      }
      final position = _position(tester);
      for (final to in [0.0, .5, 1.0, .25]) {
        position.jumpTo(position.maxScrollExtent * to);
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    }

    await goAbout();
    set(() => height = 40);
    await tester.pumpAndSettle();
    await goAbout();
    final all = rows;
    set(() => rows = const []);
    await tester.pumpAndSettle();
    set(() => rows = all);
    await tester.pumpAndSettle();
    set(() => height = 0);
    await tester.pumpAndSettle();
    await goAbout();
    set(() => rows = const [7]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

/// How far the first row seen both times moved.
double _movedBy(Map<int, double> before, Map<int, double> now) {
  final row = before.keys.firstWhere(now.containsKey);
  return now[row]! - before[row]!;
}
