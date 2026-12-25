// CloseGuard: the person's close is asked about in the window it guards, the app's own close is not, and the whole app asks every
// window.
import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:caney/caney.dart';
import 'package:caney/src/windows/seam.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<String> asked;
  late Map<String, Completer<bool>> answers;
  late bool held;

  setUp(() {
    asked = [];
    answers = {};
    held = true;
  });

  Widget guard(String name, {Key? key}) => CloseGuard(
    key: key,
    holds: () => held,
    ask: (context) {
      asked.add(name);
      return (answers[name] = Completer()).future;
    },
    child: const SizedBox(),
  );

  final contexts = <String, BuildContext>{};

  AppWindowHandle open(AppWindows windows, String name, Widget content) =>
      windows.open(
        WindowRequest(
          kind: 'test',
          title: name,
          builder: (_) => Builder(
            builder: (context) {
              contexts[name] = context;
              return content;
            },
          ),
        ),
      )!;

  void personCloses(String name) => closeAsPerson(contexts[name]!);

  Future<void> answer(WidgetTester tester, String name, bool may) async {
    answers[name]!.complete(may);
    await tester.pump();
    await tester.pump();
  }

  Future<AppExitResponse> exit() =>
      WidgetsBinding.instance.handleRequestAppExit();

  testWidgets('a window asks before the person closes it, once at a time', (
    tester,
  ) async {
    final windows = FlutterWindows();
    addTearDown(windows.dispose);
    await tester.pumpWidget(windows.host(const SizedBox()));
    final window = open(windows, 'a', guard('a'));
    final other = open(windows, 'b', const SizedBox());
    await tester.pump();

    personCloses('a');
    personCloses('a');
    await tester.pump();
    expect(asked, ['a']);
    await answer(tester, 'a', false);
    expect(window.isClosed, isFalse);

    personCloses('b');
    await tester.pump();
    expect(other.isClosed, isTrue);
    expect(asked, ['a'], reason: 'the other window has no guard');

    personCloses('a');
    await tester.pump();
    await answer(tester, 'a', true);
    expect(asked, ['a', 'a']);
    expect(window.isClosed, isTrue);
  });

  testWidgets('nothing to lose, or the app itself closing, asks nothing', (
    tester,
  ) async {
    final windows = FlutterWindows();
    addTearDown(windows.dispose);
    await tester.pumpWidget(windows.host(const SizedBox()));
    final first = open(windows, 'a', guard('a'));
    final second = open(windows, 'b', guard('b'));
    await tester.pump();
    first.close();
    expect(first.isClosed, isTrue);
    held = false;
    personCloses('b');
    await tester.pump();
    expect(second.isClosed, isTrue);
    expect(asked, isEmpty);
  });

  testWidgets(
    'the whole app asks each window in turn, and stays when one refuses',
    (tester) async {
      final windows = FlutterWindows();
      addTearDown(windows.dispose);
      await tester.pumpWidget(windows.host(guard('main')));
      open(windows, 'a', guard('a'));
      await tester.pump();

      var response = exit();
      await tester.pump();
      expect(asked, ['main']);
      await answer(tester, 'main', true);
      expect(asked, ['main', 'a']);
      await answer(tester, 'a', false);
      expect(await response, AppExitResponse.cancel);

      personCloses('a');
      await tester.pump();
      expect(asked, ['main', 'a', 'a']);
      expect(await exit(), AppExitResponse.cancel, reason: 'a is asking');
      await answer(tester, 'a', false);

      held = false;
      response = exit();
      expect(await response, AppExitResponse.exit);
      expect(asked, hasLength(3));
    },
  );

  testWidgets('a guard goes with its widget to the window it moves to', (
    tester,
  ) async {
    final windows = FlutterWindows();
    addTearDown(windows.dispose);
    final out = ValueNotifier(false);
    addTearDown(out.dispose);
    final key = GlobalKey();
    Widget at(bool place) => ValueListenableBuilder(
      valueListenable: out,
      builder: (_, isOut, _) =>
          isOut == place ? guard('panel', key: key) : const SizedBox(),
    );
    await tester.pumpWidget(windows.host(at(false)));
    final window = open(windows, 'a', at(true));
    await tester.pump();
    out.value = true;
    await tester.pump();
    personCloses('a');
    await tester.pump();
    expect(asked, ['panel']);
    await answer(tester, 'panel', false);
    out.value = false;
    await tester.pump();
    personCloses('a');
    await tester.pump();
    expect(asked, ['panel']);
    expect(window.isClosed, isTrue);
  });

  testWidgets('a question that throws is told and lets the window close', (
    tester,
  ) async {
    final windows = FlutterWindows();
    addTearDown(windows.dispose);
    await tester.pumpWidget(windows.host(const SizedBox()));
    final window = open(
      windows,
      'a',
      CloseGuard(
        holds: () => true,
        ask: (_) => throw StateError('no dialog'),
        child: const SizedBox(),
      ),
    );
    await tester.pump();
    personCloses('a');
    await tester.pump();
    expect(tester.takeException(), isStateError);
    expect(window.isClosed, isTrue);
  });

  testWidgets('a main window made in Dart asks every window, then goes', (
    tester,
  ) async {
    var gone = 0;
    late AppWindows windows;
    Widget root(VoidCallback? onMainClosed) => managedWindowsRoot(
      size: const Size(400, 300),
      title: 'Main',
      onMainClosed: onMainClosed,
      builder: (_, given) {
        windows = given;
        return Builder(
          builder: (context) {
            contexts['main'] = context;
            return guard('main');
          },
        );
      },
    );
    await tester.pumpWidget(root(() => gone++), wrapWithView: false);
    open(windows, 'a', guard('a'));
    await tester.pump();
    personCloses('main');
    await tester.pump();
    expect(asked, ['main'], reason: 'the app says it goes on without it');
    await answer(tester, 'main', false);
    expect(gone, 0);
    personCloses('main');
    await tester.pump();
    await answer(tester, 'main', true);
    expect(gone, 1);
    expect(asked, ['main', 'main']);
  });
}
