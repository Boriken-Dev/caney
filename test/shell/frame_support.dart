// What the frame and panel tests share: sections with state and a ticker, a host at a given size, text size and direction, and
// windows that open beside the app or refuse.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A section's main view that counts its taps, runs a ticker and reports its size.
class Counter extends StatefulWidget {
  const Counter(this.name, {super.key});

  final String name;

  @override
  State<Counter> createState() => CounterState();
}

class CounterState extends State<Counter> with SingleTickerProviderStateMixin {
  int count = 0;
  Size size = Size.zero;
  late final Ticker ticker;

  @override
  void initState() {
    super.initState();
    ticker = createTicker((_) {});
  }

  @override
  void dispose() {
    ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      size = box.biggest;
      return ColoredBox(
        color: const Color(0x00000000),
        child: Align(
          alignment: Alignment.topLeft,
          child: TextButton(
            key: ValueKey('${widget.name} button'),
            onPressed: () => setState(() => count++),
            child: Text('${widget.name} $count'),
          ),
        ),
      );
    },
  );
}

/// The state of the [Counter] named [name].
CounterState counter(WidgetTester tester, String name) =>
    tester.state(find.byWidgetPredicate((w) => w is Counter && w.name == name));

const runsGroup = SectionGroup(id: 'work', label: 'Work');

AppSection section(
  String id, {
  bool side = false,
  SectionGroup? group,
  bool atFoot = false,
  ValueListenable<int>? badge,
}) => AppSection(
  id: id,
  label: 'Section $id',
  icon: Icons.circle_outlined,
  group: group,
  atFoot: atFoot,
  badge: badge,
  main: (_) => Counter(id),
  side: side
      ? (_) => SidePane(
          title: 'Side $id',
          body: ListView(
            children: [
              for (var i = 0; i < 3; i++)
                SideRow(
                  key: ValueKey('side $id $i'),
                  title: 'Row $i of $id',
                  onTap: () {},
                ),
            ],
          ),
        )
      : null,
);

List<AppSection> threeSections() => [
  section('a', side: true),
  section('b'),
  section('c', side: true, group: runsGroup),
];

/// A host app of [size] with [textScale] and [direction] around [frame].
Widget host(
  Widget frame, {
  double textScale = 1,
  TextDirection direction = TextDirection.ltr,
  ThemeData? theme,
  AppWindows? windows,
}) {
  Widget app = MaterialApp(
    theme: theme ?? ThemeData(colorSchemeSeed: Colors.indigo),
    debugShowCheckedModeBanner: false,
    builder: (context, child) => Directionality(
      textDirection: direction,
      child: MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
    ),
    home: frame,
  );
  if (windows != null) app = AppWindowsScope(windows: windows, child: app);
  return app;
}

/// Sets the test window to [width] by [height] logical pixels at a device pixel ratio of 1.
void setSize(WidgetTester tester, double width, [double height = 800]) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.reset);
}

/// Windows that open beside the app, drawn by [FakeWindows.draw] in the test, or that a browser blocks.
class FakeWindows extends AppWindowList {
  FakeWindows({this.refusing = false, this.why = WindowRefusal.blocked});

  bool refusing;
  final WindowRefusal why;
  int asked = 0;

  @override
  bool get available => true;

  @override
  AppWindowHandle? open(WindowRequest request) {
    asked++;
    if (refusing) return refuse(why);
    return track(FakeHandle(request, 'w$asked'));
  }

  /// The open windows' content, side by side, as a widget to draw beside the app.
  Widget draw() => ListenableBuilder(
    listenable: this,
    builder: (context, _) => Row(
      children: [
        for (final window in windows)
          SizedBox(
            key: ValueKey('window ${window.id}'),
            width: 400,
            child: Builder(builder: window.request.builder),
          ),
      ],
    ),
  );
}

class FakeHandle implements AppWindowHandle {
  @override
  bool setPlace(WindowPlace place) => false;

  FakeHandle(this.request, this.id) : title = request.title;

  @override
  final WindowRequest request;
  @override
  final String id;
  @override
  String title;
  final _closed = Completer<void>();

  @override
  WindowPlacement get placement => WindowPlacement.window;
  @override
  Size get size => isClosed ? Size.zero : request.size;
  @override
  bool get isClosed => _closed.isCompleted;
  @override
  Future<void> get closed => _closed.future;
  @override
  void setTitle(String title) => this.title = title;
  @override
  void setSize(Size size) {}
  @override
  void activate() {}
  @override
  void close() {
    if (isClosed) return;
    _closed.complete();
    request.onClosed?.call();
  }
}

/// A host with the app at [width] and the open windows of [windows] drawn to its right, 400 wide each.
Widget hostWithWindows(
  Widget frame,
  FakeWindows windows,
  double width, {
  ThemeData? theme,
}) => AppWindowsScope(
  windows: windows,
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Row(
      children: [
        SizedBox(
          width: width,
          child: host(frame, theme: theme),
        ),
        Expanded(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Material(child: windows.draw()),
          ),
        ),
      ],
    ),
  ),
);

/// A store that counts its reads and writes.
class CountingStore implements LayoutStore {
  CountingStore([this.kept]);

  String? kept;
  int reads = 0, writes = 0;

  @override
  Future<String?> read() async {
    reads++;
    return kept;
  }

  @override
  Future<void> write(String text) async {
    writes++;
    kept = text;
  }
}

/// The form the frame says it draws.
ShellForm formOf(WidgetTester tester) =>
    ShellFrame.of(tester.element(find.byType(Counter).first)).form;

/// Opens the panel's menu.
Future<void> openPanelMenu(WidgetTester tester) async {
  await tester.tap(find.byTooltip(const ShellWords().panelMenu));
  await tester.pumpAndSettle();
}

/// The entry of the panel's menu, once open, that sends it out to a window.
Finder get panelWindowEntry =>
    find.widgetWithText(TextButton, const ShellWords().panelWindow);

/// Sends the panel out to a window by its menu.
Future<void> panelToWindow(WidgetTester tester) async {
  await openPanelMenu(tester);
  await tester.tap(panelWindowEntry);
}
