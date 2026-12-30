// ItemTable with brief rows where it is narrow: what a row says while folded, the arrow that unfolds it, the keys and a
// remote that do the same, the footer, and the padding.
import 'package:caney/look.dart';
import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

typedef Host = ({String name, String? fault, String system, String note});

const hosts = <Host>[
  (name: 'Atlas', fault: null, system: 'Linux', note: 'Builds'),
  (
    name: 'Borealis',
    fault: 'Disk almost full',
    system: 'Windows',
    note: 'Desk',
  ),
  (name: 'Cygnus', fault: null, system: 'macOS', note: 'Signs'),
];

class _Page extends StatefulWidget {
  const _Page({this.opens = false, this.selects = false, this.briefPadding});

  final bool opens, selects;
  final EdgeInsetsGeometry? briefPadding;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  Set<String> selected = {};
  final opened = <String>[], footer = <String>[];

  @override
  Widget build(BuildContext context) => ItemTable<Host>(
    rows: hosts,
    rowId: (host) => host.name,
    briefPadding: widget.briefPadding,
    brief: (host) => ItemBrief(
      name: host.name,
      wrong: host.fault,
      rest: [host.system, null, host.note],
    ),
    footer: (context, host) => TextButton(
      onPressed: () => footer.add(host.name),
      child: Text('Restart ${host.name}'),
    ),
    onOpen: widget.opens ? (host) => opened.add(host.name) : null,
    selected: widget.selects ? selected : null,
    onSelected: widget.selects ? (now) => setState(() => selected = now) : null,
    columns: [
      ItemColumn(
        id: 'name',
        label: 'Name',
        cell: (_, h) => Text('cell ${h.name}'),
      ),
      ItemColumn(id: 'system', label: 'System', cell: (_, h) => Text(h.system)),
      ItemColumn(id: 'note', label: 'Note', cell: (_, h) => Text(h.note)),
    ],
  );
}

Future<_PageState> _pump(
  WidgetTester tester, {
  bool opens = false,
  bool selects = false,
  EdgeInsetsGeometry? briefPadding,
  double width = 412,
  ShellReach reach = const ShellReach(),
  TextDirection direction = TextDirection.ltr,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 800);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => ShellReachScope(
        reach: reach,
        child: Directionality(textDirection: direction, child: child!),
      ),
      home: Scaffold(
        body: _Page(opens: opens, selects: selects, briefPadding: briefPadding),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester.state<_PageState>(find.byType(_Page));
}

Finder arrow(String name, {bool open = false}) =>
    find.byTooltip('${open ? 'Less' : 'More'} about $name');

void main() {
  testWidgets('a folded row says its name, what is wrong and one line', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('Atlas'), findsOneWidget);
    expect(find.text('Linux · Builds'), findsOneWidget);
    expect(find.text('Disk almost full'), findsOneWidget);
    // Nothing else of the row.
    expect(find.text('cell Atlas'), findsNothing);
    expect(find.text('System'), findsNothing);
    expect(find.text('Restart Atlas'), findsNothing);
  });

  testWidgets('the arrow unfolds the row in place and folds it again', (
    tester,
  ) async {
    final page = await _pump(tester);
    final before = tester.getTopLeft(find.text('Borealis')).dy;
    await tester.tap(arrow('Atlas'));
    await tester.pumpAndSettle();
    expect(find.text('System'), findsOneWidget);
    expect(find.text('Note'), findsOneWidget);
    // The first column is the name, said already.
    expect(find.text('cell Atlas'), findsNothing);
    expect(find.text('Name'), findsNothing);
    expect(tester.getTopLeft(find.text('Borealis')).dy, greaterThan(before));
    await tester.tap(find.text('Restart Atlas'));
    expect(page.footer, ['Atlas']);
    await tester.tap(arrow('Atlas', open: true));
    await tester.pumpAndSettle();
    expect(find.text('System'), findsNothing);
  });

  testWidgets('a press unfolds where it opens nothing, else opens', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('Atlas'));
    await tester.pumpAndSettle();
    expect(find.text('Restart Atlas'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    final page = await _pump(tester, opens: true);
    await tester.tap(find.text('Atlas'));
    await tester.pumpAndSettle();
    expect(page.opened, ['Atlas']);
    expect(find.text('Restart Atlas'), findsNothing);
  });

  testWidgets('a press on a row that only selects selects, the arrow unfolds', (
    tester,
  ) async {
    final page = await _pump(tester, selects: true);
    await tester.tap(find.text('Cygnus'));
    await tester.pumpAndSettle();
    expect(page.selected, {'Cygnus'});
    expect(find.text('Restart Cygnus'), findsNothing);
    await tester.tap(arrow('Cygnus'));
    await tester.pumpAndSettle();
    expect(find.text('Restart Cygnus'), findsOneWidget);
    expect(page.selected, {'Cygnus'});
  });

  testWidgets('the arrow to the end of a row unfolds it, to the start folds', (
    tester,
  ) async {
    await _pump(tester, opens: true);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.tab);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowRight);
    expect(find.text('Restart Borealis'), findsOneWidget);
    await press(LogicalKeyboardKey.arrowRight);
    expect(find.text('Restart Borealis'), findsOneWidget);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(find.text('Restart Borealis'), findsNothing);
  });

  testWidgets('right to left, the left arrow unfolds', (tester) async {
    await _pump(tester, opens: true, direction: TextDirection.rtl);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('Restart Atlas'), findsOneWidget);
  });

  testWidgets('a remote unfolds a row and comes to what is in it', (
    tester,
  ) async {
    final page = await _pump(
      tester,
      reach: const ShellReach(steering: Steering.arrows),
      opens: true,
    );
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowRight);
    expect(find.text('Restart Atlas'), findsOneWidget);
    // On to the controls: the arrow that folds, then the footer's button.
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.select);
    expect(page.footer, ['Atlas']);
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(find.text('Restart Atlas'), findsNothing);
    expect(page.opened, isEmpty);
  });

  testWidgets('a screen reader hears the row once and that it unfolds', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    final row = find.bySemanticsLabel(RegExp('^Atlas'));
    expect(row, findsOneWidget);
    expect(
      tester.getSemantics(arrow('Atlas')),
      isSemantics(isExpanded: false, hasTapAction: true),
    );
    await tester.tap(arrow('Atlas'));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(arrow('Atlas', open: true)),
      isSemantics(isExpanded: true),
    );
    handle.dispose();
  });

  testWidgets('the padding is the app\'s, else the look\'s', (tester) async {
    await _pump(tester);
    final plain = tester.getTopLeft(find.text('Atlas')).dx;
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, briefPadding: const EdgeInsets.all(30));
    expect(tester.getTopLeft(find.text('Atlas')).dx, plain + 18);
    await tester.pumpWidget(const SizedBox());

    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(412, 800);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: [
            ShellLook.fromLook(LookTokens.fromScheme(const ColorScheme.light()))
                .copyWith(briefPadding: const EdgeInsets.all(30)),
          ],
        ),
        home: const Scaffold(body: _Page()),
      ),
    );
    expect(tester.getTopLeft(find.text('Atlas')).dx, plain + 18);
  });

  testWidgets('wide, the rows are in columns as before', (tester) async {
    await _pump(tester, width: 900);
    expect(find.text('cell Atlas'), findsOneWidget);
    expect(find.text('Linux · Builds'), findsNothing);
    expect(arrow('Atlas'), findsNothing);
  });
}
