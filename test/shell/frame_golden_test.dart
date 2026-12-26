// Golden scenes of the frame with every slot filled, at 390, 700, 1000 and 1400 wide, light and dark. Text is drawn in the test font
// (Ahem), so the pictures show layout and colour, not letterforms. Regenerate with
// `flutter test test/shell/frame_golden_test.dart --update-goldens`.
//
// On Windows, where the pictures were drawn: Linux and macOS round the edges of the test font's letters otherwise.
@TestOn('windows')
library;

import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _work = SectionGroup(id: 'work', label: 'Work');

List<AppSection> _sections(ValueNotifier<int> badge) => [
  AppSection(
    id: 'home',
    label: 'Home',
    icon: Icons.home_outlined,
    main: (_) => const _Main('Home'),
    side: (_) => SidePane(
      title: 'Recent',
      body: ListView(
        children: [
          for (var i = 0; i < 4; i++)
            SideRow(
              leading: const Icon(Icons.description_outlined),
              title: 'Item $i',
              subtitle: 'Changed today',
              selected: i == 1,
              onTap: () {},
            ),
        ],
      ),
    ),
  ),
  AppSection(
    id: 'inbox',
    label: 'Inbox',
    icon: Icons.inbox_outlined,
    badge: badge,
    main: (_) => const _Main('Inbox'),
  ),
  AppSection(
    id: 'runs',
    label: 'Runs',
    icon: Icons.play_circle_outline,
    group: _work,
    main: (_) => const _Main('Runs'),
  ),
  AppSection(
    id: 'files',
    label: 'Files',
    icon: Icons.folder_outlined,
    group: _work,
    main: (_) => const _Main('Files'),
  ),
  AppSection(
    id: 'logs',
    label: 'Logs',
    icon: Icons.receipt_long_outlined,
    group: _work,
    main: (_) => const _Main('Logs'),
  ),
  AppSection(
    id: 'settings',
    label: 'Settings',
    icon: Icons.settings_outlined,
    atFoot: true,
    main: (_) => const _Main('Settings'),
  ),
];

class _Main extends StatelessWidget {
  const _Main(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final look = LookTokens.of(context);
    return ListView(
      padding: MediaQuery.paddingOf(
        context,
      ).add(const EdgeInsets.all(16)) as EdgeInsets,
      children: [
        Text(title, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 12),
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: look.surface,
                border: Border.all(color: look.border),
                borderRadius: BorderRadius.circular(look.radius),
              ),
              child: const SizedBox(height: 72),
            ),
          ),
      ],
    );
  }
}

Widget _bar() => Builder(
  builder: (context) {
    final frame = ShellFrame.of(context);
    final look = ShellLook.of(context);
    return Material(
      color: look.bar,
      child: SizedBox(
        height: look.barHeight,
        child: Row(
          children: [
            if (frame.hasNavigation)
              IconButton(
                tooltip: 'Menu',
                icon: const Icon(Icons.menu),
                onPressed: frame.openNavigation,
              )
            else
              const SizedBox(width: 16),
            const Expanded(child: Text('Workspace', maxLines: 1)),
            IconButton(
              tooltip: 'Search',
              icon: const Icon(Icons.search),
              onPressed: () {},
            ),
          ],
        ),
      ),
    );
  },
);

Widget _strip() => Builder(
  builder: (context) => ColoredBox(
    color: Theme.of(context).colorScheme.tertiaryContainer,
    child: const Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Text('Offline: changes wait', maxLines: 1),
    ),
  ),
);

Widget _dock() => Builder(
  builder: (context) {
    final look = LookTokens.of(context);
    return Material(
      color: look.raised,
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            const SizedBox(width: 12),
            Icon(Icons.music_note, color: look.accent),
            const SizedBox(width: 12),
            const Expanded(child: Text('Now playing', maxLines: 1)),
            IconButton(icon: const Icon(Icons.pause), onPressed: () {}),
          ],
        ),
      ),
    );
  },
);

Widget _status() => Builder(
  builder: (context) {
    final look = LookTokens.of(context);
    return Material(
      color: ShellLook.of(context).bar,
      child: Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: look.border)),
        ),
        alignment: AlignmentDirectional.centerStart,
        child: Text('Ready', style: TextStyle(color: look.muted, fontSize: 12)),
      ),
    );
  },
);

ShellPanel _panel(String title) => ShellPanel(
  title: title,
  size: 300,
  body: (_) => ListView(
    padding: const EdgeInsets.all(12),
    children: const [TextField(), SizedBox(height: 12), Text('Output')],
  ),
);

Future<void> _scene(WidgetTester tester, double width, ThemeMode mode) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
  addTearDown(tester.view.reset);
  // The test binding draws a shadow as a black outline; these pictures show the real one.
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
  final layout = ShellLayout();
  addTearDown(layout.dispose);
  final notices = ShellNotices(durations: const {NoticeKind.success: null});
  addTearDown(notices.dispose);
  final badge = ValueNotifier(3);
  addTearDown(badge.dispose);
  // Wide: both panels beside the main view. 1000: the bottom one pinned beside. Narrower they would
  // cover the frame, so they stay closed.
  if (width >= 1000) layout.setPanelOpen(PanelSlot.bottom, true);
  if (width >= 1200) layout.setPanelOpen(PanelSlot.right, true);
  if (width < 1200) {
    layout.setPanelPlacement(PanelSlot.bottom, PanelPlacement.side);
  }
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      themeMode: mode,
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        brightness: Brightness.dark,
      ),
      home: ShellFrame(
        sections: _sections(badge),
        layout: layout,
        notices: notices,
        topBar: _bar(),
        strips: [_strip()],
        railHead: const Padding(
          padding: EdgeInsets.all(8),
          child: Icon(Icons.hexagon_outlined),
        ),
        railFoot: const Padding(
          padding: EdgeInsets.all(8),
          child: CircleAvatar(radius: 14, child: Text('A')),
        ),
        right: _panel('Assistant'),
        bottom: _panel('Terminal'),
        dock: _dock(),
        statusBar: _status(),
        over: const SizedBox.shrink(),
      ),
    ),
  );
  notices.show('Saved', kind: NoticeKind.success);
  await tester.pumpAndSettle();
  await expectLater(
    find.byType(ShellFrame),
    matchesGoldenFile('../goldens/shell_${width.toInt()}_${mode.name}.png'),
  );
}

void main() {
  for (final width in <double>[390, 700, 1000, 1400]) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets(
        '$width ${mode.name}',
        (tester) => _scene(tester, width, mode),
      );
    }
  }
}
