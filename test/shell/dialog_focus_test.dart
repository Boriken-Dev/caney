// showShellDialog and the focus of the pages under it: what takes it there gives it back to the dialog, and the page's control
// has it again once the dialog closes, by pointer and by remote.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _ok = LogicalKeyboardKey.select;
const _down = LogicalKeyboardKey.arrowDown;

Widget _app(
  Widget home, {
  Key? key,
  bool remote = false,
  Widget Function(Widget child)? around,
}) => MaterialApp(
  key: key,
  builder: (context, child) => ShellReachScope(
    reach: ShellReach(steering: remote ? Steering.arrows : Steering.pointer),
    child: around?.call(child!) ?? child!,
  ),
  home: Material(child: home),
);

/// A second view of the test's one window.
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

FocusNode _node(WidgetTester tester, String name) {
  final node = FocusNode(debugLabel: name);
  addTearDown(node.dispose);
  return node;
}

/// A dialog with a button that closes it.
Future<void> _dialog(BuildContext context, {Widget body = const SizedBox()}) =>
    showShellDialog<void>(
      context,
      builder: (context) => ShellDialog(
        title: 'Filters',
        body: body,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('done'),
          ),
        ],
      ),
    );

/// Presses the dialog's button: with a remote it has the focus.
Future<void> _close(WidgetTester tester, bool remote) async {
  if (remote) {
    await tester.sendKeyEvent(_ok);
  } else {
    await tester.tap(find.text('done'));
  }
  await tester.pumpAndSettle();
  expect(find.byType(ShellDialog), findsNothing);
}

/// What is asked of the system's keyboard.
List<String> _calls(WidgetTester tester) => [
  for (final call in tester.testTextInput.log)
    if (const {
      'TextInput.setClient',
      'TextInput.clearClient',
      'TextInput.show',
      'TextInput.hide',
    }.contains(call.method))
      call.method,
];

void main() {
  for (final remote in [false, true]) {
    final by = remote ? 'by remote' : 'by pointer';

    for (final button in [false, true]) {
      final menu = button ? 'PopupMenuButton' : 'showMenu';
      testWidgets('after a $menu opened a dialog, the row has the focus, $by', (
        tester,
      ) async {
        final row = _node(tester, 'row');
        await tester.pumpWidget(
          _app(
            remote: remote,
            Builder(
              builder: (context) {
                Future<void> open() => _dialog(context);
                return Align(
                  alignment: Alignment.topLeft,
                  child: button
                      ? PopupMenuButton<String>(
                          onSelected: (_) => unawaited(open()),
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'edit', child: Text('Edit')),
                          ],
                          child: Focus(
                            focusNode: row,
                            child: const Text('Row'),
                          ),
                        )
                      : TextButton(
                          focusNode: row,
                          onPressed: () async {
                            final chosen = await showMenu<String>(
                              context: context,
                              position: RelativeRect.fill,
                              items: const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Edit'),
                                ),
                              ],
                            );
                            if (chosen != null) unawaited(open());
                          },
                          child: const Text('Row'),
                        ),
                );
              },
            ),
          ),
        );
        row.requestFocus();
        await tester.pump();
        expect(row.hasPrimaryFocus, isTrue);
        await tester.tap(find.text('Row'));
        await tester.pumpAndSettle();
        if (remote) {
          await tester.sendKeyEvent(_down);
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(_ok);
        } else {
          await tester.tap(find.text('Edit'));
        }
        await tester.pumpAndSettle();
        expect(find.byType(ShellDialog), findsOneWidget);
        await _close(tester, remote);
        expect(row.hasPrimaryFocus, isTrue);
      });
    }

    testWidgets('a dialog on a second page leaves the first page\'s row, $by', (
      tester,
    ) async {
      final row = _node(tester, 'row');
      late BuildContext first, second;
      await tester.pumpWidget(
        _app(
          remote: remote,
          Builder(
            builder: (context) {
              first = context;
              return TextButton(
                focusNode: row,
                onPressed: () {},
                child: const Text('Row'),
              );
            },
          ),
        ),
      );
      row.requestFocus();
      await tester.pump();
      unawaited(
        Navigator.of(first).push(
          MaterialPageRoute<void>(
            builder: (context) {
              second = context;
              return const Material(child: SizedBox());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      unawaited(_dialog(second));
      await tester.pumpAndSettle();
      await _close(tester, remote);
      Navigator.of(second).pop();
      await tester.pumpAndSettle();
      expect(row.hasPrimaryFocus, isTrue);
    });

    testWidgets('a Flutter dialog under a dialog leaves the page\'s row, $by', (
      tester,
    ) async {
      final row = _node(tester, 'row');
      late BuildContext page, under;
      await tester.pumpWidget(
        _app(
          remote: remote,
          Builder(
            builder: (context) {
              page = context;
              return TextButton(
                focusNode: row,
                onPressed: () {},
                child: const Text('Row'),
              );
            },
          ),
        ),
      );
      row.requestFocus();
      await tester.pump();
      unawaited(
        showDialog<void>(
          context: page,
          builder: (context) {
            under = context;
            return const AlertDialog(content: Text('Under'));
          },
        ),
      );
      await tester.pumpAndSettle();
      unawaited(_dialog(under));
      await tester.pumpAndSettle();
      await _close(tester, remote);
      Navigator.of(under).pop();
      await tester.pumpAndSettle();
      expect(row.hasPrimaryFocus, isTrue);
    });

    testWidgets('a page popped as a dialog opens leaves the row below, $by', (
      tester,
    ) async {
      final row = _node(tester, 'row');
      late BuildContext first, second;
      await tester.pumpWidget(
        _app(
          remote: remote,
          Builder(
            builder: (context) {
              first = context;
              return TextButton(
                focusNode: row,
                onPressed: () {},
                child: const Text('Row'),
              );
            },
          ),
        ),
      );
      row.requestFocus();
      await tester.pump();
      unawaited(
        Navigator.of(first).push(
          MaterialPageRoute<void>(
            builder: (context) {
              second = context;
              return const Material(child: SizedBox());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      Navigator.of(second).pop();
      unawaited(_dialog(first));
      await tester.pumpAndSettle();
      await _close(tester, remote);
      expect(row.hasPrimaryFocus, isTrue);
    });

    testWidgets('a dialog shown as a page opens leaves its autofocus field, '
        '$by', (tester) async {
      final field = _node(tester, 'field');
      var shown = false;
      await tester.pumpWidget(
        _app(
          remote: remote,
          Builder(
            builder: (context) {
              if (!shown) {
                shown = true;
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => unawaited(_dialog(context)),
                );
              }
              return TextField(focusNode: field, autofocus: true);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ShellDialog), findsOneWidget);
      expect(field.hasFocus, isFalse);
      await _close(tester, remote);
      expect(field.hasPrimaryFocus, isTrue);
    });

    testWidgets('a late autofocus under a dialog has the focus after it, $by', (
      tester,
    ) async {
      final late = _node(tester, 'late');
      final inside = _node(tester, 'inside');
      final show = ValueNotifier(false);
      addTearDown(show.dispose);
      late BuildContext page;
      await tester.pumpWidget(
        _app(
          remote: remote,
          ValueListenableBuilder(
            valueListenable: show,
            builder: (context, show, _) {
              page = context;
              return show
                  ? TextButton(
                      focusNode: late,
                      autofocus: true,
                      onPressed: () {},
                      child: const Text('Late'),
                    )
                  : const SizedBox();
            },
          ),
        ),
      );
      unawaited(
        _dialog(
          page,
          body: TextButton(
            focusNode: inside,
            autofocus: true,
            onPressed: () {},
            child: const Text('Inside'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(inside.hasPrimaryFocus, isTrue);
      show.value = true;
      await tester.pumpAndSettle();
      expect(inside.hasPrimaryFocus, isTrue);
      expect(late.hasFocus, isFalse);
      Navigator.of(page).pop();
      await tester.pumpAndSettle();
      expect(late.hasPrimaryFocus, isTrue);
    });

    testWidgets('what the app asks for under a dialog has the focus after it, '
        '$by', (tester) async {
      final row = _node(tester, 'row');
      final other = _node(tester, 'other');
      late BuildContext page;
      await tester.pumpWidget(
        _app(
          remote: remote,
          Builder(
            builder: (context) {
              page = context;
              return Column(
                children: [
                  TextButton(
                    focusNode: row,
                    onPressed: () {},
                    child: const Text('Row'),
                  ),
                  TextButton(
                    focusNode: other,
                    onPressed: () {},
                    child: const Text('Other'),
                  ),
                ],
              );
            },
          ),
        ),
      );
      row.requestFocus();
      await tester.pump();
      unawaited(_dialog(page));
      await tester.pumpAndSettle();
      other.requestFocus();
      await tester.pumpAndSettle();
      expect(other.hasFocus, isFalse, reason: 'the dialog keeps the focus');
      await _close(tester, remote);
      expect(other.hasPrimaryFocus, isTrue);

      unawaited(_dialog(page));
      await tester.pumpAndSettle();
      row.requestFocus();
      Navigator.of(page).pop();
      await tester.pumpAndSettle();
      expect(row.hasPrimaryFocus, isTrue, reason: 'asked as it closed');
    });

    testWidgets(
      'a page put in the place of the one below takes no focus, $by',
      (tester) async {
        final field = _node(tester, 'field');
        final inside = _node(tester, 'inside');
        late BuildContext first;
        await tester.pumpWidget(
          _app(
            remote: remote,
            Builder(
              builder: (context) {
                first = context;
                return const SizedBox();
              },
            ),
          ),
        );
        final navigator = Navigator.of(first);
        late Route<void> below;
        unawaited(
          navigator.push(
            below = MaterialPageRoute<void>(
              builder: (_) => const Material(child: SizedBox()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        unawaited(
          _dialog(
            first,
            body: TextButton(
              focusNode: inside,
              autofocus: true,
              onPressed: () {},
              child: const Text('Inside'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        navigator.replaceRouteBelow(
          anchorRoute: ModalRoute.of(inside.context!)!,
          newRoute: MaterialPageRoute<void>(
            builder: (_) =>
                Material(child: TextField(focusNode: field, autofocus: true)),
          ),
        );
        await tester.pumpAndSettle();
        expect(below.isActive, isFalse);
        expect(inside.hasPrimaryFocus, isTrue);
        Navigator.of(inside.context!).pop();
        await tester.pumpAndSettle();
        expect(field.hasPrimaryFocus, isTrue);
      },
    );
  }

  testWidgets('a field as a dialog opens asks the keyboard for no more than '
      'the other takes its place', (tester) async {
    final field = _node(tester, 'field');
    late BuildContext page;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) {
            page = context;
            return TextField(focusNode: field, autofocus: true);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    tester.testTextInput.log.clear();
    unawaited(_dialog(page, body: const TextField(autofocus: true)));
    await tester.pumpAndSettle();
    expect(_calls(tester), [
      'TextInput.clearClient',
      'TextInput.setClient',
      'TextInput.show',
      'TextInput.show',
    ]);
  });

  testWidgets(
    'a dialog\'s field keeps its caret as the focus comes back',
    (tester) async {
      final show = ValueNotifier(false);
      final text = TextEditingController();
      final field = _node(tester, 'field');
      addTearDown(show.dispose);
      addTearDown(text.dispose);
      late BuildContext page;
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder(
            valueListenable: show,
            builder: (context, show, _) {
              page = context;
              return show ? const TextField(autofocus: true) : const SizedBox();
            },
          ),
        ),
      );
      unawaited(
        _dialog(
          page,
          body: TextField(focusNode: field, controller: text, autofocus: true),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'dialog text');
      text.selection = const TextSelection(baseOffset: 2, extentOffset: 4);
      await tester.pump();
      show.value = true;
      await tester.pumpAndSettle();
      expect(field.hasPrimaryFocus, isTrue);
      expect(
        text.selection,
        const TextSelection(baseOffset: 2, extentOffset: 4),
      );
      expect(tester.testTextInput.isVisible, isTrue);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );

  for (final typing in [false, true]) {
    testWidgets(
      'on a remote a dialog\'s field ${typing ? 'typed into stays so' : 'at rest stays so'} '
      'as the focus comes back',
      (tester) async {
        final show = ValueNotifier(false);
        final field = _node(tester, 'field');
        addTearDown(show.dispose);
        late BuildContext page;
        await tester.pumpWidget(
          _app(
            remote: true,
            ValueListenableBuilder(
              valueListenable: show,
              builder: (context, show, _) {
                page = context;
                return show
                    ? TextButton(
                        autofocus: true,
                        onPressed: () {},
                        child: const Text('Late'),
                      )
                    : const SizedBox();
              },
            ),
          ),
        );
        unawaited(_dialog(page, body: TextField(focusNode: field)));
        await tester.pumpAndSettle();
        expect(field.hasPrimaryFocus, isTrue);
        if (typing) {
          await tester.sendKeyEvent(_ok);
          await tester.pumpAndSettle();
        }
        // A browser gives the page's own field the focus as soon as the app's has it.
        if (!kIsWeb) expect(tester.testTextInput.isVisible, typing);
        show.value = true;
        await tester.pumpAndSettle();
        expect(field.hasPrimaryFocus, isTrue);
        if (!kIsWeb) expect(tester.testTextInput.isVisible, typing);
        if (!typing) {
          await tester.sendKeyEvent(_down);
          await tester.pumpAndSettle();
          expect(field.hasFocus, isFalse, reason: 'the arrows go on past it');
        }
      },
    );
  }

  testWidgets('a control that asks again each time it loses the focus is not '
      'fought over', (tester) async {
    final row = _node(tester, 'row');
    late BuildContext page;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) {
            page = context;
            return TextButton(
              focusNode: row,
              onPressed: () {},
              child: const Text('Row'),
            );
          },
        ),
      ),
    );
    unawaited(_dialog(page));
    await tester.pumpAndSettle();
    var had = false;
    var gained = 0;
    row.addListener(() {
      if (had && !row.hasFocus) row.requestFocus();
      if (!had && row.hasFocus) gained++;
      had = row.hasFocus;
    });
    row.requestFocus();
    await tester.pumpAndSettle();
    expect(gained, 2, reason: 'taken back once');
    expect(row.hasPrimaryFocus, isTrue);
  });

  testWidgets('one that asks again a moment later, and two that hand the focus '
      'to each other, are not fought over', (tester) async {
    for (final two in [false, true]) {
      final row = _node(tester, 'row');
      final other = _node(tester, 'other');
      late BuildContext page;
      await tester.pumpWidget(
        _app(
          key: UniqueKey(),
          Builder(
            builder: (context) {
              page = context;
              return Column(
                children: [
                  for (final node in [row, other])
                    TextButton(
                      focusNode: node,
                      onPressed: () {},
                      child: const Text('Row'),
                    ),
                ],
              );
            },
          ),
        ),
      );
      unawaited(_dialog(page));
      await tester.pumpAndSettle();
      var gained = 0;
      void watch(FocusNode node, FocusNode next) {
        var had = false;
        node.addListener(() {
          final lost = had && !node.hasFocus;
          if (!had && node.hasFocus) gained++;
          had = node.hasFocus;
          // Ends the test where it would never end.
          if (!lost || gained > 50) return;
          if (two) {
            next.requestFocus();
          } else {
            scheduleMicrotask(next.requestFocus);
          }
        });
      }

      watch(row, two ? other : row);
      if (two) watch(other, row);
      row.requestFocus();
      await tester.pump();
      expect(gained, lessThan(5), reason: 'two: $two');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('each later time the page takes the focus it is taken back', (
    tester,
  ) async {
    final row = _node(tester, 'row');
    final inside = _node(tester, 'inside');
    late BuildContext page;
    await tester.pumpWidget(
      _app(
        FirstFocus(
          child: Builder(
            builder: (context) {
              page = context;
              return TextButton(
                focusNode: row,
                onPressed: () {},
                child: const Text('Row'),
              );
            },
          ),
        ),
        remote: true,
      ),
    );
    await tester.pumpAndSettle();
    unawaited(
      _dialog(
        page,
        body: TextButton(
          focusNode: inside,
          autofocus: true,
          onPressed: () {},
          child: const Text('Inside'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      row.requestFocus();
      await tester.pumpAndSettle();
      expect(inside.hasPrimaryFocus, isTrue, reason: 'time $i');
    }
  });

  testWidgets('a page of a navigator within a page counts as that page', (
    tester,
  ) async {
    final nested = _node(tester, 'nested');
    final inside = _node(tester, 'inside');
    late BuildContext page;
    await tester.pumpWidget(
      _app(
        Navigator(
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (context) {
              page = context;
              return Material(
                child: TextButton(
                  focusNode: nested,
                  onPressed: () {},
                  child: const Text('Nested'),
                ),
              );
            },
          ),
        ),
      ),
    );
    unawaited(
      _dialog(
        page,
        body: TextButton(
          focusNode: inside,
          autofocus: true,
          onPressed: () {},
          child: const Text('Inside'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    nested.requestFocus();
    await tester.pumpAndSettle();
    expect(inside.hasPrimaryFocus, isTrue);
  });

  testWidgets('a dialog removed, replaced or followed at once lets go of the '
      'focus', (tester) async {
    final row = _node(tester, 'row');
    final next = _node(tester, 'next');
    late BuildContext page, first;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) {
            page = context;
            return TextButton(
              focusNode: row,
              onPressed: () {},
              child: const Text('Row'),
            );
          },
        ),
      ),
    );
    row.requestFocus();
    await tester.pump();

    // Two closed out of order.
    Widget body(BuildContext context) {
      first = context;
      return const SizedBox();
    }

    unawaited(_dialog(page, body: Builder(builder: body)));
    await tester.pumpAndSettle();
    final lower = ModalRoute.of(first)!;
    unawaited(_dialog(page));
    await tester.pumpAndSettle();
    Navigator.of(page).removeRoute(lower);
    await tester.pumpAndSettle();
    await _close(tester, false);
    expect(row.hasPrimaryFocus, isTrue);

    // A second one opened as the first closes.
    unawaited(_dialog(page, body: Builder(builder: body)));
    await tester.pumpAndSettle();
    Navigator.of(first).pop();
    unawaited(_dialog(page));
    await tester.pumpAndSettle();
    await _close(tester, false);
    expect(row.hasPrimaryFocus, isTrue);

    // A page in the dialog's place.
    unawaited(_dialog(page, body: Builder(builder: body)));
    await tester.pumpAndSettle();
    unawaited(
      Navigator.of(first).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) =>
              Material(child: TextField(focusNode: next, autofocus: true)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(next.hasPrimaryFocus, isTrue);
  });

  testWidgets('what is in a view anchored in a page keeps the focus', (
    tester,
  ) async {
    final anchored = _node(tester, 'anchored');
    late BuildContext page;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) {
            page = context;
            return ViewAnchor(
              view: View(
                view: _SecondView(tester.view),
                child: MaterialApp(
                  home: Material(
                    child: TextButton(
                      focusNode: anchored,
                      onPressed: () {},
                      child: const Text('Anchored'),
                    ),
                  ),
                ),
              ),
              child: const SizedBox(),
            );
          },
        ),
      ),
    );
    unawaited(_dialog(page));
    await tester.pumpAndSettle();
    anchored.requestFocus();
    await tester.pumpAndSettle();
    expect(anchored.hasPrimaryFocus, isTrue);
  });

  testWidgets('an overlay of the app, what stands outside the navigator and an '
      'OverlayPortal of the dialog keep the focus they take', (tester) async {
    final outside = _node(tester, 'outside');
    final overlay = _node(tester, 'overlay');
    final portalled = _node(tester, 'portalled');
    final portal = OverlayPortalController();
    late BuildContext page;
    await tester.pumpWidget(
      _app(
        around: (child) => Column(
          children: [
            Material(
              child: TextButton(
                focusNode: outside,
                onPressed: () {},
                child: const Text('Outside'),
              ),
            ),
            Expanded(child: child),
          ],
        ),
        Builder(
          builder: (context) {
            page = context;
            return const SizedBox();
          },
        ),
      ),
    );
    unawaited(
      _dialog(
        page,
        body: OverlayPortal(
          controller: portal,
          overlayChildBuilder: (_) => Align(
            child: TextButton(
              focusNode: portalled,
              onPressed: () {},
              child: const Text('Portalled'),
            ),
          ),
          child: const SizedBox(height: 40),
        ),
      ),
    );
    await tester.pumpAndSettle();

    outside.requestFocus();
    await tester.pumpAndSettle();
    expect(outside.hasPrimaryFocus, isTrue);

    final entry = OverlayEntry(
      builder: (_) => Align(
        alignment: Alignment.bottomLeft,
        child: Material(
          child: TextButton(
            focusNode: overlay,
            onPressed: () {},
            child: const Text('Overlay'),
          ),
        ),
      ),
    );
    Overlay.of(page, rootOverlay: true).insert(entry);
    addTearDown(() {
      entry
        ..remove()
        ..dispose();
    });
    await tester.pumpAndSettle();
    overlay.requestFocus();
    await tester.pumpAndSettle();
    expect(overlay.hasPrimaryFocus, isTrue);

    portal.show();
    await tester.pumpAndSettle();
    portalled.requestFocus();
    await tester.pumpAndSettle();
    expect(portalled.hasPrimaryFocus, isTrue);
  });
}
