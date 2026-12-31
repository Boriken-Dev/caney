// DiffView: signs and numbers, what a screen reader hears, folded runs, changed words and code colours, what is built of a
// long one, the way from change to change by button, key and remote, what a selection copies, the bound in a chat, sideways
// scrolling, right to left, and that every colour reads in the looks caney has.
library;

import 'package:caney/appearance.dart';
import 'package:caney/code.dart';
import 'package:caney/diff.dart';
import 'package:caney/shell.dart';
import 'package:caney/src/diff/diff_colors.dart';
import 'package:caney/src/look/contrast.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'shell/text_support.dart';

Widget host(
  Widget child, {
  double width = 600,
  double height = 400,
  ThemeData? theme,
  TextDirection direction = TextDirection.ltr,
  Steering steering = Steering.pointer,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: theme,
  builder: (context, home) => Directionality(
    textDirection: direction,
    child: ShellReachScope(
      reach: ShellReach(steering: steering),
      child: home!,
    ),
  ),
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, height: height, child: child),
    ),
  ),
);

/// The code lines drawn, top to bottom, without the mark an empty one holds.
List<String> code(WidgetTester tester) => [
  for (final each in tester.widgetList<Text>(
    find.byWidgetPredicate(
      (widget) => widget is Text && widget.textDirection == TextDirection.ltr,
    ),
  ))
    (each.textSpan?.toPlainText() ?? each.data!).replaceAll('\u200B', ''),
];

/// The spans of the line that reads [text].
List<TextSpan> spans(WidgetTester tester, String text) {
  final found = tester.widget<Text>(
    find.byWidgetPredicate(
      (widget) => widget is Text && widget.textSpan?.toPlainText() == text,
    ),
  );
  final all = <TextSpan>[];
  found.textSpan!.visitChildren((span) {
    if (span is TextSpan && span.text != null) all.add(span);
    return true;
  });
  return all;
}

/// Whether the button that reads [label] has the focus.
bool focused(WidgetTester tester, String label) =>
    Focus.of(tester.element(find.text(label))).hasPrimaryFocus;

/// For texts longer than what is compared on the way past.
const long = DiffLimits(lines: 20000);

Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

String numbered(int count, {int? changed}) => [
  for (var i = 1; i <= count; i++) i == changed ? 'changed $i\n' : 'line $i\n',
].join();

void main() {
  testWidgets(
    'a sign and a number at each line, and words for a screen reader',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        host(DiffView(diff: compareTexts('a\nb\n\nc\n', 'a\nB\n\nc\n'))),
      );
      expect(code(tester), ['a', 'b', 'B', '', 'c']);
      expect(find.text('-'), findsOneWidget);
      expect(find.text('+'), findsOneWidget);
      expect(find.text('1 line added, 1 removed'), findsOneWidget);
      expect(find.bySemanticsLabel('Removed, line 2: b'), findsOneWidget);
      expect(find.bySemanticsLabel('Added, line 2: B'), findsOneWidget);
      expect(find.bySemanticsLabel('Line 3: blank'), findsOneWidget);
      semantics.dispose();
    },
  );

  testWidgets('nothing changed, and too large to compare, are said in words', (
    tester,
  ) async {
    await tester.pumpWidget(host(DiffView(diff: compareTexts('a\n', 'a\n'))));
    expect(find.text('No differences'), findsOneWidget);
    expect(code(tester), isEmpty);
    await tester.pumpWidget(
      host(
        DiffView(
          diff: compareTexts('aaa', 'b', limits: const DiffLimits(chars: 2)),
        ),
      ),
    );
    expect(find.text('Too large to compare here'), findsOneWidget);
    expect(find.text('No differences'), findsNothing);
  });

  testWidgets('unchanged runs are folded, and open', (tester) async {
    await tester.pumpWidget(
      host(
        DiffView(diff: compareTexts(numbered(30), numbered(30, changed: 15))),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('11 lines the same'), findsOneWidget);
    expect(find.text('12 lines the same'), findsOneWidget);
    expect(code(tester), contains('line 12'));
    expect(code(tester), isNot(contains('line 11')));
    await tester.tap(find.text('11 lines the same'));
    await tester.pumpAndSettle();
    expect(find.text('11 lines the same'), findsNothing);
    expect(code(tester), contains('line 1'));
  });

  testWidgets('the changed words of a line are marked, and only spaces said', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        DiffView(
          diff: compareTexts(
            'total = count + 1;\n  a\nx\n',
            'total = items + 1;\n\ta\nx\r\n',
          ),
        ),
      ),
    );
    Iterable<String> marked(String line) => [
      for (final span in spans(tester, line))
        if (span.style?.backgroundColor != null) span.text!,
    ];
    expect(marked('total = count + 1;'), ['count']);
    expect(marked('total = items + 1;'), ['items']);
    expect(marked('\ta'), ['\t']);
    // Never by colour alone.
    expect(
      spans(
        tester,
        'total = items + 1;',
      ).firstWhere((span) => span.text == 'items').style!.decoration,
      TextDecoration.underline,
    );
    expect(find.text('only spaces differ'), findsOneWidget);
    expect(
      find.text('only the line ending differs: LF to CRLF'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'Added, line 2: \ta, only spaces differ')),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('hidden characters are shown', (tester) async {
    await tester.pumpWidget(
      host(DiffView(diff: compareTexts('', 'a\u202Eb\n'))),
    );
    expect(code(tester), ['a<U+202E>b']);
  });

  testWidgets('code is coloured where the language is known', (tester) async {
    final look = BasicLooks.neutral.theme(Brightness.light);
    await tester.pumpWidget(
      host(
        DiffView(diff: compareTexts('', 'final a = 1;\n'), path: 'lib/a.dart'),
        theme: look,
      ),
    );
    final colors = {
      for (final span in spans(tester, 'final a = 1;'))
        span.text!: span.style?.color,
    };
    expect(colors['final'], isNot(colors[' a = ']));
    expect(colors['final'], isNotNull);
  });

  testWidgets('a unified diff colours by each file and shows its names', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        DiffView(
          diff: readDiff(
            'diff --git a/x.dart b/y.dart\nrename from x.dart\nrename to y.dart\n'
            '--- a/x.dart\n+++ b/y.dart\n@@ -5 +5 @@ void f()\n-var a;\n+final a;\n',
          ),
        ),
      ),
    );
    expect(find.text('x.dart renamed to y.dart'), findsOneWidget);
    expect(find.text('4 lines not in this diff · void f()'), findsOneWidget);
    expect(spans(tester, 'final a;').first.text, 'final');
  });

  testWidgets('of ten thousand lines only those in view are built', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        DiffView(
          diff: compareTexts('', numbered(10000), limits: long),
          path: 'a.dart',
        ),
      ),
    );
    expect(code(tester).length, lessThan(80));
    await tester.tap(find.text('line 3'));
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(code(tester), contains('line 10000'));
    expect(code(tester).length, lessThan(80));
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(code(tester), contains('line 1'));
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(code(tester), isNot(contains('line 1')));
  });

  testWidgets('next and previous change, by button and by key', (tester) async {
    final before = numbered(9000);
    final after = before
        .replaceFirst('line 10\n', 'ten\n')
        .replaceFirst('line 4000\n', 'four\n')
        .replaceFirst('line 8999\n', 'nine\n');
    await tester.pumpWidget(
      host(
        DiffView(
          diff: compareTexts(before, after, limits: long),
          contextLines: null,
        ),
      ),
    );
    expect(find.text('3 changes'), findsOneWidget);
    Future<void> press(String tooltip) async {
      await tester.tap(find.byTooltip(tooltip));
      await tester.pumpAndSettle();
    }

    await press('Next change');
    expect(find.text('Change 1 of 3'), findsOneWidget);
    expect(find.text('ten').hitTestable(), findsOneWidget);
    await press('Next change');
    expect(find.text('four').hitTestable(), findsOneWidget);
    await press('Next change');
    expect(find.text('nine').hitTestable(), findsOneWidget);
    // The last lines are at the foot, with no empty room under them.
    expect(find.text('line 9000').hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(find.text('line 9000')).dy, greaterThan(370));
    await press('Previous change');
    expect(find.text('Change 2 of 3'), findsOneWidget);
    expect(find.text('four').hitTestable(), findsOneWidget);
    // By key, once the list has the focus.
    await tester.tap(find.text('four'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pumpAndSettle();
    expect(find.text('ten').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.pumpAndSettle();
    expect(find.text('four').hitTestable(), findsOneWidget);
  });

  testWidgets('a remote goes from change to change and scrolls', (
    tester,
  ) async {
    final before = numbered(300);
    final after = before
        .replaceFirst('line 100\n', 'one\n')
        .replaceFirst('line 200\n', 'two\n');
    await tester.pumpWidget(
      host(
        DiffView(diff: compareTexts(before, after), contextLines: null),
        steering: Steering.arrows,
      ),
    );
    await tester.pumpAndSettle();
    // The list is what the remote begins at.
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(code(tester), isNot(contains('line 1')));
    await key(tester, LogicalKeyboardKey.select);
    expect(find.text('one').hitTestable(), findsOneWidget);
    await key(tester, LogicalKeyboardKey.select);
    expect(find.text('two').hitTestable(), findsOneWidget);
    // Past the last it begins again.
    await key(tester, LogicalKeyboardKey.select);
    expect(find.text('one').hitTestable(), findsOneWidget);
  });

  testWidgets('left and right leave a view whose lines wrap', (tester) async {
    await tester.pumpWidget(
      host(
        Row(
          children: [
            TextButton(onPressed: () {}, child: const Text('a.dart')),
            Expanded(
              child: DiffView(
                diff: compareTexts(numbered(50), numbered(50, changed: 20)),
              ),
            ),
          ],
        ),
        steering: Steering.arrows,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('changed 20'));
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(focused(tester, 'a.dart'), isTrue);
    expect(find.text('1 change'), findsOneWidget);
  });

  testWidgets('a remote stops at a fold in view, and opens it', (tester) async {
    await tester.pumpWidget(
      host(
        DiffView(diff: compareTexts(numbered(60), numbered(60, changed: 30))),
        steering: Steering.arrows,
      ),
    );
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(tester, '26 lines the same'), isTrue);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(tester, '27 lines the same'), isTrue);
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(focused(tester, '26 lines the same'), isTrue);
    await key(tester, LogicalKeyboardKey.select);
    expect(find.text('26 lines the same'), findsNothing);
    // And the lines have the focus again.
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(code(tester), isNot(contains('line 1')));
  });

  testWidgets('Enter, Space and Alt with an arrow go to no change', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        DiffView(diff: compareTexts(numbered(50), numbered(50, changed: 20))),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('changed 20'));
    await key(tester, LogicalKeyboardKey.enter);
    await key(tester, LogicalKeyboardKey.space);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(find.text('1 change'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.f7);
    expect(find.text('Change 1 of 1'), findsOneWidget);
  });

  testWidgets('the next change is the one after what is in view', (
    tester,
  ) async {
    final before = numbered(9000);
    final after = before
        .replaceFirst('line 10\n', 'ten\n')
        .replaceFirst('line 4000\n', 'four\n')
        .replaceFirst('line 8000\n', 'eight\n');
    await tester.pumpWidget(
      host(
        DiffView(
          diff: compareTexts(before, after, limits: long),
          contextLines: null,
        ),
      ),
    );
    await tester.tap(find.text('line 3'));
    await key(tester, LogicalKeyboardKey.keyN);
    expect(find.text('ten').hitTestable(), findsOneWidget);
    await key(tester, LogicalKeyboardKey.end);
    await key(tester, LogicalKeyboardKey.keyP);
    expect(find.text('eight').hitTestable(), findsOneWidget);
    await key(tester, LogicalKeyboardKey.home);
    await key(tester, LogicalKeyboardKey.keyN);
    expect(find.text('ten').hitTestable(), findsOneWidget);
    // Scrolled by hand past the first.
    for (var i = 0; i < 3; i++) {
      await key(tester, LogicalKeyboardKey.pageDown);
    }
    await key(tester, LogicalKeyboardKey.keyN);
    expect(find.text('four').hitTestable(), findsOneWidget);
    expect(find.text('Change 2 of 3'), findsOneWidget);
  });

  testWidgets('another difference opens at its top', (tester) async {
    await tester.pumpWidget(
      host(DiffView(diff: compareTexts('', numbered(900)))),
    );
    await tester.tap(find.text('line 3'));
    await key(tester, LogicalKeyboardKey.end);
    await tester.pumpWidget(
      host(DiffView(diff: compareTexts('', numbered(500)))),
    );
    await tester.pumpAndSettle();
    expect(code(tester), contains('line 1'));
    expect(code(tester), isNot(contains('line 500')));
  });

  testWidgets('two names are a rename or a copy only where the diff says so', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        DiffView(
          diff: readDiff(
            '--- a.txt.orig\n+++ a.txt\n@@ -1 +1 @@\n-a\n+b\n'
            'diff --git a/x b/y\ncopy from x\ncopy to y\n',
          ),
        ),
      ),
    );
    expect(find.text('x copied to y'), findsOneWidget);
    expect(find.text('a.txt.orig \u2192 a.txt'), findsOneWidget);
    expect(find.textContaining('renamed'), findsNothing);
  });

  testWidgets('without its counts an inline one begins with its lines', (
    tester,
  ) async {
    final diff = compareTexts('a\n', 'b\n');
    Future<double> top({required bool counts}) async {
      await tester.pumpWidget(
        host(
          SingleChildScrollView(
            child: DiffView.inline(diff: diff, maxHeight: 70, counts: counts),
          ),
        ),
      );
      expect(
        find.textContaining('1 removed'),
        counts ? findsOneWidget : findsNothing,
      );
      expect(code(tester), containsAll(['a', 'b']));
      return tester.getTopLeft(find.text('a', findRichText: true).first).dy;
    }

    expect(await top(counts: true), greaterThan(16));
    expect(await top(counts: false), lessThan(8));
  });

  testWidgets('a line that its header does not count says so', (tester) async {
    await tester.pumpWidget(
      host(DiffView(diff: readDiff('@@ -1 +1 @@\n-a\n+b\n+c\n'))),
    );
    expect(
      find.text("the part's header counts wrong: read no further"),
      findsOneWidget,
    );
  });

  testWidgets('lines that do not wrap have room for what they are drawn as', (
    tester,
  ) async {
    final hidden = '\u200E' * 200;
    final long = [for (var i = 0; i < 25; i++) '$i ${'x' * 500}\n'].join();
    await tester.pumpWidget(
      host(
        DiffView(diff: compareTexts('', '$long$hidden\n'), wrap: false),
        height: 900,
      ),
    );
    await tester.pumpAndSettle();
    final drawn = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text('<U+200E>' * 200),
        matching: find.byType(RichText),
      ),
    );
    expect(
      drawn.size.width,
      greaterThanOrEqualTo(drawn.getMaxIntrinsicWidth(double.infinity) - .5),
    );
  });

  testWidgets('in a chat a long line does not fill the place', (tester) async {
    await tester.pumpWidget(
      host(
        SingleChildScrollView(
          child: DiffView.inline(diff: compareTexts('', 'word ' * 2000)),
        ),
        width: 400,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(DiffView)).height, lessThan(520));
    expect(find.text('9500 more characters not shown'), findsOneWidget);
  });

  testWidgets('a selection copies the lines without numbers and signs', (
    tester,
  ) async {
    final copies = Copies(tester);
    await tester.pumpWidget(
      host(DiffView(diff: compareTexts('a\n\nb\n', 'a\n\nc c\n'))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('a'));
    await tester.pumpAndSettle();
    await selectAllKeys(tester);
    await copyKeys(tester);
    expect(copies.last, 'a\n\nb\nc c');
    await dragOver(tester, find.text('b'), find.text('c c'));
    await copyKeys(tester);
    expect(copies.last, 'b\nc c');
  });

  testWidgets('in a chat: as high as its lines, up to a height', (
    tester,
  ) async {
    Widget chat(TextDiff diff) => host(
      SingleChildScrollView(child: DiffView.inline(diff: diff, maxHeight: 200)),
    );
    double high() => tester.getSize(find.byType(DiffView)).height;
    await tester.pumpWidget(chat(compareTexts('', numbered(3))));
    await tester.pumpAndSettle();
    expect(high(), lessThan(150));
    expect(find.text('Show more'), findsNothing);

    await tester.pumpWidget(chat(compareTexts('', numbered(30))));
    await tester.pumpAndSettle();
    expect(find.byType(CustomScrollView), findsNothing);
    expect(high(), inInclusiveRange(200, 300));
    expect(code(tester).length, lessThan(20));
    Future<void> more() async {
      await tester.ensureVisible(find.text('Show more'));
      await tester.tap(find.text('Show more'));
      await tester.pumpAndSettle();
    }

    await more();
    expect(high(), inInclusiveRange(400, 500));
    await more();
    expect(code(tester).length, 30);
    expect(find.text('Show more'), findsNothing);
    // Another difference begins at the height asked for.
    await tester.pumpWidget(chat(compareTexts('', numbered(2500))));
    await tester.pumpAndSettle();
    expect(high(), lessThan(300));
    expect(code(tester).length, lessThan(20));
  });

  testWidgets('in a chat a button that is cut off cannot be gone to', (
    tester,
  ) async {
    final before = 'a\n${numbered(30)}';
    await tester.pumpWidget(
      host(
        SingleChildScrollView(
          child: DiffView.inline(
            diff: compareTexts(before, 'b ${'word ' * 90}\n${numbered(30)}'),
            maxHeight: 100,
          ),
        ),
        width: 300,
      ),
    );
    await tester.pumpAndSettle();
    final fold = find.text('27 lines the same', skipOffstage: false);
    expect(Focus.of(tester.element(fold)).canRequestFocus, isFalse);
    // A dialog asks how large it would be.
    await tester.pumpWidget(
      host(
        IntrinsicWidth(
          child: DiffView.inline(diff: compareTexts('a\n', 'b\n')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('long lines wrap, or scroll sideways with the sign in sight', (
    tester,
  ) async {
    final long = 'word ' * 100;
    final diff = compareTexts('', '$long\n');
    await tester.pumpWidget(host(DiffView(diff: diff)));
    expect(tester.getSize(find.text(long)).height, greaterThan(40));
    await tester.pumpWidget(host(DiffView(diff: diff, wrap: false)));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.text(long)).height, lessThan(30));
    final sign = tester.getTopLeft(find.text('+')).dx;
    final text = tester.getTopLeft(find.text(long)).dx;
    await tester.tap(find.text('+'));
    for (var i = 0; i < 5; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    }
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text(long)).dx, lessThan(text - 100));
    expect(tester.getTopLeft(find.text('+')).dx, sign);
  });

  testWidgets('a very long line is cut, and says so', (tester) async {
    await tester.pumpWidget(
      host(DiffView(diff: compareTexts('', 'x' * 9000), wrap: false)),
    );
    expect(code(tester).single.length, 4000);
    expect(find.text('5000 more characters not shown'), findsOneWidget);
  });

  testWidgets('code stays left to right in an app that reads right to left', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        DiffView(diff: compareTexts('', 'a = 1\n')),
        direction: TextDirection.rtl,
      ),
    );
    final sign = tester.getTopLeft(find.text('+')).dx;
    final text = tester.getTopLeft(find.text('a = 1')).dx;
    expect(sign, lessThan(text));
    expect(text, lessThan(200));
    expect(tester.takeException(), isNull);
  });

  testWidgets('in Spanish', (tester) async {
    await tester.pumpWidget(
      host(
        AppWordsScope(
          words: AppWords('es'),
          child: ShellWordsScope(
            words: AppWords('es').shell,
            child: DiffView(diff: compareTexts('a\n', 'b\n')),
          ),
        ),
      ),
    );
    expect(find.text('1 línea añadida, 1 quitada'), findsOneWidget);
    expect(find.byTooltip('Cambio siguiente'), findsOneWidget);
  });

  group('lines that can be pressed', () {
    // Rows: 'Line 1: a', 'Removed, line 2: b', 'Added, line 2: B', 'Line 3: c'.
    final diff = compareTexts('a\nb\nc\n', 'a\nB\nc\n');

    /// A button above and one below, and [view] between them.
    Widget between(Widget view, {Steering steering = Steering.pointer}) => host(
      Column(
        children: [
          TextButton(onPressed: () {}, child: const Text('before')),
          Expanded(child: view),
          TextButton(onPressed: () {}, child: const Text('after')),
        ],
      ),
      steering: steering,
    );

    Future<void> from(WidgetTester tester, Finder button) async {
      Focus.of(tester.element(button)).requestFocus();
      await tester.pumpAndSettle();
    }

    final before = find.text('before'), after = find.text('after');
    // The last of what stands above the lines of a page.
    final nextChange = find.byIcon(Icons.keyboard_arrow_down);

    /// That the line a screen reader hears as [label] is a button, and has the focus or not.
    void at(WidgetTester tester, String label, {bool it = true}) => expect(
      tester.getSemantics(find.bySemanticsLabel(label)),
      isSemantics(isButton: true, isFocused: it),
      reason: label,
    );

    testWidgets('by mouse and touch the whole line, and no other row', (
      tester,
    ) async {
      final pressed = <String>[];
      final patch = readDiff(
        'diff --git a/x.txt b/x.txt\n--- a/x.txt\n+++ b/x.txt\n@@ -5 +5 @@\n-b\n+B\n'
        'diff --git a/y.txt b/y.txt\n--- a/y.txt\n+++ b/y.txt\n@@ -1 +1 @@\n-d\n+D\n',
      );
      await tester.pumpWidget(
        host(
          DiffView(
            diff: patch,
            onLine: (line) => pressed.add('${line.file?.text} ${line.text}'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('B'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      // The room past the text is the line too.
      await tester.tapAt(
        Offset(560, tester.getCenter(find.text('d')).dy),
        kind: PointerDeviceKind.touch,
      );
      await tester.pumpAndSettle();
      expect(pressed, ['x.txt B', 'y.txt d']);
      await tester.tap(find.text('y.txt'));
      await tester.tap(find.text('4 lines not in this diff'));
      await tester.pumpAndSettle();
      expect(pressed.length, 2);
    });

    testWidgets('without onLine no line is a button, and nothing is added', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(host(DiffView(diff: diff)));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.bySemanticsLabel('Added, line 2: B')),
        isSemantics(isButton: false),
      );
      await tester.pumpWidget(
        host(SingleChildScrollView(child: DiffView.inline(diff: diff))),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(DiffView),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Focus &&
                widget.focusNode?.debugLabel == 'differences',
          ),
        ),
        findsNothing,
      );
      semantics.dispose();
    });

    testWidgets(
      'a drag selects, and a press that ends a selection presses no line',
      (tester) async {
        final copies = Copies(tester);
        final pressed = <String>[];
        await tester.pumpWidget(
          host(
            DiffView(
              diff: compareTexts('', 'one two three\nfour five six\n'),
              onLine: (line) => pressed.add(line.text),
            ),
          ),
        );
        await dragOver(tester, find.text('one two three'));
        expect(pressed, isEmpty);
        await copyKeys(tester);
        expect(copies.last, startsWith('one two'));
        await click(tester, tester.getCenter(find.text('four five six')));
        expect(pressed, isEmpty);
        await click(tester, tester.getCenter(find.text('four five six')));
        expect(pressed, ['four five six']);
        // A finger held on a line selects there too.
        await tester.longPressAt(
          tester.getTopLeft(find.text('one two three')) + const Offset(4, 4),
        );
        await tester.pumpAndSettle();
        expect(pressed.length, 1);
        await copyKeys(tester);
        expect(copies.last, 'one');
      },
    );

    testWidgets('a mark is drawn, said and in a tooltip, asked at each build', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final notes = <String, String>{};
      Widget view() =>
          host(DiffView(diff: diff, marks: (line) => notes[line.text]));
      await tester.pumpWidget(view());
      await tester.pumpAndSettle();
      final text = tester.getRect(find.text('B'));
      expect(find.byTooltip('2 comments'), findsNothing);
      notes['B'] = '2 comments';
      await tester.pumpWidget(view());
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('Added, line 2: B, 2 comments'),
        findsOneWidget,
      );
      expect(find.byTooltip('2 comments'), findsOneWidget);
      expect(find.byIcon(Icons.bookmark), findsOneWidget);
      // It takes no room from the code.
      expect(tester.getRect(find.text('B')), text);
      // Without onLine there is nothing to add.
      expect(find.byIcon(Icons.add_circle_outline), findsNothing);
      semantics.dispose();
    });

    testWidgets('the line under the pointer shows that a note can be added', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          DiffView(
            diff: diff,
            onLine: (_) {},
            marks: (line) => line.text == 'c' ? '1 comment' : null,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.add_circle_outline), findsNothing);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: tester.getCenter(find.text('B')));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.add_circle_outline), findsOneWidget);
      await mouse.moveTo(tester.getCenter(find.text('c')));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.add_circle_outline), findsNothing);
      expect(find.byIcon(Icons.bookmark), findsOneWidget);
    });

    testWidgets(
      'one stop of Tab, line by line by Up and Down, pressed by key',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final pressed = <String>[];
        await tester.pumpWidget(
          between(
            DiffView(diff: diff, onLine: (line) => pressed.add(line.text)),
          ),
        );
        await from(tester, nextChange);
        await key(tester, LogicalKeyboardKey.tab);
        at(tester, 'Line 1: a');
        await key(tester, LogicalKeyboardKey.arrowDown);
        at(tester, 'Removed, line 2: b');
        at(tester, 'Line 1: a', it: false);
        await key(tester, LogicalKeyboardKey.enter);
        await key(tester, LogicalKeyboardKey.arrowDown);
        await key(tester, LogicalKeyboardKey.space);
        await key(tester, LogicalKeyboardKey.select);
        expect(pressed, ['b', 'B', 'B']);
        await key(tester, LogicalKeyboardKey.tab);
        expect(focused(tester, 'after'), isTrue);
        // Back to the line that was last at.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await key(tester, LogicalKeyboardKey.tab);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        at(tester, 'Added, line 2: B');
        semantics.dispose();
      },
    );

    testWidgets('after a dialog the focus is on the line again', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        between(
          Builder(
            builder: (context) => DiffView(
              diff: diff,
              onLine: (line) => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  actions: [
                    TextButton(
                      autofocus: true,
                      onPressed: () => Navigator.pop(context),
                      child: const Text('close'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await from(tester, nextChange);
      await key(tester, LogicalKeyboardKey.tab);
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.enter);
      await key(tester, LogicalKeyboardKey.enter);
      expect(find.text('close'), findsNothing);
      at(tester, 'Removed, line 2: b');
      // By mouse, from elsewhere.
      await from(tester, after);
      await click(tester, tester.getCenter(find.text('c')));
      await tester.tap(find.text('close'));
      await tester.pumpAndSettle();
      at(tester, 'Line 3: c');
      semantics.dispose();
    });

    testWidgets('a remote goes line by line, stops at folds and leaves', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final pressed = <String>[];
      await tester.pumpWidget(
        between(
          DiffView(
            diff: compareTexts(numbered(12), numbered(12, changed: 6)),
            contextLines: 1,
            onLine: (line) => pressed.add(line.text),
          ),
          steering: Steering.arrows,
        ),
      );
      await tester.pumpAndSettle();
      // The lines begin, at the first in view.
      at(tester, 'Line 5: line 5');
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.select);
      expect(pressed, ['line 6']);
      await key(tester, LogicalKeyboardKey.arrowUp);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focused(tester, '4 lines the same'), isTrue);
      // Nothing of the lines is further up: the arrow leaves them.
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focused(tester, '4 lines the same'), isFalse);
      at(tester, 'Line 5: line 5', it: false);
      await key(tester, LogicalKeyboardKey.arrowDown);
      if (!focused(tester, '4 lines the same')) {
        await key(tester, LogicalKeyboardKey.arrowUp);
      }
      // Opening a fold leaves the focus at the first of its lines.
      await key(tester, LogicalKeyboardKey.select);
      at(tester, 'Line 1: line 1');
      for (var i = 0; i < 7; i++) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      at(tester, 'Line 7: line 7');
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, '5 lines the same'), isTrue);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, 'after'), isTrue);
      semantics.dispose();
    });

    testWidgets(
      'the line with the focus stays in view, and the page keys work',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final pressed = <String>[];
        await tester.pumpWidget(
          host(
            DiffView(
              diff: compareTexts(numbered(200), numbered(200, changed: 100)),
              contextLines: null,
              onLine: (line) => pressed.add(line.text),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await click(tester, tester.getCenter(find.text('line 3')));
        pressed.clear();
        for (var i = 0; i < 40; i++) {
          await key(tester, LogicalKeyboardKey.arrowDown);
        }
        expect(find.text('line 43').hitTestable(), findsOneWidget);
        at(tester, 'Line 43: line 43');
        await key(tester, LogicalKeyboardKey.end);
        at(tester, 'Line 200: line 200');
        await key(tester, LogicalKeyboardKey.home);
        at(tester, 'Line 1: line 1');
        await key(tester, LogicalKeyboardKey.keyN);
        at(tester, 'Removed, line 100: line 100');
        await key(tester, LogicalKeyboardKey.pageDown);
        await key(tester, LogicalKeyboardKey.enter);
        // The line pressed is one that is seen.
        expect(find.text(pressed.single).hitTestable(), findsOneWidget);
        expect(pressed.single, isNot('line 100'));
        semantics.dispose();
      },
    );

    testWidgets('in a chat the lines are one stop too', (tester) async {
      final semantics = tester.ensureSemantics();
      final pressed = <String>[];
      await tester.pumpWidget(
        between(
          SingleChildScrollView(
            child: DiffView.inline(
              diff: diff,
              onLine: (line) => pressed.add(line.text),
            ),
          ),
        ),
      );
      await from(tester, before);
      await key(tester, LogicalKeyboardKey.tab);
      at(tester, 'Line 1: a');
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.enter);
      await click(tester, tester.getCenter(find.text('c')));
      expect(pressed, ['b', 'c']);
      at(tester, 'Line 3: c');
      await key(tester, LogicalKeyboardKey.tab);
      expect(focused(tester, 'after'), isTrue);
      semantics.dispose();
    });
  });

  test('every colour reads on every line in the looks caney has', () {
    for (final look in BasicLooks.all) {
      for (final brightness in Brightness.values) {
        for (final highContrast in [false, true]) {
          final tokens = look
              .theme(brightness, highContrast: highContrast)
              .extension<LookTokens>()!;
          final colors = DiffColors(tokens);
          final where = '${look.id} ${brightness.name} $highContrast';
          final need = highContrast || look.id == 'contrast' ? 7.0 : 4.5;
          for (final ground in [
            tokens.surface,
            tokens.raised,
            colors.added,
            colors.removed,
            colors.addedMark,
            colors.removedMark,
          ]) {
            for (final drawn in [
              colors.text(ground),
              colors.muted(ground),
              colors.success(ground),
              colors.danger(ground),
              for (final kind in CodeKind.values)
                colors.code(kind, ground).color!,
            ]) {
              expect(
                contrastRatio(drawn, ground),
                greaterThanOrEqualTo(need),
                reason: where,
              );
            }
          }
          expect(colors.added, isNot(tokens.surface), reason: where);
          expect(colors.removed, isNot(colors.added), reason: where);
        }
      }
    }
  });
}
