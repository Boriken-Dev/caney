// Where text that can be selected meets what is out of sight, another pointer, a menu, a window that moves and a
// direction that runs the other way.
import 'package:caney/caney.dart';
// ignore: implementation_imports
import 'package:caney/src/shell/selectable_text_area.dart'
    show regionRecognizers;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';
import 'text_support.dart';

final _desktop = TargetPlatformVariant.only(TargetPlatform.windows);
final _phone = TargetPlatformVariant.only(TargetPlatform.android);

/// A second view, whose scenes and semantics go nowhere.
class _SecondView extends TestFlutterView {
  _SecondView(TestFlutterView view)
    : super(
        view: view,
        platformDispatcher: view.platformDispatcher,
        display: view.display,
      );

  @override
  int get viewId => 100;

  @override
  void render(Object scene, {Size? size}) {}

  @override
  void updateSemantics(Object update) {}
}

Widget _frame(Widget main, {ShellPanel? right, ShellLayout? layout}) =>
    ShellFrame(
      layout: layout ?? ShellLayout(),
      right: right,
      sections: [
        AppSection(
          id: 'first',
          label: 'First',
          icon: Icons.circle_outlined,
          main: (_) => main,
        ),
      ],
    );

Widget _lines(String name, [int count = 3]) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [for (var i = 1; i <= count; i++) Text('$name line $i')],
);

Widget _page(Widget child, {TextDirection direction = TextDirection.ltr}) =>
    host(Scaffold(body: child), direction: direction);

/// What Ctrl+A and Ctrl+C take, from the part that holds [from].
Future<String?> _all(WidgetTester tester, Copies copies, Finder from) async {
  await click(tester, tester.getCenter(from));
  await selectAllKeys(tester);
  final before = copies.all.length;
  await copyKeys(tester);
  return copies.all.length == before ? null : copies.last;
}

bool _isSelected(WidgetTester tester, String words) => tester
    .renderObject<RenderParagraph>(
      find.descendant(
        of: find.text(words, skipOffstage: false),
        matching: find.byType(RichText, skipOffstage: false),
      ),
    )
    .selections
    .any((selection) => !selection.isCollapsed);

Finder get _toolbar => find.byType(AdaptiveTextSelectionToolbar);

/// A `RichText` that registers itself, as Flutter's documentation says to make one selectable.
Widget _raw(String words) => Builder(
  builder: (context) => RichText(
    text: TextSpan(
      text: words,
      style: const TextStyle(color: Color(0xff000000)),
    ),
    selectionRegistrar: SelectionContainer.maybeOf(context),
    selectionColor: const Color(0x440000ff),
  ),
);

/// A selection of the app's own that copies other words than it shows.
class _Redacted extends StatefulWidget {
  const _Redacted({required this.child});

  final Widget child;

  @override
  State<_Redacted> createState() => _RedactedState();
}

class _RedactedState extends State<_Redacted> {
  final _words = _RedactedWords();

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SelectionContainer(delegate: _words, child: widget.child);
}

class _RedactedWords extends StaticSelectionContainerDelegate {
  @override
  SelectedContent? getSelectedContent() => super.getSelectedContent() == null
      ? null
      : const SelectedContent(plainText: 'redacted');
}

/// Says each time it is asked whether it paints its child: what looks for hidden text asks.
class _Asked extends SingleChildRenderObjectWidget {
  const _Asked({required this.asked, super.child});

  final VoidCallback asked;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderAsked(asked);
}

class _RenderAsked extends RenderProxyBox {
  _RenderAsked(this.asked);

  final VoidCallback asked;

  @override
  bool paintsChild(RenderObject child) {
    asked();
    return true;
  }
}

/// How far a finger that rests on the words and then pinches them zooms.
Future<double> _pinched(WidgetTester tester, {required bool on}) async {
  final zoom = TransformationController();
  addTearDown(zoom.dispose);
  setSize(tester, 900);
  final viewer = InteractiveViewer(
    transformationController: zoom,
    child: const Center(child: Text('a label on the map')),
  );
  await tester.pumpWidget(
    _page(on ? SelectableTextArea(child: viewer) : viewer),
  );
  await tester.pumpAndSettle();
  final at = tester.getCenter(find.text('a label on the map'));
  final one = await tester.startGesture(at - const Offset(20, 0));
  await tester.pump(const Duration(milliseconds: 700));
  final two = await tester.startGesture(at + const Offset(20, 0));
  for (var i = 0; i < 5; i++) {
    await one.moveBy(const Offset(-10, 0));
    await two.moveBy(const Offset(10, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await one.up();
  await two.up();
  await tester.pumpAndSettle();
  await tester.pumpWidget(const SizedBox());
  return zoom.value.getMaxScaleOnAxis();
}

/// How much of 30 pixels an app's `onScaleUpdate` on words hears of a finger, at once or after it rested.
Future<double> _panned(
  WidgetTester tester, {
  required bool on,
  required Duration rest,
}) async {
  var dx = 0.0;
  setSize(tester, 900);
  final canvas = GestureDetector(
    onScaleUpdate: (details) => dx += details.focalPointDelta.dx,
    child: const ColoredBox(
      color: Color(0xffdddddd),
      child: Padding(padding: EdgeInsets.all(60), child: Text('on a canvas')),
    ),
  );
  await tester.pumpWidget(
    _page(Center(child: on ? SelectableTextArea(child: canvas) : canvas)),
  );
  await tester.pumpAndSettle();
  final finger = await tester.startGesture(
    tester.getCenter(find.text('on a canvas')),
  );
  await tester.pump(rest);
  for (var i = 0; i < 3; i++) {
    await finger.moveBy(const Offset(10, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await finger.up();
  await tester.pumpAndSettle();
  await tester.pumpWidget(const SizedBox());
  return dx;
}

/// Selects from the first of [rows] through a scroll to one far down, and gives back what is copied.
Future<List<String>> _throughAScroll(
  WidgetTester tester,
  Widget list,
  Copies copies,
) async {
  setSize(tester, 900, 400);
  await tester.pumpWidget(_page(SelectableTextArea(child: list)));
  await tester.pumpAndSettle();
  final held = await tester.startGesture(
    tester.getRect(find.text('name 0')).centerLeft + const Offset(1, 0),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  final end = tester.getRect(find.text('size 3')).centerRight;
  await held.moveTo(end - const Offset(1, 0));
  await tester.pump();
  final position = tester
      .stateList<ScrollableState>(find.byType(Scrollable))
      .last
      .position;
  for (var i = 1; i <= 8; i++) {
    position.jumpTo(i * 100);
    await tester.pumpAndSettle();
    await held.moveBy(Offset(0, i.isEven ? 1 : -1));
    await tester.pumpAndSettle();
  }
  await held.up();
  await tester.pumpAndSettle();
  await copyKeys(tester);
  return copies.last!.split('\n');
}

void main() {
  testWidgets('rows selected and then scrolled out of sight are still a line '
      'each', (tester) async {
    final copies = Copies(tester);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    setSize(tester, 900, 400);
    await tester.pumpWidget(
      _page(
        SelectableTextArea(
          child: ListView.builder(
            controller: scroll,
            itemCount: 200,
            itemBuilder: (_, i) => Row(
              children: [
                Text('name $i'),
                const SizedBox(width: 24),
                Text('size $i'),
              ],
            ),
          ),
        ),
      ),
    );
    await dragOver(tester, find.text('name 0'), find.text('size 2'));
    scroll.jumpTo(2000);
    await tester.pumpAndSettle();
    await copyKeys(tester);
    expect(copies.last, 'name 0\tsize 0\nname 1\tsize 1\nname 2\tsize 2');
  }, variant: _desktop);

  group('a line each, selected through a scroll:', () {
    final cells = [for (var i = 0; i < 200; i++) i];
    Widget row(int i) => Row(
      children: [Text('name $i'), const SizedBox(width: 24), Text('size $i')],
    );
    for (final (name, list) in <(String, Widget)>[
      (
        'a table',
        ItemTable<int>(
          rows: cells,
          rowId: (i) => '$i',
          columns: [
            ItemColumn(
              id: 'name',
              label: 'Name',
              cell: (_, i) => Text('name $i'),
            ),
            ItemColumn(
              id: 'size',
              label: 'Size',
              cell: (_, i) => Text('size $i'),
            ),
          ],
        ),
      ),
      (
        'a built list',
        ListView.builder(itemCount: 200, itemBuilder: (_, i) => row(i)),
      ),
      (
        'a list of one height',
        ListView.builder(
          itemCount: 200,
          itemExtent: 28,
          itemBuilder: (_, i) => row(i),
        ),
      ),
    ]) {
      testWidgets(name, (tester) async {
        final lines = await _throughAScroll(tester, list, Copies(tester));
        expect(lines.length, greaterThan(20));
        final last = lines.removeLast();
        expect(
          lines.where(
            (line) => !RegExp(r'^name (\d+)\tsize \1$').hasMatch(line),
          ),
          isEmpty,
        );
        // The drag may end inside the last word.
        expect(last, matches(RegExp(r'^name \d+(\tsize \d*)?$')));
      }, variant: _desktop);
    }
  });

  group('the words of each piece are its own', () {
    testWidgets('a right to left table of numbers', (tester) async {
      final copies = Copies(tester);
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          ItemTable<(String, String)>(
            rows: const [('1', '12'), ('2', '20')],
            rowId: (row) => row.$1,
            columns: [
              ItemColumn(id: 'id', label: 'Id', cell: (_, row) => Text(row.$1)),
              ItemColumn(
                id: 'count',
                label: 'Count',
                cell: (_, row) => Text(row.$2),
              ),
            ],
          ),
          direction: TextDirection.rtl,
        ),
      );
      expect(
        await _all(tester, copies, find.text('Id')),
        'Id\tCount\n1\t12\n2\t20',
      );
    }, variant: _desktop);

    testWidgets('a list the other way up, of words that begin alike', (
      tester,
    ) async {
      final copies = Copies(tester);
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          SelectableTextArea(
            child: ListView(
              reverse: true,
              children: const [
                Text('ok'),
                Text('okay'),
                Text('no'),
                Text('not now'),
              ],
            ),
          ),
        ),
      );
      expect(
        await _all(tester, copies, find.text('no')),
        'not now\nno\nokay\nok',
      );
    }, variant: _desktop);

    testWidgets('a RichText that registers by itself, hidden or not', (
      tester,
    ) async {
      final copies = Copies(tester);
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          SelectableTextArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _raw('left'),
                    const SizedBox(width: 24),
                    _raw('right'),
                  ],
                ),
                _raw('below'),
                Offstage(child: _raw('hidden')),
                Opacity(opacity: 0, child: _raw('faded')),
              ],
            ),
          ),
        ),
      );
      final first = find.byType(RichText).first;
      expect(await _all(tester, copies, first), 'left\tright\nbelow');
    }, variant: _desktop);

    testWidgets('a selection of the app\'s own that says other words', (
      tester,
    ) async {
      final copies = Copies(tester);
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          const SelectableTextArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('seen words'),
                _Redacted(child: Text('a secret')),
              ],
            ),
          ),
        ),
      );
      expect(
        await _all(tester, copies, find.text('seen words')),
        'seen words\nredacted',
      );
    }, variant: _desktop);
  });

  testWidgets('what is shown again is selected by the next drag', (
    tester,
  ) async {
    final copies = Copies(tester);
    late StateSetter set;
    var shown = 0;
    setSize(tester, 900);
    await tester.pumpWidget(
      _page(
        SelectableTextArea(
          child: StatefulBuilder(
            builder: (_, setState) {
              set = setState;
              return IndexedStack(
                index: shown,
                children: [_lines('front'), _lines('back')],
              );
            },
          ),
        ),
      ),
    );
    for (final (index, name) in [(0, 'front'), (1, 'back'), (0, 'front')]) {
      set(() => shown = index);
      expect(
        await dragCopy(
          tester,
          copies,
          find.text('$name line 1'),
          find.text('$name line 3'),
        ),
        '$name line 1\n$name line 2\n$name line 3',
      );
    }
  }, variant: _desktop);

  // Nothing clears the selection there is before a finger's hold.
  testWidgets('what is shown again is selected by the next held finger', (
    tester,
  ) async {
    Copies(tester);
    late StateSetter set;
    var shown = 0;
    setSize(tester, 500);
    await tester.pumpWidget(
      _page(
        SelectableTextArea(
          child: StatefulBuilder(
            builder: (_, setState) {
              set = setState;
              return IndexedStack(
                index: shown,
                children: [_lines('front'), _lines('back')],
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final (index, name) in [(0, 'front'), (1, 'back'), (0, 'front')]) {
      set(() => shown = index);
      await tester.pumpAndSettle();
      await tester.longPress(find.text('$name line 2'));
      await tester.pumpAndSettle();
      expect(_isSelected(tester, '$name line 2'), isTrue, reason: name);
    }
  }, variant: _phone);

  testWidgets('after a click on words, a frame looks for nothing hidden', (
    tester,
  ) async {
    var asked = 0;
    setSize(tester, 900);
    await tester.pumpWidget(
      _page(
        SelectableTextArea(
          child: Column(
            children: [
              const Text('some words'),
              Offstage(
                child: _Asked(
                  asked: () => asked++,
                  child: const Text('hidden words'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await click(tester, tester.getCenter(find.text('some words')));
    asked = 0;
    for (var i = 0; i < 20; i++) {
      tester.binding.scheduleFrame();
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(asked, 0);
  }, variant: _desktop);

  group('zoomed and panned from its words', () {
    testWidgets('a pinch after a finger rested there', (tester) async {
      final off = await _pinched(tester, on: false);
      expect(off, greaterThan(2));
      expect(await _pinched(tester, on: true), moreOrLessEquals(off));
    }, variant: _phone);

    for (final (name, rest) in [
      ('at once', Duration.zero),
      ('after a rest', const Duration(milliseconds: 700)),
    ]) {
      testWidgets('one finger, $name', (tester) async {
        final off = await _panned(tester, on: false, rest: rest);
        expect(off, greaterThan(0));
        expect(await _panned(tester, on: true, rest: rest), off);
      }, variant: _phone);
    }
  });

  testWidgets('a Shift press on words is heard by an app\'s tap around', (
    tester,
  ) async {
    var taps = 0;
    setSize(tester, 900);
    await tester.pumpWidget(
      _page(
        GestureDetector(
          onTap: () => taps++,
          child: SelectableTextArea(child: _lines('some')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await click(tester, tester.getCenter(find.text('some line 2')));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(taps, 1);
  }, variant: _desktop);

  testWidgets('a click and then a Shift click select what is between', (
    tester,
  ) async {
    final copies = Copies(tester);
    setSize(tester, 900);
    await tester.pumpWidget(_page(SelectableTextArea(child: _lines('some'))));
    await tester.pumpAndSettle();
    await click(
      tester,
      tester.getRect(find.text('some line 1')).centerLeft + const Offset(1, 0),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await click(
      tester,
      tester.getRect(find.text('some line 2')).centerRight - const Offset(1, 0),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await copyKeys(tester);
    expect(copies.last, 'some line 1\nsome line 2');
  }, variant: _desktop);

  group('the settings of appearance', () {
    for (final (name, width, locked) in [
      ('with tiles', 900.0, null),
      ('narrow, with a menu, the mode set', 300.0, ThemeMode.dark),
    ]) {
      testWidgets('$name: the rows\' words are copied and no control\'s', (
        tester,
      ) async {
        final copies = Copies(tester);
        final appearance = Appearance(
          looks: [BasicLooks.neutral, BasicLooks.paper],
          words: const WordPack(strings: {'en': {}, 'es': {}}),
          lockedMode: locked,
        );
        addTearDown(appearance.dispose);
        setSize(tester, width);
        await tester.pumpWidget(
          _page(
            SingleChildScrollView(
              child: AppearanceSettings(
                appearance: appearance,
                modeNote: const Text('From this computer'),
              ),
            ),
          ),
        );
        final words = appearance.words;
        final copied = await _all(
          tester,
          copies,
          find.text(words('appearance.title')),
        );
        expect(copied!.split(RegExp('[\n\t]')), [
          words('appearance.title'),
          words('appearance.look'),
          words('appearance.mode'),
          if (locked != null) words('appearance.locked'),
          'From this computer',
          words('appearance.language'),
        ]);
      }, variant: _desktop);
    }

    testWidgets('a symbol that is a letter is a picture, and not copied', (
      tester,
    ) async {
      final copies = Copies(tester);
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          AppWordsScope(
            words: AppWords(
              'en',
              app: WordPack(symbols: const {'prompt': WordSymbol.glyph('>')}),
            ),
            child: const SelectableTextArea(
              child: Row(children: [AppSymbol('prompt'), Text('a command')]),
            ),
          ),
        ),
      );
      expect(await _all(tester, copies, find.text('a command')), 'a command');
    }, variant: _desktop);
  });

  testWidgets(
    'words under the other side of a look: its menu and its colour',
    (tester) async {
      setSize(tester, 900);
      await tester.pumpWidget(
        MaterialApp(
          theme: BasicLooks.paper.theme(Brightness.light),
          home: Scaffold(
            body: LookSideOf(
              look: BasicLooks.paper,
              brightness: Brightness.dark,
              child: Material(child: SelectableTextArea(child: _lines('dark'))),
            ),
          ),
        ),
      );
      await dragOver(tester, find.text('dark line 1'));
      final held = await tester.startGesture(
        tester.getCenter(find.text('dark line 1')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await held.up();
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(_toolbar)).brightness, Brightness.dark);
      final dark = BasicLooks.paper.theme(Brightness.dark).textSelectionTheme;
      expect(
        tester
            .widget<RichText>(
              find.descendant(
                of: find.text('dark line 1'),
                matching: find.byType(RichText),
              ),
            )
            .selectionColor,
        dark.selectionColor,
      );
    },
    variant: _desktop,
    skip: kIsWeb,
  );

  group('text nobody can see is neither selected nor copied', () {
    testWidgets('a page covered by another, and back when it is uncovered', (
      tester,
    ) async {
      final copies = Copies(tester);
      final pages = GlobalKey<NavigatorState>();
      setSize(tester, 900);
      await tester.pumpWidget(
        host(
          _frame(
            Navigator(
              key: pages,
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => Material(child: _lines('covered')),
              ),
            ),
          ),
        ),
      );
      pages.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => Material(child: _lines('top'))),
      );
      await tester.pumpAndSettle();
      expect(
        await dragCopy(
          tester,
          copies,
          find.text('top line 1'),
          find.text('top line 3'),
        ),
        'top line 1\ntop line 2\ntop line 3',
      );
      expect(
        await _all(tester, copies, find.text('top line 1')),
        'top line 1\ntop line 2\ntop line 3',
      );
      pages.currentState!.pop();
      await tester.pumpAndSettle();
      expect(
        await _all(tester, copies, find.text('covered line 1')),
        'covered line 1\ncovered line 2\ncovered line 3',
      );
    }, variant: _desktop);

    testWidgets('the children of a stack that shows one', (tester) async {
      final copies = Copies(tester);
      late StateSetter set;
      var shown = 0;
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          SelectableTextArea(
            child: StatefulBuilder(
              builder: (_, setState) {
                set = setState;
                return IndexedStack(
                  index: shown,
                  children: [_lines('front'), _lines('back')],
                );
              },
            ),
          ),
        ),
      );
      expect(
        await dragCopy(
          tester,
          copies,
          find.text('front line 1'),
          find.text('front line 3'),
        ),
        'front line 1\nfront line 2\nfront line 3',
      );
      expect(
        await _all(tester, copies, find.text('front line 1')),
        'front line 1\nfront line 2\nfront line 3',
      );
      set(() => shown = 1);
      await tester.pumpAndSettle();
      expect(
        await _all(tester, copies, find.text('back line 1')),
        'back line 1\nback line 2\nback line 3',
      );
    }, variant: _desktop);

    for (final (name, hidden) in <(String, Widget)>[
      ('offstage', const Offstage(child: Text('hidden words'))),
      (
        'kept while not visible',
        const Visibility(
          visible: false,
          maintainState: true,
          child: Text('hidden words'),
        ),
      ),
      (
        'not visible, its size kept',
        const Visibility.maintain(visible: false, child: Text('hidden words')),
      ),
      ('of no opacity', const Opacity(opacity: 0, child: Text('hidden words'))),
    ]) {
      testWidgets('what is $name', (tester) async {
        final copies = Copies(tester);
        setSize(tester, 900);
        await tester.pumpWidget(
          _page(
            SelectableTextArea(
              child: Column(children: [const Text('seen words'), hidden]),
            ),
          ),
        );
        expect(
          await _all(tester, copies, find.text('seen words')),
          'seen words',
        );
      }, variant: _desktop);
    }

    testWidgets('what is hidden in a row of a list is not copied', (
      tester,
    ) async {
      final copies = Copies(tester);
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          SelectableTextArea(
            child: ListView(
              children: const [
                Text('first row'),
                IndexedStack(
                  children: [Text('second row'), Text('hidden words')],
                ),
                Text('third row'),
              ],
            ),
          ),
        ),
      );
      expect(
        await _all(tester, copies, find.text('first row')),
        'first row\nsecond row\nthird row',
      );
    }, variant: _desktop);

    testWidgets('the entries of an open menu of the app\'s', (tester) async {
      final copies = Copies(tester);
      final menu = MenuController();
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          SelectableTextArea(
            child: MenuAnchor(
              controller: menu,
              menuChildren: [
                MenuItemButton(
                  onPressed: () {},
                  child: const Text('menu entry'),
                ),
              ],
              child: const Text('seen words'),
            ),
          ),
        ),
      );
      await click(tester, tester.getCenter(find.text('seen words')));
      menu.open();
      await tester.pumpAndSettle();
      await selectAllKeys(tester);
      expect(_isSelected(tester, 'seen words'), isTrue);
      expect(_isSelected(tester, 'menu entry'), isFalse);
      await copyKeys(tester);
      expect(copies.last, 'seen words');
    }, variant: _desktop);
  });

  // A browser shows its own menu.
  testWidgets('a finger down on a canvas is heard at once', (tester) async {
    var downs = 0;
    setSize(tester, 900);
    await tester.pumpWidget(
      host(
        _frame(
          // Downs alone: with nothing else after the press, it is heard before Flutter's own wait is over.
          GestureDetector(
            onTapDown: (_) => downs++,
            child: const ColoredBox(
              key: ValueKey('canvas'),
              color: Color(0xff808080),
              child: SizedBox.square(dimension: 300),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final held = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('canvas'))),
    );
    await tester.pump(const Duration(milliseconds: 20));
    expect(downs, 1);
    await held.up();
  }, variant: _phone);

  group('the menu of the right button', () {
    Future<TestGesture> held(WidgetTester tester, Finder on) async {
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(
        tester.getCenter(on),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await tester.pump(const Duration(milliseconds: 200));
      return gesture;
    }

    testWidgets(
      'opens as the button comes up, over words',
      (tester) async {
        setSize(tester, 900);
        await tester.pumpWidget(
          _page(SelectableTextArea(child: _lines('some'))),
        );
        final button = await held(tester, find.text('some line 1'));
        expect(_toolbar, findsNothing);
        await button.up();
        await tester.pumpAndSettle();
        expect(_toolbar, findsOneWidget);
      },
      variant: _desktop,
      skip: kIsWeb,
    );

    testWidgets('does not open over a picture with no words', (tester) async {
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          SelectableTextArea(
            child: Column(
              children: [
                _lines('some'),
                const ColoredBox(
                  key: ValueKey('picture'),
                  color: Color(0xff808080),
                  child: SizedBox.square(dimension: 200),
                ),
              ],
            ),
          ),
        ),
      );
      final button = await held(tester, find.byKey(const ValueKey('picture')));
      await button.up();
      await tester.pumpAndSettle();
      expect(_toolbar, findsNothing);
    }, variant: _desktop);

    for (final (name, outside) in [('on the words', false), ('around', true)]) {
      testWidgets('leaves the press to a detector of the app\'s $name', (
        tester,
      ) async {
        var taken = 0;
        setSize(tester, 900);
        Widget detector(Widget child) =>
            GestureDetector(onSecondaryTapUp: (_) => taken++, child: child);
        final area = SelectableTextArea(
          child: outside
              ? _lines('some')
              : Column(children: [detector(const Text('some line 1'))]),
        );
        await tester.pumpWidget(_page(outside ? detector(area) : area));
        final button = await held(tester, find.text('some line 1'));
        await button.up();
        await tester.pumpAndSettle();
        expect(taken, 1);
        expect(_toolbar, findsNothing);
      }, variant: _desktop);
    }
  });

  group('right to left', () {
    testWidgets('a setting\'s name before its value', (tester) async {
      final copies = Copies(tester);
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          const SettingsGroup(
            title: 'Server',
            children: [
              SettingsRow(title: 'Address', control: Text('10.0.0.7')),
              SettingsRow(title: 'Port', control: Text('8443')),
            ],
          ),
          direction: TextDirection.rtl,
        ),
      );
      expect(
        await _all(tester, copies, find.text('Server')),
        'Server\nAddress\t10.0.0.7\nPort\t8443',
      );
    }, variant: _desktop);

    // A browser's field lets go of the focus at any touch outside it.
    testWidgets('a table\'s first column first', (tester) async {
      final copies = Copies(tester);
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          ItemTable<(String, String)>(
            rows: const [('alpha', '12 MB'), ('bravo', '7 MB')],
            rowId: (row) => row.$1,
            columns: [
              ItemColumn(
                id: 'name',
                label: 'Name',
                cell: (_, row) => Text(row.$1),
              ),
              ItemColumn(
                id: 'size',
                label: 'Size',
                cell: (_, row) => Text(row.$2),
              ),
            ],
          ),
          direction: TextDirection.rtl,
        ),
      );
      expect(
        await _all(tester, copies, find.text('alpha')),
        'Name\tSize\nalpha\t12 MB\nbravo\t7 MB',
      );
    }, variant: _desktop);
  });

  testWidgets(
    'a finger\'s tap on words leaves a field its keys and the '
    'keyboard open',
    (tester) async {
      final field = FocusNode();
      addTearDown(field.dispose);
      setSize(tester, 500);
      await tester.pumpWidget(
        _page(
          SelectableTextArea(
            child: Column(
              children: [
                TextField(focusNode: field),
                _lines('some'),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      await tester.tap(find.text('some line 2'));
      await tester.pumpAndSettle();
      expect(field.hasPrimaryFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
    },
    variant: _phone,
    skip: kIsWeb,
  );

  testWidgets('a finger on words while the mouse is down on a row: the row is '
      'still pressed', (tester) async {
    var pressed = 0;
    setSize(tester, 900);
    await tester.pumpWidget(
      _page(
        SelectableTextArea(
          child: Column(
            children: [
              ListTile(title: const Text('a row'), onTap: () => pressed++),
              _lines('some'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final mouse = await tester.startGesture(
      tester.getCenter(find.text('a row')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 30));
    final finger = await tester.startGesture(
      tester.getCenter(find.text('some line 2')),
    );
    await tester.pump(const Duration(milliseconds: 30));
    // A press of a mouse slips a little and is still a press.
    await mouse.moveBy(const Offset(5, 0));
    await tester.pump(const Duration(milliseconds: 30));
    await finger.up();
    await mouse.up();
    await tester.pumpAndSettle();
    expect(pressed, 1);
  }, variant: _desktop);

  // In a browser the press that sends a panel out clears its selection anyway.
  testWidgets(
    'a part that moved to another window is not cleared by a press '
    'where it was',
    (tester) async {
      Copies(tester);
      final windows = FakeWindows();
      addTearDown(windows.dispose);
      final layout = ShellLayout()..setPanelOpen(PanelSlot.right, true);
      addTearDown(layout.dispose);
      setSize(tester, 1300);
      final second = _SecondView(tester.view);
      await tester.pumpWidget(
        wrapWithView: false,
        AppWindowsScope(
          windows: windows,
          child: ListenableBuilder(
            listenable: windows,
            builder: (context, _) => ViewCollection(
              views: [
                View(
                  view: tester.view,
                  child: host(
                    _frame(
                      _lines('main'),
                      layout: layout,
                      right: ShellPanel(
                        title: 'Details',
                        // Clear of the divider's own reach at the panel's edge.
                        body: (_) => Padding(
                          padding: const EdgeInsets.all(12),
                          child: _lines('panel'),
                        ),
                      ),
                    ),
                  ),
                ),
                for (final window in windows.windows)
                  View(
                    key: ValueKey(window.id),
                    view: second,
                    child: Builder(builder: window.request.builder),
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await dragOver(
        tester,
        find.text('panel line 1'),
        find.text('panel line 2'),
      );
      expect(_isSelected(tester, 'panel line 1'), isTrue);
      await panelToWindow(tester);
      await tester.pumpAndSettle();
      expect(View.of(tester.element(find.text('panel line 1'))).viewId, 100);
      expect(_isSelected(tester, 'panel line 1'), isTrue);
      await click(tester, tester.getCenter(find.text('main line 1')));
      expect(_isSelected(tester, 'panel line 1'), isTrue);
    },
    variant: _desktop,
    skip: kIsWeb,
  );

  testWidgets('over a card of the app\'s own the pointer is the card\'s', (
    tester,
  ) async {
    setSize(tester, 900);
    await tester.pumpWidget(
      _page(
        SelectableTextArea(
          child: Column(
            children: [
              const Text('some words'),
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () {},
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('card words'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    MouseCursor? cursor() =>
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
    await mouse.moveTo(tester.getCenter(find.text('card words')));
    await tester.pump();
    expect(cursor(), SystemMouseCursors.click);
    await mouse.moveTo(tester.getCenter(find.text('some words')));
    await tester.pump();
    expect(cursor(), SystemMouseCursors.text);
  }, variant: _desktop);

  testWidgets('a press on a row leaves a selection as it is, quick or slow', (
    tester,
  ) async {
    Copies(tester);
    setSize(tester, 900);
    await tester.pumpWidget(
      _page(
        SelectableTextArea(
          child: Column(
            children: [
              _lines('some'),
              ListTile(title: const Text('a row'), onTap: () {}),
            ],
          ),
        ),
      ),
    );
    await dragOver(tester, find.text('some line 1'), find.text('some line 2'));
    await click(tester, tester.getCenter(find.text('a row')));
    expect(_isSelected(tester, 'some line 1'), isTrue);
    final slow = await tester.startGesture(
      tester.getCenter(find.text('a row')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await slow.up();
    await tester.pumpAndSettle();
    expect(_isSelected(tester, 'some line 1'), isTrue);
  }, variant: _desktop);

  for (final (name, outside) in [
    ('alone', false),
    ('under an app\'s tap', true),
  ]) {
    testWidgets('a mouse\'s click on words lets a selection go, $name', (
      tester,
    ) async {
      final copies = Copies(tester);
      setSize(tester, 900);
      final area = SelectableTextArea(child: _lines('some'));
      await tester.pumpWidget(
        _page(outside ? GestureDetector(onTap: () {}, child: area) : area),
      );
      await dragOver(tester, find.text('some line 1'));
      expect(_isSelected(tester, 'some line 1'), isTrue);
      await click(tester, tester.getCenter(find.text('some line 3')));
      expect(_isSelected(tester, 'some line 1'), isFalse);
      await copyKeys(tester);
      expect(copies.all, isEmpty);
    }, variant: _desktop);
  }

  testWidgets('a finger\'s tap elsewhere lets a selection go', (tester) async {
    Copies(tester);
    setSize(tester, 500);
    await tester.pumpWidget(_page(SelectableTextArea(child: _lines('some'))));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('some line 1'));
    await tester.pumpAndSettle();
    expect(_isSelected(tester, 'some line 1'), isTrue);
    await tester.tap(find.text('some line 3'));
    await tester.pumpAndSettle();
    expect(_isSelected(tester, 'some line 1'), isFalse);
  }, variant: _phone);

  testWidgets('a double click on words takes the word', (tester) async {
    final copies = Copies(tester);
    setSize(tester, 900);
    await tester.pumpWidget(_page(SelectableTextArea(child: _lines('some'))));
    await tester.pumpAndSettle();
    final at =
        tester.getRect(find.text('some line 2')).centerLeft +
        const Offset(4, 0);
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await copyKeys(tester);
    expect(copies.last, 'some');
  }, variant: _desktop);

  // A Flutter whose region is another fails here; an app then has its text, not to be selected, and no error.
  testWidgets('Flutter\'s region is built as the area reads it', (
    tester,
  ) async {
    await tester.pumpWidget(_page(const SelectionArea(child: Text('words'))));
    Widget? built;
    tester
        .element(find.byType(SelectableRegion))
        .visitChildElements((child) => built = child.widget);
    final detector = switch (built) {
      TapRegion(
        child: CompositedTransformTarget(
          child: RawGestureDetector(child: Actions(child: Focus())) && final it,
        ),
      ) =>
        it,
      _ => null,
    };
    expect(
      detector,
      isNotNull,
      reason:
          'TapRegion, CompositedTransformTarget, RawGestureDetector, Actions, '
          'Focus',
    );
    expect(detector!.gestures.keys.toSet(), {
      TapAndPanGestureRecognizer,
      TapAndHorizontalDragGestureRecognizer,
      LongPressGestureRecognizer,
      TapGestureRecognizer,
    });
    expect(regionRecognizers, detector.gestures.keys.toSet());
  });

  testWidgets('with a region that is not the one known, the text is there and '
      'not to be selected, and debug says so once', (tester) async {
    final copies = Copies(tester);
    final known = regionRecognizers;
    regionRecognizers = {TapGestureRecognizer};
    addTearDown(() => regionRecognizers = known);
    final said = <String?>[];
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) => said.add(message);
    try {
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          Column(
            children: [
              SelectableTextArea(child: _lines('one')),
              SelectableTextArea(child: _lines('other')),
            ],
          ),
        ),
      );
      expect(await dragCopy(tester, copies, find.text('one line 1')), isNull);
    } finally {
      debugPrint = print;
    }
    expect(tester.takeException(), isNull);
    expect(said.where((line) => line!.startsWith('caney:')), hasLength(1));
  }, variant: _desktop);
}
