// What is done as the app ends: when it is asked to, and as a main window made in Dart closes.
import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:caney/src/main_view.dart';
import 'package:caney/src/windows/app_end.dart';
import 'package:caney/src/windows/app_life.dart';
import 'package:caney/src/windows/app_windows.dart';
import 'package:caney/src/windows/main_end_io.dart';
import 'package:caney/src/windows/seam.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Windows' engine as `watchEngineEnd` sees it.
final class _Engine implements EngineEnd {
  _Engine(this.onWindowThread);

  @override
  bool? onWindowThread;
  final heard = <void Function()>[];

  @override
  void listen(void Function() ending) => heard.add(ending);
}

void main() {
  test('what cannot wait asks the engine to tell of its end, once', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final engine = _Engine(true);
    engineEndForTesting = engine;
    addTearDown(() => engineEndForTesting = null);
    final log = <String>[];
    Future<void> work() async {}
    Future<void> other() async {}
    appEnd.add(other);
    addTearDown(() => appEnd.remove(other));
    expect(engine.heard, isEmpty, reason: 'nothing that cannot wait');
    appEnd.add(work, atOnce: () => log.add('at once'));
    addTearDown(() => appEnd.remove(work));
    appEnd.add(work, atOnce: () => log.add('at once'));
    expect(engine.heard, hasLength(1));
    engine.heard.single();
    expect(log, ['at once']);
  });

  test('the engine is not asked where Dart runs on a thread of its own, which '
      'it would call from another, nor with no window to tell by', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final engine = _Engine(false);
    engineEndForTesting = engine;
    addTearDown(() => engineEndForTesting = null);
    Future<void> work() async {}
    appEnd.add(work, atOnce: () {});
    addTearDown(() => appEnd.remove(work));
    engine.onWindowThread = null;
    appEnd.add(work, atOnce: () {});
    expect(engine.heard, isEmpty);
    // Asked again at the next, once there is a window.
    engine.onWindowThread = true;
    appEnd.add(work, atOnce: () {});
    expect(engine.heard, hasLength(1));
  });

  testWidgets('a main window made in Dart has the engine asked while it is '
      'there: what is added once no window is left is done at its end', (
    tester,
  ) async {
    final engine = _Engine(true);
    engineEndForTesting = engine;
    addTearDown(() => engineEndForTesting = null);
    await tester.pumpWidget(
      managedWindowsRoot(
        size: const Size(400, 300),
        title: 'Main',
        builder: (_, _) => const SizedBox(),
      ),
      wrapWithView: false,
    );
    // No window is left to tell the thread by.
    engine.onWindowThread = null;
    final log = <String>[];
    Future<void> work() async {}
    appEnd.add(work, atOnce: () => log.add('at once'));
    addTearDown(() => appEnd.remove(work));
    expect(engine.heard, hasLength(1));
    engine.heard.single();
    expect(log, ['at once']);
    await tester.pumpWidget(const SizedBox());
  });

  test('work added again without waiting for a sure end waits for it no '
      'longer', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    var done = 0;
    Future<void> work() async => done++;
    appEnd
      ..add(work, onceSure: true)
      ..add(work);
    addTearDown(() => appEnd.remove(work));
    await appEnd.settle(mayBeRefused: true);
    expect(done, 1);
  });

  testWidgets('the app waits a second for it at most', (tester) async {
    var asked = 0;
    final never = Completer<void>();
    Future<void> work() {
      asked++;
      return never.future;
    }

    appEnd.add(work);
    AppExitResponse? answer;
    unawaited(tester.binding.handleRequestAppExit().then((it) => answer = it));
    await tester.pump(const Duration(milliseconds: 900));
    expect([asked, answer], [1, null]);
    await tester.pump(const Duration(milliseconds: 100));
    expect(answer, AppExitResponse.exit);
    appEnd.remove(work);
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
    expect(asked, 1);
  });

  test('what cannot wait is done at once, each its own way', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final log = <String>[];
    Future<void> work() async => log.add('work');
    Future<void> other() async => log.add('other');
    appEnd
      ..add(work, atOnce: () => log.add('at once'))
      ..add(other)
      ..settleAtOnce();
    expect(log, ['at once']);
    appEnd
      ..remove(work)
      ..settleAtOnce()
      ..remove(other);
    expect(log, ['at once']);
  });

  test('the end of the engine comes after what cannot wait, and each is done '
      'once', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final log = <String>[];
    Future<void> work() async {}
    Future<void> ends() async {}
    appEnd
      ..add(
        ends,
        atOnce: () {
          log.add('at once');
          appEnd.lastly(() => log.add('last'));
        },
      )
      ..add(work, atOnce: () => log.add('other'));
    addTearDown(
      () => appEnd
        ..remove(work)
        ..remove(ends),
    );
    appEnd
      ..settleAtOnce()
      ..settleAtOnce();
    expect(log, ['at once', 'other'], reason: 'the engine is still there');
    appEnd
      ..engineEnds()
      ..engineEnds();
    expect(log, ['at once', 'other', 'last']);
  });

  testWidgets('a window that goes with nobody here having closed it ends '
      'nothing: the app goes on', (tester) async {
    final log = <String>[];
    Future<void> work() async {}
    appEnd.add(work, atOnce: () => log.add('at once'));
    addTearDown(() => appEnd.remove(work));
    appEnd.lastly(() => log.add('last'));
    // Taken back: the next test's end is not this one's.
    addTearDown(appEnd.engineEnds);
    late BuildContext inside;
    late AppWindows windows;
    await tester.pumpWidget(
      managedWindowsRoot(
        size: const Size(400, 300),
        title: 'Main',
        builder: (_, given) {
          windows = given;
          return const SizedBox();
        },
      ),
      wrapWithView: false,
    );
    AppWindowHandle open(String name) => windows.open(
      WindowRequest(
        kind: 'test',
        title: name,
        builder: (_) => Builder(
          builder: (context) {
            inside = context;
            return const SizedBox();
          },
        ),
        onClosed: () => log.add('$name closed'),
      ),
    )!;
    final first = open('first');
    await tester.pump();
    final other = open('second');
    await tester.pump();

    // As the system does with a window whose owner it destroys, or a program that calls `DestroyWindow`.
    destroyAsEngine(inside);
    await tester.pump();
    expect(log, ['second closed']);
    expect([first.isClosed, other.isClosed], [false, true]);
    await tester.pumpWidget(const SizedBox());
  }, skip: !windowingEnabled);

  testWidgets('a main window made in Dart that goes with the engine leaves '
      'time for nothing but what is done at once', (tester) async {
    final log = <String>[];
    Future<void> work() async => log.add('work');
    appEnd.add(work, atOnce: () => log.add('at once'));
    addTearDown(() => appEnd.remove(work));
    late BuildContext inside;
    await tester.pumpWidget(
      managedWindowsRoot(
        size: const Size(400, 300),
        title: 'Main',
        builder: (_, _) => Builder(
          builder: (context) {
            inside = context;
            return const SizedBox();
          },
        ),
      ),
      wrapWithView: false,
    );
    // The test binding does not let an app end, and throws.
    runZonedGuarded(() => destroyAsEngine(inside), (_, _) {});
    expect(log, ['at once']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a main window made in Dart ends the app after it, and not at '
      'all when the app goes on', (tester) async {
    final log = <String>[];
    Future<void> work() async => log.add('work');
    appEnd.add(work);
    addTearDown(() => appEnd.remove(work));

    addTearDown(() => mainIsGoing = false);
    for (final (onClosed, expected) in [
      (() => log.add('on'), ['on']),
      (null, ['work', 'exit']),
    ]) {
      late BuildContext inside;
      log.clear();
      await tester.pumpWidget(
        managedWindowsRoot(
          size: const Size(400, 300),
          title: 'Main',
          onMainClosed: onClosed,
          builder: (_, _) => Builder(
            builder: (context) {
              inside = context;
              return const SizedBox();
            },
          ),
        ),
        wrapWithView: false,
      );
      expect(mainIsGoing, isFalse, reason: 'a new main window');
      // The test binding does not let an app end, and throws.
      runZonedGuarded(
        () => closeAsPerson(inside),
        (error, _) => log.add('$error'.contains('exit') ? 'exit' : '$error'),
      );
      await tester.pump();
      await tester.pump();
      expect(log, expected);
      // An app that could not end goes on, with its window.
      expect(mainIsGoing, onClosed != null);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('no window stands for the main one while the app is asked to '
      'end, and it is there again when the app stays', (tester) async {
    mainIsGoing = false;
    final done = Completer<void>();
    Future<void> work() => done.future;
    appEnd.add(work);
    addTearDown(() => appEnd.remove(work));
    // A person who presses X twice asks twice at once.
    final asked = [
      tester.binding.handleRequestAppExit(),
      tester.binding.handleRequestAppExit(),
    ];
    await tester.pump();
    expect(isMainLost, isTrue);
    done.complete();
    await Future.wait(asked);
    expect(isMainLost, isFalse);
    appLife.stage.value = LifeStage.ending;
    addTearDown(() => appLife.stage.value = LifeStage.on);
    expect(isMainLost, isTrue);
  });
}
