// What a person with Tab sees: at each stop of each piece, something drawn in the look's focus colour that was not
// there before. A divider, which takes the accent, is the one that differs.
import 'dart:ui' as ui;

import 'package:caney/appearance.dart';
import 'package:caney/command_line.dart';
import 'package:caney/links.dart';
import 'package:caney/plots.dart';
import 'package:caney/secret.dart';
import 'package:caney/shell.dart';
import 'package:caney/sign_in.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _shot = GlobalKey();

/// How many pixels of the screen are near [colour]: a button lays its own tint over its ring.
Future<int> _pixels(WidgetTester tester, Color colour) async {
  final boundary =
      _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final data = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return bytes!;
  });
  final r = (colour.r * 255).round(),
      g = (colour.g * 255).round(),
      b = (colour.b * 255).round();
  var count = 0;
  for (var at = 0; at < data!.lengthInBytes; at += 4) {
    if ((data.getUint8(at) - r).abs() < 60 &&
        (data.getUint8(at + 1) - g).abs() < 60 &&
        (data.getUint8(at + 2) - b).abs() < 60) {
      count++;
    }
  }
  return count;
}

/// What has the focus, for a failure to name it: its words, else the widgets around it.
String _name() {
  final node = FocusManager.instance.primaryFocus!;
  final words = <String>[];
  void visit(Element element) {
    if (element.widget case Text(:final data?)) words.add(data);
    if (element.widget case Icon(:final icon?)) {
      words.add('icon ${icon.codePoint}');
    }
    element.visitChildren(visit);
  }

  final context = node.context! as Element;
  context.visitChildren(visit);
  if (words.isNotEmpty && words.length < 6) return words.join(' ');
  final above = <String>[];
  context.visitAncestorElements((element) {
    final type = '${element.widget.runtimeType}';
    if (!type.startsWith('_')) above.add(type);
    return above.length < 6;
  });
  return '${node.debugLabel ?? ''} in ${above.join(' < ')}';
}

/// Walks [child] with Tab, and answers with the stops and those of them that show nothing.
Future<(List<String>, List<String>)> _walk(
  WidgetTester tester,
  Widget child, {
  LogicalKeyboardKey key = LogicalKeyboardKey.tab,
  Future<void> Function()? open,
  required bool themed,
  Size size = const Size(900, 1400),
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  // A focus colour that nothing else is drawn in.
  final side = BasicLooks.neutral.side(Brightness.light);
  final tokens = side.tokens.copyWith(focus: const Color(0xFFFF00FF));
  final theme = AppLook(
    id: 'walk',
    label: 'Walk',
    light: side.copyWith(tokens: tokens),
    dark: BasicLooks.neutral.side(Brightness.dark),
    componentThemes: themed,
  ).theme(Brightness.light);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _shot,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await open?.call();
  final stops = <String>[], unseen = <String>[];
  final seen = <FocusNode>{};
  // The picture before any key: nothing is marked yet.
  final focus = await _pixels(tester, tokens.focus);
  final accent = await _pixels(tester, tokens.accent);
  for (var i = 0; i < 60; i++) {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
    final node = FocusManager.instance.primaryFocus;
    if (node == null || node is FocusScopeNode) continue;
    if (!seen.add(node)) break;
    // A field shows it by its caret and its border.
    if (node.context!.findAncestorStateOfType<EditableTextState>() != null) {
      continue;
    }
    final name = _name();
    stops.add(name);
    final divider =
        node.context!.findAncestorWidgetOfExactType<ResizeDivider>() != null;
    final more = divider
        ? await _pixels(tester, tokens.accent) - accent
        : await _pixels(tester, tokens.focus) - focus;
    if (more < 20) unseen.add('$name ($more)');
  }
  return (stops, unseen);
}

class _Page extends StatelessWidget {
  const _Page(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
}

const _options = [
  SegmentOption(value: 1, label: 'Table'),
  SegmentOption(value: 2, label: 'Board'),
];

class _Unreachable extends SignInBackend {
  @override
  Future<SignInOffer?> offer() async => throw StateError('no server');
}

void main() {
  group('under the look', () => _walks(themed: true));
  group('with its component themes off', () => _walks(themed: false));
}

void _walks({required bool themed}) {
  testWidgets('buttons, choices, rows of settings and links show the focus', (
    tester,
  ) async {
    final table = ShortcutTable(const [
      ShortcutSpec(id: 'find', what: 'Find', keys: 'Mod+F'),
    ]);
    final (stops, unseen) = await _walk(
      tester,
      themed: themed,
      _Page([
        ToolButton(icon: Icons.tv, tooltip: 'Watch', onPressed: () {}),
        ToolMenu(icon: Icons.more_vert, tooltip: 'More', items: () => const []),
        SegmentedChoice<int>(
          label: 'Show',
          options: _options,
          selected: 1,
          onChanged: (_) {},
        ),
        SizedBox(
          width: 90,
          child: SegmentedChoice<int>(
            label: 'Narrow',
            options: _options,
            selected: 1,
            onChanged: (_) {},
          ),
        ),
        SettingsGroup(
          children: [
            SettingsSwitch(title: 'Names', value: false, onChanged: (_) {}),
            SettingsSwitch(title: 'Sound', value: true, onChanged: (_) {}),
          ],
        ),
        ShortcutSettings(table: table, onChanged: (_) {}),
        const SizedBox(width: 500, child: CommandLine('caney run')),
        AppLink(onOpen: () {}, child: const Text('Somewhere')),
        SizedBox(
          width: 300,
          child: SideRow(title: 'A row', onTap: () {}),
        ),
        SizedBox(
          width: 400,
          child: SecretText(
            id: 'one',
            name: 'Password',
            fetch: () async => 'kept',
          ),
        ),
        SizedBox(
          width: 400,
          child: TabStrip(
            label: 'Open',
            tabs: const [ShellTab(id: 'a', label: 'First')],
            selected: 'a',
            onSelect: (_) {},
            onClose: (_) {},
            onAdd: () {},
          ),
        ),
      ]),
    );
    expect(unseen, isEmpty, reason: '$stops');
    expect(stops.length, greaterThan(10), reason: '$stops');
  });

  testWidgets('the rows of a table and a tree, and their checkboxes, show the '
      'focus', (tester) async {
    final (stops, unseen) = await _walk(
      tester,
      themed: themed,
      _Page([
        SizedBox(
          height: 250,
          child: ItemTable<String>(
            rows: const ['one', 'two'],
            rowId: (row) => row,
            columns: [
              ItemColumn(
                id: 'name',
                label: 'Name',
                sortable: true,
                cell: (_, row) => Text(row),
              ),
            ],
            onSort: (_) {},
            onOpen: (_) {},
            selected: const {'two'},
            onSelected: (_) {},
          ),
        ),
        SizedBox(
          height: 200,
          child: ItemTree<String>(
            roots: const ['here', 'there'],
            children: (_) => const [],
            itemId: (item) => item,
            name: (item) => item,
            onSelect: (_) {},
          ),
        ),
        SizedBox(
          height: 300,
          child: SeriesPlot(
            values: const [1, 3, 2],
            label: 'Load',
            axis: PlotAxis(format: (at) => '$at'),
            valueAxis: PlotAxis(format: (value) => '$value'),
            onPosition: (_) {},
            position: 1,
          ),
        ),
      ]),
    );
    expect(unseen, isEmpty, reason: '$stops');
    expect(stops.length, greaterThan(4), reason: '$stops');
  });

  testWidgets('the frame, its rail, panels and dividers show the focus', (
    tester,
  ) async {
    final layout = ShellLayout()..setPanelOpen(PanelSlot.right, true);
    addTearDown(layout.dispose);
    Widget button(String name) =>
        ToolButton(icon: Icons.tv, tooltip: name, onPressed: () {});
    final (stops, unseen) = await _walk(
      tester,
      themed: themed,
      // Wide enough for the panel to lie beside: Tab stays in one that is a sheet.
      size: const Size(1400, 900),
      ShellFrame(
        layout: layout,
        topBar: SizedBox(height: 48, child: button('Bar')),
        sections: [
          AppSection(
            id: 'runs',
            label: 'Runs',
            icon: Icons.play_arrow,
            side: (_) => SidePane(
              title: 'Side',
              body: SideRow(title: 'Chosen', selected: true, onTap: () {}),
            ),
            main: (_) => button('Main'),
          ),
          AppSection(
            id: 'logs',
            label: 'Logs',
            icon: Icons.list,
            main: (_) => const SizedBox(),
          ),
        ],
        right: ShellPanel(title: 'Details', body: (_) => button('Right')),
      ),
    );
    expect(unseen, isEmpty, reason: '$stops');
    expect(stops.length, greaterThan(6), reason: '$stops');
  });

  testWidgets('the appearance settings show the focus', (tester) async {
    final appearance = Appearance(
      looks: [BasicLooks.neutral, BasicLooks.paper],
      words: const WordPack(strings: {'en': {}, 'es': {}}),
    );
    addTearDown(appearance.dispose);
    final (stops, unseen) = await _walk(
      tester,
      themed: themed,
      AppearanceSettings(appearance: appearance),
    );
    expect(unseen, isEmpty, reason: '$stops');
    expect(stops.length, greaterThan(6), reason: '$stops');
  });

  testWidgets('a notice and its buttons show the focus', (tester) async {
    final notices = ShellNotices();
    addTearDown(notices.dispose);
    final (stops, unseen) = await _walk(
      tester,
      themed: themed,
      Stack(
        children: [
          Align(
            alignment: Alignment.bottomCenter,
            child: NoticeView(notices: notices),
          ),
        ],
      ),
      open: () async {
        notices.show(
          'Kept',
          action: NoticeAction(label: 'Undo', onPressed: () {}),
          duration: ShellNotices.stays,
        );
        await tester.pumpAndSettle();
      },
    );
    expect(unseen, isEmpty, reason: '$stops');
    expect(stops.length, greaterThan(1), reason: '$stops');
    notices.dismiss();
    await tester.pumpAndSettle();
  });

  testWidgets('the sign-in screen shows the focus', (tester) async {
    final (stops, unseen) = await _walk(
      tester,
      themed: themed,
      SignInScreen(
        methods: const [
          SignInMethod(SignInMethodKind.password, 'Password'),
          SignInMethod(SignInMethodKind.totp, 'One-time code'),
        ],
        callbacks: SignInCallbacks(
          password: (_, _) => const SignedIn(),
          totp: (_, _) => const SignedIn(),
          startAgain: () {},
        ),
        brand: const SignInBrand(name: 'Acme'),
      ),
    );
    expect(unseen, isEmpty, reason: '$stops');
    expect(stops.length, greaterThan(2), reason: '$stops');
  });

  testWidgets('the buttons of a later step of signing in show the focus', (
    tester,
  ) async {
    final (stops, unseen) = await _walk(
      tester,
      themed: themed,
      SignInScreen(
        methods: const [SignInMethod(SignInMethodKind.totp, 'One-time code')],
        callbacks: SignInCallbacks(
          totp: (_, _) => const SignedIn(),
          startAgain: () {},
        ),
        brand: const SignInBrand(name: 'Acme'),
        step: const SignInStep.next(account: 'someone'),
        notice: SignInNotice(
          message: 'No',
          action: SignInNoticeAction(label: 'Set up', onPressed: () {}),
        ),
      ),
      // The button that sends is off until there is a code.
      open: () async {
        await tester.enterText(find.byType(TextField), '123456');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
      },
    );
    expect(unseen, isEmpty, reason: '$stops');
    expect(stops, containsAll(['Set up', 'Sign in', 'Start again']));
  });

  testWidgets('the panel of a server that cannot be reached shows the focus', (
    tester,
  ) async {
    final (stops, unseen) = await _walk(
      tester,
      themed: themed,
      SignInFlow(
        backend: _Unreachable(),
        brand: const SignInBrand(name: 'Acme'),
        onSignedIn: () {},
      ),
      // The button has the focus as it comes.
      open: () async {
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
      },
    );
    expect(unseen, isEmpty, reason: '$stops');
    expect(stops, contains('Try again'));
  });

  testWidgets('the menus of narrow appearance settings show the focus', (
    tester,
  ) async {
    final appearance = Appearance(
      looks: [BasicLooks.neutral, BasicLooks.paper],
    );
    addTearDown(appearance.dispose);
    final (stops, unseen) = await _walk(
      tester,
      themed: themed,
      size: const Size(260, 900),
      AppearanceSettings(appearance: appearance),
    );
    expect(unseen, isEmpty, reason: '$stops');
    expect(stops.length, greaterThan(1), reason: '$stops');
  });

  testWidgets('the entries of a menu show the focus', (tester) async {
    final (stops, unseen) = await _walk(
      tester,
      themed: themed,
      Center(
        child: ToolMenu(
          icon: Icons.more_vert,
          tooltip: 'More',
          items: () => [
            ShellMenuItem(label: 'First', onPressed: () {}),
            ShellMenuItem(label: 'Second', onPressed: () {}),
          ],
        ),
      ),
      key: LogicalKeyboardKey.arrowDown,
      open: () async {
        await tester.tap(find.byType(ToolMenu));
        await tester.pumpAndSettle();
      },
    );
    expect(unseen, isEmpty, reason: '$stops');
    expect(stops, containsAll(['First', 'Second']));
  });
}
