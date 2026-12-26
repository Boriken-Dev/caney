// AppTray over the stand-in for the system's tray.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:caney/src/tray/tray.dart' show traySystemForTesting;
import 'package:caney/src/tray/tray_system.dart';
import 'package:caney/src/windows/app_life.dart';
import 'package:caney/src/windows/seam.dart' show managedWindowsRoot;
import 'package:caney/testing.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void _paint(Canvas canvas, Size size, Brightness bar) => canvas.drawRect(
  Offset.zero & size,
  Paint()
    ..color = bar == Brightness.dark
        ? const Color(0xFFFF8000)
        : const Color(0xFF0000FF),
);

const _look = TrayLook(tooltip: 'App', paint: _paint);

/// A tray whose icon takes its time to go.
final class _Slow implements TraySystem {
  final stopped = Completer<void>();

  @override
  Future<TrayState> start(TrayHost host, TrayLook look) async =>
      TrayState.shown;
  @override
  void update(TrayLook look) {}
  @override
  Future<void> stop() => stopped.future;
  @override
  void stopAtOnce() {}
}

void main() {
  tearDown(() {
    traySystemForTesting = null;
    AppTray.forgetForTesting();
    appLife.stage.value = LifeStage.on;
  });

  for (final turn in ['one test', 'the next']) {
    testWidgets('a stand-in takes the icon with it: $turn', (tester) async {
      expect(appLife.reachable.value, isNull);
      final system = TestTray();
      addTearDown(system.dispose);
      await AppTray.show(look: _look, menu: () => []);
      expect(appLife.reachable.value, isTrue);
    });
  }

  testWidgets('one that is taken away says nothing of the next', (
    tester,
  ) async {
    final slow = _Slow();
    traySystemForTesting = slow;
    final tray = await AppTray.show(look: _look, menu: () => []);
    final removed = tray.remove();
    unawaited(tray.remove());
    await tester.pump();
    await expectLater(
      AppTray.show(look: _look, menu: () => []),
      throwsStateError,
      reason: 'it is still there',
    );
    slow.stopped.complete();
    await removed;
    expect(appLife.reachable.value, isFalse);
    final next = await AppTray.show(look: _look, menu: () => []);
    expect(appLife.reachable.value, isTrue);
    await tray.remove();
    tray.changed(TrayState.noTray);
    expect(appLife.reachable.value, isTrue);
    expect(next.state.value, TrayState.shown);
  });

  testWidgets('one that a test left behind says nothing of the next', (
    tester,
  ) async {
    final slow = _Slow();
    traySystemForTesting = slow;
    final left = await AppTray.show(look: _look, menu: () => []);
    final removed = left.remove();
    traySystemForTesting = null;
    AppTray.forgetForTesting();
    final system = TestTray();
    addTearDown(system.dispose);
    await AppTray.show(look: _look, menu: () => []);
    slow.stopped.complete();
    await removed;
    expect(appLife.reachable.value, isTrue);
    system.dispose();
    expect(appLife.reachable.value, isNull);
    final next = TestTray();
    addTearDown(next.dispose);
    await AppTray.show(look: _look, menu: () => []);
    expect(next.there, isTrue);
  });

  testWidgets('an end that fails gives a hidden window back', (tester) async {
    final system = TestTray();
    addTearDown(system.dispose);
    appExitForTesting = () async => throw StateError('no');
    addTearDown(() => appExitForTesting = null);
    final tray = await AppTray.show(look: _look, menu: () => []);
    Object? failed;
    unawaited(appLife.quit().then((_) {}, onError: (Object e) => failed = e));
    await tester.pump(const Duration(seconds: 1));
    expect(failed, isStateError);
    expect(system.there, isFalse);
    expect(tray.state.value, TrayState.noTray);
    expect(appLife.reachable.value, isFalse);
  });

  testWidgets(
    'a line that does nothing is off, and one with no label that does '
    'something is an error',
    (tester) async {
      final system = TestTray();
      addTearDown(system.dispose);
      await AppTray.show(
        look: _look,
        menu: () => [
          const TrayItem('3 waiting'),
          const TrayItem('', children: []),
        ],
      );
      expect(system.openMenu().lines, ['(3 waiting)', '']);
      expect(() => TrayItem('', onPressed: () {}), throwsAssertionError);
    },
  );

  testWidgets('without a stand-in a test has no tray', (tester) async {
    final tray = await AppTray.show(look: _look, menu: () => []);
    expect(tray.state.value, TrayState.notHere);
    expect(appLife.reachable.value, isFalse);
  });

  testWidgets('and the next test that shows one is told no error', (
    tester,
  ) async {
    final tray = await AppTray.show(look: _look, menu: () => []);
    expect(tray.state.value, TrayState.notHere);
    final system = TestTray();
    addTearDown(system.dispose);
    final shown = await AppTray.show(look: _look, menu: () => []);
    expect(shown.state.value, TrayState.shown);
    // What was no icon takes none away.
    await tray.remove();
    expect(appLife.reachable.value, isTrue);
    await shown.remove();
  });

  testWidgets('a click opens, and the menu is of the time it opens', (
    tester,
  ) async {
    final system = TestTray();
    addTearDown(system.dispose);
    var opened = 0, waiting = 1;
    final chosen = <String>[];
    final tray = await AppTray.show(
      look: _look,
      menu: () => [
        TrayItem('Open ($waiting waiting)', onPressed: () => opened++),
        TrayItem('Sound', checked: true, onPressed: () => chosen.add('sound')),
        const TrayItem.divider(),
        TrayItem(
          'More',
          children: [
            TrayItem('About', onPressed: () => chosen.add('about')),
            const TrayItem('Update', enabled: false),
          ],
        ),
      ],
      onOpen: () => opened++,
    );
    expect(tray.state.value, TrayState.shown);
    expect(appLife.reachable.value, isTrue);
    system.click();
    expect(opened, 1);
    waiting = 2;
    final menu = system.openMenu();
    expect(menu.lines, [
      'Open (2 waiting)',
      '[x] Sound',
      '-',
      'More',
      'More > About',
      '(More > Update)',
    ]);
    menu.choose('More > About');
    expect(chosen, ['about']);
    expect(() => menu.choose('More > Update'), throwsStateError);
    await tray.remove();
    expect(system.there, isFalse);
    expect(appLife.reachable.value, isFalse);
  });

  testWidgets('one icon at a time', (tester) async {
    final system = TestTray();
    addTearDown(system.dispose);
    final tray = await AppTray.show(look: _look, menu: () => []);
    await expectLater(
      AppTray.show(look: _look, menu: () => []),
      throwsStateError,
    );
    await tray.remove();
    await (await AppTray.show(look: _look, menu: () => [])).remove();
  });

  testWidgets('a menu that is open does what it says, whatever came since', (
    tester,
  ) async {
    final system = TestTray();
    addTearDown(system.dispose);
    final said = <String>[];
    var turn = 0;
    final tray = await AppTray.show(
      look: _look,
      menu: () {
        final now = ++turn;
        return [
          if (now > 1) TrayItem('New', onPressed: () => said.add('new $now')),
          TrayItem('Line $now', onPressed: () => said.add('line $now')),
        ];
      },
    );
    final open = system.openMenu();
    tray.update(const TrayLook(tooltip: 'Other', paint: _paint));
    final later = system.openMenu();
    for (var i = 0; i < 20; i++) {
      system.openMenu();
    }
    open.choose('Line 1');
    later.choose('Line 2');
    expect(said, ['line 1', 'line 2']);
    await tray.remove();
  });

  testWidgets('the same lines are the same menu, with what they do now', (
    tester,
  ) async {
    final system = TestTray();
    addTearDown(system.dispose);
    final said = <int>[];
    var turn = 0;
    final tray = await AppTray.show(
      look: _look,
      menu: () {
        final now = ++turn;
        return [TrayItem('Go', onPressed: () => said.add(now))];
      },
    );
    final open = system.openMenu();
    system.openMenu();
    open.choose('Go');
    expect(said, [2]);
    await tray.remove();
  });

  testWidgets('a tray that starts again is not told, one that went is', (
    tester,
  ) async {
    final system = TestTray();
    addTearDown(system.dispose);
    final tray = await AppTray.show(look: _look, menu: () => []);
    final told = <TrayState>[];
    tray.state.addListener(() => told.add(tray.state.value));
    system.state = TrayState.noTray;
    await tester.pump(const Duration(milliseconds: 1500));
    system.state = TrayState.shown;
    await tester.pump(const Duration(seconds: 5));
    expect(told, isEmpty);
    system.state = TrayState.noTray;
    await tester.pump(AppTray.patience);
    expect(told, [TrayState.noTray]);
    expect(appLife.reachable.value, isFalse);
    system.state = TrayState.shown;
    expect(told, [TrayState.noTray, TrayState.shown]);
    await tray.remove();
  });

  group('as the app ends', () {
    late List<String> log;
    late Completer<void> work;
    late TestTray system;

    // The test binding does not let an app end, and throws.
    void ends(void Function() by) => runZonedGuarded(
      by,
      (error, _) => log.add(
        '$error'.contains('exit') ? 'exit, ${system.there}' : '$error',
      ),
    );

    Future<void> start(WidgetTester tester, {bool lasts = true}) async {
      log = [];
      work = Completer();
      system = TestTray();
      addTearDown(system.dispose);
      await tester.pumpWidget(
        managedWindowsRoot(
          size: const Size(400, 300),
          title: 'Main',
          closing: MainClosing.hides,
          lastWork: lasts
              ? () {
                  log.add('last');
                  return work.future;
                }
              : null,
          builder: (_, _) => const SizedBox(),
        ),
        wrapWithView: false,
      );
      final tray = await AppTray.show(
        look: _look,
        menu: () => [
          TrayItem('Open', onPressed: () => log.add('open')),
          TrayItem(
            'More',
            children: [TrayItem('Go', onPressed: () => log.add('go'))],
          ),
          const TrayItem('Quit', onPressed: quitApp),
        ],
        onOpen: () => log.add('clicked'),
      );
      addTearDown(tray.remove);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
    }

    testWidgets('its icon is there until the last work is done, and only a '
        'Quit line and a click on it act', (tester) async {
      await start(tester);
      final open = system.openMenu();
      ends(() => open.choose('Quit'));
      await tester.pump(const Duration(seconds: 1));
      expect(log, ['last']);
      open
        ..choose('Open')
        ..choose('More > Go');
      system.click();
      expect(log, ['last', 'clicked']);
      expect(system.openMenu().lines, [
        '(Open)',
        'More',
        '(More > Go)',
        'Quit',
      ]);
      expect(system.there, isTrue);
      work.complete();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(log, ['last', 'clicked', 'exit, false']);
    });

    testWidgets('its Quit line ends an app whose last work never does', (
      tester,
    ) async {
      await start(tester);
      ends(() => system.openMenu().choose('Quit'));
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(seconds: 6));
      expect(log, ['last']);
      ends(() => system.openMenu().choose('Quit'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(log.toSet(), {'last', 'exit, false'});
    });

    testWidgets('signing out is held up until the last work is done', (
      tester,
    ) async {
      await start(tester);
      var over = false;
      ends(() => unawaited(system.endSession().then((_) => over = true)));
      await tester.pump(const Duration(seconds: 1));
      expect(
        [log, over],
        [
          ['last'],
          false,
        ],
      );
      work.complete();
      await tester.pump();
      await tester.pump();
      expect(over, isTrue);
    });

    testWidgets('signing out ends no app that has no last work', (
      tester,
    ) async {
      await start(tester, lasts: false);
      await system.endSession();
      await tester.pump();
      expect([log, system.there], [isEmpty, true]);
    });
  });

  testWidgets('an error of the app does not end the icon', (tester) async {
    final system = TestTray();
    addTearDown(system.dispose);
    final tray = await AppTray.show(
      look: _look,
      menu: () => [TrayItem('Bad', onPressed: () => throw 'pressed')],
      onOpen: () => throw 'opened',
    );
    system.click();
    expect(tester.takeException(), 'opened');
    system.openMenu().choose('Bad');
    expect(tester.takeException(), 'pressed');
    await tray.remove();
  });

  testWidgets('the picture is painted at each size, colours as they are', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final [small, large] = await paintTray(_look, [16, 24], Brightness.dark);
      expect((small.size, small.pixels.length), (16, 16 * 16 * 4));
      expect((large.size, large.pixels.length), (24, 24 * 24 * 4));
      expect(small.pixels.sublist(0, 4), [255, 128, 0, 255]);
      final half = await paintTray(
        TrayLook(
          tooltip: '',
          paint: (canvas, size, _) => canvas.drawRect(
            Offset.zero & size,
            Paint()..color = const Color(0x80FF0000),
          ),
        ),
        [16],
        Brightness.dark,
      );
      // Not multiplied by the opacity.
      expect(half.single.pixels[0], greaterThan(250));
      expect(half.single.pixels[3], 128);
    });
  });

  testWidgets('an older picture never comes after a newer one', (tester) async {
    await tester.runAsync(() async {
      final shown = <String>[];
      final painter = TrayPainter((look, _) => shown.add(look.tooltip));
      await Future.wait([
        for (var i = 0; i < 10; i++)
          painter.paint(TrayLook(tooltip: '$i', paint: _paint), [
            if (i.isEven) 256 else 16,
          ], Brightness.dark),
      ]);
      expect(shown.last, '9');
      expect(shown, [...shown]..sort());
    });
  });
}
