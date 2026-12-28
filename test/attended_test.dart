import 'dart:io';

import 'package:caney/notify.dart';
import 'package:caney/src/notify/browser_notifier.dart';
import 'package:caney/src/windows/attention_io.dart';
import 'package:caney/src/windows/session_lock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'notify_support.dart';

void main() {
  testWidgets('foreground ownership can change while Flutter stays resumed', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    bool? own = true;
    final attention = LifecycleAttention(null, foreground: () => own);
    addTearDown(attention.dispose);
    final told = <bool>[];
    void listen() => told.add(attention.value);
    attention.addListener(listen);
    addTearDown(() => attention.removeListener(listen));
    expect(attention.value, isTrue);
    final browser = FakeBrowser()..permission = 'granted';
    final notifier = BrowserNotifier(browser, appName: 'App', appId: 'app');
    final notices = NotifyWhenAway(notifier: notifier, attended: attention);
    addTearDown(notifier.dispose);
    addTearDown(notices.dispose);
    const notice = AppNotice(id: 'a', title: 'Ready', silent: true);

    own = false;
    expect(attention.value, isFalse);
    expect(await notices.show(notice), isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(told, [false]);
    own = null;
    await tester.pump(const Duration(seconds: 2));
    expect(attention.value, isFalse);
    expect(told, [false]);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    own = true;
    await tester.pump(const Duration(seconds: 2));
    // A native dialog in this process can have the keyboard while Flutter is inactive.
    expect(attention.value, isTrue);
    expect(told, [false, true]);
    expect(browser.shown.single.closed, isTrue);
    own = null;
    await tester.pump(const Duration(seconds: 2));
    expect(attention.value, isTrue);
    expect(told, [false, true]);
  });

  testWidgets(
    'an app whose windows are all minimized is not attended, though the system still names one of them the window in front',
    (tester) async {
      final attention = LifecycleAttention(null, foreground: () => true);
      addTearDown(attention.dispose);
      expect(attention.value, isTrue);
      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(attention.value, isFalse);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(attention.value, isTrue);
    },
  );

  testWidgets(
    'attended follows the app going to the back and coming to the front, and tells each change once',
    (tester) async {
      // Not the machine's own session, which may be locked as the test runs.
      final attended = LifecycleAttention(_Lock());
      addTearDown(attended.dispose);
      expect(attended.value, isTrue);
      final told = <bool>[];
      void listen() => told.add(attended.value);
      attended.addListener(listen);
      addTearDown(() => attended.removeListener(listen));

      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(attended.value, isFalse);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(attended.value, isTrue);
      expect(told, [false, true]);
    },
  );

  group('a locked session', () {
    late _Lock lock;
    late LifecycleAttention attention;

    setUp(() {
      lock = _Lock();
      attention = LifecycleAttention(lock);
      addTearDown(attention.dispose);
    });

    testWidgets('is not attended, when it is asked, with no timer running', (
      tester,
    ) async {
      lock.reads = 0;
      expect(attention.value, isTrue);
      lock.state = true;
      expect(attention.value, isFalse);
      lock.state = false;
      expect(attention.value, isTrue);
      await tester.pump(const Duration(minutes: 1));
      expect(lock.reads, 3, reason: 'nobody listens: nothing is watched');
    });

    testWidgets('tells the lock and the unlock once each, within the period', (
      tester,
    ) async {
      final told = <bool>[];
      void listen() => told.add(attention.value);
      attention.addListener(listen);
      await tester.pump(const Duration(seconds: 7));
      expect(told, isEmpty);
      lock.state = true;
      await tester.pump(const Duration(seconds: 3));
      expect(told, [false]);
      await tester.pump(const Duration(seconds: 10));
      expect(told, [false]);
      lock.state = false;
      await tester.pump(const Duration(seconds: 3));
      expect(told, [false, true]);
      attention.removeListener(listen);
      final reads = lock.reads;
      await tester.pump(const Duration(seconds: 30));
      expect(lock.reads, reads, reason: 'the last listener went');
    });

    testWidgets('asks the lock only while a window claims the focus', (
      tester,
    ) async {
      void ignore() {}
      attention.addListener(ignore);
      addTearDown(() => attention.removeListener(ignore));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      lock.reads = 0;
      await tester.pump(const Duration(seconds: 30));
      expect(attention.value, isFalse);
      expect(lock.reads, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      lock.state = true;
      await tester.pump(const Duration(seconds: 3));
      expect(attention.value, isFalse);
    });
  });

  test('the session flags say locked for level 1 and 0 alone', () {
    expect(sessionFlagsSayLocked(1, 0), isTrue);
    expect(sessionFlagsSayLocked(1, 1), isFalse);
    expect(sessionFlagsSayLocked(1, 2), isFalse);
    expect(sessionFlagsSayLocked(2, 0), isFalse);
  });

  test('a build for the web and the other desktops reaches none of it', () {
    final web = File('lib/src/windows/attention_web.dart').readAsStringSync();
    expect(web, isNot(contains('session_lock')));
    expect(web, isNot(contains('dart:ffi')));
    expect(platformSessionLock() == null, !Platform.isWindows);
  });
}

final class _Lock implements SessionLock {
  bool state = false;
  int reads = 0;

  @override
  bool get locked {
    reads++;
    return state;
  }
}
