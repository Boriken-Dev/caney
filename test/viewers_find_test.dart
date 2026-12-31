// What is looked for and where it is: case and accents, the places in the text as written, a long list searched by pieces,
// its bound, and the bar: "2 of 7", the keys that step, match case, Escape and the focus it gives back.
library;

import 'package:caney/shell.dart';
import 'package:caney/viewers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Where [query] is in [text], as the words that are there.
List<String> found(String query, String text, {bool matchCase = false}) => [
  for (final (from, to) in FindQuery(query, matchCase: matchCase).matches(text))
    text.substring(from, to),
];

ListFind list(
  List<String> rows,
  List<(int, int)> revealed, {
  int most = 10000,
}) => ListFind(
  length: () => rows.length,
  text: (row) => rows[row],
  reveal: (row, nth) => revealed.add((row, nth)),
  most: most,
);

Future<void> key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pumpAndSettle();
}

Widget host(Widget child, {double width = 600, ShellWords? words}) =>
    MaterialApp(
      home: Scaffold(
        body: ShellWordsScope(
          words: words ?? const ShellWords(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    );

void main() {
  group('FindQuery', () {
    test('finds in any case and without the marks of letters', () {
      expect(found('camion', 'El Camión y el CAMION'), ['Camión', 'CAMION']);
      expect(found('CAMIÓN', 'camion'), ['camion']);
      // A mark written after its letter is part of what is marked.
      expect(found('cafe', 'cafe\u0301 noir'), ['cafe\u0301']);
      expect(found('aa', 'aaaaa'), ['aa', 'aa']);
      expect(found('', 'anything'), isEmpty);
    });

    test('with match case, finds only what is written so', () {
      expect(found('Cafe', 'cafe Cafe CAFE Café', matchCase: true), ['Cafe']);
    });

    test('gives the places in the text as written, past other letters', () {
      expect(found('x', 'ñ İ 😀 x'), ['x']);
      expect(found('😀', 'a😀b'), ['😀']);
    });
  });

  group('ListFind', () {
    test('counts, steps and says which row and which in it', () {
      final revealed = <(int, int)>[];
      final source = list(['one two', 'none', 'two two'], revealed);
      source.search(const FindQuery('two'));
      expect(source.count, 3);
      expect(source.current, isNull);
      source.show(0);
      source.show(2);
      expect(revealed, [(0, 0), (2, 1)]);
      expect(source.current, 2);
      expect(source.currentIn(2), 1);
      expect(source.currentIn(0), isNull);
      source.search(const FindQuery(''));
      expect(source.count, 0);
      expect(source.current, isNull);
      source.dispose();
    });

    test('a long list is searched by pieces, not in one go', () async {
      final rows = List.generate(20000, (i) => 'row number $i of the log');
      final source = list(rows, []);
      var told = 0;
      source.addListener(() => told++);
      source.search(const FindQuery('row'));
      expect(source.busy, isTrue);
      expect(source.count, greaterThan(0));
      expect(source.count, lessThan(20000));
      while (source.busy) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(told, greaterThan(1));
      expect(source.count, 10000);
      expect(source.more, isTrue);
      source.dispose();
    });

    test('stops at its bound and says that there are more', () {
      final source = list(['a a a a a', 'a'], [], most: 3);
      source.search(const FindQuery('a'));
      expect(source.count, 3);
      expect(source.more, isTrue);
      expect(source.busy, isFalse);
      source.dispose();
    });

    test('rows added are looked in, and the one shown stays', () {
      final rows = ['x', 'y'];
      final source = list(rows, []);
      source.search(const FindQuery('x'));
      source.show(0);
      rows.add('x x');
      source.changed(2);
      expect(source.count, 3);
      expect(source.current, 0);
      source.dispose();
    });
  });

  group('FindController', () {
    test('passes on to whoever it was given to, with what was asked', () {
      final controller = FindController();
      controller.search(const FindQuery('b'));
      final one = list(['b b'], []);
      controller.attach(one);
      expect(controller.count, 2);
      final two = list(['b'], []);
      controller.attach(two);
      expect(controller.count, 1);
      expect(one.count, 0);
      controller.detach(one);
      expect(controller.count, 1);
      controller.detach(two);
      expect(controller.count, 0);
      controller.dispose();
      one.dispose();
      two.dispose();
    });
  });

  group('FindBar', () {
    testWidgets('says "2 of 7", steps by Enter, F3 and the buttons', (
      tester,
    ) async {
      final revealed = <(int, int)>[];
      final source = list([for (var i = 0; i < 7; i++) 'item $i'], revealed);
      addTearDown(source.dispose);
      await tester.pumpWidget(host(FindBar(find: source)));
      await tester.pumpAndSettle();
      await tester.enterText(field(), 'item');
      await tester.pumpAndSettle();
      expect(said('1 of 7'), findsOneWidget);
      // Enter reaches a field as its input's action.
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(said('2 of 7'), findsOneWidget);
      await key(tester, LogicalKeyboardKey.enter, shift: true);
      await key(tester, LogicalKeyboardKey.enter, shift: true);
      expect(said('7 of 7'), findsOneWidget);
      await key(tester, LogicalKeyboardKey.f3);
      expect(said('1 of 7'), findsOneWidget);
      await key(tester, LogicalKeyboardKey.f3, shift: true);
      expect(said('7 of 7'), findsOneWidget);
      await tester.tap(tooltip('Next match'));
      await tester.pumpAndSettle();
      expect(said('1 of 7'), findsOneWidget);
      expect(revealed.last, (0, 0));
      await tester.enterText(field(), 'nothing');
      await tester.pumpAndSettle();
      expect(said('Not found'), findsOneWidget);
    });

    testWidgets('match case narrows', (tester) async {
      final source = list(['Ab', 'ab'], []);
      addTearDown(source.dispose);
      await tester.pumpWidget(host(FindBar(find: source)));
      await tester.pumpAndSettle();
      await tester.enterText(field(), 'ab');
      await tester.pumpAndSettle();
      expect(said('1 of 2'), findsOneWidget);
      await tester.tap(tooltip('Match case'));
      await tester.pumpAndSettle();
      expect(said('1 of 1'), findsOneWidget);
    });

    testWidgets('Escape closes it, and the focus goes back where it was', (
      tester,
    ) async {
      final source = list(['a'], []);
      addTearDown(source.dispose);
      final before = FocusNode();
      addTearDown(before.dispose);
      var open = false;
      late StateSetter set;
      await tester.pumpWidget(
        host(
          StatefulBuilder(
            builder: (context, setState) {
              set = setState;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    focusNode: before,
                    onPressed: () {},
                    child: const Text('before'),
                  ),
                  if (open)
                    FindBar(
                      find: source,
                      onClose: () => setState(() => open = false),
                    ),
                ],
              );
            },
          ),
        ),
      );
      before.requestFocus();
      await tester.pump();
      set(() => open = true);
      await tester.pumpAndSettle();
      expect(before.hasFocus, isFalse);
      await tester.enterText(field(), 'a');
      await tester.pumpAndSettle();
      await key(tester, LogicalKeyboardKey.escape);
      expect(find.byType(FindBar), findsNothing);
      expect(before.hasFocus, isTrue);
      // Closed, it marks nothing.
      expect(source.count, 0);
    });

    testWidgets('wide, its buttons are at the end; a search it is given is at '
        'its first match', (tester) async {
      final source = list(['a a'], [])..search(const FindQuery('a'));
      addTearDown(source.dispose);
      await tester.pumpWidget(
        host(FindBar(find: source, onClose: () {}), width: 800),
      );
      await tester.pumpAndSettle();
      expect(said('1 of 2'), findsOneWidget);
      expect(
        tester.getTopRight(tooltip('Close')).dx,
        closeTo(tester.getTopRight(find.byType(FindBar)).dx - 4, 1),
      );
    });

    testWidgets('fits a panel 300 wide, by finger too', (tester) async {
      final source = list(['a a a'], []);
      addTearDown(source.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(visualDensity: VisualDensity.standard),
          home: Scaffold(
            body: SizedBox(width: 300, child: FindBar(find: source)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(field(), 'a');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(field()).width, greaterThan(150));
    });
  });
}

Finder field() => find.byType(TextField);
Finder said(String words) => find.text(words);
Finder tooltip(String words) => find.byTooltip(RegExp('^$words'));
