// showShellDialog: in the middle or a sheet by the window's width, what asks it to close, a body that follows its data, low windows, a
// dialog over a dialog, and a dialog in the window a panel went out to.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

class _Page extends StatelessWidget {
  const _Page(this.open);
  final void Function(BuildContext context) open;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(
        autofocus: true,
        onPressed: () => open(context),
        child: const Text('Open'),
      ),
    ),
  );
}

Widget _close(BuildContext context, [String answer = 'done']) => FilledButton(
  onPressed: () => Navigator.of(context).pop(answer),
  child: Text(answer),
);

ShellDialog _filters(BuildContext context, {Widget? body}) => ShellDialog(
  title: 'Filters',
  body: body ?? const TextField(),
  actions: [_close(context)],
);

Future<void> _open(
  WidgetTester tester,
  void Function(BuildContext context) open, {
  double textScale = 1,
}) async {
  await tester.pumpWidget(host(_Page(open), textScale: textScale));
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Rect _dialog(WidgetTester tester) => tester.getRect(
  find
      .ancestor(
        of: find.byType(ShellDialog).last,
        matching: find.byType(Material),
      )
      .first,
);

void main() {
  testWidgets('an autofocus behind the dialog leaves its field focused', (
    tester,
  ) async {
    final lateControls = ValueNotifier(false);
    final under = FocusNode();
    final field = FocusNode();
    final text = TextEditingController();
    addTearDown(lateControls.dispose);
    addTearDown(under.dispose);
    addTearDown(field.dispose);
    addTearDown(text.dispose);
    late BuildContext page;
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) {
            page = context;
            return Scaffold(
              body: ValueListenableBuilder(
                valueListenable: lateControls,
                builder: (_, show, _) => show
                    ? TextField(autofocus: true, focusNode: under)
                    : const SizedBox(),
              ),
            );
          },
        ),
      ),
    );
    unawaited(
      showShellDialog<void>(
        page,
        builder: (context) => _filters(
          context,
          body: TextField(focusNode: field, controller: text),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'dialog text');
    expect(field.hasPrimaryFocus, isTrue);
    final selection = text.selection;

    lateControls.value = true;
    await tester.pumpAndSettle();
    expect(field.hasPrimaryFocus, isTrue);
    expect(under.hasFocus, isFalse);
    expect(text.selection, selection);
    await tester.tap(find.text('done'));
    await tester.pumpAndSettle();
    expect(under.hasPrimaryFocus, isTrue);
  });

  testWidgets('a menu above a dialog keeps its keyboard action, and the dialog '
      'has the focus again after it', (tester) async {
    final showField = ValueNotifier(false);
    final pageField = FocusNode();
    addTearDown(showField.dispose);
    addTearDown(pageField.dispose);
    late BuildContext page;
    await tester.pumpWidget(
      host(
        Scaffold(
          body: ValueListenableBuilder(
            valueListenable: showField,
            builder: (context, show, _) {
              page = context;
              return show
                  ? TextField(autofocus: true, focusNode: pageField)
                  : const SizedBox();
            },
          ),
        ),
      ),
    );
    String? chosen;
    unawaited(
      showShellDialog<void>(
        page,
        builder: (_) => ShellDialog(
          title: 'Filters',
          body: PopupMenuButton<String>(
            tooltip: 'Filter options',
            onSelected: (value) => chosen = value,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'recent', child: Text('Recent')),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filter options'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(chosen, 'recent');
    expect(find.byType(ShellDialog), findsOneWidget);

    // Under a route the dialog is not the one to keep the focus: it has it back when that route goes.
    await tester.tap(find.byTooltip('Filter options'));
    await tester.pumpAndSettle();
    showField.value = true;
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Recent'), findsNothing);
    expect(pageField.hasFocus, isFalse);
    expect(find.byType(ShellDialog), findsOneWidget);
  });

  testWidgets('closing an animated dialog returns focus to the page below', (
    tester,
  ) async {
    final opener = FocusNode();
    addTearDown(opener.dispose);
    await tester.pumpWidget(
      host(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              focusNode: opener,
              onPressed: () =>
                  showShellDialog<void>(context, builder: _filters),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    opener.requestFocus();
    await tester.pump();
    expect(opener.hasPrimaryFocus, isTrue);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(opener.hasFocus, isFalse);

    await tester.tap(find.text('done'));
    await tester.pump();
    expect(opener.hasPrimaryFocus, isTrue);
    await tester.pumpAndSettle();
    expect(opener.hasPrimaryFocus, isTrue);
  });

  testWidgets('a second dialog keeps the first and the page out of focus', (
    tester,
  ) async {
    final pageLate = ValueNotifier(false);
    final firstLate = ValueNotifier(false);
    final pageField = FocusNode();
    final firstField = FocusNode();
    final topField = FocusNode();
    addTearDown(pageLate.dispose);
    addTearDown(firstLate.dispose);
    addTearDown(pageField.dispose);
    addTearDown(firstField.dispose);
    addTearDown(topField.dispose);
    late BuildContext page;
    await tester.pumpWidget(
      host(
        Scaffold(
          body: ValueListenableBuilder(
            valueListenable: pageLate,
            builder: (context, show, _) {
              page = context;
              return show
                  ? TextField(autofocus: true, focusNode: pageField)
                  : const SizedBox();
            },
          ),
        ),
      ),
    );
    unawaited(
      showShellDialog<void>(
        page,
        builder: (context) => ShellDialog(
          title: 'First',
          body: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(focusNode: firstField),
              ValueListenableBuilder(
                valueListenable: firstLate,
                builder: (_, show, _) =>
                    show ? const TextField(autofocus: true) : const SizedBox(),
              ),
            ],
          ),
          actions: [_close(context, 'close first')],
        ),
      ),
    );
    await tester.pumpAndSettle();
    firstField.requestFocus();
    await tester.pump();
    expect(firstField.hasPrimaryFocus, isTrue);

    unawaited(
      showShellDialog<void>(
        page,
        builder: (context) => ShellDialog(
          title: 'Second',
          body: TextField(focusNode: topField),
          actions: [_close(context, 'close second')],
        ),
      ),
    );
    await tester.pumpAndSettle();
    topField.requestFocus();
    await tester.pump();
    expect(topField.hasPrimaryFocus, isTrue);

    firstLate.value = true;
    await tester.pumpAndSettle();
    expect(topField.hasPrimaryFocus, isTrue);

    await tester.tap(find.text('close second'));
    await tester.pumpAndSettle();
    expect(firstField.hasPrimaryFocus, isTrue);

    pageLate.value = true;
    await tester.pumpAndSettle();
    expect(firstField.hasPrimaryFocus, isTrue);
    expect(pageField.hasFocus, isFalse);

    await tester.tap(find.text('close first'));
    await tester.pumpAndSettle();
    expect(pageField.hasPrimaryFocus, isTrue);
  });

  testWidgets('a ToolMenu above a dialog keeps its keyboard action', (
    tester,
  ) async {
    final showField = ValueNotifier(false);
    addTearDown(showField.dispose);
    late BuildContext page;
    await tester.pumpWidget(
      host(
        Scaffold(
          body: ValueListenableBuilder(
            valueListenable: showField,
            builder: (context, show, _) {
              page = context;
              return show ? const TextField(autofocus: true) : const SizedBox();
            },
          ),
        ),
      ),
    );
    var picked = false;
    unawaited(
      showShellDialog<void>(
        page,
        builder: (_) => ShellDialog(
          title: 'Filters',
          body: ToolMenu(
            icon: Icons.more_vert,
            tooltip: 'More',
            items: () => [
              ShellMenuItem(label: 'Apply', onPressed: () => picked = true),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    showField.value = true;
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picked, isTrue);
    expect(find.byType(ShellDialog), findsOneWidget);
  });

  testWidgets('Tab goes through a long body before the actions, and back', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1300, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final nodes = [for (var i = 0; i < 12; i++) FocusNode(debugLabel: '$i')];
    addTearDown(() {
      for (final node in nodes) {
        node.dispose();
      }
    });
    await _open(
      tester,
      (context) => showShellDialog<void>(
        context,
        maxWidth: 640,
        builder: (context) => _filters(
          context,
          body: Column(
            children: [
              for (final node in nodes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 110),
                  child: TextField(focusNode: node),
                ),
            ],
          ),
        ),
      ),
    );
    nodes.first.requestFocus();
    await tester.pumpAndSettle();
    String at() {
      final node = FocusManager.instance.primaryFocus!;
      return nodes.contains(node) ? node.debugLabel! : 'done';
    }

    Future<List<String>> walk() async {
      final seen = [at()];
      for (var i = 0; i < nodes.length; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        seen.add(at());
      }
      return seen;
    }

    final there = [for (var i = 0; i < nodes.length; i++) '$i', 'done'];
    expect(await walk(), there);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    expect(await walk(), there.reversed);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
  });

  testWidgets('in the middle of a wide window, along the bottom of a narrow '
      'one, with what was typed kept, and its answer given', (tester) async {
    setSize(tester, 1000, 800);
    Object? answer;
    await _open(
      tester,
      (context) async =>
          answer = await showShellDialog<String>(context, builder: _filters),
    );
    final middle = _dialog(tester);
    expect(middle.width, 560);
    expect(middle.center, const Offset(500, 400));
    await tester.enterText(find.byType(TextField), 'drama');
    setSize(tester, 400, 800);
    await tester.pumpAndSettle();
    final sheet = _dialog(tester);
    expect(sheet.bottomLeft, const Offset(0, 800));
    expect(sheet.width, 400);
    expect(find.text('drama'), findsOneWidget);
    await tester.tap(find.text('done'));
    await tester.pumpAndSettle();
    expect(answer, 'done');
    expect(find.byType(ShellDialog), findsNothing);
  });

  testWidgets("a field's label at the top of the body is drawn whole", (
    tester,
  ) async {
    setSize(tester, 1000, 800);
    await _open(
      tester,
      (context) => showShellDialog<void>(
        context,
        builder: (context) => _filters(
          context,
          body: const TextField(
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Name',
              border: OutlineInputBorder(),
            ),
          ),
        ),
      ),
    );
    final label = tester.getRect(find.text('Name'));
    final body = tester.getRect(
      find
          .ancestor(
            of: find.byType(TextField),
            matching: find.byType(SingleChildScrollView),
          )
          .first,
    );
    expect(label.top, greaterThanOrEqualTo(body.top));
  });

  testWidgets('a line shows where the body goes on', (tester) async {
    setSize(tester, 1000, 600);
    var rows = 2;
    late StateSetter set;
    await _open(
      tester,
      (context) => showShellDialog<void>(
        context,
        builder: (context) => _filters(
          context,
          body: StatefulBuilder(
            builder: (context, setState) {
              set = setState;
              return Column(
                children: [
                  for (var i = 0; i < rows; i++)
                    SizedBox(height: 50, child: Text('row $i')),
                ],
              );
            },
          ),
        ),
      ),
    );
    ({bool above, bool below}) lines() => (
      above: find.byKey(const ValueKey('more above')).evaluate().isNotEmpty,
      below: find.byKey(const ValueKey('more below')).evaluate().isNotEmpty,
    );
    expect(lines(), (above: false, below: false));
    set(() => rows = 30);
    await tester.pumpAndSettle();
    expect(lines(), (above: false, below: true));
    await tester.drag(find.text('row 3'), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(lines(), (above: true, below: true));
    await tester.drag(find.text('row 6'), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(lines(), (above: true, below: false));
    set(() => rows = 1);
    await tester.pumpAndSettle();
    expect(lines(), (above: false, below: false));
    expect(tester.takeException(), isNull);
  });

  testWidgets('asks before it is dismissed, with the cause', (tester) async {
    setSize(tester, 400, 800);
    final causes = <ShellDismissal>[];
    var allow = false;
    await _open(
      tester,
      (context) => showShellDialog<void>(
        context,
        builder: _filters,
        dismissible: (cause) {
          causes.add(cause);
          return allow;
        },
      ),
    );
    await tester.tapAt(const Offset(200, 40));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final at = _dialog(tester);
    await tester.drag(find.text('Filters'), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(causes, [
      ShellDismissal.outside,
      ShellDismissal.escape,
      ShellDismissal.back,
      ShellDismissal.drag,
    ]);
    expect(_dialog(tester), at, reason: 'refused: it goes back to its place');
    allow = true;
    await tester.drag(find.text('Filters'), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.byType(ShellDialog), findsNothing);
  });

  testWidgets('a small pull is no dismissal', (tester) async {
    setSize(tester, 400, 800);
    await _open(
      tester,
      (context) => showShellDialog<void>(context, builder: _filters),
    );
    final at = _dialog(tester);
    await tester.drag(find.text('Filters'), const Offset(0, 30));
    await tester.pumpAndSettle();
    expect(_dialog(tester), at);
  });

  testWidgets('Escape is first its content\'s', (tester) async {
    setSize(tester, 1000, 800);
    var taken = 0;
    await _open(
      tester,
      (context) => showShellDialog<void>(
        context,
        builder: (context) => _filters(
          context,
          body: Focus(
            autofocus: true,
            onKeyEvent: (_, event) {
              if (event.logicalKey != LogicalKeyboardKey.escape) {
                return KeyEventResult.ignored;
              }
              taken++;
              return KeyEventResult.handled;
            },
            child: const SizedBox(height: 40),
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(taken, greaterThan(0));
    expect(find.byType(ShellDialog), findsOneWidget);
  });

  testWidgets('asks "discard?" over itself and closes on the answer', (
    tester,
  ) async {
    setSize(tester, 1000, 800);
    await _open(
      tester,
      (context) => showShellDialog<void>(
        context,
        builder: _filters,
        dismissible: (_) {
          showShellDialog<String>(
            context,
            builder: (context) => ShellDialog(
              title: 'Discard?',
              body: const Text('What you wrote is lost.'),
              actions: [_close(context, 'Discard')],
            ),
          ).then((answer) {
            if (answer != null && context.mounted) {
              Navigator.of(context, rootNavigator: true).pop();
            }
          });
          return false;
        },
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ShellDialog), findsNWidgets(2));
    expect(_dialog(tester).center, const Offset(500, 400));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Filters'), findsOneWidget, reason: 'only the upper one');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(ShellDialog), findsNothing);
  });

  testWidgets('its body and actions follow what changes while it is open', (
    tester,
  ) async {
    setSize(tester, 400, 800);
    final count = ValueNotifier(12);
    addTearDown(count.dispose);
    await _open(
      tester,
      (context) => showShellDialog<void>(
        context,
        builder: (context) => ValueListenableBuilder(
          valueListenable: count,
          builder: (context, count, _) => ShellDialog(
            title: 'Filters',
            body: const TextField(),
            actions: [_close(context, 'Show $count')],
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'drama');
    count.value = 3;
    await tester.pump();
    expect(find.text('Show 3'), findsOneWidget);
    expect(find.text('drama'), findsOneWidget);
  });

  for (final (size, scale) in const [
    (Size(360, 260), 1.0),
    (Size(360, 640), 2.0),
    (Size(844, 390), 1.5),
    (Size(1000, 200), 1.0),
  ]) {
    testWidgets('stays in a window ${size.width} by ${size.height}, text '
        '$scale, with every action in reach', (tester) async {
      setSize(tester, size.width, size.height);
      await _open(
        tester,
        textScale: scale,
        (context) => showShellDialog<void>(
          context,
          builder: (context) => ShellDialog(
            title: 'May this command always run in this folder?',
            body: Text('A long reason. ' * 60),
            actions: [
              for (final each in ['Deny', 'Allow once', 'Always allow here'])
                _close(context, each),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final dialog = _dialog(tester);
      expect(dialog.top, greaterThanOrEqualTo(0));
      expect(dialog.bottom, lessThanOrEqualTo(size.height));
      expect(find.text('Always allow here').hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.text('Deny'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Deny'));
      await tester.pumpAndSettle();
      expect(find.byType(ShellDialog), findsNothing);
    });
  }

  testWidgets('the keyboard of a phone pushes the sheet up', (tester) async {
    setSize(tester, 400, 800);
    addTearDown(tester.view.resetViewInsets);
    await _open(
      tester,
      (context) => showShellDialog<void>(context, builder: _filters),
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(_dialog(tester).bottom, 500);
  });

  // A television's margin, or a phone on its side with a cut-out.
  for (final (name, width) in [('in the middle', 960.0), ('a sheet', 560.0)]) {
    testWidgets('$name, only the dialog keeps clear of the screen\'s edges', (
      tester,
    ) async {
      setSize(tester, width, 540);
      tester.view.padding = const FakeViewPadding(
        left: 48,
        top: 27,
        right: 48,
        bottom: 27,
      );
      addTearDown(tester.view.resetPadding);
      late EdgeInsets left;
      await _open(
        tester,
        (context) => showShellDialog<void>(
          context,
          builder: (context) {
            left = MediaQuery.paddingOf(context);
            return _filters(
              context,
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Above'),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Live only'),
                    value: true,
                    onChanged: (_) {},
                  ),
                ],
              ),
            );
          },
        ),
      );
      expect(left, EdgeInsets.zero);
      expect(
        tester.getTopLeft(find.text('Live only')).dx,
        tester.getTopLeft(find.text('Above')).dx,
      );
      final dialog = _dialog(tester);
      final button = tester.getRect(find.widgetWithText(FilledButton, 'done'));
      if (width < 600) {
        expect(dialog.bottom, 540);
        expect(button.right, lessThanOrEqualTo(width - 48));
        expect(button.bottom, lessThanOrEqualTo(540 - 27));
      } else {
        expect(dialog.top, greaterThanOrEqualTo(27));
        expect(dialog.bottom, lessThanOrEqualTo(540 - 27));
      }
    });
  }

  testWidgets('a body that scrolls itself has the height that is left', (
    tester,
  ) async {
    setSize(tester, 1000, 600);
    await _open(
      tester,
      (context) => showShellDialog<void>(
        context,
        builder: (context) => ShellDialog(
          title: 'Files',
          scrolls: false,
          body: ListView(
            children: [for (var i = 0; i < 100; i++) Text('file $i')],
          ),
          actions: [_close(context)],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(_dialog(tester).height, 552);
    expect(find.text('done').hitTestable(), findsOneWidget);
  });

  testWidgets('is told as a dialog by its title, and gives the focus back', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    setSize(tester, 400, 800);
    await _open(
      tester,
      (context) => showShellDialog<void>(context, builder: _filters),
    );
    expect(
      tester.getSemantics(find.text('Filters')),
      isSemantics(label: 'Filters', isHeader: true, namesRoute: true),
    );
    expect(find.semantics.byLabel('Open'), findsNothing);
    expect(find.semantics.byLabel('Close'), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    final context = FocusManager.instance.primaryFocus!.context!;
    expect(ModalRoute.of(context), isA<PopupRoute<void>>());
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(ShellDialog), findsOneWidget, reason: 'Open has it');
    handle.dispose();
  });

  testWidgets(
    'the dialog itself is named, by its title as it changes or by the label',
    (tester) async {
      final handle = tester.ensureSemantics();
      // Not in a browser there, which names it as on every other system.
      final apple =
          !kIsWeb &&
          (debugDefaultTargetPlatformOverride == TargetPlatform.iOS ||
              debugDefaultTargetPlatformOverride == TargetPlatform.macOS);
      Matcher named(String label) => isSemantics(
        label: apple ? '' : label,
        role: SemanticsRole.dialog,
        scopesRoute: true,
        namesRoute: !apple,
      );
      SemanticsNode dialog() {
        var node = tester.getSemantics(find.text('Body'));
        while (node.role != SemanticsRole.dialog) {
          node = node.parent!;
        }
        return node;
      }

      final title = ValueNotifier('One');
      addTearDown(title.dispose);
      Widget content(BuildContext _) => ListenableBuilder(
        listenable: title,
        builder: (_, _) =>
            ShellDialog(title: title.value, body: const Text('Body')),
      );
      await _open(
        tester,
        (context) => showShellDialog<void>(context, builder: content),
      );
      expect(dialog(), named('One'));
      title.value = 'Two';
      await tester.pump();
      expect(dialog(), named('Two'));
      setSize(tester, 400, 800);
      await tester.pumpAndSettle();
      expect(dialog(), named('Two'));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await _open(
        tester,
        (context) => showShellDialog<void>(
          context,
          label: 'Of the app',
          builder: content,
        ),
      );
      expect(
        dialog(),
        isSemantics(label: 'Of the app', scopesRoute: true, namesRoute: true),
      );
      handle.dispose();
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );

  testWidgets('opens in the window a panel went out to', (tester) async {
    setSize(tester, 1400);
    final windows = FakeWindows();
    addTearDown(windows.dispose);
    final layout = ShellLayout()..setPanelOpen(PanelSlot.right, true);
    addTearDown(layout.dispose);
    // As caney draws a window: beside the app, below no navigator of its.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [
            Expanded(
              child: host(
                ShellFrame(
                  layout: layout,
                  sections: threeSections(),
                  right: ShellPanel(
                    title: 'Chat',
                    body: (_) => Builder(
                      builder: (context) => TextButton(
                        onPressed: () =>
                            showShellDialog<void>(context, builder: _filters),
                        child: const Text('Ask'),
                      ),
                    ),
                  ),
                ),
                windows: windows,
              ),
            ),
            MediaQuery(
              data: const MediaQueryData(size: Size(400, 800)),
              child: SizedBox(width: 400, child: windows.draw()),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    ShellFrame.of(tester.element(find.byType(Counter).first))
        .openWindow(PanelSlot.right);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ask'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_dialog(tester).left, 1000);
    expect(_dialog(tester).width, 400);
    await tester.enterText(find.byType(TextField), 'yes');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ShellDialog), findsNothing);
    expect(find.text('Ask'), findsOneWidget);
  });

  testWidgets(
    'a sheet pulled down goes back up when the app asks first and the '
    'person keeps it',
    (tester) async {
      setSize(tester, 400, 800);
      await _open(
        tester,
        (context) => showShellDialog<void>(
          context,
          builder: _filters,
          dismissible: (_) {
            showShellDialog<void>(
              context,
              builder: (inner) => ShellDialog(
                title: 'Discard?',
                body: const SizedBox(),
                actions: [_close(inner, 'Keep')],
              ),
            );
            return false;
          },
        ),
      );
      final at = _dialog(tester);
      await tester.drag(find.text('Filters'), const Offset(0, 200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(find.text('Discard?'), findsNothing);
      expect(_dialog(tester), at);
    },
  );
}
