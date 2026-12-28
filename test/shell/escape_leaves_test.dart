import 'dart:async';

import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// A page over a home, wrapped in `EscapeLeaves`.

const _page = Key('page');
final _navigator = GlobalKey<NavigatorState>();

Widget _framed(Widget child) => Scaffold(
  key: _page,
  body: EscapeLeaves(child: Center(child: child)),
);

Future<void> _open(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: _navigator,
      home: const Scaffold(body: Text('home')),
    ),
  );
  await _push(tester, page);
}

Future<void> _push(WidgetTester tester, Widget page) async {
  _navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => page));
  await tester.pumpAndSettle();
}

Future<bool> _escape(WidgetTester tester) async {
  final handled = await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  return handled;
}

Finder get _shown => find.byKey(_page);

Widget _button(String words, {bool autofocus = false}) =>
    TextButton(autofocus: autofocus, onPressed: () {}, child: Text(words));

class _Own extends Intent {
  const _Own();
}

/// A page to push that has nothing to take the focus.
Route<void> _editor() => MaterialPageRoute<void>(
  builder: (_) => const Material(child: EscapeLeaves(child: Text('editor'))),
);

/// A navigator of its own, with a button on its first page.
Widget _pane(GlobalKey<NavigatorState> navigator, String words) => Navigator(
  key: navigator,
  onGenerateRoute: (_) =>
      MaterialPageRoute<void>(builder: (_) => Material(child: _button(words))),
);

void _focus(WidgetTester tester, String words) =>
    Focus.of(tester.element(find.text(words))).requestFocus();

void main() {
  testWidgets('Escape leaves the page, from what has the focus in it', (
    tester,
  ) async {
    await _open(tester, _framed(_button('here', autofocus: true)));
    expect(await _escape(tester), isTrue);
    expect(_shown, findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('and when nothing in it has the focus', (tester) async {
    await _open(tester, _framed(_button('here')));
    await _escape(tester);
    expect(_shown, findsNothing);

    await _push(tester, _framed(_button('here', autofocus: true)));
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    await _escape(tester);
    expect(_shown, findsNothing);
  });

  testWidgets('and when the focus is on the same route outside it', (
    tester,
  ) async {
    await _open(
      tester,
      Scaffold(
        key: _page,
        body: Column(
          children: [
            _button('outside', autofocus: true),
            const EscapeLeaves(child: Text('inside')),
          ],
        ),
      ),
    );
    await _escape(tester);
    expect(_shown, findsNothing);
  });

  testWidgets('a field has no use for Escape, in a page with a Scaffold', (
    tester,
  ) async {
    await _open(tester, _framed(const TextField(autofocus: true)));
    await _escape(tester);
    expect(_shown, findsNothing);
  });

  testWidgets('a field being composed in keeps Escape', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await _open(
      tester,
      _framed(TextField(autofocus: true, controller: controller)),
    );
    controller.value = const TextEditingValue(
      text: 'abc',
      selection: TextSelection.collapsed(offset: 3),
      composing: TextRange(start: 0, end: 3),
    );
    await _escape(tester);
    expect(_shown, findsOneWidget);
    controller.value = const TextEditingValue(text: 'abc');
    await _escape(tester);
    expect(_shown, findsNothing);
  });

  testWidgets("a field's menu is closed first", (tester) async {
    await _open(tester, _framed(const TextField()));
    await tester.enterText(find.byType(EditableText), 'words here');
    await tester.longPress(find.byType(EditableText));
    await tester.pumpAndSettle();
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    await _escape(tester);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    expect(_shown, findsOneWidget);
    await _escape(tester);
    expect(_shown, findsNothing);
    // A browser shows its own menu over a field.
  }, skip: kIsWeb);

  testWidgets("a selection's menu is closed first", (tester) async {
    await _open(
      tester,
      _framed(const SelectionArea(child: Text('words here'))),
    );
    await tester.longPress(find.text('words here'));
    await tester.pumpAndSettle();
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    await _escape(tester);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    expect(_shown, findsOneWidget);
    await _escape(tester);
    expect(_shown, findsNothing);
  });

  testWidgets('an open menu is closed first', (tester) async {
    final menu = MenuController();
    await _open(
      tester,
      _framed(
        MenuAnchor(
          controller: menu,
          menuChildren: [
            MenuItemButton(onPressed: () {}, child: const Text('entry')),
          ],
          child: TextButton(
            autofocus: true,
            onPressed: menu.open,
            child: const Text('menu'),
          ),
        ),
      ),
    );
    menu.open();
    await tester.pumpAndSettle();
    await _escape(tester);
    expect(menu.isOpen, isFalse);
    expect(_shown, findsOneWidget);
    await _escape(tester);
    expect(_shown, findsNothing);
  });

  testWidgets('an open dropdown is closed first, a closed one has no use', (
    tester,
  ) async {
    await _open(
      tester,
      _framed(
        const DropdownMenu<int>(
          requestFocusOnTap: true,
          dropdownMenuEntries: [
            DropdownMenuEntry(value: 1, label: 'one'),
            DropdownMenuEntry(value: 2, label: 'two'),
          ],
        ),
      ),
    );
    await tester.tap(find.byType(EditableText));
    await tester.pumpAndSettle();
    expect(find.text('two').hitTestable(), findsOneWidget);
    await _escape(tester);
    expect(find.text('two').hitTestable(), findsNothing);
    expect(_shown, findsOneWidget);
    await _escape(tester);
    expect(_shown, findsNothing);
  });

  testWidgets('a field a shut menu is around has no use for Escape', (
    tester,
  ) async {
    await _open(
      tester,
      _framed(
        MenuAnchor(
          menuChildren: [
            MenuItemButton(onPressed: () {}, child: const Text('entry')),
          ],
          child: const TextField(autofocus: true),
        ),
      ),
    );
    await _escape(tester);
    expect(_shown, findsNothing);
  });

  testWidgets("an app's own key above a field keeps Escape", (tester) async {
    var taken = 0;
    await _open(
      tester,
      _framed(
        Actions(
          actions: {_Own: CallbackAction<_Own>(onInvoke: (_) => taken++)},
          child: const Shortcuts(
            shortcuts: {SingleActivator(LogicalKeyboardKey.escape): _Own()},
            child: TextField(autofocus: true),
          ),
        ),
      ),
    );
    await _escape(tester);
    expect(taken, 1);
    expect(_shown, findsOneWidget);
  });

  testWidgets("a field's offered words are closed first", (tester) async {
    await _open(
      tester,
      _framed(
        Autocomplete<String>(optionsBuilder: (_) => const ['alpha', 'beta']),
      ),
    );
    await tester.tap(find.byType(EditableText));
    await tester.enterText(find.byType(EditableText), 'a');
    await tester.pumpAndSettle();
    expect(find.text('beta'), findsOneWidget);
    await _escape(tester);
    expect(find.text('beta'), findsNothing);
    expect(_shown, findsOneWidget);
    await _escape(tester);
    expect(_shown, findsNothing);
  });

  testWidgets('an open drawer is closed first', (tester) async {
    await _open(
      tester,
      Scaffold(
        key: _page,
        drawer: Drawer(child: _button('in the drawer', autofocus: true)),
        body: EscapeLeaves(child: _button('open')),
      ),
    );
    tester.state<ScaffoldState>(find.byKey(_page)).openDrawer();
    await tester.pumpAndSettle();
    await _escape(tester);
    expect(find.text('in the drawer'), findsNothing);
    expect(_shown, findsOneWidget);
    await _escape(tester);
    expect(_shown, findsNothing);
  });

  testWidgets('a key of its own in the page keeps Escape', (tester) async {
    var taken = 0;
    await _open(
      tester,
      _framed(
        CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () => taken++,
          },
          child: _button('here', autofocus: true),
        ),
      ),
    );
    await _escape(tester);
    expect(taken, 1);
    expect(_shown, findsOneWidget);
  });

  testWidgets('a guarded form is asked, once a press', (tester) async {
    var asked = 0;
    await _open(
      tester,
      _framed(
        PopScope(
          canPop: false,
          onPopInvokedWithResult: (popped, _) {
            if (!popped) asked++;
          },
          child: const TextField(autofocus: true),
        ),
      ),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(asked, 1);
    expect(_shown, findsOneWidget);
  });

  testWidgets('the key that asked does not close the question', (tester) async {
    await _open(
      tester,
      _framed(
        Builder(
          builder: (context) => PopScope(
            canPop: false,
            onPopInvokedWithResult: (popped, _) {
              if (popped) return;
              showShellDialog<void>(
                context,
                builder: (_) => const ShellDialog(
                  title: 'Discard?',
                  body: Text('what was typed'),
                ),
              );
            },
            child: _button('here', autofocus: true),
          ),
        ),
      ),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Discard?'), findsOneWidget);
    // The next press is the dialog's, and the one after it the page's again.
    await _escape(tester);
    expect(find.text('Discard?'), findsNothing);
    expect(_shown, findsOneWidget);
  });

  testWidgets('a held Escape leaves one page', (tester) async {
    await _open(tester, _framed(_button('first', autofocus: true)));
    await _push(
      tester,
      Scaffold(body: EscapeLeaves(child: _button('second', autofocus: true))),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('second'), findsNothing);
    expect(find.text('first'), findsOneWidget);
    await _escape(tester);
    expect(find.text('first'), findsNothing);
  });

  testWidgets('a key held with another is not Escape', (tester) async {
    await _open(tester, _framed(_button('here', autofocus: true)));
    for (final held in [
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.metaLeft,
    ]) {
      await tester.sendKeyDownEvent(held);
      await _escape(tester);
      await tester.sendKeyUpEvent(held);
      expect(_shown, findsOneWidget, reason: '$held');
    }
  });

  testWidgets('a dialog over the page is closed, not the page', (tester) async {
    await _open(tester, _framed(_button('here', autofocus: true)));
    unawaited(
      showShellDialog<void>(
        tester.element(find.text('here')),
        builder: (_) => const ShellDialog(title: 'Over', body: Text('words')),
      ),
    );
    await tester.pumpAndSettle();
    await _escape(tester);
    expect(find.text('Over'), findsNothing);
    expect(_shown, findsOneWidget);
  });

  testWidgets('of two pages one inside the other, the inner is left', (
    tester,
  ) async {
    final inner = GlobalKey<NavigatorState>();
    Widget within(String words, {bool autofocus = false}) => Material(
      child: EscapeLeaves(child: _button(words, autofocus: autofocus)),
    );
    await _open(
      tester,
      _framed(
        Navigator(
          key: inner,
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (_) => within('inner first', autofocus: true),
          ),
        ),
      ),
    );
    for (final focused in [true, false]) {
      inner.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => within('inner second', autofocus: focused),
        ),
      );
      await tester.pumpAndSettle();
      if (!focused) FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      await _escape(tester);
      expect(find.text('inner second'), findsNothing, reason: '$focused');
      expect(_shown, findsOneWidget, reason: '$focused');
    }
    // The inner navigator has nothing left to leave: the page around it is left.
    await _escape(tester);
    expect(_shown, findsNothing);
  });

  for (final (name, around) in <(String, Widget Function(int, List<Widget>))>[
    ('an IndexedStack', (at, of) => IndexedStack(index: at, children: of)),
    (
      'a KeptAlive',
      (at, of) => Stack(
        children: [
          for (final (i, child) in of.indexed)
            KeptAlive(shown: i == at, child: child),
        ],
      ),
    ),
    (
      'an Offstage',
      (at, of) => Stack(
        children: [
          for (final (i, child) in of.indexed)
            Offstage(offstage: i != at, child: child),
        ],
      ),
    ),
  ]) {
    testWidgets('a page $name hides is not left', (tester) async {
      final inner = GlobalKey<NavigatorState>();
      final shown = ValueNotifier(0);
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: ValueListenableBuilder(
              valueListenable: shown,
              builder: (_, at, _) => around(at, [
                _pane(inner, 'first'),
                Center(child: _button('elsewhere')),
              ]),
            ),
          ),
        ),
      );
      inner.currentState!.push(_editor());
      await tester.pumpAndSettle();
      shown.value = 1;
      await tester.pumpAndSettle();
      _focus(tester, 'elsewhere');
      await tester.pump();
      await _escape(tester);
      expect(inner.currentState!.canPop(), isTrue, reason: 'from a button');
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      await _escape(tester);
      expect(inner.currentState!.canPop(), isTrue, reason: 'from nothing');
      // Shown again, it is left.
      shown.value = 0;
      await tester.pumpAndSettle();
      await _escape(tester);
      expect(inner.currentState!.canPop(), isFalse);
    });
  }

  testWidgets('Escape in one pane leaves no page of another', (tester) async {
    final left = GlobalKey<NavigatorState>();
    final right = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            Expanded(child: _pane(left, 'left')),
            Expanded(child: _pane(right, 'right')),
          ],
        ),
      ),
    );
    right.currentState!.push(_editor());
    await tester.pumpAndSettle();
    _focus(tester, 'left');
    await tester.pump();
    expect(await _escape(tester), isFalse);
    expect(right.currentState!.canPop(), isTrue);
  });

  for (final (name, beside) in [('around it', false), ('beside it', true)]) {
    testWidgets(
      'a dialog that must be answered, on a navigator $name, is not gone past',
      (tester) async {
        final inner = GlobalKey<NavigatorState>();
        final pane = _pane(inner, 'ask');
        await _open(
          tester,
          beside
              ? Scaffold(
                  body: Column(
                    children: [
                      const EscapeLeaves(child: Text('page')),
                      Expanded(child: pane),
                    ],
                  ),
                )
              : _framed(pane),
        );
        unawaited(
          showDialog<void>(
            context: tester.element(find.text('ask')),
            useRootNavigator: false,
            barrierDismissible: false,
            builder: (_) =>
                AlertDialog(actions: [_button('answer', autofocus: true)]),
          ),
        );
        await tester.pumpAndSettle();
        await _escape(tester);
        expect(_navigator.currentState!.canPop(), isTrue);
        expect(inner.currentState!.canPop(), isTrue);
      },
    );
  }

  testWidgets('a page on a navigator in it, with no EscapeLeaves of its own, '
      'is not gone past', (tester) async {
    final inner = GlobalKey<NavigatorState>();
    await _open(tester, _framed(_pane(inner, 'first')));
    inner.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => Material(child: _button('second', autofocus: true)),
      ),
    );
    await tester.pumpAndSettle();
    await _escape(tester);
    expect(_navigator.currentState!.canPop(), isTrue);
    expect(inner.currentState!.canPop(), isTrue);
  });

  testWidgets('at a shut dropdown an open tooltip is closed before the page', (
    tester,
  ) async {
    await _open(
      tester,
      _framed(
        const Column(
          children: [
            Tooltip(message: 'help', child: Text('what')),
            DropdownMenu<int>(
              requestFocusOnTap: true,
              dropdownMenuEntries: [DropdownMenuEntry(value: 1, label: 'one')],
            ),
          ],
        ),
      ),
    );
    tester
        .widget<EditableText>(find.byType(EditableText))
        .focusNode
        .requestFocus();
    await tester.pump();
    tester.state<TooltipState>(find.byType(Tooltip)).ensureTooltipVisible();
    await tester.pumpAndSettle();
    expect(find.text('help'), findsOneWidget);
    await _escape(tester);
    expect(find.text('help'), findsNothing);
    expect(_navigator.currentState!.canPop(), isTrue);
    await _escape(tester);
    expect(_navigator.currentState!.canPop(), isFalse);
  });

  testWidgets('a release lost with the app does not cost the next press', (
    tester,
  ) async {
    await _open(
      tester,
      _framed(
        Builder(
          builder: (context) => PopScope(
            canPop: false,
            onPopInvokedWithResult: (popped, _) {
              if (popped) return;
              showShellDialog<void>(
                context,
                builder: (_) => const ShellDialog(
                  title: 'Discard?',
                  body: Text('what was typed'),
                ),
              );
            },
            child: _button('here', autofocus: true),
          ),
        ),
      ),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    // Let go in another program: the next press is told as a repeat.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    // In a browser the focus is gone meanwhile, and back a frame later.
    await tester.pumpAndSettle();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Discard?'), findsNothing);
  });

  testWidgets('with no page under it Escape is nobody\'s', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: _framed(_button('here', autofocus: true))),
    );
    expect(await _escape(tester), isFalse);
    expect(_shown, findsOneWidget);
  });
}
