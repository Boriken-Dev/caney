// The main window made in Dart on an app that lives on without it: hiding, where the person can get it back or cannot, a start with no window,
// and the end.
import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:caney/caney.dart';
import 'package:caney/src/windows/app_end.dart';
import 'package:caney/src/windows/app_life.dart';
import 'package:caney/src/windows/attention_io.dart';
import 'package:caney/src/windows/ending_area.dart';
import 'package:caney/src/windows/main_keeper.dart';
import 'package:caney/src/windows/main_show.dart';
import 'package:caney/src/windows/seam.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late _Show show;
  late BuildContext inside;

  setUp(() => mainShowForTesting = show = _Show());
  tearDown(() {
    mainShowForTesting = null;
    appLife.reachable.value = null;
    // Some of these end with the last work still under way.
    appLife.stage.value = LifeStage.on;
    appsEndForTesting = null;
  });

  Future<MainWindowHandle> start(
    WidgetTester tester, {
    MainClosing closing = MainClosing.hides,
    bool minimizeHides = false,
    bool startShown = true,
    VoidCallback? onClosed,
    Future<void> Function()? lastWork,
    Widget child = const SizedBox(),
  }) async {
    await tester.pumpWidget(
      managedWindowsRoot(
        onMainClosed: onClosed,
        lastWork: lastWork,
        size: const Size(400, 300),
        title: 'Main',
        closing: closing,
        minimizeHides: minimizeHides,
        startShown: startShown,
        builder: (_, _) => Builder(
          builder: (context) {
            inside = context;
            return child;
          },
        ),
      ),
      wrapWithView: false,
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    return AppWindows.of(inside).main!;
  }

  // The person minimises the window: the system says that it is minimised, and then its messages that the person did it.
  void personMinimizes() {
    appLife.main!
      ..minimizeWindow()
      ..minimizedByPerson();
  }

  // The test binding does not let an app end, and throws.
  void ends(void Function() by) => runZonedGuarded(
    by,
    (error, _) => show.log.add('$error'.contains('exit') ? 'exit' : '$error'),
  );

  // As the engine asks, for Cmd+Q and for `exitApplication(AppExitType.cancelable)`.
  Future<String> asks(WidgetTester tester) async {
    const codec = JSONMethodCodec();
    final answer = Completer<ByteData?>();
    ends(
      () => unawaited(
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          SystemChannels.platform.name,
          codec.encodeMethodCall(const MethodCall('System.requestAppExit')),
          answer.complete,
        ),
      ),
    );
    final said = codec.decodeEnvelope((await answer.future)!) as Map;
    return said['response'] as String;
  }

  Future<bool?> quit(WidgetTester tester) async {
    bool? answer;
    ends(() => unawaited(quitApp().then((it) => answer = it)));
    await tester.pump();
    await tester.pump();
    return answer;
  }

  testWidgets('closing hides it, asks nothing and ends nothing', (
    tester,
  ) async {
    appLife.reachable.value = true;
    var asked = 0;
    final main = await start(
      tester,
      child: CloseGuard(
        holds: () => true,
        ask: (_) async => ++asked > 0,
        child: const SizedBox(),
      ),
    );
    expect(main.shown.value, isTrue);
    closeAsPerson(inside);
    await tester.pump();
    expect(
      [show.log, main.shown.value, asked],
      [
        ['hide'],
        false,
        0,
      ],
    );
    closeAsPerson(inside);
    expect(show.log, ['hide']);
    main.show();
    expect(show.log, ['hide', 'show']);
    expect(main.shown.value, isTrue);
    expect(inside.mounted, isTrue);
  });

  testWidgets(
    'it is not hidden where nobody would get it back, and comes back then',
    (tester) async {
      final main = await start(tester);
      main.hide();
      expect(show.log, ['minimize']);
      expect(main.shown.value, isTrue);

      appLife.reachable.value = true;
      main
        ..show()
        ..hide();
      expect(main.shown.value, isFalse);
      show.log.clear();
      appLife.reachable.value = false;
      expect(show.log, ['minimized']);
      expect(main.shown.value, isTrue);
    },
  );

  testWidgets(
    'a start with no window waits to be within reach, and is minimised '
    'where it is not',
    (tester) async {
      var main = await start(tester, startShown: false);
      expect(show.log, ['hold']);
      expect(main.shown.value, isFalse);
      appLife.reachable.value = true;
      await tester.pump(reachPatience * 2);
      expect(show.log, ['hold']);
      await tester.pumpWidget(const SizedBox());

      show.log.clear();
      appLife.reachable.value = null;
      main = await start(tester, startShown: false);
      await tester.pump(reachPatience);
      expect(show.log, ['hold', 'minimized']);
      expect(main.shown.value, isTrue);
      await tester.pumpWidget(const SizedBox());

      show.log.clear();
      appLife.reachable.value = null;
      main = await start(tester, startShown: false);
      appLife.reachable.value = false;
      await tester.pump(const Duration(seconds: 7));
      expect(show.log, ['hold'], reason: 'one may come yet');
      expect(main.shown.value, isFalse);
      appLife.reachable.value = true;
      await tester.pump(reachPatience);
      expect(show.log, ['hold']);
      // From here on one that goes is one that went.
      appLife.reachable.value = false;
      expect(show.log, ['hold', 'minimized']);
      expect(main.shown.value, isTrue);
    },
  );

  testWidgets('it is raised, and the answer is the system\'s', (tester) async {
    appLife.reachable.value = true;
    final main = await start(tester, startShown: false);
    show.raises = false;
    expect(await main.raise(token: 'abc'), isFalse);
    expect(show.log, ['hold', 'raise abc']);
    expect(main.shown.value, isTrue, reason: 'behind, but there');
    show.raises = true;
    expect(await main.raise(), isTrue);

    show.never = true;
    bool? answer;
    unawaited(main.raise().then((it) => answer = it));
    await tester.pump(const Duration(seconds: 2));
    expect(answer, isFalse);
  });

  testWidgets('nobody looks at an app with no window on the screen', (
    tester,
  ) async {
    appLife.reachable.value = true;
    final attention = LifecycleAttention(null);
    addTearDown(attention.dispose);
    final main = await start(tester);
    expect(attention.value, isTrue);
    main.hide();
    expect(attention.value, isFalse);
    final other = AppWindows.of(inside).open(
      WindowRequest(kind: 'a', title: 'A', builder: (_) => const SizedBox()),
    )!;
    expect(attention.value, isTrue);
    other.close();
    expect(attention.value, isFalse);
    main.show();
    expect(attention.value, isTrue);
  });

  testWidgets('quitting asks, does the app\'s work, and only then ends', (
    tester,
  ) async {
    appLife.reachable.value = true;
    late Completer<bool> answer;
    final slow = Completer<void>();
    final main = await start(
      tester,
      child: CloseGuard(
        holds: () => true,
        ask: (_) {
          show.log.add('ask');
          return (answer = Completer()).future;
        },
        child: const SizedBox(),
      ),
      lastWork: () {
        show.log.add('last');
        return slow.future;
      },
    );
    Future<void> own() async => show.log.add('own work');
    appEnd.add(own);
    addTearDown(() => appEnd.remove(own));
    main.hide();
    show.log.clear();

    // Refused: the app goes on, with its window there.
    bool? ended;
    unawaited(quitApp().then((it) => ended = it));
    await tester.pump();
    await tester.pump();
    expect(show.log, ['raise null', 'ask']);
    answer.complete(false);
    await tester.pump();
    expect(ended, isFalse);
    expect(main.shown.value, isTrue);

    // A window that is not hidden is only asked.
    show.log.clear();
    await quit(tester);
    await quit(tester);
    answer.complete(true);
    await tester.pump(const Duration(minutes: 1));
    expect(show.log, ['ask', 'last'], reason: 'it takes the time it needs');
    slow.complete();
    await tester.pump();
    await tester.pump();
    expect(show.log.take(3), ['ask', 'last', 'own work']);
    expect(show.log.skip(3), everyElement('exit'));
    expect(show.log, contains('exit'));
  });

  testWidgets(
    'a question in a window that cannot be raised is still answered',
    (tester) async {
      appLife.reachable.value = true;
      final main = await start(
        tester,
        child: CloseGuard(
          holds: () => true,
          ask: (_) async {
            show.log.add('ask');
            return false;
          },
          child: const SizedBox(),
        ),
      );
      main.hide();
      show
        ..log.clear()
        ..never = true;
      bool? ended;
      unawaited(quitApp().then((it) => ended = it));
      await tester.pump();
      expect(show.log, ['raise null']);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(show.log, ['raise null', 'ask']);
      expect(ended, isFalse);
    },
  );

  for (final (name, closing, way)
      in <(String, MainClosing, void Function(WidgetTester))>[
        ('quitApp', MainClosing.hides, (_) => unawaited(quitApp())),
        (
          'the closing of a main window that ends it',
          MainClosing.quits,
          (_) => closeAsPerson(inside),
        ),
        (
          'a request of the system, as Cmd+Q makes',
          MainClosing.hides,
          (tester) => unawaited(asks(tester)),
        ),
        ('signing out', MainClosing.hides, (_) => appLife.sessionEnds()),
      ]) {
    testWidgets('$name does the last work, once whatever else comes, and the '
        'window takes no input meanwhile', (tester) async {
      final slow = Completer<void>();
      var pressed = 0;
      await start(
        tester,
        closing: closing,
        lastWork: () {
          show.log.add('last');
          return slow.future;
        },
        child: GestureDetector(
          onTap: () => pressed++,
          child: const ColoredBox(color: Color(0xFF000000)),
        ),
      );
      void press() => tester
          .widget<GestureDetector>(find.byType(GestureDetector))
          .onTap
          ?.call();
      press();
      expect(pressed, 1);
      ends(() => way(tester));
      await tester.pump(const Duration(seconds: 1));
      expect(show.log, ['last']);
      expect(
        tester
            .widget<AbsorbPointer>(
              find
                  .ancestor(
                    of: find.byType(GestureDetector),
                    matching: find.byType(AbsorbPointer),
                  )
                  .first,
            )
            .absorbing,
        isTrue,
      );
      // The same person again, in every way at once.
      ends(() {
        closeAsPerson(inside);
        unawaited(quitApp());
      });
      expect(await asks(tester), 'cancel');
      await tester.pump(const Duration(seconds: 3));
      expect(show.log, ['last']);
      expect(inside.mounted, isTrue);
      slow.complete();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(show.log.toSet(), {'last', 'exit'});
      expect(show.log.first, 'last');
    });

    testWidgets('$name ends an app whose last work never does, as the person '
        'quits again', (tester) async {
      var asked = 0;
      await start(
        tester,
        closing: closing,
        lastWork: () {
          show.log.add('last');
          return Completer<void>().future;
        },
        child: CloseGuard(
          holds: () => true,
          ask: (_) async => ++asked > 0,
          child: const SizedBox(),
        ),
      );
      ends(() => way(tester));
      await tester.pump(lastWorkPatience);
      await tester.pump(lastWorkPatience);
      expect(show.log, ['last']);
      final before = asked;
      ends(() => way(tester));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(show.log.toSet(), {'last', 'exit'});
      expect(asked, before);
    });
  }

  testWidgets('the last work waits for each question, asked once, and is not '
      'done where the app goes on', (tester) async {
    var asked = 0;
    late Completer<bool> answer;
    await start(
      tester,
      closing: MainClosing.quits,
      lastWork: () async => show.log.add('last'),
      child: CloseGuard(
        holds: () => true,
        ask: (_) {
          asked++;
          return (answer = Completer()).future;
        },
        child: const SizedBox(),
      ),
    );
    for (final goes in [false, true]) {
      asked = 0;
      ends(() => closeAsPerson(inside));
      expect(await asks(tester), 'cancel');
      await quit(tester);
      await tester.pump(const Duration(minutes: 1));
      expect([asked, show.log], [1, isEmpty]);
      answer.complete(goes);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(show.log.toSet(), goes ? {'last', 'exit'} : isEmpty);
    }
  });

  testWidgets('a listener of the app\'s own that refuses keeps it, with the '
      'last work not done', (tester) async {
    final own = AppLifecycleListener(
      onExitRequested: () async {
        show.log.add('asked');
        return AppExitResponse.cancel;
      },
    );
    addTearDown(own.dispose);
    await start(tester, lastWork: () async => show.log.add('last'));
    expect(await quit(tester), isFalse);
    expect(show.log, ['asked']);
  });

  testWidgets('one Quit asks each once, a refusal holds, and the next Quit '
      'ends the app', (tester) async {
    final answers = [AppExitResponse.cancel, AppExitResponse.exit];
    final own = AppLifecycleListener(
      onExitRequested: () async {
        show.log.add('asked');
        return answers.removeAt(0);
      },
    );
    addTearDown(own.dispose);
    await start(tester, lastWork: () async => show.log.add('last'));
    expect(await asks(tester), 'cancel');
    await tester.pump(const Duration(seconds: 1));
    expect(show.log, ['asked']);
    expect(await asks(tester), 'cancel');
    await tester.pump(const Duration(seconds: 1));
    expect(show.log.take(3), ['asked', 'asked', 'last']);
    expect(show.log.skip(3).toSet(), {'exit'});
  });

  // A round of the system's own that began before the app quits by caney goes on beside it.
  group('a Quit of the system\'s and one of caney\'s at once', () {
    late Completer<AppExitResponse> listener;
    late Completer<bool> guard;

    Future<void> both(WidgetTester tester, {required bool listens}) async {
      listener = Completer();
      guard = Completer();
      if (listens) {
        final own = AppLifecycleListener(
          onExitRequested: () {
            show.log.add('listener asked');
            return listener.future;
          },
        );
        addTearDown(own.dispose);
      }
      Future<void> clears() async {
        show.log.add('cleared');
      }

      await start(
        tester,
        closing: MainClosing.quits,
        child: CloseGuard(
          holds: () => true,
          ask: (_) {
            show.log.add('guard asked');
            return guard.future;
          },
          child: const SizedBox(),
        ),
      );
      appEnd.add(clears);
      addTearDown(() => appEnd.remove(clears));
      unawaited(asks(tester).then((it) => show.log.add('told $it')));
      await tester.pump();
      ends(() => closeAsPerson(inside));
      await tester.pump();
    }

    testWidgets('waits for the question that is open', (tester) async {
      await both(tester, listens: true);
      expect(show.log, ['listener asked', 'guard asked']);
      listener.complete(AppExitResponse.exit);
      await tester.pump();
      await tester.pump();
      expect(show.log, ['listener asked', 'guard asked']);
      guard.complete(false);
      await tester.pump();
      await tester.pump();
      expect(show.log.last, 'told cancel');
      expect(show.log, isNot(contains('exit')));
    });

    testWidgets('clears what is to be cleared before the system is told', (
      tester,
    ) async {
      await both(tester, listens: false);
      expect(show.log, ['guard asked']);
      guard.complete(true);
      await tester.pump();
      await tester.pump();
      expect(show.log, containsAllInOrder(['guard asked', 'cleared']));
      expect(
        show.log.indexOf('told exit'),
        greaterThan(show.log.indexOf('cleared')),
      );
    });
  });

  testWidgets('a handler of somebody else\'s that asks as Flutter does ends no '
      'app before its last work', (tester) async {
    await start(tester, lastWork: () async => show.log.add('last'));
    late AppExitResponse told;
    ends(
      () => unawaited(
        // ignore: invalid_use_of_protected_member
        tester.binding.handleRequestAppExit().then((it) => told = it),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(told, AppExitResponse.cancel);
    expect(show.log.toSet(), {'last', 'exit'});
  });

  testWidgets('an engine that takes no call to exit is left all the same', (
    tester,
  ) async {
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    appExitForTesting = () =>
        throw PlatformException(code: 'Request already in progress');
    addTearDown(() => appExitForTesting = null);
    await start(tester, lastWork: () async => show.log.add('last'));
    expect(await quit(tester), isTrue);
    expect(show.log, ['last']);
    expect(calls, contains('SystemNavigator.pop'));
  });

  testWidgets('once the last work has begun no window asks, and none closes', (
    tester,
  ) async {
    await start(tester, lastWork: () => Completer<void>().future);
    final inWindow = <String, BuildContext>{};
    AppWindowHandle open(String name, {required bool holds}) =>
        AppWindows.of(inside).open(
          WindowRequest(
            kind: name,
            title: name,
            builder: (_) => CloseGuard(
              holds: () => holds,
              ask: (_) async {
                show.log.add('ask $name');
                return true;
              },
              child: Builder(
                builder: (context) {
                  inWindow[name] = context;
                  return const SizedBox();
                },
              ),
            ),
          ),
        )!;
    final windows = [open('a', holds: true), open('b', holds: false)];
    await tester.pump();
    await quit(tester);
    expect(show.log, ['ask a']);
    inWindow.values.forEach(closeAsPerson);
    await tester.pump();
    expect(show.log, ['ask a']);
    expect(windows.any((window) => window.isClosed), isFalse);
    await tester.pump(lastWorkPatience);
  });

  testWidgets('signing out ends the questions that are under way', (
    tester,
  ) async {
    final answers = <Completer<bool>>[];
    Widget guard(Widget child) => CloseGuard(
      holds: () => true,
      ask: (_) {
        answers.add(Completer());
        return answers.last.future;
      },
      child: child,
    );
    await start(
      tester,
      lastWork: () async => show.log.add('last'),
      child: guard(guard(const SizedBox())),
    );
    await quit(tester);
    expect(answers, hasLength(1));
    ends(appLife.sessionEnds);
    expect(show.log.first, 'last');
    answers.single.complete(true);
    await tester.pump();
    await tester.pump();
    expect(answers, hasLength(1));
    expect(show.log.where((it) => it == 'last'), hasLength(1));
  });

  testWidgets(
    'a press held as the ending begins does nothing as it is let go',
    (tester) async {
      var pressed = 0, cancelled = 0;
      // In the test's own view: a window of the binding has no size.
      await tester.pumpWidget(
        EndingArea(
          child: GestureDetector(
            onTap: () => pressed++,
            onTapCancel: () => cancelled++,
            child: const ColoredBox(color: Color(0xFF000000)),
          ),
        ),
      );
      final at = find.byType(ColoredBox);
      await tester.tap(at);
      expect(pressed, 1);
      final held = await tester.press(at);
      await tester.pump(const Duration(milliseconds: 200));
      appLife.stage.value = LifeStage.ending;
      await tester.pump();
      await held.up();
      await tester.pump();
      expect([pressed, cancelled], [1, 1]);
    },
  );

  testWidgets('an app with no last work is asked to end as before', (
    tester,
  ) async {
    await start(tester);
    expect(await asks(tester), 'exit');
  });

  testWidgets(
    'one that is closed while the app goes on is not there any more',
    (tester) async {
      final main = await start(
        tester,
        closing: MainClosing.quits,
        onClosed: () => show.log.add('closed'),
      );
      final windows = AppWindows.of(inside);
      closeAsPerson(inside);
      await tester.pump();
      expect(show.log, ['closed']);
      expect([main.shown.value, windows.main], [false, null]);
      main.show();
      expect(await main.raise(), isFalse);
      expect(show.log, ['closed']);
    },
  );

  testWidgets('a closing does what is set as it comes', (tester) async {
    appLife.reachable.value = true;
    final main = await start(tester, closing: MainClosing.quits);
    expect(main.closing, MainClosing.quits);
    main.closing = MainClosing.hides;
    closeAsPerson(inside);
    await tester.pump();
    expect(
      [main.closing, show.log],
      [
        MainClosing.hides,
        ['hide'],
      ],
    );
    main
      ..show()
      ..closing = MainClosing.quits;
    ends(() => closeAsPerson(inside));
    await tester.pump();
    await tester.pump();
    expect(show.log.toSet(), {'hide', 'show', 'exit'});
  });

  testWidgets('a change while a closing is asked about changes nothing of it', (
    tester,
  ) async {
    appLife.reachable.value = true;
    late Completer<bool> answer;
    final main = await start(
      tester,
      closing: MainClosing.quits,
      child: CloseGuard(
        holds: () => true,
        ask: (_) => (answer = Completer()).future,
        child: const SizedBox(),
      ),
    );
    ends(() => closeAsPerson(inside));
    await tester.pump();
    main.closing = MainClosing.hides;
    answer.complete(true);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(show.log.toSet(), {'exit'});
  });

  testWidgets('it is named anew, away too, and not once it is closed', (
    tester,
  ) async {
    appLife.reachable.value = true;
    final main = await start(
      tester,
      onClosed: () {},
      closing: MainClosing.quits,
    );
    expect([main.title, windowTitleOf(inside)], ['Main', 'Main']);
    main.setTitle('Letter - Main');
    expect(
      [main.title, windowTitleOf(inside)],
      ['Letter - Main', 'Letter - Main'],
    );
    main
      ..hide()
      ..setTitle('Notes - Main');
    expect(windowTitleOf(inside), 'Notes - Main');
    main.show();
    closeAsPerson(inside);
    await tester.pump();
    main.setTitle('Late');
    expect(main.title, 'Notes - Main');
  });

  testWidgets('a window that is closed with onClosed is not set to hide', (
    tester,
  ) async {
    final main = await start(
      tester,
      closing: MainClosing.quits,
      onClosed: () => show.log.add('closed'),
    );
    expect(() => main.closing = MainClosing.hides, throwsAssertionError);
    main.closing = MainClosing.quits;
    closeAsPerson(inside);
    await tester.pump();
    expect(
      [main.closing, show.log],
      [
        MainClosing.quits,
        ['closed'],
      ],
    );
  });

  testWidgets('a minimise by the person hides it, while that is set', (
    tester,
  ) async {
    appLife.reachable.value = true;
    final main = await start(tester);
    expect(main.minimizeHides, isFalse);
    personMinimizes();
    expect([show.log, main.shown.value], [isEmpty, true]);
    main.minimizeHides = true;
    personMinimizes();
    expect(
      [show.log, main.shown.value],
      [
        ['hide'],
        false,
      ],
    );
    main
      ..show()
      ..minimizeHides = false;
    personMinimizes();
    expect(show.log, ['hide', 'show']);
    await tester.pumpWidget(const SizedBox());

    expect((await start(tester, minimizeHides: true)).minimizeHides, isTrue);
  });

  testWidgets('a minimise leaves it while a question of its guard is open', (
    tester,
  ) async {
    appLife.reachable.value = true;
    late Completer<bool> answer;
    final main = await start(
      tester,
      closing: MainClosing.quits,
      minimizeHides: true,
      onClosed: () {},
      child: CloseGuard(
        holds: () => true,
        ask: (_) => (answer = Completer()).future,
        child: const SizedBox(),
      ),
    );
    closeAsPerson(inside);
    await tester.pump();
    personMinimizes();
    expect([show.log, main.shown.value], [isEmpty, true]);
    answer.complete(false);
    await tester.pump();
    personMinimizes();
    expect(show.log, ['hide']);
  });

  testWidgets('a minimise leaves it while the app is asked to end', (
    tester,
  ) async {
    appLife.reachable.value = true;
    final answer = Completer<AppExitResponse>();
    final own = AppLifecycleListener(onExitRequested: () => answer.future);
    addTearDown(own.dispose);
    final main = await start(tester, minimizeHides: true);
    unawaited(quitApp());
    await tester.pump();
    personMinimizes();
    expect([show.log, main.shown.value], [isEmpty, true]);
    answer.complete(AppExitResponse.cancel);
    await tester.pump();
    personMinimizes();
    expect(show.log, ['hide']);
  });

  for (final meanwhile in [false, true]) {
    testWidgets('a second closing leaves the window while a question about it '
        'is open, closing set to hide '
        '${meanwhile ? 'meanwhile' : 'from the start'}', (tester) async {
      appLife.reachable.value = true;
      final asked = <Completer<bool>>[];
      final main = await start(
        tester,
        closing: meanwhile ? MainClosing.quits : MainClosing.hides,
        child: CloseGuard(
          holds: () => true,
          ask: (_) => (asked..add(Completer())).last.future,
          child: const SizedBox(),
        ),
      );
      ends(() => meanwhile ? closeAsPerson(inside) : unawaited(quitApp()));
      await tester.pump();
      main.closing = MainClosing.hides;
      closeAsPerson(inside);
      await tester.pump();
      expect([asked.length, show.log, main.shown.value], [1, isEmpty, true]);
      asked.single.complete(false);
      await tester.pump();
      // Once it is answered, a closing hides again.
      closeAsPerson(inside);
      await tester.pump();
      expect(
        [show.log, main.shown.value],
        [
          ['hide'],
          false,
        ],
      );
    });
  }

  group('over a window that is told of', () {
    late bool minimized;
    late List<String> did;

    MainKeeper keeper({
      required bool startShown,
      bool says = true,
      bool minimizeHides = false,
    }) {
      minimized = false;
      did = [];
      final keeper = MainKeeper(
        minimizeHides: minimizeHides,
        view: 1,
        isMinimized: () => minimized,
        minimizeWindow: () {
          did.add('minimize');
          minimized = says;
        },
        startShown: startShown,
      );
      addTearDown(keeper.dispose);
      return keeper;
    }

    testWidgets('what waits for the window to be shown waits on while it is '
        'only minimised', (tester) async {
      final main = keeper(startShown: false)
        ..whenShown(() => did.add('maximise'));
      await tester.pump(reachPatience);
      expect(
        [show.log, did],
        [
          ['hold', 'minimized'],
          isEmpty,
        ],
      );
      main.show();
      expect(did, ['maximise']);
    });

    testWidgets('and is done as the person takes it from there', (
      tester,
    ) async {
      final main = keeper(startShown: false)
        ..whenShown(() => did.add('maximise'));
      minimized = true;
      appLife.reachable.value = false;
      await tester.pump(reachPatience);
      main.changed();
      expect(did, isEmpty);
      minimized = false;
      main
        ..changed()
        ..changed();
      expect(did, ['maximise']);
    });

    testWidgets('one that caney minimised is shown where the system does not '
        'say that it is minimised', (tester) async {
      keeper(startShown: true, says: false)
        ..minimize()
        ..show()
        ..show();
      expect(
        [did, show.log],
        [
          ['minimize'],
          ['minimize', 'show'],
        ],
      );
    });

    testWidgets('the person\'s minimise, out of reach, leaves it minimised, '
        'and it follows the icon from there', (tester) async {
      appLife.reachable.value = false;
      final main = keeper(startShown: true, minimizeHides: true);
      var hidden = 0;
      main.watchHide(() => hidden++);
      minimized = true;
      main
        ..minimizedByPerson()
        ..changed();
      expect(
        [did, show.log, main.shown.value, main.isHidden, hidden],
        [isEmpty, isEmpty, true, true, 1],
      );
      appLife.reachable.value = true;
      expect(
        [show.log, main.shown.value],
        [
          ['hide'],
          false,
        ],
      );
      appLife.reachable.value = false;
      expect(show.log, ['hide', 'minimized']);
      main.show();
      expect(show.log, ['hide', 'minimized', 'show']);
    });

    testWidgets('one the person took back is not hidden as an icon comes, '
        'minimised again or not', (tester) async {
      appLife.reachable.value = false;
      final main = keeper(startShown: true)..hide();
      main.changed();
      minimized = false;
      main.changed();
      minimized = true;
      main.changed();
      appLife.reachable.value = true;
      expect(
        [show.log, main.shown.value],
        [
          ['minimize'],
          true,
        ],
      );
    });

    testWidgets('the app\'s own minimise stays a minimise', (tester) async {
      appLife.reachable.value = true;
      show.heard = false;
      final main = keeper(startShown: true, minimizeHides: true)..minimize();
      main
        ..changed()
        ..changed();
      expect(
        [did, show.log, main.shown.value, main.isHidden],
        [
          ['minimize'],
          ['minimize'],
          true,
          false,
        ],
      );
    });

    testWidgets('where only the window\'s state tells of a minimise, one that '
        'caney did not make is the person\'s', (tester) async {
      appLife.reachable.value = true;
      show.heard = false;
      final main = keeper(startShown: true);
      minimized = true;
      main.changed();
      expect(show.log, isEmpty);
      minimized = false;
      main
        ..changed()
        ..minimizeHides = true;
      minimized = true;
      main.changed();
      expect(
        [show.log, main.shown.value],
        [
          ['hide'],
          false,
        ],
      );
      // As the window manager has it again, and once more.
      main.show();
      minimized = false;
      main.changed();
      minimized = true;
      main.changed();
      expect(show.log, ['hide', 'show', 'hide']);
    });

    testWidgets('one shown while the system still has it minimised is not '
        'minimised again by that', (tester) async {
      appLife.reachable.value = true;
      show.heard = false;
      final main = keeper(startShown: true, minimizeHides: true)..minimize();
      main
        ..changed()
        ..show()
        // Its title, say, before the window manager has brought it back.
        ..changed();
      expect(
        [show.log, main.shown.value],
        [
          ['minimize', 'show'],
          true,
        ],
      );
      minimized = false;
      main.changed();
      minimized = true;
      main.changed();
      expect(show.log, ['minimize', 'show', 'hide']);
    });

    testWidgets('one raised before the news of its minimise comes is not '
        'hidden by it', (tester) async {
      appLife.reachable.value = true;
      final main = keeper(startShown: true, minimizeHides: true);
      minimized = true;
      main.changed();
      await main.raise();
      // The system has it back, and only then says that the person minimised it.
      minimized = false;
      main.minimizedByPerson();
      expect(
        [show.log, main.shown.value],
        [
          ['raise null'],
          true,
        ],
      );
    });

    for (final back in ['raise null', 'show']) {
      testWidgets('nor by a minimise that the system says only after $back', (
        tester,
      ) async {
        appLife.reachable.value = true;
        show.heard = false;
        final main = keeper(startShown: true, minimizeHides: true);
        // The person minimised it, and nothing has said so yet.
        back == 'show' ? main.show() : await main.raise();
        show.log.clear();
        minimized = true;
        main.changed();
        expect([show.log, main.shown.value], [isEmpty, true]);
        minimized = false;
        main.changed();
        minimized = true;
        main.changed();
        expect(show.log, ['hide'], reason: 'the next one is the person\'s');
      });
    }

    testWidgets('one on the screen that was raised and minimised right after '
        'is hidden a moment later', (tester) async {
      appLife.reachable.value = true;
      show.heard = false;
      final main = keeper(startShown: true, minimizeHides: true);
      await main.raise();
      minimized = true;
      main.changed();
      show.log.clear();
      await tester.pump(const Duration(seconds: 1));
      expect(show.log, isEmpty);
      await tester.pump(const Duration(seconds: 2));
      expect(
        [show.log, main.shown.value],
        [
          ['hide'],
          false,
        ],
      );
    });

    testWidgets('and one that is slow to come back is left', (tester) async {
      appLife.reachable.value = true;
      show.heard = false;
      final main = keeper(startShown: true, minimizeHides: true);
      minimized = true;
      await main.raise();
      main.changed();
      show.log.clear();
      await tester.pump(const Duration(seconds: 3));
      expect([show.log, main.shown.value], [isEmpty, true]);
    });

    testWidgets('nor by the mark that a window manager owes it', (
      tester,
    ) async {
      appLife.reachable.value = true;
      show
        ..heard = false
        ..iconic = false;
      final main = keeper(startShown: true, minimizeHides: true);
      minimized = true;
      main.changed();
      await main.raise();
      show
        ..iconic = true
        ..log.clear();
      await tester.pump(const Duration(milliseconds: 300));
      expect([show.log, main.shown.value], [isEmpty, true]);
    });

    testWidgets('a minimise of the app\'s own from before the setting is not '
        'the person\'s', (tester) async {
      appLife.reachable.value = true;
      show.heard = false;
      final main = keeper(startShown: true, says: false)
        ..minimize()
        ..show()
        ..minimizeHides = true;
      minimized = true;
      main.changed();
      expect(
        [show.log, main.shown.value],
        [
          ['minimize', 'show'],
          true,
        ],
      );
    });

    testWidgets('a minimise of the app\'s own that is said after the window is '
        'shown again hides nothing', (tester) async {
      appLife.reachable.value = true;
      show.heard = false;
      final main = keeper(startShown: true, minimizeHides: true, says: false)
        ..minimize()
        ..show();
      minimized = true;
      main.changed();
      expect(
        [show.log, main.shown.value],
        [
          ['minimize', 'show'],
          true,
        ],
      );
      // The next one is the person's.
      minimized = false;
      main.changed();
      minimized = true;
      main.changed();
      expect(show.log, ['minimize', 'show', 'hide']);
    });

    testWidgets('and where the system never says it, a minimise is the '
        'person\'s again a while after', (tester) async {
      appLife.reachable.value = true;
      show.heard = false;
      final main = keeper(startShown: true, minimizeHides: true, says: false)
        ..minimize()
        ..show();
      await tester.pump(const Duration(seconds: 3));
      minimized = true;
      main.changed();
      expect(show.log, ['minimize', 'show', 'hide']);
    });

    for (final comes in [true, false]) {
      testWidgets('minimised by the app as it is hidden while minimised, on a '
          'system that ${comes ? 'brings it back first' : 'leaves it there'}', (
        tester,
      ) async {
        appLife.reachable.value = true;
        show
          ..heard = false
          ..unminimizesToHide = comes;
        final main = keeper(startShown: true, minimizeHides: true)
          ..minimize()
          ..changed()
          ..hide()
          ..minimize()
          // Something else of it, while it is still where it was.
          ..changed();
        show.log.clear();
        minimized = false;
        main.changed();
        if (comes) {
          // Back from there, and minimised as caney asked.
          minimized = true;
          main.changed();
          expect([show.log, main.shown.value], [isEmpty, true]);
          minimized = false;
          main.changed();
        }
        // The person had it back: the next minimise is theirs.
        minimized = true;
        main.changed();
        expect(
          [show.log, main.shown.value],
          [
            ['hide'],
            false,
          ],
        );
      });
    }

    testWidgets('one that only says it is minimised, behind another in a tab, '
        'is left', (tester) async {
      appLife.reachable.value = true;
      show
        ..heard = false
        ..iconic = false;
      final main = keeper(startShown: true, minimizeHides: true);
      minimized = true;
      main.changed();
      expect([show.log, main.shown.value], [isEmpty, true]);
      // The system says at its next change that it is minimised after all.
      show.iconic = true;
      main.changed();
      expect(
        [show.log, main.shown.value],
        [
          ['hide'],
          false,
        ],
      );
    });

    testWidgets(
      'a minimise of the app\'s own that the system said and took back '
      'is owed no more',
      (tester) async {
        appLife.reachable.value = true;
        show
          ..heard = false
          // Its window manager has not marked it by the time it says so.
          ..iconic = false;
        final main = keeper(startShown: true, minimizeHides: true, says: false)
          ..minimize()
          ..show();
        minimized = true;
        main.changed();
        minimized = false;
        main.changed();
        show.iconic = true;
        minimized = true;
        main.changed();
        expect(show.log, ['minimize', 'show', 'hide']);
      },
    );

    testWidgets('one that the window manager marks a moment after the system '
        'says it is minimised is hidden then', (tester) async {
      appLife.reachable.value = true;
      show
        ..heard = false
        ..iconic = false;
      final main = keeper(startShown: true, minimizeHides: true);
      minimized = true;
      main.changed();
      show.iconic = true;
      // With nothing more said of the window.
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        [show.log, main.shown.value],
        [
          ['hide'],
          false,
        ],
      );
    });

    testWidgets('the setting off lets a window that the person minimised be, '
        'as an icon comes', (tester) async {
      appLife.reachable.value = false;
      final main = keeper(startShown: true, minimizeHides: true);
      minimized = true;
      main
        ..minimizedByPerson()
        ..minimizeHides = false;
      appLife.reachable.value = true;
      expect(
        [show.log, main.shown.value, main.isHidden],
        [isEmpty, true, false],
      );
    });

    testWidgets('one already hidden stays hidden as the setting goes off, and '
        'is let be once it is minimised', (tester) async {
      appLife.reachable.value = true;
      final main = keeper(startShown: true, minimizeHides: true);
      minimized = true;
      main
        ..minimizedByPerson()
        ..minimizeHides = false;
      expect(
        [show.log, main.shown.value],
        [
          ['hide'],
          false,
        ],
      );
      appLife.reachable.value = false;
      appLife.reachable.value = true;
      expect(
        [show.log, main.shown.value],
        [
          ['hide', 'minimized'],
          true,
        ],
      );
    });

    testWidgets('the setting off does not undo the app\'s own hide', (
      tester,
    ) async {
      appLife.reachable.value = false;
      final main = keeper(startShown: true, minimizeHides: true);
      minimized = true;
      main
        ..minimizedByPerson()
        ..hide()
        ..minimizeHides = false;
      appLife.reachable.value = true;
      expect(
        [show.log, main.shown.value],
        [
          ['hide'],
          false,
        ],
      );
    });

    testWidgets(
      'nor one that comes when the person\'s minimise has hidden it',
      (tester) async {
        appLife.reachable.value = true;
        final main = keeper(startShown: true, minimizeHides: true);
        minimized = true;
        main
          ..minimizedByPerson()
          ..hide()
          ..minimizeHides = false;
        appLife.reachable.value = false;
        appLife.reachable.value = true;
        expect(
          [show.log, main.shown.value],
          [
            ['hide', 'minimized', 'hide'],
            false,
          ],
        );
      },
    );

    testWidgets('where the system tells of the person\'s minimise, the state '
        'alone hides nothing', (tester) async {
      appLife.reachable.value = true;
      final main = keeper(startShown: true, minimizeHides: true);
      minimized = true;
      main.changed();
      expect([show.log, main.shown.value], [isEmpty, true]);
    });
  });

  testWidgets('the system\'s own way to the app brings back what is away, and '
      'nothing else', (tester) async {
    appLife.reachable.value = true;
    final main = await start(tester);
    show.wanted();
    expect(show.log, isEmpty);
    main.hide();
    show.wanted();
    expect(show.log, ['hide', 'show']);
    expect(main.shown.value, isTrue);
  });

  testWidgets('an app of a phone is not ended, and nothing is done', (
    tester,
  ) async {
    appsEndForTesting = false;
    var asked = 0;
    await start(
      tester,
      child: CloseGuard(
        holds: () => true,
        ask: (_) async => ++asked > 0,
        child: const SizedBox(),
      ),
      lastWork: () async => show.log.add('last'),
    );
    final answer = await quit(tester);
    expect([answer, asked, show.log], [false, 0, isEmpty]);
  });

  testWidgets('last work that fails is told, and the app ends', (tester) async {
    await start(tester, lastWork: () async => throw StateError('no'));
    await quit(tester);
    await tester.pump();
    expect(tester.takeException(), isStateError);
    expect(show.log, ['exit']);
  });
}

final class _Show implements MainShow {
  final log = <String>[];
  bool raises = true, never = false;

  /// Whether this stands for a system whose window's messages tell of the person's minimise; and, where they do not, whether
  /// a window that says it is minimised is so.
  bool heard = true, iconic = true;

  /// Whether this stands for a system that brings a minimised window back before it hides it.
  @override
  bool unminimizesToHide = false;

  @override
  bool isMinimizedByPerson(int view) => !heard && iconic;
  late void Function() wanted;

  @override
  void holdBack(int view) => log.add('hold');

  @override
  void show(int view, {required bool minimized}) =>
      log.add(minimized ? 'minimized' : 'show');

  @override
  void hide(int view) => log.add('hide');

  @override
  bool minimize(int view) {
    log.add('minimize');
    return false;
  }

  @override
  Future<bool> raise(int view, String? token) {
    log.add('raise $token');
    return never ? Completer<bool>().future : SynchronousFuture(raises);
  }

  @override
  void listen(void Function() wanted) => this.wanted = wanted;

  @override
  void dispose() {}
}
