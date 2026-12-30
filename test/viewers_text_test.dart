// The text viewer of a FileView: line numbers and pieces of long lines, a selection of its own that keeps what scrolled
// away and copies the text itself, a line to open at, a text that grows, search, and large files.
library;

import 'dart:convert';

import 'package:caney/shell.dart' hide chord;
import 'package:caney/viewers.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'shell/text_support.dart';

Widget host(
  Widget child, {
  double width = 700,
  double height = 400,
  ThemeData? theme,
  Steering steering = Steering.pointer,
}) => MaterialApp(
  theme: theme,
  builder: (context, home) => ShellReachScope(
    reach: ShellReach(steering: steering),
    child: home!,
  ),
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, height: height, child: child),
    ),
  ),
);

Finder line(String words) => find.descendant(
  of: find.byType(CustomScrollView),
  matching: find.textContaining(words, findRichText: true),
);

/// What the rows built now read, top to bottom.
List<String> drawn(WidgetTester tester) => [
  for (final each in tester.widgetList<RichText>(
    find.descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(RichText),
    ),
  ))
    // A number has no space after it, and a row does.
    if (each.text.toPlainText().endsWith(' ')) each.text.toPlainText(),
];

/// The left end of the row that reads [words].
Offset startOf(WidgetTester tester, String words) {
  final rect = tester.getRect(line(words).first);
  return Offset(rect.left + 1, rect.top + 8);
}

Future<void> shiftClick(WidgetTester tester, Offset at) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await click(tester, at);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
}

Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

String numbered(int count, {String end = '\n'}) =>
    [for (var i = 1; i <= count; i++) 'row $i$end'].join();

/// Whether the row that reads [words] is wholly in the view.
bool inView(WidgetTester tester, String words) {
  if (line(words).evaluate().isEmpty) return false;
  final row = tester.getRect(line(words).first);
  final view = tester.getRect(find.byType(CustomScrollView));
  return row.top >= view.top - 1 && row.bottom <= view.bottom + 1;
}

void main() {
  testWidgets('line numbers, and words for a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      host(const FileView(name: 'a.txt', text: 'one\r\ntwo\r\n')),
    );
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsNothing);
    expect(find.bySemanticsLabel('Line 2: two'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets(
    'a long line is drawn in pieces with one number, and copied whole',
    (tester) async {
      final copies = Copies(tester);
      final long = [for (var i = 0; i < 1500; i++) 'word$i '].join();
      final text = '$long\nlast\n';
      tester.view
        ..physicalSize = const Size(800, 2000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        host(FileView(name: 'a.txt', text: text), height: 1900),
      );
      await tester.pumpAndSettle();
      final pieces = drawn(tester);
      expect(pieces.length, greaterThan(2), reason: 'the line is in pieces');
      expect(find.text('2'), findsNothing, reason: 'the pieces have no number');
      await click(tester, startOf(tester, 'word0 '));
      await selectAllKeys(tester);
      await copyKeys(tester);
      expect(copies.last, text);
      // A drag over the end of one piece and the start of the next puts no break in.
      final held = await tester.startGesture(
        startOf(tester, 'word0 '),
        kind: PointerDeviceKind.mouse,
      );
      final second = find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.text(pieces[1], findRichText: true),
      );
      await held.moveTo(
        tester.getRect(second).bottomRight + const Offset(-1, -2),
      );
      await held.up();
      await tester.pump(kDoubleTapTimeout);
      await copyKeys(tester);
      expect(copies.last!.length, greaterThan(pieces.first.length));
      expect(copies.last, isNot(contains('\n')));
      expect(text, startsWith(copies.last!));
    },
  );

  testWidgets('what scrolled away stays selected, and is copied', (
    tester,
  ) async {
    final copies = Copies(tester);
    final text = numbered(2000);
    await tester.pumpWidget(host(FileView(name: 'a.txt', text: text)));
    await tester.pumpAndSettle();
    await click(tester, startOf(tester, 'row 2 '));
    await key(tester, LogicalKeyboardKey.end);
    expect(line('row 2 '), findsNothing);
    final end = tester.getRect(line('row 1999 ').first);
    await shiftClick(tester, Offset(end.right - 1, end.center.dy));
    await copyKeys(tester);
    expect(
      copies.last,
      text.substring(text.indexOf('row 2\n'), text.indexOf('row 1999\n') + 8),
    );
  });

  testWidgets('select all copies all of the text as it is, hidden too', (
    tester,
  ) async {
    final copies = Copies(tester);
    const text = 'a\u202Eb\r\nsecond\r\n';
    await tester.pumpWidget(host(const FileView(name: 'a.txt', text: text)));
    await tester.pumpAndSettle();
    expect(line('a<U+202E>b'), findsOneWidget);
    await click(tester, startOf(tester, 'second'));
    await selectAllKeys(tester);
    await copyKeys(tester);
    expect(copies.last, text);
  });

  testWidgets('a double click takes a word, a triple one the line', (
    tester,
  ) async {
    final copies = Copies(tester);
    await tester.pumpWidget(
      host(const FileView(name: 'a.txt', text: 'alpha beta\ngamma\n')),
    );
    await tester.pumpAndSettle();
    final at = startOf(tester, 'alpha beta');
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await copyKeys(tester);
    expect(copies.last, 'alpha');
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await copyKeys(tester);
    expect(copies.last, 'alpha beta\n');
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('a held finger takes a word, and the button copies it', (
    tester,
  ) async {
    final copies = Copies(tester);
    await tester.pumpWidget(
      host(const FileView(name: 'a.txt', text: 'alpha beta\n')),
    );
    await tester.pumpAndSettle();
    await tester.longPressAt(startOf(tester, 'alpha beta'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Copy the selection'));
    await tester.pumpAndSettle();
    expect(copies.last, 'alpha');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a line to open at is marked in the middle, in a file shown already too',
    (tester) async {
      final text = numbered(1000);
      Widget view(int? at) =>
          host(FileView(name: 'a.txt', text: text, line: at));
      await tester.pumpWidget(view(null));
      await tester.pumpAndSettle();
      expect(line('row 500 '), findsNothing);
      final semantics = tester.ensureSemantics();
      for (final at in [500, 20, 999, 1]) {
        await tester.pumpWidget(view(at));
        await tester.pumpAndSettle();
        expect(inView(tester, 'row $at '), isTrue, reason: 'line $at');
        expect(
          tester.getSemantics(find.bySemanticsLabel('Line $at: row $at')),
          isSemantics(isSelected: true),
        );
      }
      await tester.pumpWidget(view(500));
      await tester.pumpAndSettle();
      final row = tester.getRect(line('row 500 ').first);
      final all = tester.getRect(find.byType(CustomScrollView));
      expect((row.center.dy - all.center.dy).abs(), lessThan(row.height));
      semantics.dispose();
    },
  );

  testWidgets('a file that is opened at a line begins there', (tester) async {
    await tester.pumpWidget(
      host(FileView(name: 'a.txt', text: numbered(1000), line: 700)),
    );
    await tester.pumpAndSettle();
    expect(inView(tester, 'row 700 '), isTrue);
  });

  testWidgets('a log follows its end, and stops as the person scrolls up', (
    tester,
  ) async {
    var rows = 200;
    Widget view() =>
        host(FileView(name: 'a.log', text: numbered(rows), follow: true));
    await tester.pumpWidget(view());
    await tester.pumpAndSettle();
    expect(inView(tester, 'row 200 '), isTrue);
    rows = 260;
    await tester.pumpWidget(view());
    await tester.pumpAndSettle();
    expect(inView(tester, 'row 260 '), isTrue);
    await tester.drag(
      find.byType(CustomScrollView),
      const Offset(0, 120),
      kind: PointerDeviceKind.touch,
    );
    await tester.pumpAndSettle();
    final seen = drawn(tester).first;
    final at = tester.getRect(line(seen).first).top;
    rows = 320;
    await tester.pumpWidget(view());
    await tester.pumpAndSettle();
    expect(tester.getRect(line(seen).first).top, at);
    expect(line('row 320 '), findsNothing);
    await tester.tap(find.byTooltip('Follow the end'));
    await tester.pumpAndSettle();
    expect(inView(tester, 'row 320 '), isTrue);
  });

  testWidgets(
    'a short log that follows begins at its top, and follows as it fills',
    (tester) async {
      var rows = 3;
      Widget view() =>
          host(FileView(name: 'a.log', text: numbered(rows), follow: true));
      await tester.pumpWidget(view());
      await tester.pumpAndSettle();
      final top = tester.getRect(find.byType(CustomScrollView)).top;
      expect(tester.getRect(line('row 1 ')).top, closeTo(top, 1));
      rows = 100;
      await tester.pumpWidget(view());
      await tester.pumpAndSettle();
      expect(inView(tester, 'row 100 '), isTrue);
    },
  );

  testWidgets('Ctrl+F finds in the text, and brings each match into view', (
    tester,
  ) async {
    final text = numbered(600).replaceFirst('row 400\n', 'row 400 needle\n');
    await tester.pumpWidget(
      host(FileView(name: 'a.txt', text: '${text}needle\n')),
    );
    await tester.pumpAndSettle();
    await click(tester, startOf(tester, 'row 1 '));
    await chord(tester, LogicalKeyboardKey.keyF);
    await tester.enterText(find.byType(TextField), 'needle');
    await tester.pumpAndSettle();
    expect(find.text('1 of 2'), findsOneWidget);
    expect(inView(tester, 'row 400 needle'), isTrue);
    await key(tester, LogicalKeyboardKey.f3);
    expect(find.text('2 of 2'), findsOneWidget);
    expect(line('row 600 '), findsOneWidget);
    await key(tester, LogicalKeyboardKey.escape);
    expect(find.byType(FindBar), findsNothing);
  });

  testWidgets('a match far along a line in pieces, and along one not wrapped', (
    tester,
  ) async {
    final text = '${'ab ' * 5000}needle ${'cd ' * 100}\n';
    await tester.pumpWidget(host(FileView(name: 'a.txt', text: text)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(RegExp('^Find')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'needle');
    await tester.pumpAndSettle();
    expect(line('needle'), findsOneWidget);
    await tester.tap(find.byTooltip('Wrap long lines'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip(RegExp('^Next match')));
    await tester.pumpAndSettle();
    final match = tester.getRect(line('needle').first);
    expect(
      match.overlaps(tester.getRect(find.byType(CustomScrollView))),
      isTrue,
    );
  });

  testWidgets(
    'a file of 5 MB and a line of 1 MB open, and build what is in view',
    (tester) async {
      final many =
          'a line of a long file, some sixty characters in all of it..\n' *
          90000;
      await tester.pumpWidget(host(FileView(name: 'a.txt', text: many)));
      await tester.pumpAndSettle();
      expect(drawn(tester).length, lessThan(100));
      await click(tester, startOf(tester, 'a line of'));
      await key(tester, LogicalKeyboardKey.end);
      expect(find.text('90000'), findsOneWidget);
      final one = 'x' * (1 << 20);
      await tester.pumpWidget(
        host(
          FileView(name: 'b.txt', bytes: Uint8List.fromList(utf8.encode(one))),
        ),
      );
      await tester.pumpAndSettle();
      expect(drawn(tester).length, lessThan(40));
      final thrown = tester.takeException();
      if (thrown is Error) debugPrint('${thrown.stackTrace}');
      expect(thrown, isNull);
    },
  );

  testWidgets('a file read in part says so, with the app\'s way to the rest', (
    tester,
  ) async {
    var asked = 0;
    await tester.pumpWidget(
      host(
        FileView(
          name: 'a.log',
          bytes: Uint8List.fromList(utf8.encode('start of it, né')..length),
          size: 3 * 1024 * 1024,
          onRest: () => asked++,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('of 3 MiB'), findsOneWidget);
    await tester.tap(find.text('Read the rest'));
    expect(asked, 1);
    await tester.pumpWidget(
      host(
        FileView(
          name: 'a.log',
          // Cut in the middle of a character.
          bytes: Uint8List.fromList(utf8.encode('start é').sublist(0, 7)),
          cut: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Only a part of this file was read'), findsOneWidget);
    expect(line('start '), findsOneWidget);
    expect(find.textContaining('\uFFFD', findRichText: true), findsNothing);
  });

  testWidgets('code is in colours, and a remote scrolls it', (tester) async {
    await tester.pumpWidget(
      host(
        FileView(name: 'a.dart', text: 'final x = 1; // one\n' * 100),
        steering: Steering.arrows,
      ),
    );
    await tester.pumpAndSettle();
    final first = tester.widget<RichText>(line('final x').first);
    final colors = <Color?>{};
    first.text.visitChildren((span) {
      if (span is TextSpan && span.text != null) colors.add(span.style?.color);
      return true;
    });
    expect(colors.length, greaterThan(2));
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(position.pixels, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty file says so, and 300 wide fits', (tester) async {
    await tester.pumpWidget(
      host(const FileView(name: 'a.txt', text: ''), width: 300),
    );
    await tester.pumpAndSettle();
    expect(find.text('This file is empty'), findsOneWidget);
    await tester.pumpWidget(
      host(FileView(name: 'b.txt', text: numbered(100)), width: 300),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
