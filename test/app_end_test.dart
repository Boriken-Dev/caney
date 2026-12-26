// What is done as the app ends: when it is asked to, and as a main window made in Dart closes.
import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:caney/src/main_view.dart';
import 'package:caney/src/windows/app_end.dart';
import 'package:caney/src/windows/app_life.dart';
import 'package:caney/src/windows/seam.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
