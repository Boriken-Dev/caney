import 'dart:async';

import 'package:caney/notify.dart';
import 'package:caney/src/notify/toast_state.dart';
import 'package:caney/src/notify/win32_toasts.dart' show readHandlerVariable;
import 'package:caney/src/notify/windows_notifier.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Windows' toasts as the notifier sees them, keeping what it was asked.
final class FakeToasts implements ToastSystem {
  String? reason;
  int value = toastSettingUnknown;
  ToastFailure? settingFails;
  ToastFailure? registerFails;
  ToastFailure? showFails;
  final calls = <String>[];
  final shown = <FakeToast>[];

  /// Shows wait for this, when set.
  Completer<void>? hold;

  /// A click comes as a show ends, before it has returned the toast.
  bool clickBeforeReturn = false;

  @override
  String? get unavailable => reason;

  @override
  int setting(String appId) {
    calls.add('setting:$appId');
    if (settingFails case final failure?) throw failure;
    return value;
  }

  @override
  void register(String appId, {required String displayName, String? iconUri}) {
    calls.add(
      'register:$appId:$displayName${iconUri == null ? '' : ':$iconUri'}',
    );
    if (registerFails case final failure?) throw failure;
  }

  @override
  void unregister(String appId) => calls.add('unregister:$appId');

  @override
  Future<ShownToast> show(
    String appId, {
    required String tag,
    required String group,
    required String xml,
    required VoidCallback onActivated,
  }) async {
    calls.add('show:$appId:$group:$tag');
    if (hold case final hold?) await hold.future;
    if (showFails case final failure?) throw failure;
    final toast = FakeToast(this, tag, xml, onActivated);
    shown.add(toast);
    if (clickBeforeReturn) onActivated();
    return toast;
  }

  @override
  void remove(String appId, {required String tag, required String group}) =>
      calls.add('remove:$appId:$group:$tag');

  @override
  void bringToFront() => calls.add('front');
}

final class FakeToast implements ShownToast {
  FakeToast(this.system, this.tag, this.xml, this.onActivated);

  final FakeToasts system;
  final String tag;
  final String xml;
  final VoidCallback onActivated;
  bool released = false;

  @override
  void release() {
    released = true;
    system.calls.add('release:$tag');
  }
}

const appId = 'caney.test.unit';

void main() {
  late FakeToasts toasts;
  late WindowsNotifier n;
  setUp(() {
    toasts = FakeToasts();
    n = WindowsNotifier(toasts, appName: 'App', appId: appId);
  });
  tearDown(() => n.dispose());

  group('the Windows notifier', () {
    test('asks and registers nothing until it is used', () {
      expect(toasts.calls, isEmpty);
      expect(n.lastProblem, isNull);
    });

    test('leave reads the setting, and registers nothing', () {
      expect(n.leave.value, NotifyLeave.given);
      toasts.value = toastEnabled;
      expect(n.leave.value, NotifyLeave.given);
      for (final off in [
        toastOffForApp,
        toastOffForUser,
        toastOffByPolicy,
        toastOffByManifest,
        9,
      ]) {
        toasts.value = off;
        expect(n.leave.value, NotifyLeave.refused, reason: '$off');
      }
      expect(toasts.calls.where((call) => !call.startsWith('setting:')), []);
    });

    test('leave is unavailable when Windows has no way or does not say', () {
      toasts.reason = 'no window';
      expect(n.leave.value, NotifyLeave.unavailable);
      toasts.reason = null;
      toasts.settingFails = const ToastFailure('get_Setting', 0x80004005);
      expect(n.leave.value, NotifyLeave.unavailable);
    });

    test('ask puts no question and answers what leave is', () async {
      expect(await n.ask(), NotifyLeave.given);
      expect(n.lastProblem, isNull);
      toasts.value = toastOffForApp;
      expect(await n.ask(), NotifyLeave.refused);
      expect(toasts.calls.where((call) => !call.startsWith('setting:')), []);
    });

    test('each way notices are off is refused and named', () async {
      final problems = <String>{};
      for (final off in [
        toastOffForApp,
        toastOffForUser,
        toastOffByPolicy,
        toastOffByManifest,
      ]) {
        toasts.value = off;
        expect(await n.ask(), NotifyLeave.refused);
        problems.add(n.lastProblem!);
        expect(await n.show(const AppNotice(id: 'a', title: 't')), isFalse);
        expect(n.lastProblem, problems.last);
      }
      expect(problems, hasLength(4));
      expect(toasts.calls.where((call) => call.startsWith('register')), []);
      expect(toasts.calls.where((call) => call.startsWith('show')), []);
    });

    test('unavailable says why, and shows nothing', () async {
      toasts.reason = 'Flutter runs Dart on another thread.';
      expect(await n.ask(), NotifyLeave.unavailable);
      expect(n.lastProblem, 'Flutter runs Dart on another thread.');
      expect(await n.show(const AppNotice(id: 'a', title: 't')), isFalse);
      expect(n.lastProblem, 'Flutter runs Dart on another thread.');
      expect(toasts.calls, isEmpty);
    });

    test(
      'a setting Windows does not give is unavailable, with the code',
      () async {
        toasts.settingFails = const ToastFailure('get_Setting', 0x80004005);
        expect(await n.show(const AppNotice(id: 'a', title: 't')), isFalse);
        expect(n.lastProblem, contains('0x80004005'));
      },
    );

    test('show registers the id once, then shows the toast', () async {
      expect(
        await n.show(const AppNotice(id: 'a', title: 'Done', body: 'Built')),
        isTrue,
      );
      expect(await n.show(const AppNotice(id: 'b', title: 'Done')), isTrue);
      expect(toasts.calls.where((call) => call.startsWith('register')), [
        'register:$appId:App',
      ]);
      expect(toasts.calls, contains('show:$appId:$toastGroup:a'));
      expect(
        toasts.shown.first.xml,
        toastXml(const AppNotice(id: 'a', title: 'Done', body: 'Built')),
      );
      expect(n.lastProblem, isNull);
    });

    test(
      'a registration or a show that fails is false, with the code',
      () async {
        toasts.registerFails = const ToastFailure('RegCreateKeyExW', 5);
        expect(await n.show(const AppNotice(id: 'a', title: 't')), isFalse);
        expect(n.lastProblem, contains('0x00000005'));
        toasts.registerFails = null;
        toasts.showFails = const ToastFailure('Show', 0x803E0111);
        expect(await n.show(const AppNotice(id: 'a', title: 't')), isFalse);
        expect(n.lastProblem, contains('0x803e0111'));
        toasts.showFails = null;
        expect(await n.show(const AppNotice(id: 'a', title: 't')), isTrue);
        expect(n.lastProblem, isNull);
      },
    );

    test(
      'the same id replaces the toast, and the earlier one is let go',
      () async {
        await n.show(const AppNotice(id: 'a', title: 'one'));
        await n.show(const AppNotice(id: 'a', title: 'two'));
        expect(toasts.shown, hasLength(2));
        expect(toasts.shown.first.released, isTrue);
        expect(toasts.shown.last.released, isFalse);
        final opened = <String>[];
        final sub = n.opened.listen(opened.add);
        toasts.shown.first.onActivated();
        await pumpEventQueue();
        expect(opened, isEmpty);
        expect(toasts.calls, isNot(contains('front')));
        await sub.cancel();
      },
    );

    test('a show waits for the one under way, and one outdated before its turn is skipped', () async {
      toasts.hold = Completer<void>();
      final first = n.show(const AppNotice(id: 'a', title: 'one'));
      final second = n.show(const AppNotice(id: 'a', title: 'two'));
      toasts.hold!.complete();
      expect(await first, isFalse);
      expect(await second, isTrue);
      expect(toasts.shown.single.xml, contains('two'));
    });

    test('shows run in the order asked', () async {
      toasts.hold = Completer<void>();
      final first = n.show(const AppNotice(id: 'a', title: 'one'));
      await pumpEventQueue();
      final second = n.show(const AppNotice(id: 'a', title: 'two'));
      await pumpEventQueue();
      expect(
        toasts.calls.where((call) => call.startsWith('show')),
        hasLength(1),
      );
      toasts.hold!.complete();
      expect(await first, isFalse);
      expect(await second, isTrue);
      expect(toasts.shown.map((toast) => toast.xml), [
        contains('one'),
        contains('two'),
      ]);
      expect(toasts.shown.first.released, isTrue);
    });

    test('a click takes the toast away, brings the window to the front, then gives the id once', () async {
      await n.show(const AppNotice(id: 'a', title: 't'));
      final opened = <String>[];
      n.opened.listen((id) {
        expect(toasts.calls.last, 'front');
        opened.add(id);
      });
      toasts.shown.single.onActivated();
      toasts.shown.single.onActivated();
      await pumpEventQueue();
      expect(opened, ['a']);
      expect(toasts.shown.single.released, isTrue);
      n.withdraw('a');
      expect(toasts.calls.where((call) => call.startsWith('remove')), [
        'remove:$appId:$toastGroup:a',
      ]);
    });

    test(
      'a click that comes as the show ends is given once the notice is shown',
      () async {
        toasts.clickBeforeReturn = true;
        final opened = <String>[];
        n.opened.listen(opened.add);
        expect(await n.show(const AppNotice(id: 'a', title: 't')), isTrue);
        await pumpEventQueue();
        expect(opened, ['a']);
        expect(toasts.calls, contains('front'));
        expect(toasts.shown.single.released, isTrue);
        expect(toasts.calls, contains('remove:$appId:$toastGroup:a'));
      },
    );

    test('a click that comes as the show ends, for a notice withdrawn meanwhile, gives nothing', () async {
      toasts.clickBeforeReturn = true;
      toasts.hold = Completer<void>();
      final opened = <String>[];
      n.opened.listen(opened.add);
      final shown = n.show(const AppNotice(id: 'a', title: 't'));
      await pumpEventQueue();
      n.withdraw('a');
      toasts.hold!.complete();
      expect(await shown, isFalse);
      await pumpEventQueue();
      expect(opened, isEmpty);
    });

    test(
      'a click that comes as the notifier is disposed touches no window',
      () async {
        toasts.clickBeforeReturn = true;
        toasts.hold = Completer<void>();
        final shown = n.show(const AppNotice(id: 'a', title: 't'));
        await pumpEventQueue();
        n.dispose();
        toasts.hold!.complete();
        expect(await shown, isFalse);
        toasts.shown.single.onActivated();
        expect(toasts.calls, isNot(contains('front')));
      },
    );

    test('withdraw takes the toast away from the history; an id not shown is nothing', () async {
      await n.show(const AppNotice(id: 'a', title: 't'));
      n.withdraw('a');
      expect(toasts.calls, contains('remove:$appId:$toastGroup:a'));
      expect(toasts.shown.single.released, isTrue);
      final before = toasts.calls.length;
      n.withdraw('a');
      n.withdraw('never');
      expect(toasts.calls, hasLength(before));
    });

    test(
      'a toast withdrawn while its show is under way is taken away',
      () async {
        toasts.hold = Completer<void>();
        final shown = n.show(const AppNotice(id: 'a', title: 't'));
        await pumpEventQueue();
        n.withdraw('a');
        toasts.hold!.complete();
        expect(await shown, isFalse);
        expect(toasts.calls, contains('remove:$appId:$toastGroup:a'));
        expect(toasts.shown.single.released, isTrue);
      },
    );

    test('dispose withdraws what it shows and shows nothing after', () async {
      await n.show(const AppNotice(id: 'a', title: 't'));
      await n.show(const AppNotice(id: 'b', title: 't'));
      var done = false;
      n.opened.listen(null, onDone: () => done = true);
      n.dispose();
      await pumpEventQueue();
      expect(done, isTrue);
      expect(
        toasts.calls,
        containsAll([
          'remove:$appId:$toastGroup:a',
          'remove:$appId:$toastGroup:b',
        ]),
      );
      expect(toasts.shown.every((toast) => toast.released), isTrue);
      expect(await n.show(const AppNotice(id: 'c', title: 't')), isFalse);
      n.dispose();
    });

    test('a show under way when it is disposed leaves nothing', () async {
      toasts.hold = Completer<void>();
      final shown = n.show(const AppNotice(id: 'a', title: 't'));
      await pumpEventQueue();
      n.dispose();
      toasts.hold!.complete();
      expect(await shown, isFalse);
      expect(toasts.calls, contains('remove:$appId:$toastGroup:a'));
      expect(toasts.shown.single.released, isTrue);
    });

    test(
      'leave tells its listeners when an ask or a show finds it changed',
      () async {
        final told = <NotifyLeave>[];
        void listener() => told.add(n.leave.value);
        n.leave.addListener(listener);
        await n.ask();
        toasts.value = toastOffForUser;
        await n.ask();
        await n.show(const AppNotice(id: 'a', title: 't'));
        toasts.value = toastEnabled;
        await n.show(const AppNotice(id: 'a', title: 't'));
        expect(told, [NotifyLeave.refused, NotifyLeave.given]);
        n.leave.removeListener(listener);
      },
    );

    test('a live notifier registers the id again after forget', () async {
      expect(await n.show(const AppNotice(id: 'a', title: 't')), isTrue);
      WindowsNotifier.forgetWith(toasts, appName: 'App', appId: appId);
      expect(await n.show(const AppNotice(id: 'a', title: 't')), isTrue);
      expect(await n.show(const AppNotice(id: 'b', title: 't')), isTrue);
      expect(
        toasts.calls.where(
          (call) => call.startsWith('register') || call.startsWith('unreg'),
        ),
        ['register:$appId:App', 'unregister:$appId', 'register:$appId:App'],
      );
    });

    test('forget unregisters the id', () {
      WindowsNotifier.forgetWith(toasts, appName: 'App', appId: appId);
      WindowsNotifier.forgetWith(toasts, appName: 'My App');
      expect(toasts.calls, ['unregister:$appId', 'unregister:caney.MyApp']);
    });
  });

  group('whether toasts can be shown', () {
    test(
      'no window yet is asked again; once there is one, the answer stays',
      () {
        var window = 0;
        var prepared = 0;
        final readiness = ToastReadiness(() => window, (window) {
          prepared++;
          return (reason: null, lasts: true);
        });
        expect(readiness.reason, ToastReadiness.noWindow);
        expect(readiness.reason, ToastReadiness.noWindow);
        window = 7;
        expect(readiness.reason, isNull);
        window = 0;
        expect(readiness.reason, isNull);
        expect(prepared, 1);
      },
    );

    test(
      'a reason that cannot change is kept, and nothing is prepared again',
      () {
        var window = 0;
        var prepared = 0;
        final readiness = ToastReadiness(() => window, (window) {
          prepared++;
          return (reason: 'another thread', lasts: true);
        });
        expect(readiness.reason, ToastReadiness.noWindow);
        window = 7;
        expect(readiness.reason, 'another thread');
        expect(readiness.reason, 'another thread');
        expect(prepared, 1);
      },
    );

    test('a reason that may pass is asked again', () {
      var prepared = 0;
      final readiness = ToastReadiness(
        () => 7,
        (window) => ++prepared == 1
            ? (reason: 'the proxy could not be made', lasts: false)
            : (reason: null, lasts: true),
      );
      expect(readiness.reason, 'the proxy could not be made');
      expect(readiness.reason, isNull);
      expect(readiness.reason, isNull);
      expect(prepared, 2);
    });
  });

  group('the clicks of toasts', () {
    test('a click that comes before its show ends is given when it ends', () {
      final clicks = ToastClicks();
      var clicked = 0;
      clicks.begin();
      clicks.clicked(1);
      clicks.shown(1, () => clicked++);
      clicks.end();
      expect(clicked, 1);
      clicks.clicked(1);
      expect(clicked, 2);
    });

    test('a click on a toast let go, with no show under way, is dropped', () {
      final clicks = ToastClicks();
      var first = 0, second = 0;
      clicks.begin();
      clicks.shown(1, () => first++);
      clicks.end();
      clicks.forget(1);
      clicks.clicked(1);
      // The address of the toast let go names a new toast.
      clicks.begin();
      clicks.shown(1, () => second++);
      clicks.end();
      expect((first, second), (0, 0));
    });

    test(
      'what is left of early clicks is dropped when no show is under way',
      () {
        final clicks = ToastClicks();
        var shown = 0;
        clicks.begin();
        clicks.clicked(2);
        clicks.shown(1, () {});
        clicks.end();
        clicks.begin();
        clicks.shown(2, () => shown++);
        clicks.end();
        expect(shown, 0);
      },
    );
  });

  group('the handover of the click delegate', () {
    test('is read only when it names this very process', () {
      const stamp = '1a2c 1dc5f0e9a3b4c00';
      expect(readHandlerVariable('$stamp 7ff0 8ff0', stamp), (
        delegate: 0x7ff0,
        proxy: 0x8ff0,
      ));
      expect(readHandlerVariable('$stamp 7ff0 0', stamp), (
        delegate: 0x7ff0,
        proxy: 0,
      ));
      // Another process: its id, or the same id with another creation time.
      expect(
        readHandlerVariable('1a2d 1dc5f0e9a3b4c00 7ff0 8ff0', stamp),
        isNull,
      );
      expect(
        readHandlerVariable('1a2c 1dc5f0e9a3b4c01 7ff0 8ff0', stamp),
        isNull,
      );
      // Without a stamp, or not a handover at all.
      expect(readHandlerVariable('7ff0 8ff0', stamp), isNull);
      expect(readHandlerVariable(null, stamp), isNull);
      expect(readHandlerVariable('$stamp 0 8ff0', stamp), isNull);
      expect(readHandlerVariable('$stamp x 8ff0', stamp), isNull);
    });
  });

  group('the app icon', () {
    test('is written beside the name at the first show', () async {
      final shown = WindowsNotifier(
        toasts,
        appName: 'App',
        appId: appId,
        appIcon: r'C:\Program Files\App\icon.png',
      );
      addTearDown(shown.dispose);
      expect(toasts.calls, isEmpty);
      expect(await shown.show(const AppNotice(id: 'a', title: 't')), isTrue);
      expect(toasts.calls.where((call) => call.startsWith('register')), [
        r'register:caney.test.unit:App:C:\Program Files\App\icon.png',
      ]);
    });

    test('takes a path with forward slashes as Windows writes it', () async {
      final shown = WindowsNotifier(
        toasts,
        appName: 'App',
        appId: appId,
        appIcon: 'C:/App/icon.png',
      );
      addTearDown(shown.dispose);
      await shown.show(const AppNotice(id: 'a', title: 't'));
      expect(toasts.calls.where((call) => call.startsWith('register')), [
        r'register:caney.test.unit:App:C:\App\icon.png',
      ]);
    });

    test('must be an absolute path', () {
      for (final bad in [
        '',
        'icon.png',
        r'App\icon.png',
        r'\icon.png',
        'C:icon.png',
        'C:\\a\x00.png',
      ]) {
        expect(
          () => WindowsNotifier(toasts, appName: 'App', appIcon: bad),
          throwsArgumentError,
          reason: bad,
        );
      }
      for (final good in [r'C:\a.png', r'\\server\share\a.ico']) {
        WindowsNotifier(toasts, appName: 'App', appIcon: good).dispose();
      }
    });

    test('there already stays, unless it is a file that is gone', () {
      bool stays(String there, {bool file = false}) =>
          keepsIcon(there, exists: (_) => file);
      expect(stays(r'C:\Program Files\App\icon.png', file: true), isTrue);
      expect(stays(r'C:\Program Files\App\icon.png'), isFalse);
      expect(stays('C:/App/icon.png'), isFalse);
      // What this cannot look for is the installer's to know.
      expect(stays(r'%ProgramFiles%\App\icon.png'), isTrue);
      expect(stays(r'\\server\share\icon.png'), isTrue);
      expect(stays('ms-appx:///icon.png'), isTrue);
      expect(stays(''), isFalse);
    });

    test('is the platform\'s choice where it is not Windows', () {
      final notifier = AppNotifier(appName: 'App', appIcon: 'icon.png');
      notifier.dispose();
    }, testOn: '!windows');
  });

  group('the app id', () {
    test('without appId is caney. and the letters, digits, dots and dashes of the name', () {
      expect(windowsAppId('My App', null), 'caney.MyApp');
      expect(windowsAppId('Ünïcode / app_2.0-b', null), 'caney.ncodeapp_2.0-b');
      expect(windowsAppId('   ', null), 'caney.app');
      expect(windowsAppId('x' * 300, null), hasLength(128));
    });

    test('given, is taken as it is when Windows can name a key by it', () {
      expect(windowsAppId('App', 'Example.Notes'), 'Example.Notes');
      for (final bad in ['', 'a b', r'a\b', 'a/b', 'x' * 129]) {
        expect(
          () => windowsAppId('App', bad),
          throwsArgumentError,
          reason: bad,
        );
        expect(
          () => WindowsNotifier(toasts, appName: 'App', appId: bad),
          throwsArgumentError,
        );
      }
    });
  });

  group('the toast', () {
    test(
      'holds the title and body as text, and silent as an audio element',
      () {
        expect(
          toastXml(const AppNotice(id: 'a', title: 'Done', body: 'Built')),
          '<toast><visual><binding template="ToastGeneric"><text>Done</text><text>Built</text></binding></visual></toast>',
        );
        expect(
          toastXml(const AppNotice(id: 'a', title: 'Done', silent: true)),
          '<toast><visual><binding template="ToastGeneric"><text>Done</text></binding></visual><audio silent="true"/></toast>',
        );
      },
    );

    test('escapes whatever the text holds', () {
      final xml = toastXml(
        const AppNotice(
          id: 'a',
          title: '<b>&amp;"\'</b>',
          body: 'a\u0000b\u0007c\td\ne\u{1F600}f\uD800g\uDC00h\uFFFEi\uFFFF]]>',
        ),
      );
      expect(
        xml,
        contains('<text>&lt;b&gt;&amp;amp;&quot;&apos;&lt;/b&gt;</text>'),
      );
      expect(
        xml,
        contains(
          '<text>a\uFFFDb\uFFFDc\td\ne\u{1F600}f\uFFFDg\uFFFDh\uFFFDi\uFFFD]]&gt;</text>',
        ),
      );
    });

    test('a tag is the id up to 64 units, else a stable hash of it', () {
      expect(toastTag('job-1'), 'job-1');
      expect(toastTag('x' * 64), 'x' * 64);
      final long = toastTag('x' * 65);
      expect(long.length, lessThanOrEqualTo(64));
      expect(long, toastTag('x' * 65));
      expect(long, isNot(toastTag('${'x' * 64}y')));
      expect(long, isNot('x' * 64));
    });
  });
}
