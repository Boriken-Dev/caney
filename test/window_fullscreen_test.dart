// WindowFullscreen: the window a widget is drawn in is asked, wherever that widget is, and the state is the window's own.
import 'package:caney/caney.dart';
import 'package:caney/src/windows/seam.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shows whether its window is full screen, and keeps what `of` answered.
class _Probe extends StatelessWidget {
  const _Probe(this.name, this.found);

  final String name;
  final Map<String, WindowFullscreen?> found;

  @override
  Widget build(BuildContext context) {
    final fullscreen = found[name] = WindowFullscreen.of(context);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: fullscreen == null
          ? Text('$name: none')
          : ValueListenableBuilder(
              valueListenable: fullscreen,
              builder: (context, on, _) => Text('$name: $on'),
            ),
    );
  }
}

void main() {
  late Map<String, WindowFullscreen?> found;
  setUp(() => found = {});

  AppWindowHandle open(AppWindows windows, Widget content) => windows.open(
    WindowRequest(
      kind: 'test',
      title: 'T',
      size: const Size(400, 300),
      builder: (_) => content,
    ),
  )!;

  testWidgets(
    'each opened window has its own, heard by what is drawn in it alone',
    (tester) async {
      final windows = FlutterWindows();
      addTearDown(windows.dispose);
      await tester.pumpWidget(windows.host(_Probe('main', found)));
      open(windows, _Probe('a', found));
      open(windows, _Probe('b', found));
      await tester.pump();
      expect(find.text('main: none'), findsOneWidget, reason: "the runner's");
      expect(find.text('a: false'), findsOneWidget);
      expect(found['a'], isNot(found['b']));

      found['a']!.request(true);
      await tester.pump();
      expect(find.text('a: true'), findsOneWidget);
      expect(find.text('b: false'), findsOneWidget);
      expect(found['a']!.value, isTrue);

      found['a']!.request(false);
      await tester.pump();
      expect(find.text('a: false'), findsOneWidget);
    },
  );

  testWidgets(
    'a window that is gone is not full screen, and asking it is no error',
    (tester) async {
      final windows = FlutterWindows();
      addTearDown(windows.dispose);
      await tester.pumpWidget(windows.host(const SizedBox()));
      final window = open(windows, _Probe('a', found));
      await tester.pump();
      final fullscreen = found['a']!..request(true);
      window.close();
      expect(fullscreen.value, isFalse);
      fullscreen.request(true);
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a widget that moves to another window asks that one, and one window has one answer',
    (tester) async {
      final windows = FlutterWindows();
      addTearDown(windows.dispose);
      final key = GlobalKey();
      final inFirst = ValueNotifier(true);
      addTearDown(inFirst.dispose);
      Widget place(bool first) => ValueListenableBuilder(
        valueListenable: inFirst,
        builder: (context, here, _) => here == first
            ? KeyedSubtree(key: key, child: _Probe('moving', found))
            : const SizedBox(),
      );
      await tester.pumpWidget(windows.host(const SizedBox()));
      open(windows, place(true));
      open(windows, place(false));
      await tester.pump();
      final before = found['moving']!..request(true);
      await tester.pump();
      expect(WindowFullscreen.of(key.currentContext!), before);
      expect(find.text('moving: true'), findsOneWidget);

      inFirst.value = false;
      await tester.pump();
      expect(found['moving'], isNot(before));
      expect(find.text('moving: false'), findsOneWidget);
    },
  );

  testWidgets('listeners hear the state turn, and nothing else of the window', (
    tester,
  ) async {
    final windows = FlutterWindows();
    addTearDown(windows.dispose);
    await tester.pumpWidget(windows.host(const SizedBox()));
    final window = open(windows, _Probe('a', found));
    await tester.pump();
    final heard = <bool>[];
    void hear() => heard.add(found['a']!.value);
    found['a']!.addListener(hear);
    window.setTitle('B');
    window.setSize(const Size(300, 200));
    await tester.pump();
    expect(heard, isEmpty);
    found['a']!.request(true);
    found['a']!.request(true);
    await tester.pump();
    found['a']!.request(false);
    await tester.pump();
    expect(heard, [true, false]);
    found['a']!
      ..removeListener(hear)
      ..request(true);
    await tester.pump();
    expect(heard, [true, false]);
  });
}
