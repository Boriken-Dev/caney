// TabStrip: what is drawn in how much room, the menu of the rest, keys, closing, moving, renaming, a tab's menu, widths that hold under the
// pointer and while titles change, and what a screen reader hears.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _needs = TabMark(label: 'needs you', color: Colors.orange, urgency: 3);
const _works = TabMark(label: 'working', urgency: 1);

const _surfaces = [
  ShellTab(id: 'details', label: 'Details', icon: Icons.info_outline),
  ShellTab(id: 'changes', label: 'Changes', icon: Icons.difference, badge: 3),
  ShellTab(id: 'files', label: 'Files', icon: Icons.folder_outlined),
  ShellTab(id: 'agents', label: 'Subagents', icon: Icons.group, badge: 2),
];

/// [count] shells, which share an icon.
List<ShellTab> _shells(int count, {TabMark? Function(int)? mark}) => [
  for (var i = 0; i < count; i++)
    ShellTab(
      id: 's$i',
      label: 'Shell number $i',
      icon: Icons.terminal,
      badge: i,
      mark: mark?.call(i),
    ),
];

class _Page extends StatefulWidget {
  const _Page({
    super.key,
    required this.tabs,
    this.selected,
    this.width = 400,
    this.menu,
    this.addItems,
    this.drops = true,
    this.density = VisualDensity.compact,
    this.direction = TextDirection.ltr,
    this.scale = 1,
    this.edits = true,
  });

  final List<ShellTab> tabs;
  final String? selected;
  final double width, scale;
  final FutureOr<List<ShellMenuItem>> Function(String)? menu;
  final ShellMenuItems? addItems;
  final bool drops, edits;
  final VisualDensity density;
  final TextDirection direction;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  late List<ShellTab> tabs = [...widget.tabs];
  late String? selected = widget.selected ?? tabs.firstOrNull?.id;
  late double width = widget.width;
  final asked = <String>[], moved = <(String, int)>[], named = <String>[];

  void change(VoidCallback set) => setState(set);

  List<String> get order => [for (final tab in tabs) tab.id];

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: ThemeData(
      extensions: [
        LookTokens.fromScheme(ColorScheme.fromSeed(seedColor: Colors.teal))
            .copyWith(density: widget.density),
      ],
    ),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(widget.scale),
        disableAnimations: true,
      ),
      child: Directionality(textDirection: widget.direction, child: child!),
    ),
    home: Material(
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: SizedBox(
          width: width,
          child: TabStrip(
            label: 'Panel',
            tabs: tabs,
            selected: selected,
            onSelect: (id) => setState(() => selected = id),
            onClose: !widget.edits
                ? null
                : (id) {
                    asked.add(id);
                    if (!widget.drops) return;
                    setState(() {
                      final at = tabs.indexWhere((tab) => tab.id == id);
                      tabs.removeAt(at);
                      if (selected == id) {
                        selected = tabs.isEmpty
                            ? null
                            : tabs[at.clamp(0, tabs.length - 1)].id;
                      }
                    });
                  },
            onMove: !widget.edits
                ? null
                : (id, to) => setState(() {
                    moved.add((id, to));
                    final tab = tabs.firstWhere((tab) => tab.id == id);
                    tabs
                      ..remove(tab)
                      ..insert(to, tab);
                  }),
            onRename: !widget.edits
                ? null
                : (id, name) => setState(() {
                    named.add(name);
                    final at = tabs.indexWhere((tab) => tab.id == id);
                    tabs[at] = ShellTab(
                      id: id,
                      label: name,
                      icon: tabs[at].icon,
                    );
                  }),
            menu: widget.menu,
            addItems: widget.addItems,
          ),
        ),
      ),
    ),
  );
}

final _key = GlobalKey<_PageState>();
_PageState get _page => _key.currentState!;

Finder _view(String id) => find.byKey(ValueKey(id));
bool _drawn(String id) => _view(id).evaluate().isNotEmpty;
Rect _rect(WidgetTester tester, String id) => tester.getRect(_view(id));

/// The label of a tab, where it is drawn with one.
bool _worded(String id, String label) => find
    .descendant(of: _view(id), matching: find.text(label))
    .evaluate()
    .isNotEmpty;

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _with(
  WidgetTester tester,
  List<LogicalKeyboardKey> held,
  LogicalKeyboardKey key,
) async {
  for (final each in held) {
    await tester.sendKeyDownEvent(each);
  }
  await _press(tester, key);
  for (final each in held.reversed) {
    await tester.sendKeyUpEvent(each);
  }
  await tester.pumpAndSettle();
}

Future<TestGesture> _mouse(WidgetTester tester, Offset at) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: at);
  addTearDown(mouse.removePointer);
  await tester.pumpAndSettle();
  return mouse;
}

void main() {
  testWidgets(
    'with room all have their labels; with less, icons where they say '
    'which one it is; then the rest is in a menu',
    (tester) async {
      await tester.pumpWidget(_Page(key: _key, tabs: _surfaces, width: 900));
      for (final tab in _surfaces) {
        expect(_worded(tab.id, tab.label), isTrue);
      }
      _page.change(() => _page.width = 260);
      await tester.pumpAndSettle();
      expect(_worded('details', 'Details'), isTrue, reason: 'the selected one');
      expect(_drawn('agents'), isTrue);
      expect(_worded('agents', 'Subagents'), isFalse);
      _page.change(() => _page.width = 170);
      await tester.pumpAndSettle();
      expect(_worded('details', 'Details'), isTrue);
      expect(_drawn('agents'), isFalse);
      expect(find.textContaining('+'), findsOneWidget);

      await tester.tap(find.textContaining('+'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Subagents'));
      await tester.pumpAndSettle();
      expect(_page.selected, 'agents');
      expect(_worded('agents', 'Subagents'), isTrue);
    },
  );

  testWidgets(
    'nothing overflows and the selected tab is there at every width',
    (tester) async {
      for (final scale in [1.0, 2.0]) {
        for (final tabs in [_surfaces, _shells(12), _shells(0)]) {
          final key = GlobalKey<_PageState>();
          await tester.pumpWidget(
            _Page(
              key: key,
              tabs: tabs,
              scale: scale,
              selected: tabs.lastOrNull?.id,
              addItems: () => const [],
            ),
          );
          for (var width = 80.0; width < 1500; width += 37) {
            key.currentState!.change(() => key.currentState!.width = width);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: '$width at $scale');
            if (tabs.isEmpty) continue;
            final last = _rect(tester, tabs.last.id);
            expect(last.width, greaterThan(0));
            expect(last.right, lessThanOrEqualTo(width));
          }
        }
      }
    },
  );

  testWidgets('tabs that share an icon are never their icons alone', (
    tester,
  ) async {
    await tester.pumpWidget(_Page(key: _key, tabs: _shells(9), width: 560));
    final drawn = [
      for (final tab in _page.tabs)
        if (_drawn(tab.id)) tab,
    ];
    expect(drawn.length, greaterThan(1));
    for (final tab in drawn) {
      expect(_worded(tab.id, tab.label), isTrue);
    }
  });

  testWidgets('the menu says the most urgent mark and the sum of the counts '
      'under it', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _Page(
        key: _key,
        tabs: _shells(
          6,
          mark: (i) => switch (i) {
            3 => _works,
            4 => _needs,
            5 => _works,
            _ => null,
          },
        ),
        width: 200,
      ),
    );
    final hidden = [
      for (final tab in _page.tabs)
        if (!_drawn(tab.id)) tab,
    ];
    expect(hidden.map((tab) => tab.id), containsAll(['s3', 's4', 's5']));
    final sum = hidden.fold(0, (sum, tab) => sum + tab.badge);
    expect(
      find.bySemanticsLabel('${hidden.length} more tabs, $sum new, needs you'),
      findsOneWidget,
    );
    await tester.tap(find.text('+${hidden.length}'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(
        RegExp('^Shell number 4, 4 new, needs you, tab 5 of 6'),
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('in the least room the menu still shows that something waits', (
    tester,
  ) async {
    await tester.pumpWidget(
      _Page(
        key: _key,
        tabs: _shells(6, mark: (i) => i == 4 ? _needs : null),
        width: 90,
      ),
    );
    expect(find.textContaining('+'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(TabStrip),
        matching: find.byWidgetPredicate(
          (each) =>
              each is DecoratedBox &&
              each.decoration ==
                  const BoxDecoration(
                    color: Colors.orange,
                    shape: BoxShape.circle,
                  ),
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('one Tab stop, arrows and Home and End, Enter selects', (
    tester,
  ) async {
    for (final direction in TextDirection.values) {
      final key = GlobalKey<_PageState>();
      final rtl = direction == TextDirection.rtl;
      await tester.pumpWidget(
        _Page(key: key, tabs: _surfaces, width: 900, direction: direction),
      );
      final page = key.currentState!;
      await _press(tester, LogicalKeyboardKey.tab);
      await _press(
        tester,
        rtl ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight,
      );
      expect(page.selected, 'details', reason: 'an arrow moves the focus');
      await _press(tester, LogicalKeyboardKey.enter);
      expect(page.selected, 'changes');
      await _press(tester, LogicalKeyboardKey.end);
      await _press(tester, LogicalKeyboardKey.space);
      expect(page.selected, 'agents');
      await _press(tester, LogicalKeyboardKey.home);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(page.selected, 'details');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('closing only asks: its button, the middle button, Delete', (
    tester,
  ) async {
    await tester.pumpWidget(
      _Page(key: _key, tabs: _surfaces, width: 900, drops: false),
    );
    await tester.tap(
      find.descendant(of: _view('details'), matching: find.byIcon(Icons.close)),
    );
    await tester.tap(_view('files'), buttons: kTertiaryButton);
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.tab);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.delete);
    expect(_page.asked, ['details', 'files', 'changes']);
    expect(_page.selected, 'details');
    expect(_drawn('files'), isTrue);
  });

  testWidgets(
    'a tab under the pointer has a close button, in the width it had',
    (tester) async {
      await tester.pumpWidget(_Page(key: _key, tabs: _surfaces, width: 900));
      final before = _rect(tester, 'files');
      final close = find.descendant(
        of: _view('files'),
        matching: find.byIcon(Icons.close),
      );
      expect(close, findsNothing);
      final mouse = await _mouse(tester, before.center);
      expect(_rect(tester, 'files'), before);
      // "Files" is short: with no room for the button beside it there is none.
      expect(close.evaluate().length, lessThan(2));
      await mouse.moveTo(_rect(tester, 'agents').center);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: _view('agents'),
          matching: find.byIcon(Icons.close),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('tabs closed one after the other under the pointer keep their '
      'width until it leaves', (tester) async {
    await tester.pumpWidget(_Page(key: _key, tabs: _shells(5), width: 760));
    final width = _rect(tester, 's1').width;
    final mouse = await _mouse(tester, _rect(tester, 's1').center);
    for (final id in ['s1', 's2']) {
      await tester.tap(
        _view(id),
        buttons: kTertiaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
    }
    expect(_page.asked, ['s1', 's2']);
    expect(_rect(tester, 's3').width, width);
    await mouse.moveTo(const Offset(300, 400));
    await tester.pumpAndSettle();
    expect(_rect(tester, 's3').width, greaterThan(width));
  });

  testWidgets(
    'titles, counts and marks that change never move the selected tab',
    (tester) async {
      for (final width in [300.0, 500.0, 1200.0]) {
        final key = GlobalKey<_PageState>();
        await tester.pumpWidget(
          _Page(key: key, tabs: _shells(4), selected: 's2', width: width),
        );
        final page = key.currentState!;
        final at = _rect(tester, 's2').left;
        for (final title in ['a', 'npm run build --watch everything', 'zsh']) {
          page.change(() {
            for (var i = 0; i < 4; i++) {
              page.tabs[i] = ShellTab(
                id: 's$i',
                label: '$title $i',
                icon: Icons.terminal,
                badge: title.length,
                mark: title == 'zsh' ? null : _works,
              );
            }
          });
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(_rect(tester, 's2').left, at, reason: '$title at $width');
        }
      }
    },
  );

  testWidgets('moved by a drag, by keys and by its menu, and the new place is '
      'said', (tester) async {
    final said = <String>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      (message) async {
        said.add(((message as Map)['data'] as Map)['message'] as String);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(
            SystemChannels.accessibility,
            null,
          ),
    );
    await tester.pumpWidget(_Page(key: _key, tabs: _surfaces, width: 900));
    Future<void> drag(String id, double to) async {
      final mouse = await tester.startGesture(
        _rect(tester, id).center,
        kind: PointerDeviceKind.mouse,
      );
      for (var i = 0; i < 10; i++) {
        await mouse.moveBy(Offset((to - _rect(tester, id).center.dx) / 2, 0));
        await tester.pump();
      }
      await mouse.up();
      await tester.pumpAndSettle();
    }

    await drag('details', _rect(tester, 'files').center.dx + 10);
    expect(_page.order, ['changes', 'files', 'details', 'agents']);
    await drag('agents', 0);
    expect(_page.order, ['agents', 'changes', 'files', 'details']);
    await drag('changes', _rect(tester, 'changes').center.dx + 5);
    expect(_page.moved, hasLength(2), reason: 'let go where it was');

    Focus.of(tester.element(find.text('Details'))).requestFocus();
    await tester.pumpAndSettle();
    await _with(tester, [
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.shiftLeft,
    ], LogicalKeyboardKey.arrowLeft);
    expect(_page.order, ['agents', 'changes', 'details', 'files']);
    expect(said.last, 'Details, moved to 3 of 4');

    await tester.tap(_view('files'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move right'));
    await tester.pumpAndSettle();
    expect(_page.order.last, 'files', reason: 'the last goes no further');
    await _press(tester, LogicalKeyboardKey.escape);
  });

  testWidgets('a drag puts a tab beside the one it is dropped at when others '
      'are in the menu', (tester) async {
    await tester.pumpWidget(_Page(key: _key, tabs: _shells(9), width: 560));
    final drawn = [
      for (final id in _page.order)
        if (_drawn(id)) id,
    ];
    final mouse = await tester.startGesture(
      _rect(tester, 's0').center,
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 20; i++) {
      await mouse.moveBy(const Offset(25, 0));
      await tester.pump();
    }
    await mouse.up();
    await tester.pumpAndSettle();
    expect(_page.moved.single, ('s0', drawn.length - 1));
  });

  testWidgets('its menu has the app\'s entries as they are at the press, late '
      'ones too, then the strip\'s own', (tester) async {
    var word = 'Restart';
    final late = Completer<List<ShellMenuItem>>();
    final ran = <String>[];
    await tester.pumpWidget(
      _Page(
        key: _key,
        tabs: _surfaces,
        width: 900,
        menu: (id) => id == 'files'
            ? late.future
            : [
                ShellMenuItem(label: '$word $id', onPressed: () => ran.add(id)),
                const ShellMenuItem(label: 'Not now', onPressed: null),
              ],
      ),
    );
    word = 'Stop';
    await tester.tap(_view('changes'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop changes'));
    await tester.pumpAndSettle();
    expect(ran, ['changes']);

    await tester.longPress(_view('files'));
    await tester.pumpAndSettle();
    expect(find.text('Loading…'), findsOneWidget);
    late.complete([ShellMenuItem(label: 'Come', onPressed: () {})]);
    await tester.pumpAndSettle();
    expect(find.text('Come'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.escape);

    await _press(tester, LogicalKeyboardKey.tab);
    await _press(tester, LogicalKeyboardKey.contextMenu);
    expect(find.text('Stop details'), findsOneWidget);
  });

  testWidgets('F2 renames in place; Escape and an empty name do not', (
    tester,
  ) async {
    await tester.pumpWidget(_Page(key: _key, tabs: _shells(3), width: 500));
    await _press(tester, LogicalKeyboardKey.tab);
    await _press(tester, LogicalKeyboardKey.f2);
    await tester.enterText(find.byType(TextField), 'x');
    await _press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(TextField), findsNothing);
    await _press(tester, LogicalKeyboardKey.f2);
    await tester.enterText(find.byType(TextField), '  ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(_page.named, isEmpty);
    await _press(tester, LogicalKeyboardKey.f2);
    await tester.enterText(find.byType(TextField), ' build ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(_page.named, ['build']);
    expect(find.text('build'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(_page.selected, 's1', reason: 'the keyboard is at the tab again');
  });

  testWidgets('the button that adds has entries that come late, and one that '
      'fails says so', (tester) async {
    var fail = false;
    await tester.pumpWidget(
      _Page(
        key: _key,
        tabs: _surfaces,
        addItems: () async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          if (fail) throw StateError('no host');
          return [const ShellMenuItem(label: 'Terminal', onPressed: null)];
        },
      ),
    );
    await tester.tap(find.byTooltip('New tab'));
    await tester.pump();
    expect(find.text('Loading…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('Terminal'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.escape);
    fail = true;
    await tester.tap(find.byTooltip('New tab'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.takeException(), isStateError);
    await tester.pumpAndSettle();
    expect(find.text('This could not be loaded'), findsOneWidget);
  });

  testWidgets('a screen reader hears a tab with its count, its place and '
      'whether it is selected', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_Page(key: _key, tabs: _surfaces, width: 260));
    expect(
      tester.getSemantics(find.bySemanticsLabel('Details, tab 1 of 4')),
      isSemantics(
        role: SemanticsRole.tab,
        isSelected: true,
        hasTapAction: true,
        isFocusable: true,
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Changes, 3 new, tab 2 of 4')),
      isSemantics(role: SemanticsRole.tab, isSelected: false),
    );
    handle.dispose();
  });

  testWidgets('its height is by the density, and grows with the text', (
    tester,
  ) async {
    Future<double> height({double scale = 1, VisualDensity? density}) async {
      await tester.pumpWidget(
        _Page(
          key: UniqueKey(),
          tabs: _surfaces,
          scale: scale,
          density: density ?? VisualDensity.compact,
        ),
      );
      return tester.getSize(find.byType(TabStrip)).height;
    }

    expect(await height(), 35);
    expect(await height(density: VisualDensity.standard), 44);
    expect(await height(scale: 2), greaterThan(40));
  });

  testWidgets(
    'one the person only looks at has no close, move, rename or menu',
    (tester) async {
      await tester.pumpWidget(
        _Page(key: _key, tabs: _surfaces, width: 900, edits: false),
      );
      expect(find.byIcon(Icons.close), findsNothing);
      await tester.tap(_view('files'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.byType(Divider), findsNothing);
      expect(find.text('This could not be loaded'), findsNothing);
      expect(find.text('Nothing here'), findsNothing);
      await _press(tester, LogicalKeyboardKey.tab);
      await _press(tester, LogicalKeyboardKey.f2);
      expect(find.byType(TextField), findsNothing);
    },
  );
}
