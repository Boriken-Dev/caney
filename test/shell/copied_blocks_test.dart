// What a selection over a chat copies: parts set apart with a line of the app's, and a long list copied whole, the
// rows that were never built too.
import 'package:caney/markdown.dart';
import 'package:caney/shell.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'text_support.dart';

final _desktop = TargetPlatformVariant.only(TargetPlatform.windows);

/// The two selections a part can be in: caney's own, and one an app has around everything.
final _areas = <String, Widget Function(Widget child)>{
  'in caney\'s area': (child) => SelectableTextArea(child: child),
  'in an app\'s own': (child) => SelectionArea(child: child),
};

Widget _page(Widget body) => MaterialApp(home: Scaffold(body: body));

/// A press just before [from]'s first glyph, dragged to just after [to]'s last one.
Future<void> _drag(WidgetTester tester, String from, String to) =>
    dragOver(tester, find.text(from), find.text(to));

/// Flutter's own copy, which an app's `SelectionArea` has, goes to the platform's clipboard as caney's does.
Future<String?> _copy(WidgetTester tester, Copies copies) async {
  await copyKeys(tester);
  return copies.last;
}

Widget _said(String who, List<String> lines) => CopiedBlock(
  head: who,
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [for (final line in lines) Text(line)],
  ),
);

/// A chat of [count] messages: what is drawn and what the app says of a message that is not are told apart.
class _Chat {
  _Chat(this.count);

  int count;
  final scroll = ScrollController();
  final grown = <int, String>{};
  int asked = 0;

  String drawn(int at) => 'row $at drawn${grown[at] ?? ''}';

  Widget list({bool reverse = false}) => CopiedList(
    count: count,
    textOf: (at) {
      asked++;
      return 'message $at${grown[at] ?? ''}';
    },
    headOf: (at) => at.isEven ? 'Ana' : 'Ben',
    child: ListView.builder(
      controller: scroll,
      reverse: reverse,
      itemCount: count,
      itemBuilder: (context, index) {
        final at = reverse ? count - 1 - index : index;
        return CopiedBlock.at(
          at,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 26),
            child: Align(alignment: Alignment.topLeft, child: Text(drawn(at))),
          ),
        );
      },
    ),
  );

  /// Every message there is, as a copy of them all writes it.
  String get whole => [
    for (var at = 0; at < count; at++)
      '${at.isEven ? 'Ana' : 'Ben'}\nmessage $at${grown[at] ?? ''}',
  ].join('\n\n');
}

/// The middle of the first glyphs of [text], from its start.
Offset _start(WidgetTester tester, String text) {
  final box = tester.getRect(find.text(text));
  return Offset(box.left + 1, box.center.dy);
}

Offset _end(WidgetTester tester, String text) {
  final box = tester.getRect(find.text(text));
  return Offset(box.right - 1, box.center.dy);
}

/// A mouse's drag from [from] that rests at the list's foot until it has scrolled for [frames].
Future<void> _dragDown(WidgetTester tester, Offset from, int frames) async {
  await tester.pumpAndSettle();
  final held = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await tester.pump();
  await held.moveBy(const Offset(30, 0));
  await tester.pump();
  await held.moveTo(const Offset(400, 620));
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  await held.moveTo(const Offset(400, 300));
  await tester.pumpAndSettle();
  await held.up();
  await tester.pumpAndSettle();
  await tester.pump(kDoubleTapTimeout);
}

List<int> _numbers(String text, RegExp of) => [
  for (final found in of.allMatches(text)) int.parse(found[1]!),
];

void main() {
  for (final MapEntry(key: where, value: area) in _areas.entries) {
    group(where, () {
      testWidgets('parts have a blank line between them, each its own line', (
        tester,
      ) async {
        final copies = Copies(tester);
        await tester.pumpWidget(
          _page(
            area(
              Column(
                children: [
                  _said('Ana', ['one', 'two']),
                  _said('Ben', ['three', 'four']),
                ],
              ),
            ),
          ),
        );
        await _drag(tester, 'one', 'four');
        expect(
          await _copy(tester, copies),
          'Ana\none\ntwo\n\nBen\nthree\nfour',
        );
        // Within one part it is the words alone.
        await click(tester, const Offset(700, 500));
        await _drag(tester, 'one', 'two');
        expect(await _copy(tester, copies), 'one\ntwo');
      }, variant: _desktop);

      testWidgets('a part without a head is set apart alone', (tester) async {
        final copies = Copies(tester);
        await tester.pumpWidget(
          _page(
            area(
              const Column(
                children: [
                  CopiedBlock(child: Text('one')),
                  CopiedBlock(child: Text('two')),
                  CopiedBlock(child: Text('three')),
                ],
              ),
            ),
          ),
        );
        await _drag(tester, 'one', 'three');
        expect(await _copy(tester, copies), 'one\n\ntwo\n\nthree');
      }, variant: _desktop);

      testWidgets('parts nest', (tester) async {
        final copies = Copies(tester);
        await tester.pumpWidget(
          _page(
            area(
              Column(
                children: [
                  const CopiedBlock(
                    head: 'Ana',
                    child: Column(
                      children: [
                        Text('words'),
                        CopiedBlock(head: 'Ran', child: Text('output')),
                        Text('after'),
                      ],
                    ),
                  ),
                  _said('Ben', ['reply']),
                ],
              ),
            ),
          ),
        );
        await _drag(tester, 'words', 'reply');
        expect(
          await _copy(tester, copies),
          'Ana\nwords\n\nRan\noutput\n\nafter\n\nBen\nreply',
        );
      }, variant: _desktop);

      testWidgets('a long list is copied whole by Select all', (tester) async {
        final copies = Copies(tester);
        final chat = _Chat(1000);
        await tester.pumpWidget(_page(area(chat.list())));
        await click(tester, _start(tester, chat.drawn(1)));
        await selectAllKeys(tester);
        expect(await _copy(tester, copies), chat.whole);
        // Scrolled away from where it was selected, the same.
        chat.scroll.jumpTo(20000);
        await tester.pumpAndSettle();
        expect(await _copy(tester, copies), chat.whole);
      }, variant: _desktop);

      testWidgets('a selection dragged on through a long list copies what is '
          'chosen of the ends and the app\'s text between', (tester) async {
        final copies = Copies(tester);
        final chat = _Chat(1000);
        await tester.pumpWidget(_page(area(chat.list())));
        await tester.pumpAndSettle();
        // From the fifth letter of the third message.
        // The first glyphs are fourteen wide each.
        await _dragDown(
          tester,
          _start(tester, chat.drawn(2)) + const Offset(56, 0),
          200,
        );
        final text = (await _copy(tester, copies))!;
        expect(text, startsWith('Ana\n2 drawn\n\nBen\nmessage 3\n\n'));
        final between = _numbers(text, RegExp(r'message (\d+)'));
        expect(between.length, greaterThan(20));
        expect(between, [for (var at = 3; at <= between.last; at++) at]);
        // The last one is what the pointer reached of it.
        expect(text.split('\n\n').last, contains('row ${between.last + 1} '));
      }, variant: _desktop);

      testWidgets('the ends stay what was chosen of them once they have '
          'scrolled away', (tester) async {
        final copies = Copies(tester);
        final chat = _Chat(1000);
        await tester.pumpWidget(_page(area(chat.list())));
        await _drag(tester, chat.drawn(1), chat.drawn(3));
        final chosen = 'Ben\nrow 1 drawn\n\nAna\nmessage 2\n\nBen\nrow 3 drawn';
        expect(await _copy(tester, copies), chosen);
        chat.scroll.jumpTo(30000);
        await tester.pumpAndSettle();
        expect(await _copy(tester, copies), chosen);
      }, variant: _desktop);

      testWidgets('within one message of a list it is the words alone', (
        tester,
      ) async {
        final copies = Copies(tester);
        final chat = _Chat(50);
        await tester.pumpWidget(_page(area(chat.list())));
        await _drag(tester, chat.drawn(1), chat.drawn(1));
        expect(await _copy(tester, copies), 'row 1 drawn');
      }, variant: _desktop);

      testWidgets('after a selection made anew Select all is over', (
        tester,
      ) async {
        final copies = Copies(tester);
        final chat = _Chat(200);
        await tester.pumpWidget(_page(area(chat.list())));
        await click(tester, _start(tester, chat.drawn(1)));
        await selectAllKeys(tester);
        expect(await _copy(tester, copies), chat.whole);
        await _drag(tester, chat.drawn(3), chat.drawn(3));
        expect(await _copy(tester, copies), 'row 3 drawn');
        await selectAllKeys(tester);
        await click(tester, _start(tester, chat.drawn(2)));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await click(tester, _end(tester, chat.drawn(3)));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        expect(
          await _copy(tester, copies),
          'Ana\nrow 2 drawn\n\nBen\nrow 3 drawn',
        );
      }, variant: _desktop);

      testWidgets('a list built from its foot is copied in reading order', (
        tester,
      ) async {
        final copies = Copies(tester);
        final chat = _Chat(100);
        await tester.pumpWidget(_page(area(chat.list(reverse: true))));
        await click(tester, _start(tester, chat.drawn(98)));
        await selectAllKeys(tester);
        expect(await _copy(tester, copies), chat.whole);
        await click(tester, const Offset(700, 100));
        await _drag(tester, chat.drawn(97), chat.drawn(99));
        expect(
          await _copy(tester, copies),
          'Ben\nrow 97 drawn\n\nAna\nmessage 98\n\nBen\nrow 99 drawn',
        );
      }, variant: _desktop);

      testWidgets('a chat that grows keeps what is selected, and asks for no '
          'message\'s text meanwhile', (tester) async {
        final copies = Copies(tester);
        final chat = _Chat(1000);
        late StateSetter grow;
        await tester.pumpWidget(
          _page(
            area(
              StatefulBuilder(
                builder: (context, set) {
                  grow = set;
                  return chat.list();
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        chat.scroll.jumpTo(chat.scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
        chat.scroll.jumpTo(chat.scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
        await _drag(tester, chat.drawn(997), chat.drawn(998));
        const chosen = 'Ben\nrow 997 drawn\n\nAna\nrow 998 drawn';
        expect(await _copy(tester, copies), chosen);
        chat.asked = 0;
        for (var i = 0; i < 90; i++) {
          grow(() {
            chat.grown[999] = '${chat.grown[999] ?? ''} and more';
            if (i % 30 == 29) chat.count++;
          });
          await tester.pump(const Duration(milliseconds: 33));
          chat.scroll.jumpTo(chat.scroll.position.maxScrollExtent);
        }
        expect(chat.asked, 0);
        expect(await _copy(tester, copies), chosen);
        await selectAllKeys(tester);
        expect(await _copy(tester, copies), chat.whole);
      }, variant: _desktop);
    });
  }

  testWidgets('what stands before the parts is on a line of its own', (
    tester,
  ) async {
    final copies = Copies(tester);
    await tester.pumpWidget(
      _page(
        SelectableTextArea(
          child: Column(
            children: [
              const Text('title'),
              _said('Ana', ['one']),
              const Text('end'),
            ],
          ),
        ),
      ),
    );
    await _drag(tester, 'title', 'end');
    expect(await _copy(tester, copies), 'title\n\nAna\none\n\nend');
    await click(tester, const Offset(700, 500));
    // The part is all of what is chosen but for the title: its head is written.
    await _drag(tester, 'title', 'one');
    expect(await _copy(tester, copies), 'title\n\nAna\none');
  }, variant: _desktop);

  testWidgets('the menu\'s Select all and Copy have the whole list', (
    tester,
  ) async {
    final copies = Copies(tester);
    final chat = _Chat(300);
    await tester.pumpWidget(_page(SelectableTextArea(child: chat.list())));
    await tester.pumpAndSettle();
    await tester.tapAt(
      _start(tester, chat.drawn(1)) + const Offset(20, 0),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    await tester.tapAt(
      _start(tester, chat.drawn(2)) + const Offset(20, 0),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(copies.last, chat.whole);
  }, variant: _desktop);

  for (final MapEntry(key: where, value: area) in _areas.entries) {
    testWidgets('a message of Markdown as a sliver is one part, $where', (
      tester,
    ) async {
      final copies = Copies(tester);
      const messages = ['first\n\n- one\n- two', 'second', 'last\n\nwords'];
      await tester.pumpWidget(
        _page(
          area(
            CopiedList(
              count: messages.length,
              textOf: (at) => plainMarkdown(messages[at]),
              headOf: (at) => 'n$at',
              child: CustomScrollView(
                slivers: [
                  for (final (at, message) in messages.indexed) ...[
                    SliverToBoxAdapter(
                      child: CopiedBlock.at(at, child: Text('by $at')),
                    ),
                    SliverMarkdown(message, copiedAt: at),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
      await dragOver(
        tester,
        find.text('by 0'),
        find.textContaining('words', findRichText: true),
      );
      expect(
        await _copy(tester, copies),
        'n0\nby 0\nfirst\none\ntwo\n\n'
        'n1\n${plainMarkdown(messages[1])}\n\n'
        'n2\nby 2\nlast\nwords',
      );
    }, variant: _desktop);
  }

  group('an app\'s own selection on a page that stands still', () {
    testWidgets('takes parts in parts', (tester) async {
      final copies = Copies(tester);
      await tester.pumpWidget(
        _page(
          const SelectionArea(
            child: SingleChildScrollView(
              child: CopiedBlock(
                child: CopiedBlock(
                  child: CopiedBlock(
                    child: CopiedBlock(
                      child: Column(children: [Text('one'), Text('two')]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      // Draws only the frames that were asked for.
      await _drag(tester, 'one', 'two');
      expect(await _copy(tester, copies), 'one\ntwo');
    }, variant: _desktop);
  });

  for (final (name, room) in [('in its room', 20.0), ('moving', null)]) {
    testWidgets(
      'what arrives in a part before the last one chosen is taken in, '
      '$name',
      (tester) async {
        final copies = Copies(tester);
        Widget page({required bool more}) => _page(
          SelectionArea(
            child: CopiedBlock(
              child: Column(
                children: [
                  const Text('one'),
                  SizedBox(
                    height: room,
                    child: more ? const Text('two') : null,
                  ),
                  const Text('three', key: ValueKey('three')),
                  const Text('four', key: ValueKey('four')),
                ],
              ),
            ),
          ),
        );
        await tester.pumpWidget(page(more: false));
        await _drag(tester, 'one', 'four');
        await tester.pumpWidget(page(more: true));
        await tester.pumpAndSettle();
        expect(await _copy(tester, copies), 'one\ntwo\nthree\nfour');
      },
      variant: _desktop,
    );
  }

  for (final (what, from, to, wanted, byWords) in [
    (
      'in it',
      'first words',
      'second words',
      'first words\nsecond words',
      false,
    ),
    (
      'from the message before into it',
      'row 38',
      'second words',
      'n38\nrow 38\n\nn39\nfirst words\nsecond words',
      false,
    ),
    ('in the paragraph that grows', 'go', 'go', null, true),
    ('a word of it taken by two clicks', 'go', 'go', null, true),
  ]) {
    testWidgets(
      'what is chosen stays as the last message grows, followed, $what',
      (tester) async {
        final copies = Copies(tester);
        final scroll = ScrollController();
        var more = 0;
        late StateSetter grow;
        String said() => byWords
            ? ['first words', 'go${' and on' * more}'].join('\n\n')
            : [
                'first words',
                'second words',
                'third words',
                for (var i = 0; i < more; i++) 'more words $i',
              ].join('\n\n');
        await tester.pumpWidget(
          _page(
            SelectableTextArea(
              child: CopiedList(
                count: 40,
                textOf: (at) => 'message $at',
                headOf: (at) => 'n$at',
                child: StatefulBuilder(
                  builder: (context, set) {
                    grow = set;
                    return ListView.builder(
                      controller: scroll,
                      itemCount: 40,
                      itemBuilder: (context, at) => CopiedBlock.at(
                        at,
                        child: at < 39 ? Text('row $at') : MarkdownView(said()),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        Future<void> follow() async {
          scroll.jumpTo(scroll.position.maxScrollExtent);
          await tester.pumpAndSettle();
        }

        await tester.pumpAndSettle();
        await follow();
        await follow();
        Finder words(String text) =>
            find.textContaining(text, findRichText: true);
        if (what.endsWith('two clicks')) {
          final line = tester.getRect(words('go').last);
          final at = Offset(line.left + 5, line.center.dy);
          await tester.tapAt(at, kind: PointerDeviceKind.mouse);
          await tester.pump(const Duration(milliseconds: 80));
          await tester.tapAt(at, kind: PointerDeviceKind.mouse);
          await tester.pumpAndSettle();
        } else if (byWords) {
          // The first word of the line alone.
          final line = tester.getRect(words('go').last);
          final held = await tester.startGesture(
            Offset(line.left + 1, line.center.dy),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
          await held.moveBy(const Offset(27, 0));
          await tester.pump();
          await held.up();
          await tester.pumpAndSettle();
        } else {
          await dragOver(tester, words(from), words(to));
        }
        final chosen = wanted ?? 'go';
        expect(await _copy(tester, copies), chosen);
        for (var i = 0; i < 90; i++) {
          grow(() => more++);
          await tester.pump(const Duration(milliseconds: 33));
          scroll.jumpTo(scroll.position.maxScrollExtent);
        }
        await tester.pumpAndSettle();
        expect(await _copy(tester, copies), chosen);
      },
      variant: _desktop,
    );
  }
  testWidgets(
    'a new last text of a long part is placed without looking at each',
    (tester) async {
      await tester.pumpWidget(
        _page(
          const SelectionArea(child: CopiedBlock(child: SizedBox.expand())),
        ),
      );
      final part =
          tester
                  .widget<SelectionContainer>(
                    find.descendant(
                      of: find.byType(CopiedBlock),
                      matching: find.byType(SelectionContainer),
                    ),
                  )
                  .delegate!
              as MultiSelectableSelectionContainerDelegate;
      final looked = <int>[];
      final texts = [for (var i = 0; i < 200; i++) _Text(i, looked)];
      texts.forEach(part.add);
      await tester.pumpAndSettle();
      looked.clear();
      final last = _Text(200, looked);
      part.add(last);
      await tester.pumpAndSettle();
      expect(part.selectables.last, last);
      expect(looked.length, lessThan(20));
      for (final text in [...texts, last]) {
        part.remove(text);
      }
      await tester.pumpAndSettle();
    },
  );

  testWidgets('a part with no selection around it is only its child', (
    tester,
  ) async {
    await tester.pumpWidget(
      _page(const CopiedBlock(head: 'Ana', child: Text('one'))),
    );
    expect(find.text('one'), findsOneWidget);
    expect(find.byType(SelectionContainer), findsNothing);
  });
}

/// A text as a selection knows it, the [at]th down a page, which notes each time it is asked where it is.
class _Text extends ChangeNotifier with Selectable {
  _Text(this.at, this.looked);

  final int at;
  final List<int> looked;

  @override
  Matrix4 getTransformTo(RenderObject? ancestor) {
    looked.add(at);
    return Matrix4.translationValues(0, at * 2, 0);
  }

  @override
  Size get size => const Size(10, 1);

  @override
  List<Rect> get boundingBoxes => [Offset.zero & size];

  @override
  SelectionGeometry get value =>
      const SelectionGeometry(status: SelectionStatus.none, hasContent: true);

  @override
  int get contentLength => 1;

  @override
  SelectedContent? getSelectedContent() => null;

  @override
  SelectedContentRange? getSelection() => null;

  @override
  SelectionResult dispatchSelectionEvent(SelectionEvent event) =>
      SelectionResult.none;

  @override
  void pushHandleLayers(LayerLink? startHandle, LayerLink? endHandle) {}
}
