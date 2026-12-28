// Where the focus goes when what had it is gone: to the list from a detail that is closed, to the next row from one that is removed.
// And the arrows go on once it is gone.
import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';
import 'keys_in_use.dart';

Widget _button(String name, VoidCallback press) =>
    TextButton(onPressed: press, child: Text(name));

/// A button that stays under one that goes in the way [how] says once it is pressed.
class _Going extends StatefulWidget {
  const _Going(this.how);

  final String how;

  @override
  State<_Going> createState() => _GoingState();
}

class _GoingState extends State<_Going> {
  bool gone = false;

  @override
  Widget build(BuildContext context) {
    void go() => setState(() => gone = true);
    return Column(
      children: [
        Expanded(
          child: switch (widget.how) {
            'a button that is removed' => Column(
              children: [if (!gone) _button('goes', go)],
            ),
            'a button that becomes text' =>
              gone ? const Text('done') : _button('goes', go),
            'a table that empties' => ItemTable<String>(
              rows: [if (!gone) 'goes'],
              rowId: (row) => row,
              cardsBelow: 0,
              onOpen: (_) => go(),
              columns: [
                ItemColumn(
                  id: 'name',
                  label: 'Name',
                  cell: (_, row) => Text(row),
                ),
              ],
            ),
            _ =>
              gone
                  ? const Text('Loading')
                  : ListView(children: [_button('goes', go)]),
          },
        ),
        _button('stays', () {}),
      ],
    );
  }
}

/// A frame whose first section, which is not kept, has a button that shows the second, where there is a button [or] nothing.
Widget _leaving({required bool or}) => MaterialApp(
  builder: (_, child) => ShellReachScope(
    reach: const ShellReach(steering: Steering.arrows),
    child: child!,
  ),
  home: ShellFrame(
    layout: ShellLayout(),
    sections: [
      AppSection(
        id: 'one',
        label: 'One',
        icon: Icons.list,
        keep: false,
        main: (_) => Builder(
          builder: (context) => Center(
            child: _button('leave', () => ShellFrame.of(context).select('two')),
          ),
        ),
      ),
      AppSection(
        id: 'two',
        label: 'Two',
        icon: Icons.info,
        main: (_) =>
            Center(child: or ? _button('there', () {}) : const Text('empty')),
      ),
    ],
  ),
);

/// A frame of two sections, the first with [body] [where] it says: in its side pane, in a panel of its own, or on a page
/// pushed over it. The second has one button.
Widget _switching(
  ShellLayout layout,
  String where,
  Widget body, {
  bool keep = true,
  bool keepPanel = true,
  Steering steering = Steering.arrows,
}) => MaterialApp(
  builder: (_, child) => ShellReachScope(
    reach: ShellReach(steering: steering),
    child: child!,
  ),
  home: ShellFrame(
    layout: layout,
    sections: [
      AppSection(
        id: 'one',
        label: 'One',
        icon: Icons.list,
        keep: keep,
        side: where == 'side pane' ? (_) => Center(child: body) : null,
        right: where == 'own panel'
            ? ShellPanel(
                title: 'Right',
                keep: keepPanel,
                body: (_) => Center(child: body),
              )
            : null,
        main: (_) => Builder(
          builder: (context) => Center(
            child: _button('in one', () {
              if (where != 'pushed page') return;
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Material(child: Center(child: body)),
                ),
              );
            }),
          ),
        ),
      ),
      AppSection(
        id: 'two',
        label: 'Two',
        icon: Icons.info,
        main: (_) => Center(child: _button('there', () {})),
      ),
    ],
  ),
);

/// Gives the focus to what [finder] finds in the first section, after the page it is on has been pushed.
Future<void> _focusIn(WidgetTester tester, String where, Finder finder) async {
  if (where == 'pushed page') {
    Focus.of(tester.element(find.text('in one'))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
  }
  Focus.of(tester.element(finder)).requestFocus();
  await tester.pumpAndSettle();
}

class _Runs extends StatefulWidget {
  const _Runs();

  @override
  State<_Runs> createState() => _RunsState();
}

class _RunsState extends State<_Runs> {
  final runs = [for (var i = 0; i < 6; i++) 'run $i'];
  final other = FocusNode();
  final opened = <String>[];
  String? chosen = 'run 3';

  @override
  void dispose() {
    other.dispose();
    super.dispose();
  }

  void _drop(String run) => setState(() => runs.remove(run));

  @override
  Widget build(BuildContext context) => ListDetail(
    listMin: 200,
    detailMin: 200,
    size: 700,
    onClose: () => setState(() => chosen = null),
    list: Column(
      children: [
        TextButton(
          focusNode: other,
          onPressed: () {},
          child: const Text('new'),
        ),
        Expanded(
          child: ItemTable<String>(
            rows: runs,
            rowId: (run) => run,
            cardsBelow: 0,
            onOpen: opened.add,
            columns: [
              ItemColumn(
                id: 'name',
                label: 'Name',
                cell: (_, run) => Text(run),
              ),
              ItemColumn(
                id: 'do',
                label: 'Do',
                width: 400,
                actions: true,
                cell: (_, run) => Row(
                  children: [
                    TextButton(
                      onPressed: () => _drop(run),
                      child: Text('drop $run'),
                    ),
                    TextButton(
                      onPressed: () {
                        _drop(run);
                        other.requestFocus();
                      },
                      child: const Text('move'),
                    ),
                    TextButton(
                      onPressed: () => showShellDialog<void>(
                        context,
                        builder: (_) => TextButton(
                          autofocus: true,
                          onPressed: () {},
                          child: const Text('sure?'),
                        ),
                      ),
                      child: Text('ask $run'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ),
    detail: chosen == null
        ? null
        : TextButton(
            onPressed: () => setState(() => chosen = null),
            child: const Text('close'),
          ),
  );
}

void main() {
  setUp(keysInUse);

  Future<_RunsState> start(
    WidgetTester tester, {
    Steering steering = Steering.pointer,
  }) async {
    setSize(tester, 1300, 700);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => ShellReachScope(
          reach: ShellReach(steering: steering),
          child: child!,
        ),
        home: const Material(child: _Runs()),
      ),
    );
    return tester.state(find.byType(_Runs));
  }

  Future<void> pressAt(WidgetTester tester, Finder what) async {
    Focus.of(tester.element(what)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
  }

  String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

  testWidgets(
    'the list has it where the detail beside it is closed, at the row '
    'that had it',
    (tester) async {
      final runs = await start(tester);
      await tester.tap(find.text('run 2'));
      await tester.pumpAndSettle();
      await pressAt(tester, find.text('close'));
      expect(find.text('close'), findsNothing);
      expect(focused(), 'rows');
      runs.opened.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(runs.opened, ['run 2']);
    },
  );

  testWidgets('the list has it where the detail beside it is closed and the '
      'list never had it', (tester) async {
    final runs = await start(tester);
    await pressAt(tester, find.text('close'));
    expect(find.text('close'), findsNothing);
    expect(runs.other.hasPrimaryFocus, isTrue);
  });

  for (final (dropped, next) in [('run 2', 'run 3'), ('run 5', 'run 4')]) {
    testWidgets('the row after $dropped has it once that one is removed by its '
        'own button', (tester) async {
      final runs = await start(tester);
      await pressAt(tester, find.text('drop $dropped'));
      expect(find.text('drop $dropped'), findsNothing);
      expect(focused(), 'rows');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(runs.opened, [next]);
    });
  }

  for (final steering in [Steering.pointer, Steering.arrows]) {
    testWidgets('a control in a row has it again once the dialog it opened is '
        'closed with Back: ${steering.name}', (tester) async {
      await start(tester, steering: steering);
      final ask = find.text('ask run 2');
      await pressAt(tester, ask);
      expect(find.text('sure?'), findsOneWidget);
      expect(Focus.of(tester.element(ask)).hasPrimaryFocus, isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('sure?'), findsNothing);
      expect(Focus.of(tester.element(ask)).hasPrimaryFocus, isTrue);
    });
  }

  for (final how in const [
    'a button that is removed',
    'a button that becomes text',
    'a table that empties',
    'a list replaced by a word',
  ]) {
    testWidgets('arrows go on after $how had the focus', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => ShellReachScope(
            reach: const ShellReach(steering: Steering.arrows),
            child: child!,
          ),
          home: Material(child: _Going(how)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      // Held here, so that it is not collected before the next arrow.
      final had = FocusManager.instance.primaryFocus;
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('goes'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final stays = tester.element(find.text('stays'));
      expect(Focus.of(stays).hasPrimaryFocus, isTrue);
      expect(had!.hasPrimaryFocus, isFalse);
    });
  }

  for (final or in const [true, false]) {
    testWidgets('arrows go on after a section that is not kept is left for '
        '${or ? 'a button' : 'nothing to press'}', (tester) async {
      setSize(tester, 1200, 700);
      await tester.pumpWidget(_leaving(or: or));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final had = FocusManager.instance.primaryFocus;
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('leave'), findsNothing);
      for (final key in const [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowRight,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$key');
      }
      final at = FocusManager.instance.primaryFocus!;
      expect(at, isNot(isA<FocusScopeNode>()));
      expect(at, isNot(had));
    });
  }

  for (final (where, keep, keepPanel, name) in const [
    ('side pane', true, true, 'the side pane of a kept section'),
    ('side pane', false, true, 'the side pane of a section that is not kept'),
    ('own panel', true, true, 'the kept panel of a kept section'),
    ('own panel', true, false, 'the panel, not kept, of a kept section'),
    ('own panel', false, true, 'the panel of a section that is not kept'),
    ('pushed page', true, true, 'a page pushed over a kept section'),
    ('pushed page', false, true, 'a page pushed over a section not kept'),
  ]) {
    testWidgets('arrows begin in the section that is seen after the app leaves '
        '$name', (tester) async {
      setSize(tester, 1280, 720);
      final layout = ShellLayout()..setPanelOpen(PanelSlot.right, true);
      await tester.pumpWidget(
        _switching(
          layout,
          where,
          _button('goes', () {}),
          keep: keep,
          keepPanel: keepPanel,
        ),
      );
      for (final key in const [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowRight,
      ]) {
        layout.select('one');
        await tester.pumpAndSettle();
        await _focusIn(tester, where, find.text('goes'));
        // Held here, so that it is not collected before the arrow.
        final had = FocusManager.instance.primaryFocus!;
        expect(had.context!.mounted, isTrue);
        layout.select('two');
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$key');
        final there = tester.element(find.text('there'));
        expect(Focus.of(there).hasPrimaryFocus, isTrue, reason: '$key');
      }
    });
  }

  testWidgets('an arrow moves no slider in what the app left', (tester) async {
    setSize(tester, 1280, 720);
    final layout = ShellLayout()..setPanelOpen(PanelSlot.right, true);
    final changes = <double>[];
    await tester.pumpWidget(
      _switching(
        layout,
        'own panel',
        Slider(value: .5, divisions: 4, onChanged: changes.add),
      ),
    );
    await tester.pumpAndSettle();
    final had = FocusManager.instance.rootScope.traversalDescendants.firstWhere(
      (node) => node.context?.findAncestorWidgetOfExactType<Slider>() != null,
    );
    had.requestFocus();
    await tester.pumpAndSettle();
    expect(had.hasPrimaryFocus, isTrue);
    layout.select('two');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    final there = tester.element(find.text('there'));
    expect(Focus.of(there).hasPrimaryFocus, isTrue);
  });

  for (final (steering, key, letter, what) in [
    for (final steering in [Steering.pointer, Steering.arrows]) ...[
      (steering, LogicalKeyboardKey.select, null, 'OK'),
      (steering, LogicalKeyboardKey.enter, null, 'Enter'),
      (steering, LogicalKeyboardKey.space, ' ', 'the space bar'),
    ],
  ]) {
    testWidgets(
      '$what presses nothing in what the app left, and the keys begin '
      'in what is seen: ${steering.name}',
      (tester) async {
        setSize(tester, 1280, 720);
        final layout = ShellLayout()..setPanelOpen(PanelSlot.right, true);
        var pressed = 0;
        await tester.pumpWidget(
          _switching(
            layout,
            'own panel',
            _button('goes', () => pressed++),
            steering: steering,
          ),
        );
        await tester.pumpAndSettle();
        await _focusIn(tester, 'own panel', find.text('goes'));
        await tester.sendKeyEvent(key, character: letter);
        await tester.pumpAndSettle();
        // In a browser Flutter gives OK no use of its own, seen or not.
        final uses =
            !kIsWeb ||
            steering == Steering.arrows ||
            key != LogicalKeyboardKey.select;
        expect(pressed, uses ? 1 : 0);
        layout.select('two');
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(key, character: letter);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.sendKeyRepeatEvent(key, character: letter);
        await tester.sendKeyUpEvent(key);
        await tester.pumpAndSettle();
        expect(pressed, uses ? 1 : 0);
        final there = tester.element(find.text('there'));
        expect(Focus.of(there).hasPrimaryFocus, isTrue);
      },
    );
  }

  for (final steering in [Steering.pointer, Steering.arrows]) {
    testWidgets(
      'with no frame around, a key after the one that pressed nothing '
      'hidden is the app\'s: ${steering.name}',
      (tester) async {
        final shown = ValueNotifier(true);
        addTearDown(shown.dispose);
        var pressed = 0, paused = 0;
        final goes = KeyedSubtree(
          key: GlobalKey(),
          child: _button('goes', () => pressed++),
        );
        await tester.pumpWidget(
          MaterialApp(
            builder: (_, child) => ShellReachScope(
              reach: ShellReach(steering: steering),
              child: child!,
            ),
            home: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.space): () => paused++,
              },
              child: FocusScope(
                child: Material(
                  child: ValueListenableBuilder(
                    valueListenable: shown,
                    builder: (_, front, _) => Column(
                      children: [
                        if (front) goes,
                        ExcludeFocus(child: front ? const SizedBox() : goes),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        Focus.of(tester.element(find.text('goes'))).requestFocus();
        await tester.pumpAndSettle();
        shown.value = false;
        await tester.pumpAndSettle();
        for (var i = 0; i < 2; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.space, character: ' ');
          await tester.pumpAndSettle();
        }
        expect((pressed, paused), (0, 1));
      },
    );
  }

  testWidgets('arrows go on after the app closes a kept panel that had the '
      'focus', (tester) async {
    setSize(tester, 1280, 720);
    final layout = ShellLayout()..setPanelOpen(PanelSlot.right, true);
    await tester.pumpWidget(
      _switching(layout, 'own panel', _button('goes', () {})),
    );
    await tester.pumpAndSettle();
    await _focusIn(tester, 'own panel', find.text('goes'));
    final had = FocusManager.instance.primaryFocus!;
    layout.setPanelOpen(PanelSlot.right, false);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final seen = tester.element(find.text('in one'));
    expect(Focus.of(seen).hasPrimaryFocus, isTrue);
    expect(had.hasPrimaryFocus, isFalse);
  });

  testWidgets('arrows go on from what is hidden with no frame around', (
    tester,
  ) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    final goes = KeyedSubtree(key: GlobalKey(), child: _button('goes', () {}));
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => ShellReachScope(
          reach: const ShellReach(steering: Steering.arrows),
          child: child!,
        ),
        home: Material(
          child: ValueListenableBuilder(
            valueListenable: shown,
            // Moved to where nothing takes the focus, which Flutter leaves with it.
            builder: (_, front, _) => Column(
              children: [
                if (front) goes,
                ExcludeFocus(child: front ? const SizedBox() : goes),
                _button('stays', () {}),
              ],
            ),
          ),
        ),
      ),
    );
    Focus.of(tester.element(find.text('goes'))).requestFocus();
    await tester.pumpAndSettle();
    final had = FocusManager.instance.primaryFocus!;
    shown.value = false;
    await tester.pumpAndSettle();
    expect(had.hasPrimaryFocus, isTrue);
    expect(had.canRequestFocus, isFalse);
    // Nothing lies over what was left.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    final stays = tester.element(find.text('stays'));
    expect(Focus.of(stays).hasPrimaryFocus, isTrue);
  });

  for (final steering in [Steering.pointer, Steering.arrows]) {
    testWidgets('closing a detail beside its list brings no keyboard: '
        '${steering.name}', (tester) async {
      var open = true;
      final search = TextEditingController(), name = TextEditingController();
      addTearDown(search.dispose);
      addTearDown(name.dispose);
      setSize(tester, 1300, 700);
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => ShellReachScope(
            reach: ShellReach(steering: steering),
            child: child!,
          ),
          home: Material(
            child: StatefulBuilder(
              builder: (context, setState) => ListDetail(
                onClose: () {},
                list: Column(
                  children: [
                    TextField(controller: search),
                    const Text('a run'),
                  ],
                ),
                detail: !open
                    ? null
                    : Column(
                        children: [
                          TextField(key: const Key('name'), controller: name),
                          _button('close', () => setState(() => open = false)),
                        ],
                      ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('name')));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.text('close'));
      await tester.pumpAndSettle();
      expect(find.text('close'), findsNothing);
      // In a browser the page's own field has the focus as soon as the app's has it.
      if (!kIsWeb) expect(tester.testTextInput.isVisible, isFalse);
      final at = FocusManager.instance.primaryFocus?.context;
      final onField = at?.findAncestorStateOfType<EditableTextState>() != null;
      if (steering == Steering.pointer) expect(onField, isFalse);
    });
  }

  testWidgets('what the app gives the focus to as a row goes keeps it', (
    tester,
  ) async {
    final runs = await start(tester);
    await pressAt(tester, find.text('move').at(2));
    expect(runs.runs, hasLength(5));
    expect(runs.other.hasPrimaryFocus, isTrue);
  });
}
