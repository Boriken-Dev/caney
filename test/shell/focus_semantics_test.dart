// What a screen reader is told of the keyboard's focus on each control of the shell and the sign-in screen that a keyboard reaches:
// the control is one node, focusable, focused while it has the focus, with its label read once.
import 'dart:ui' show Tristate;

import 'package:caney/caney.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

/// The node a screen reader is told of for [finder], the one that holds its render object's semantics.
SemanticsNode _node(WidgetTester tester, Finder finder) =>
    tester.getSemantics(finder);

/// Every label in the tree the platform is sent, a node at a time.
List<String> _labels(WidgetTester tester) {
  final labels = <String>[];
  void visit(SemanticsNode node) {
    final label = node.getSemanticsData().label;
    if (label.isNotEmpty) labels.add(label);
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return labels;
}

/// Gives the keyboard's focus to the control that draws [inside] and waits for the tree.
Future<FocusNode> _focus(WidgetTester tester, Finder inside) async {
  final node = Focus.of(tester.element(inside));
  node.requestFocus();
  // The focus changes in a microtask after the request, and the node it moved to rebuilds in the next frame.
  await tester.pump();
  await tester.pump();
  return node;
}

/// That [node] is the control's one node: focusable, focused as [focused] says, labelled [label] and read nowhere else.
void _expectOneFocusable(
  WidgetTester tester,
  SemanticsNode node,
  String label, {
  required bool focused,
}) {
  final data = node.getSemanticsData();
  expect(data.label, label);
  // A focusable node's focus is true or false; one that is not focusable has none.
  expect(
    data.flagsCollection.isFocused,
    focused ? Tristate.isTrue : Tristate.isFalse,
  );
  expect(data.hasAction(SemanticsAction.focus), isTrue, reason: 'focus action');
  expect(node.childrenCount, 0, reason: 'one node: $label');
  final heard = _labels(tester).where((each) => each.contains(label));
  expect(heard, [label], reason: 'read once');
}

const _sections = [
  AppSection(id: 'movies', label: 'Movies', icon: Icons.movie, main: _main),
  AppSection(id: 'shows', label: 'Shows', icon: Icons.tv, main: _main),
];

Widget _main(BuildContext context) => const SizedBox();

Widget _app(Widget child) => MaterialApp(
  theme: ThemeData(colorSchemeSeed: Colors.indigo),
  home: Scaffold(body: child),
);

void main() {
  for (final labelled in [false, true]) {
    testWidgets(
      'a rail entry (${labelled ? 'labelled' : 'icons'}) is one node, focusable and focused with the keyboard',
      (tester) async {
        final handle = tester.ensureSemantics();
        final badge = ValueNotifier(3);
        addTearDown(badge.dispose);
        await tester.pumpWidget(
          _app(
            SectionRail(
              sections: [
                AppSection(
                  id: 'movies',
                  label: 'Movies',
                  icon: Icons.movie,
                  badge: badge,
                  main: _main,
                ),
                _sections[1],
              ],
              selected: 'movies',
              onSelect: (_) {},
              labelled: labelled,
            ),
          ),
        );
        final movies = find.byIcon(Icons.movie);
        final shows = find.byIcon(Icons.tv);
        _expectOneFocusable(
          tester,
          _node(tester, movies),
          'Movies, 3 new',
          focused: false,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        _expectOneFocusable(
          tester,
          _node(tester, movies),
          'Movies, 3 new',
          focused: true,
        );
        expect(
          _node(tester, movies),
          matchesSemantics(
            label: 'Movies, 3 new',
            isButton: true,
            hasSelectedState: true,
            isSelected: true,
            hasTapAction: true,
            isFocusable: true,
            isFocused: true,
            hasFocusAction: true,
          ),
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        _expectOneFocusable(
          tester,
          _node(tester, movies),
          'Movies, 3 new',
          focused: false,
        );
        _expectOneFocusable(
          tester,
          _node(tester, shows),
          'Shows',
          focused: true,
        );
        handle.dispose();
      },
    );
  }

  testWidgets(
    'a screen reader\'s focus action gives the rail entry the keyboard\'s focus',
    (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          SectionRail(
            sections: _sections,
            selected: 'movies',
            onSelect: (_) {},
          ),
        ),
      );
      final node = _node(tester, find.byIcon(Icons.tv));
      tester.binding.renderViews.first.owner!.semanticsOwner!.performAction(
        node.id,
        SemanticsAction.focus,
      );
      await tester.pump();
      expect(
        Focus.of(tester.element(find.byIcon(Icons.tv))).hasPrimaryFocus,
        isTrue,
      );
      expect(
        node.getSemanticsData().flagsCollection.isFocused,
        Tristate.isTrue,
      );
      handle.dispose();
    },
  );

  testWidgets('a group\'s heading and divider in the rail are not focusable', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    const group = SectionGroup(id: 'work', label: 'Work');
    for (final labelled in [true, false]) {
      await tester.pumpWidget(
        _app(
          SectionRail(
            sections: [
              _sections[0],
              const AppSection(
                id: 'runs',
                label: 'Runs',
                icon: Icons.work,
                group: group,
                main: _main,
              ),
            ],
            selected: 'movies',
            onSelect: (_) {},
            labelled: labelled,
          ),
        ),
      );
      final data = tester
          .getSemantics(find.bySemanticsLabel('Work'))
          .getSemanticsData();
      expect(
        data.flagsCollection.isFocused,
        Tristate.none,
        reason: 'labelled: $labelled',
      );
      expect(data.hasAction(SemanticsAction.focus), isFalse);
    }
    handle.dispose();
  });

  testWidgets(
    'a phone bar entry is one node, focusable and focused with the keyboard',
    (tester) async {
      final handle = tester.ensureSemantics();
      setSize(tester, 390);
      final layout = ShellLayout();
      addTearDown(layout.dispose);
      await tester.pumpWidget(
        host(ShellFrame(sections: threeSections(), layout: layout)),
      );
      await tester.pumpAndSettle();
      final label = find.text('Section b');
      _expectOneFocusable(
        tester,
        _node(tester, label),
        'Section b',
        focused: false,
      );
      await _focus(tester, label);
      _expectOneFocusable(
        tester,
        _node(tester, label),
        'Section b',
        focused: true,
      );
      handle.dispose();
    },
  );

  testWidgets(
    'a side row is one node, focusable and focused with the keyboard',
    (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              SideRow(title: 'Inbox', subtitle: '3 unread', onTap: () {}),
              SideRow(title: 'Sent', selected: true, onTap: () {}),
            ],
          ),
        ),
      );
      final inbox = find.text('Inbox');
      final node = _node(tester, inbox);
      expect(
        node.getSemanticsData().flagsCollection.isFocused,
        Tristate.isFalse,
      );
      await _focus(tester, inbox);
      final now = _node(tester, inbox).getSemanticsData();
      expect(now.label, 'Inbox\n3 unread');
      expect(now.flagsCollection.isFocused, Tristate.isTrue);
      expect(now.flagsCollection.isButton, isTrue);
      expect(_node(tester, inbox).childrenCount, 0);
      handle.dispose();
    },
  );

  testWidgets('a resize divider is focusable and focused with the keyboard', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        SizedBox(
          height: 300,
          child: SplitPane(
            size: 200,
            first: const Text('first'),
            second: const Text('second'),
            dividerKey: const ValueKey('divider'),
          ),
        ),
      ),
    );
    final divider = find.byKey(const ValueKey('divider'));
    final node = _node(tester, divider);
    expect(node.getSemanticsData().flagsCollection.isFocused, Tristate.isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final data = _node(tester, divider).getSemanticsData();
    expect(data.flagsCollection.isFocused, Tristate.isTrue);
    expect(data.flagsCollection.isSlider, isTrue);
    expect(data.label, const ShellWords().resize);
    handle.dispose();
  });

  testWidgets('the rail is no node of its own with a pointer: the frame says '
      'as many nodes as its parts have', (tester) async {
    final handle = tester.ensureSemantics();
    setSize(tester, 1280);
    await tester.pumpWidget(
      _app(ShellFrame(layout: ShellLayout(), sections: _sections)),
    );
    await tester.pumpAndSettle();
    var nodes = 0;
    bool count(SemanticsNode node) {
      nodes++;
      node.visitChildren(count);
      return true;
    }

    count(
      tester
          .binding
          .renderViews
          .first
          .owner!
          .semanticsOwner!
          .rootSemanticsNode!,
    );
    expect(nodes, 10);
    handle.dispose();
  });

  testWidgets(
    'a sign-in method tab is one node, focusable and focused with the keyboard',
    (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          home: SignInScreen(
            methods: const [
              SignInMethod(SignInMethodKind.password, 'Password'),
              SignInMethod(SignInMethodKind.totp, 'One-time code'),
            ],
            callbacks: SignInCallbacks(
              password: (_, _) => const SignedIn(),
              totp: (_, _) => const SignedIn(),
            ),
            brand: const SignInBrand(name: 'Canoa'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tab = find.descendant(
        of: find.byKey(const ValueKey('sign-in-tab-totp')),
        matching: find.text('One-time code'),
      );
      _expectOneFocusable(
        tester,
        _node(tester, tab),
        'One-time code',
        focused: false,
      );
      await _focus(tester, tab);
      _expectOneFocusable(
        tester,
        _node(tester, tab),
        'One-time code',
        focused: true,
      );
      expect(
        _node(tester, tab),
        matchesSemantics(
          label: 'One-time code',
          isButton: true,
          hasSelectedState: true,
          isInMutuallyExclusiveGroup: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
          isFocusable: true,
          isFocused: true,
          hasFocusAction: true,
        ),
      );
      handle.dispose();
    },
  );
}
