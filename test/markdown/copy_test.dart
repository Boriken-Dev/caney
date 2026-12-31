// What is copied from the reader: the same lines in a selection of the app's own as in one of caney's.
import 'package:caney/markdown.dart';
import 'package:caney/shell.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../shell/text_support.dart';
import 'support.dart';

const _sample =
    'First\n\n- one\n  - two\n- [x] three\n\n  ```\n  a\n    b\n  ```\n\n1. four\n\n> five\n>\n> six\n\n'
    '| k | v |\n|---|---|\n| c | d |\n\nLast';
const _lines =
    'First\none\ntwo\nthree\na\n  b\nfour\nfive\nsix\nk\tv\nc\td\nLast';

/// An app's own selection, and caney's: what is copied is one.
final _areas = <String, Widget Function(Widget)>{
  'an app\'s SelectionArea': (child) => SelectionArea(child: child),
  'caney\'s SelectableTextArea': (child) => SelectableTextArea(child: child),
};

Widget _column(List<Widget> children) => SingleChildScrollView(
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: children,
  ),
);

/// The three ways a text is set out.
final _views = <String, Widget Function(String)>{
  'MarkdownView': (text) => _column([MarkdownView(text)]),
  'a list of its own': (text) => MarkdownView(text, scrolls: true),
  'SliverMarkdown': (text) => CustomScrollView(slivers: [SliverMarkdown(text)]),
};

Future<void> _drag(WidgetTester tester, Offset from, Offset to) async {
  await tester.pumpAndSettle();
  final held = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await tester.pump();
  await held.moveTo(Offset.lerp(from, to, .5)!);
  await tester.pump();
  await held.moveTo(to);
  await tester.pump();
  await held.up();
  await tester.pumpAndSettle();
  await tester.pump(kDoubleTapTimeout);
}

Offset _startOf(WidgetTester tester, String words) {
  final place = placeOfWords(tester, words);
  return Offset(place.left + 1, place.center.dy);
}

Offset _endOf(WidgetTester tester, String words) {
  final place = placeOfWords(tester, words);
  return Offset(place.right - 1, place.center.dy);
}

/// What Select all and a copy give, after a click on [words].
Future<String?> _all(
  WidgetTester tester,
  Copies copies, [
  String words = 'First',
]) async {
  await click(tester, _startOf(tester, words));
  await selectAllKeys(tester);
  await copyKeys(tester);
  return copies.last;
}

/// An app's own container that puts a line end between what it holds, and goes into a container where that adds no words.
class _Joining extends StaticSelectionContainerDelegate {
  @override
  SelectedContent? getSelectedContent() {
    final parts = [for (final each in selectables) ..._parts(each)];
    return parts.isEmpty ? null : SelectedContent(plainText: parts.join('\n'));
  }

  static List<String> _parts(Selectable selectable) {
    final text = selectable.getSelectedContent()?.plainText;
    if (text == null) return const [];
    if (selectable case State(
      widget: SelectionContainer(
        delegate: final MultiSelectableSelectionContainerDelegate inner,
      ),
    )) {
      final parts = [for (final each in inner.selectables) ..._parts(each)];
      if (parts.join() == text) return parts;
    }
    return [text];
  }
}

void main() {
  group('the reader\'s own lines are copied', () {
    for (final MapEntry(key: area, value: around) in _areas.entries) {
      for (final MapEntry(key: view, value: set) in _views.entries) {
        testWidgets('in $area, as $view', (tester) async {
          final copies = Copies(tester);
          await tester.pumpWidget(page(around(set(_sample)), bare: true));
          expect(
            await dragCopy(tester, copies, prose('First'), prose('Last')),
            _lines,
          );
          expect(await _all(tester, copies), _lines);
        });
      }
    }

    testWidgets(
      'once, in a container of the app\'s that puts line ends between what it holds',
      (tester) async {
        final copies = Copies(tester);
        final joining = _Joining();
        addTearDown(joining.dispose);
        await tester.pumpWidget(
          page(
            SelectionArea(
              child: SelectionContainer(
                delegate: joining,
                child: const MarkdownView(_sample),
              ),
            ),
          ),
        );
        expect(await _all(tester, copies), _lines);
      },
    );

    test('as plainMarkdown gives them', () {
      expect(plainMarkdown(_sample), _lines);
    });

    for (final (name, text, copied) in [
      ('a list', '- one\n- two', 'one\ntwo'),
      ('a table', '| a | b |\n|--|--|\n| c | d |', 'a\tb\nc\td'),
      ('a quote of two paragraphs', '> one\n>\n> two', 'one\ntwo'),
      ('a footnote', 'n[^1]\n\n[^1]: note', 'n1\nnote'),
      ('indented code', 'c\n\n```\n    a\n  b\n```', 'c\n    a\n  b'),
    ]) {
      testWidgets('of $name', (tester) async {
        final copies = Copies(tester);
        await tester.pumpWidget(page(SelectionArea(child: MarkdownView(text))));
        expect(await _all(tester, copies, copied.substring(0, 1)), copied);
        expect(plainMarkdown(text), copied);
      });
    }

    testWidgets('of a long list, over each of its stretches', (tester) async {
      final copies = Copies(tester);
      final items = [for (var i = 1; i <= 200; i++) 'item $i.'];
      await tester.pumpWidget(
        page(
          SelectionArea(
            child: _column([
              MarkdownView([for (final item in items) '- $item'].join('\n')),
            ]),
          ),
          bare: true,
        ),
      );
      expect(await _all(tester, copies, 'item 1.'), items.join('\n'));
    });

    for (final MapEntry(key: area, value: around) in _areas.entries) {
      testWidgets('of a table with empty cells, each in its column, in $area', (
        tester,
      ) async {
        const table =
            '| a | b | c |\n|--|--|--|\n| | e | |\n| f | | h |\n| i | j | k |';
        const rows = 'a\tb\tc\n\te\t\nf\t\th\ni\tj\tk';
        final copies = Copies(tester);
        await tester.pumpWidget(page(around(const MarkdownView(table))));
        expect(plainMarkdown(table), rows);
        expect(await _all(tester, copies, 'a'), rows);
        // What starts within a row has nothing before it.
        await click(tester, const Offset(700, 500));
        await _drag(tester, _startOf(tester, 'e'), _endOf(tester, 'f'));
        await copyKeys(tester);
        expect(copies.last, 'e\t\nf');
      });
    }

    testWidgets('of a table that runs from right to left', (tester) async {
      final copies = Copies(tester);
      await tester.pumpWidget(
        page(
          const SelectionArea(
            child: MarkdownView(
              '| \u05d0 | \u05d1 |\n|--|--|\n| \u05d2 | \u05d3 |',
            ),
          ),
          direction: TextDirection.rtl,
        ),
      );
      expect(
        await _all(tester, copies, '\u05d0'),
        '\u05d0\t\u05d1\n\u05d2\t\u05d3',
      );
    });
  });

  group('a part of it:', () {
    const text = '- alpha beta\n- gamma delta\n\n```\nepsilon\nzeta\n```';
    Widget view() => page(const SelectionArea(child: MarkdownView(text)));

    testWidgets('of one line', (tester) async {
      final copies = Copies(tester);
      await tester.pumpWidget(view());
      await _drag(tester, _startOf(tester, 'beta'), _endOf(tester, 'beta'));
      await copyKeys(tester);
      expect(copies.last, 'beta');
    });

    testWidgets('from the middle of a block to the middle of another, and '
        'back', (tester) async {
      final copies = Copies(tester);
      await tester.pumpWidget(view());
      for (final backwards in [false, true]) {
        final ends = [_startOf(tester, 'beta'), _endOf(tester, 'epsi')];
        await click(tester, _startOf(tester, 'zeta'));
        await _drag(tester, ends[backwards ? 1 : 0], ends[backwards ? 0 : 1]);
        await copyKeys(tester);
        expect(copies.last, 'beta\ngamma delta\nepsi');
      }
    });

    testWidgets('of code, between its lines', (tester) async {
      final copies = Copies(tester);
      await tester.pumpWidget(view());
      await _drag(tester, _startOf(tester, 'silon'), _endOf(tester, 'ze'));
      await copyKeys(tester);
      expect(copies.last, 'silon\nze');
    });

    testWidgets('widened by the keys into the next block', (tester) async {
      final copies = Copies(tester);
      await tester.pumpWidget(view());
      await _drag(tester, _startOf(tester, 'beta'), _endOf(tester, 'beta'));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      await copyKeys(tester);
      expect(copies.last, startsWith('beta\ngamma'));
      expect(copies.last, isNot(endsWith('\n')));
    });
  });

  group('readers and what is around them:', () {
    for (final (name, child, copied) in <(String, Widget, String)>[
      (
        'two readers one after the other',
        _column(const [MarkdownView('one'), MarkdownView('two')]),
        'one\ntwo',
      ),
      (
        'the app\'s words between two',
        _column(const [
          MarkdownView('one'),
          Text('words'),
          MarkdownView('two'),
        ]),
        'one\nwords\ntwo',
      ),
      (
        'the app\'s words before and after',
        _column(const [Text('one'), MarkdownView('words'), Text('two')]),
        'one\nwords\ntwo',
      ),
      (
        'slivers with the app\'s words between',
        const CustomScrollView(
          slivers: [
            SliverMarkdown('one'),
            SliverToBoxAdapter(child: Text('words')),
            SliverMarkdown('two'),
          ],
        ),
        'one\nwords\ntwo',
      ),
      (
        'two lists of their own',
        const Column(
          children: [
            Expanded(child: MarkdownView('one', scrolls: true)),
            Expanded(child: MarkdownView('two', scrolls: true)),
          ],
        ),
        'one\ntwo',
      ),
    ]) {
      testWidgets('$name, each on its lines', (tester) async {
        final copies = Copies(tester);
        await tester.pumpWidget(page(SelectionArea(child: child), bare: true));
        expect(await _all(tester, copies, 'one'), copied);
      });
    }

    testWidgets('a selection that stays in one reader ends with no line '
        'end', (tester) async {
      final copies = Copies(tester);
      await tester.pumpWidget(
        page(
          SelectionArea(
            child: _column(const [MarkdownView('one'), MarkdownView('two')]),
          ),
          bare: true,
        ),
      );
      expect(await dragCopy(tester, copies, prose('two')), 'two');
      await click(tester, const Offset(700, 500));
      expect(await dragCopy(tester, copies, prose('one')), 'one');
    });

    testWidgets('a picture of the app\'s, in its line', (tester) async {
      final copies = Copies(tester);
      await tester.pumpWidget(
        page(
          SelectionArea(
            child: MarkdownView(
              'a ![x](p.png) b\n\nc',
              picture: (context, address, alt) => const Text('pic'),
            ),
          ),
        ),
      );
      expect(await _all(tester, copies, 'a '), 'a pic b\nc');
    });

    testWidgets('nothing of a reader that wants no text selected', (
      tester,
    ) async {
      final copies = Copies(tester);
      await tester.pumpWidget(
        page(
          SelectionArea(
            child: _column(const [
              Text('above'),
              MarkdownView('words', selectableText: false),
            ]),
          ),
          bare: true,
        ),
      );
      expect(await _all(tester, copies, 'above'), 'above');
    });
  });

  for (final (name, middle, more) in [
    ('as the text grows', '- item', ' grows.\n\nAnd on'),
    ('when a definition reads one of them again', '[item][a]', '\n\n[a]: /x\n'),
  ]) {
    testWidgets('in an app\'s selection, what is selected stays $name', (
      tester,
    ) async {
      final copies = Copies(tester);
      Widget view(String text) =>
          page(SelectionArea(child: MarkdownView(text)));
      final text =
          'First one.\n\n$middle\n\nSecond one.\n\nThird one.\n\nFourth';
      await tester.pumpWidget(view(text));
      await dragOver(tester, prose('First one.'), prose('Second one.'));
      await tester.pumpWidget(view('$text$more'));
      await tester.pumpAndSettle();
      await copyKeys(tester);
      expect(copies.last, 'First one.\nitem\nSecond one.');
    });
  }

  for (final MapEntry(key: area, value: around) in _areas.entries) {
    testWidgets('$area asks for the selected text as it builds its menu', (
      tester,
    ) async {
      const answers = MethodChannel('flutter/processtext');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        answers,
        (_) async => {'share': 'Share'},
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          answers,
          null,
        ),
      );
      await tester.pumpWidget(page(around(const MarkdownView(_sample))));
      await tester.pumpAndSettle();
      tester
          .state<SelectableRegionState>(_region)
          .selectAll(SelectionChangedCause.toolbar);
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  for (final (name, asks, around) in <(String, bool, Widget Function(Widget))>[
    ('an app\'s plain container', false, (child) => child),
    (
      'an app\'s container that asks for its frames, in a scroll view',
      true,
      (child) => _column([child]),
    ),
  ]) {
    testWidgets('a text that stands still can be selected in $name', (
      tester,
    ) async {
      String? selected;
      await tester.pumpWidget(
        page(
          SelectionArea(
            onSelectionChanged: (content) => selected = content?.plainText,
            child: around(_Contained(asks: asks)),
          ),
        ),
      );
      // Only the frames that were asked for.
      await tester.pumpAndSettle();
      tester
          .state<SelectableRegionState>(_region)
          .selectAll(SelectionChangedCause.keyboard);
      await tester.pump();
      expect(selected, 'First\none');
    });
  }
}

/// The region of an area: caney's has one of its own kind.
final _region = find.byWidgetPredicate((widget) => widget is SelectableRegion);

/// An app's container around the reader; one that [asks] has Flutter draw the frame it is made known after.
class _Contained extends StatefulWidget {
  const _Contained({required this.asks});

  final bool asks;

  @override
  State<_Contained> createState() => _ContainedState();
}

class _ContainedState extends State<_Contained> {
  late final _delegate = widget.asks
      ? _Asking()
      : StaticSelectionContainerDelegate();

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SelectionContainer(
    delegate: _delegate,
    child: const MarkdownView('First\n\n- one'),
  );
}

class _Asking extends StaticSelectionContainerDelegate {
  @override
  void add(Selectable selectable) {
    super.add(selectable);
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  @override
  void didChangeSelectables() {
    super.didChangeSelectables();
    SchedulerBinding.instance.ensureVisualUpdate();
  }
}
