// ListDetail: beside each other or one at a time by its room, what is kept across that, who hears Escape and back, where the focus goes,
// and the size that is remembered.
import 'package:caney/caney.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

/// A list of runs and the one chosen, as an app holds them.
class _Runs extends StatefulWidget {
  const _Runs({
    super.key,
    this.layout,
    this.sized = SplitPart.second,
    this.size = 480,
    this.empty,
    this.detail,
    this.onResized,
  });

  final ShellLayout? layout;
  final SplitPart sized;
  final double size;
  final Widget? empty;
  final Widget Function(int run)? detail;
  final ValueChanged<double>? onResized;

  @override
  State<_Runs> createState() => _RunsState();
}

class _RunsState extends State<_Runs> {
  int? chosen;
  int closed = 0;

  void choose(int? run) => setState(() => chosen = run);

  @override
  Widget build(BuildContext context) => ListDetail(
    layout: widget.layout,
    id: widget.layout == null ? null : 'runs',
    sized: widget.sized,
    size: widget.size,
    listMin: 250,
    empty: widget.empty,
    label: 'Resize the run',
    detailLabel: 'Run $chosen',
    onResized: widget.onResized,
    onClose: () {
      closed++;
      choose(null);
    },
    list: Material(
      child: ListView(
        children: [
          for (var i = 0; i < 60; i++)
            ListTile(
              title: Text('run $i'),
              selected: i == chosen,
              onTap: () => choose(i),
            ),
        ],
      ),
    ),
    detail: chosen == null
        ? null
        : KeyedSubtree(
            key: ValueKey(chosen),
            child:
                widget.detail?.call(chosen!) ??
                Material(
                  child: Column(
                    children: [
                      Text('detail $chosen'),
                      Builder(
                        builder: (context) => Text(
                          ListDetail.isBeside(context) ? 'beside' : 'page',
                        ),
                      ),
                      const TextField(),
                    ],
                  ),
                ),
          ),
  );
}

final _key = GlobalKey<_RunsState>();

Widget _app(_Runs runs) => host(Scaffold(body: runs));

double _offset(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(
        of: find.byType(ListView, skipOffstage: false),
        matching: find.byType(Scrollable),
      ),
    )
    .position
    .pixels;

Future<void> _escape(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('beside each other, then a page over the list, with both kept', (
    tester,
  ) async {
    setSize(tester, 1000);
    await tester.pumpWidget(_app(_Runs(key: _key)));
    expect(tester.getSize(find.byType(ListView)).width, 1000, reason: 'alone');
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    final offset = _offset(tester);
    _key.currentState!.choose(20);
    await tester.pumpAndSettle();
    expect(find.text('beside'), findsOneWidget);
    expect(tester.getSize(find.byType(ListView)).width, 1000 - 480 - 1);
    await tester.enterText(find.byType(TextField), 'half an answer');

    setSize(tester, 500);
    await tester.pumpAndSettle();
    expect(find.text('page'), findsOneWidget);
    expect(find.text('half an answer'), findsOneWidget);
    expect(find.text('run 20').hitTestable(), findsNothing);
    expect(
      FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<EditableText>(),
      isNotNull,
      reason: 'still being typed in',
    );

    setSize(tester, 1000);
    await tester.pumpAndSettle();
    expect(find.text('half an answer'), findsOneWidget);
    _key.currentState!.choose(null);
    setSize(tester, 500);
    await tester.pumpAndSettle();
    expect(_offset(tester), offset);
    expect(tester.takeException(), isNull);
  });

  testWidgets('another choice is another state', (tester) async {
    setSize(tester, 1000);
    await tester.pumpWidget(_app(_Runs(key: _key)));
    _key.currentState!.choose(1);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'for one');
    _key.currentState!.choose(2);
    await tester.pumpAndSettle();
    expect(find.text('for one'), findsNothing);
  });

  testWidgets('Escape and back leave the page, and only the page', (
    tester,
  ) async {
    setSize(tester, 500);
    await tester.pumpWidget(_app(_Runs(key: _key)));
    await tester.tap(find.text('run 3'));
    await tester.pumpAndSettle();
    await _escape(tester);
    expect(_key.currentState!.closed, 1);
    await tester.tap(find.text('run 3'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_key.currentState!.closed, 2);
    expect(find.text('run 3').hitTestable(), findsOneWidget);

    setSize(tester, 1000);
    await tester.pumpAndSettle();
    _key.currentState!.choose(3);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    await _escape(tester);
    expect(_key.currentState!.closed, 2, reason: 'nothing covers the list');
  });

  testWidgets('a terminal in the detail has Escape', (tester) async {
    setSize(tester, 500);
    final got = <LogicalKeyboardKey>[];
    await tester.pumpWidget(
      _app(
        _Runs(
          key: _key,
          detail: (_) => Focus(
            autofocus: true,
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent) got.add(event.logicalKey);
              return KeyEventResult.handled;
            },
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.tap(find.text('run 3'));
    await tester.pumpAndSettle();
    await _escape(tester);
    expect(got, [LogicalKeyboardKey.escape]);
    expect(_key.currentState!.closed, 0);
  });

  testWidgets('the focus stays in the list beside it, goes to a page, and '
      'comes back', (tester) async {
    setSize(tester, 1000);
    await tester.pumpWidget(_app(_Runs(key: _key)));
    bool on(String text) {
      final at = FocusManager.instance.primaryFocus?.context;
      return at != null &&
          find
              .descendant(
                of: find.byElementPredicate((e) => e == at),
                matching: find.text(text, skipOffstage: false),
              )
              .evaluate()
              .isNotEmpty;
    }

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(on('run 0'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('detail 0'), findsOneWidget);
    expect(on('run 0'), isTrue, reason: 'beside: the person goes on choosing');
    _key.currentState!.choose(null);
    setSize(tester, 500);
    await tester.pumpAndSettle();
    expect(on('run 0'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(on('run 0'), isFalse);
    await _escape(tester);
    expect(_key.currentState!.closed, 1);
    expect(on('run 0'), isTrue);
  });

  testWidgets('a screen reader hears the page by its name and not the list '
      'under it', (tester) async {
    final handle = tester.ensureSemantics();
    setSize(tester, 500);
    await tester.pumpWidget(_app(_Runs(key: _key)));
    await tester.tap(find.text('run 3'));
    await tester.pumpAndSettle();
    expect(find.semantics.byLabel('Run 3'), findsOne);
    expect(find.semantics.byLabel('run 4'), findsNothing);
    setSize(tester, 1000);
    await tester.pumpAndSettle();
    expect(find.semantics.byLabel('run 4'), findsOne);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('a narrow list and a detail that takes the rest, with a first '
      'page while nothing is chosen', (tester) async {
    setSize(tester, 1000);
    await tester.pumpWidget(
      _app(
        _Runs(
          key: _key,
          sized: SplitPart.first,
          size: 260,
          empty: const Text('General'),
        ),
      ),
    );
    expect(tester.getSize(find.byType(ListView)).width, 260);
    expect(find.text('General'), findsOneWidget);
    setSize(tester, 500);
    await tester.pumpAndSettle();
    expect(find.text('General'), findsNothing);
    expect(tester.getSize(find.byType(ListView)).width, 500);
  });

  testWidgets('the size is told and written once, at the end of a drag, and '
      'remembered', (tester) async {
    setSize(tester, 1000);
    final store = CountingStore();
    final layout = ShellLayout(store: store);
    addTearDown(layout.dispose);
    final sizes = <double>[];
    final runs = _Runs(key: _key, layout: layout, onResized: sizes.add);
    await tester.pumpWidget(_app(runs));
    _key.currentState!.choose(1);
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(
      tester.getCenter(find.byType(ResizeDivider)),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 5; i++) {
      await drag.moveBy(const Offset(-20, 0));
      await tester.pump();
    }
    expect(sizes, isEmpty);
    await drag.up();
    await tester.pumpAndSettle();
    expect(sizes, hasLength(1));
    expect(layout.paneSize('runs'), sizes.single);
    expect(sizes.single, greaterThan(500));
    expect(store.writes, 1);

    final again = ShellLayout(store: store);
    addTearDown(again.dispose);
    await again.load();
    expect(again.paneSize('runs'), sizes.single);
    again.reset();
    expect(again.paneSize('runs'), isNull);
  });

  testWidgets('a size cleared right after a drag goes back on the screen', (
    tester,
  ) async {
    setSize(tester, 1000);
    final layout = ShellLayout();
    addTearDown(layout.dispose);
    await tester.pumpWidget(host(_Runs(key: _key, layout: layout)));
    _key.currentState!.choose(3);
    await tester.pumpAndSettle();
    final divider = find.byType(ResizeDivider);
    final before = tester.getCenter(divider).dx;
    await tester.drag(
      divider,
      const Offset(-60, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(divider).dx, isNot(before));
    layout.reset();
    await tester.pumpAndSettle();
    expect(tester.getCenter(divider).dx, before);
  });

  testWidgets('without a layout the size lasts through a page', (tester) async {
    setSize(tester, 1000);
    await tester.pumpWidget(_app(_Runs(key: _key)));
    _key.currentState!.choose(1);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ResizeDivider), const Offset(-100, 0));
    await tester.pumpAndSettle();
    final width = tester.getSize(find.byType(ListView)).width;
    expect(width, lessThan(511));
    setSize(tester, 500);
    await tester.pumpAndSettle();
    setSize(tester, 1000);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(ListView)).width, width);
  });

  testWidgets('in a section that is hidden, an open page has no say in back', (
    tester,
  ) async {
    setSize(tester, 500);
    final layout = ShellLayout()..select('runs');
    addTearDown(layout.dispose);
    await tester.pumpWidget(
      host(
        ShellFrame(
          layout: layout,
          sections: [
            AppSection(
              id: 'runs',
              label: 'Runs',
              icon: Icons.list,
              main: (_) => _Runs(key: _key),
            ),
            section('b'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('run 3'));
    await tester.pumpAndSettle();
    layout.select('b');
    await tester.pumpAndSettle();
    final frame = tester.widget<PopScope<Object?>>(
      find
          .ancestor(
            of: find.byType(Scaffold).first,
            matching: find.byWidgetPredicate((w) => w is PopScope<Object?>),
          )
          .first,
    );
    expect(frame.canPop, isTrue, reason: 'back goes to the app there');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_key.currentState!.closed, 0);
    layout.select('runs');
    await tester.pumpAndSettle();
    expect(find.text('detail 3'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_key.currentState!.closed, 1);
  });
}
