// Where an app says text is not to be selected, and where it adds it: its own pages, the bars, a tree's rows.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';
import 'text_support.dart';

final _desktop = TargetPlatformVariant.only(TargetPlatform.windows);

Widget _page(Widget child) => host(Scaffold(body: child));

Widget _lines(List<String> lines) => Padding(
  padding: const EdgeInsets.all(12),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [for (final line in lines) Text(line)],
  ),
);

/// What a press on [from] and Ctrl+A copy, or null for nothing.
Future<String?> _all(WidgetTester tester, Copies copies, String from) async {
  final before = copies.all.length;
  await click(tester, tester.getCenter(find.text(from)));
  await selectAllKeys(tester);
  await copyKeys(tester);
  return copies.all.length == before ? null : copies.last;
}

void main() {
  testWidgets('a section can say not: its main view and its side', (
    tester,
  ) async {
    final copies = Copies(tester);
    final layout = ShellLayout();
    setSize(tester, 1300);
    await tester.pumpWidget(
      host(
        ShellFrame(
          layout: layout,
          sections: [
            AppSection(
              id: 'off',
              label: 'Off',
              icon: Icons.circle_outlined,
              selectableText: false,
              main: (_) => _lines(['closed words']),
              side: (_) => _lines(['closed side']),
            ),
            AppSection(
              id: 'on',
              label: 'On',
              icon: Icons.square_outlined,
              main: (_) => _lines(['open words']),
            ),
          ],
        ),
      ),
    );
    expect(await dragCopy(tester, copies, find.text('closed words')), isNull);
    expect(await dragCopy(tester, copies, find.text('closed side')), isNull);
    layout.select('on');
    await tester.pumpAndSettle();
    expect(
      await dragCopy(tester, copies, find.text('open words')),
      'open words',
    );
  }, variant: _desktop);

  testWidgets('a panel can say not, beside and in its window', (tester) async {
    final copies = Copies(tester);
    final windows = FakeWindows();
    final layout = ShellLayout();
    setSize(tester, 1700);
    await tester.pumpWidget(
      hostWithWindows(
        ShellFrame(
          layout: layout,
          sections: [
            AppSection(
              id: 'one',
              label: 'One',
              icon: Icons.circle_outlined,
              main: (_) => _lines(['main words']),
            ),
          ],
          right: ShellPanel(
            title: 'Details',
            selectableText: false,
            body: (_) => _lines(['panel words']),
          ),
        ),
        windows,
        1200,
      ),
    );
    layout.setPanelOpen(PanelSlot.right, true);
    await tester.pumpAndSettle();
    expect(await dragCopy(tester, copies, find.text('panel words')), isNull);
    expect(
      await dragCopy(tester, copies, find.text('main words')),
      'main words',
    );
    await panelToWindow(tester);
    await tester.pumpAndSettle();
    expect(windows.windows, hasLength(1));
    // What was selected in the main window stays its own.
    expect(
      await dragCopy(tester, copies, find.text('panel words')),
      isNot('panel words'),
    );
  }, variant: _desktop);

  testWidgets('a frame can say not: its sections, panels, bars and notices', (
    tester,
  ) async {
    final copies = Copies(tester);
    final windows = FakeWindows();
    final layout = ShellLayout();
    final notices = ShellNotices();
    addTearDown(notices.dispose);
    setSize(tester, 1700);
    await tester.pumpWidget(
      hostWithWindows(
        ShellFrame(
          layout: layout,
          notices: notices,
          selectableText: false,
          statusBar: const Text('status words'),
          sections: [
            AppSection(
              id: 'one',
              label: 'One',
              icon: Icons.circle_outlined,
              main: (_) => _lines(['main words']),
            ),
          ],
          right: ShellPanel(
            title: 'Details',
            body: (_) => _lines(['panel words']),
          ),
        ),
        windows,
        1200,
      ),
    );
    layout.setPanelOpen(PanelSlot.right, true);
    notices.show('notice words', duration: ShellNotices.stays);
    await tester.pumpAndSettle();
    for (final words in [
      'main words',
      'panel words',
      'status words',
      'notice words',
    ]) {
      expect(
        await dragCopy(tester, copies, find.text(words)),
        isNull,
        reason: words,
      );
    }
    await panelToWindow(tester);
    await tester.pumpAndSettle();
    expect(await dragCopy(tester, copies, find.text('panel words')), isNull);
  }, variant: _desktop);

  testWidgets('the bars of a frame, each by itself', (tester) async {
    final copies = Copies(tester);
    setSize(tester, 1300);
    await tester.pumpWidget(
      host(
        ShellFrame(
          layout: ShellLayout(),
          topBar: _lines(['top words']),
          strips: [
            _lines(['strip one']),
            _lines(['strip two']),
          ],
          dock: _lines(['dock words']),
          statusBar: _lines(['status words']),
          sections: [
            AppSection(
              id: 'one',
              label: 'One',
              icon: Icons.circle_outlined,
              main: (_) => _lines(['main words']),
            ),
          ],
        ),
      ),
    );
    expect(await _all(tester, copies, 'top words'), 'top words');
    expect(await _all(tester, copies, 'strip one'), 'strip one\nstrip two');
    expect(await _all(tester, copies, 'dock words'), 'dock words');
    expect(await _all(tester, copies, 'status words'), 'status words');
    expect(await _all(tester, copies, 'main words'), 'main words');
  }, variant: _desktop);

  testWidgets('a dialog can say not', (tester) async {
    final copies = Copies(tester);
    setSize(tester, 1000);
    late BuildContext context;
    await tester.pumpWidget(
      _page(
        Builder(
          builder: (at) {
            context = at;
            return const SizedBox();
          },
        ),
      ),
    );
    unawaited(
      showShellDialog<void>(
        context,
        selectableText: false,
        builder: (_) => ShellDialog(
          title: 'A title',
          body: _lines(['dialog words']),
          actions: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(await dragCopy(tester, copies, find.text('dialog words')), isNull);
    expect(await dragCopy(tester, copies, find.text('A title')), isNull);
  }, variant: _desktop);

  testWidgets('a page of the app\'s has it by SelectableTextArea, and nothing '
      'without', (tester) async {
    final copies = Copies(tester);
    await tester.pumpWidget(_page(_lines(['page words'])));
    expect(await dragCopy(tester, copies, find.text('page words')), isNull);
    await tester.pumpWidget(
      _page(SelectableTextArea(child: _lines(['page words', 'more words']))),
    );
    expect(
      await dragCopy(
        tester,
        copies,
        find.text('page words'),
        find.text('more words'),
      ),
      'page words\nmore words',
    );
  }, variant: _desktop);

  testWidgets('a SelectionContainer.disabled leaves its widget out', (
    tester,
  ) async {
    final copies = Copies(tester);
    await tester.pumpWidget(
      _page(
        const SelectableTextArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('first'),
              SelectionContainer.disabled(child: Text('left out')),
              Text('last'),
            ],
          ),
        ),
      ),
    );
    expect(await _all(tester, copies, 'first'), 'first\nlast');
  }, variant: _desktop);

  testWidgets('a tree\'s row that is carried is carried, and another is '
      'selected in', (tester) async {
    final copies = Copies(tester);
    final got = <String>[];
    setSize(tester, 600, 300);
    await tester.pumpWidget(
      _page(
        Row(
          children: [
            Expanded(
              child: ItemTree<String>(
                roots: const ['carried row', 'other row'],
                children: (_) => const [],
                itemId: (item) => item,
                name: (item) => item,
                drag: (item) => item == 'carried row' ? item : null,
              ),
            ),
            Expanded(
              child: DragTarget<String>(
                onAcceptWithDetails: (drop) => got.add(drop.data),
                builder: (context, _, _) => const SizedBox.expand(),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final held = await tester.startGesture(
      tester.getCenter(find.text('carried row')),
      kind: PointerDeviceKind.mouse,
    );
    await held.moveBy(const Offset(30, 0));
    await held.moveTo(const Offset(500, 100));
    await tester.pump();
    await held.up();
    await tester.pumpAndSettle();
    expect(got, ['carried row']);
    await copyKeys(tester);
    expect(copies.all, isEmpty);
    expect(await dragCopy(tester, copies, find.text('other row')), 'other row');
  }, variant: _desktop);
}
