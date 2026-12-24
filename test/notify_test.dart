import 'dart:async';

import 'package:caney/notify.dart';
import 'package:caney/src/notify/browser_notifier.dart';
import 'package:caney/src/notify/platform_stub.dart' as stub;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_test/flutter_test.dart';

import 'notify_support.dart';

AppNotifier notifier(FakeBrowser browser) =>
    BrowserNotifier(browser, appName: 'App', appId: 'app');

void main() {
  group('AppNotice', () {
    test('is equal by value', () {
      expect(
        const AppNotice(id: 'a', title: 't', body: 'b'),
        const AppNotice(id: 'a', title: 't', body: 'b'),
      );
      expect(
        const AppNotice(id: 'a', title: 't'),
        isNot(const AppNotice(id: 'a', title: 't', silent: true)),
      );
      expect(
        const AppNotice(id: 'a', title: 't').hashCode,
        const AppNotice(id: 'a', title: 't').hashCode,
      );
    });
  });

  group('a platform with no way', () {
    test('answers unavailable and says why', () async {
      final n = stub.createAppNotifier(appName: 'App');
      expect(n.leave.value, NotifyLeave.unavailable);
      expect(await n.ask(), NotifyLeave.unavailable);
      expect(await n.show(const AppNotice(id: 'a', title: 't')), isFalse);
      expect(n.lastProblem, isNotEmpty);
      n.withdraw('a');
      n.dispose();
    });
  });

  group('the web notifier', () {
    late FakeBrowser browser;
    late AppNotifier n;
    setUp(() {
      browser = FakeBrowser();
      n = notifier(browser);
    });
    tearDown(() => n.dispose());

    test('asks and registers nothing until it is used', () {
      expect(browser.calls, isEmpty);
      expect(n.lastProblem, isNull);
    });

    test('leave follows the permission', () {
      expect(n.leave.value, NotifyLeave.notAsked);
      browser.permission = 'granted';
      expect(n.leave.value, NotifyLeave.given);
      browser.permission = 'denied';
      expect(n.leave.value, NotifyLeave.refused);
    });

    test(
      'leave follows a change made in the browser while it is listened to',
      () {
        final told = <NotifyLeave>[];
        void listener() => told.add(n.leave.value);
        n.leave.addListener(listener);
        browser.change('granted');
        browser.change('granted');
        browser.change('denied');
        expect(told, [NotifyLeave.given, NotifyLeave.refused]);
        n.leave.removeListener(listener);
        expect(browser.calls, contains('unwatch'));
      },
    );

    test('leave is still right where the browser does not tell', () {
      browser.tells = false;
      n.leave.addListener(() {});
      browser.permission = 'denied';
      expect(n.leave.value, NotifyLeave.refused);
    });

    test('ask puts the question in the click, before anything is awaited', () {
      final answer = n.ask();
      expect(browser.calls, ['request']);
      return answer.then((leave) => expect(leave, NotifyLeave.given));
    });

    test('ask tells leave when the answer comes', () async {
      final told = <NotifyLeave>[];
      n.leave.addListener(() => told.add(n.leave.value));
      browser.answer = 'denied';
      expect(await n.ask(), NotifyLeave.refused);
      expect(told, [NotifyLeave.refused]);
    });

    test('ask does not ask again when the person has answered', () async {
      browser.permission = 'denied';
      expect(await n.ask(), NotifyLeave.refused);
      browser.permission = 'granted';
      expect(await n.ask(), NotifyLeave.given);
      expect(browser.calls.where((c) => c == 'request'), isEmpty);
    });

    test('a page with no way is unavailable, with its reason', () async {
      browser.reason = 'A page in a frame cannot show notifications.';
      expect(n.leave.value, NotifyLeave.unavailable);
      expect(await n.ask(), NotifyLeave.unavailable);
      expect(n.lastProblem, browser.reason);
      expect(await n.show(const AppNotice(id: 'a', title: 't')), isFalse);
      expect(n.lastProblem, browser.reason);
      expect(browser.calls, isNot(contains('request')));
      expect(browser.calls.where((c) => c.startsWith('create')), isEmpty);
    });

    test('show shows nothing before leave is given', () async {
      expect(await n.show(const AppNotice(id: 'a', title: 't')), isFalse);
      browser.permission = 'denied';
      expect(await n.show(const AppNotice(id: 'a', title: 't')), isFalse);
      expect(browser.shown, isEmpty);
    });

    test('show gives the words and the id as the tag', () async {
      browser.permission = 'granted';
      expect(
        await n.show(
          const AppNotice(
            id: 'job',
            title: 'Done',
            body: 'It ended',
            silent: true,
          ),
        ),
        isTrue,
      );
      final one = browser.shown.single;
      expect(one.title, 'Done');
      expect(one.body, 'It ended');
      expect(one.silent, isTrue);
      expect(one.tag, 'app:job');
      expect(n.lastProblem, isNull);
    });

    test(
      'a constructor that throws is false and a problem, not an exception',
      () async {
        browser.permission = 'granted';
        browser.createThrows = true;
        expect(await n.show(const AppNotice(id: 'a', title: 't')), isFalse);
        expect(n.lastProblem, isNotEmpty);
        browser.createThrows = false;
        expect(await n.show(const AppNotice(id: 'a', title: 't')), isTrue);
        expect(n.lastProblem, isNull);
      },
    );

    test('the same id replaces the notice, and the old one closing forgets nothing', () async {
      browser.permission = 'granted';
      final opened = collect(n.opened);
      await n.show(const AppNotice(id: 'a', title: 'one'));
      await n.show(const AppNotice(id: 'a', title: 'two'));
      expect(browser.shown.map((s) => s.tag).toSet(), {'app:a'});
      // The browser tells the replaced notice closed.
      browser.shown.first.onClose();
      browser.calls.clear();
      n.withdraw('a');
      expect(browser.calls, ['close:app:a']);
      expect(browser.shown.last.closed, isTrue);
      // A click on the notice that is shown now still names its id.
      await n.show(const AppNotice(id: 'a', title: 'three'));
      browser.shown.first.onClose();
      browser.shown.last.onClick();
      await settle();
      expect(opened, ['a']);
    });

    test('withdraw of an unknown id is nothing', () {
      n.withdraw('nobody');
      expect(browser.calls, isEmpty);
    });

    test(
      'a click brings the page to the front, then gives the id once',
      () async {
        browser.permission = 'granted';
        final log = <String>[];
        n.opened.listen((id) => log.add('opened:$id'));
        await n.show(const AppNotice(id: 'a', title: 't'));
        final one = browser.shown.single;
        one.onClick();
        one.onClick();
        await settle();
        expect(browser.calls.where((c) => c == 'front'), hasLength(1));
        expect(log, ['opened:a']);
        // The page came first.
        expect(
          browser.calls.indexOf('front'),
          lessThan(browser.calls.indexOf('close:app:a')),
        );
      },
    );

    test('opened gives the id after the front call', () async {
      browser.permission = 'granted';
      final log = <String>[];
      n.opened.listen(
        (id) => log.add('opened:$id:${browser.calls.contains('front')}'),
      );
      await n.show(const AppNotice(id: 'a', title: 't'));
      browser.shown.single.onClick();
      await settle();
      expect(log, ['opened:a:true']);
    });

    test('dispose withdraws what it shows and stops listening', () async {
      browser.permission = 'granted';
      n.leave.addListener(() {});
      await n.show(const AppNotice(id: 'a', title: 't'));
      await n.show(const AppNotice(id: 'b', title: 't'));
      n.dispose();
      expect(browser.shown.every((s) => s.closed), isTrue);
      expect(browser.permissionChanged, isNull);
      expect(await n.show(const AppNotice(id: 'c', title: 't')), isFalse);
      expect(browser.shown, hasLength(2));
    });
  });

  group('NotifyWhenAway', () {
    late FakeBrowser browser;
    late AppNotifier base;
    late CountedAttended attended;
    late NotifyWhenAway away;
    setUp(() {
      browser = FakeBrowser()..permission = 'granted';
      base = notifier(browser);
      attended = CountedAttended(false);
      away = NotifyWhenAway(notifier: base, attended: attended);
    });
    tearDown(() {
      away.dispose();
      base.dispose();
    });

    test('shows while no window is attended', () async {
      expect(await away.show(const AppNotice(id: 'a', title: 't')), isTrue);
      expect(browser.shown, hasLength(1));
    });

    test('shows nothing while a window is attended', () async {
      attended.value = true;
      expect(await away.show(const AppNotice(id: 'a', title: 't')), isFalse);
      expect(browser.calls, isEmpty);
    });

    test('withdraws what it showed when a window is attended', () async {
      await away.show(const AppNotice(id: 'a', title: 't'));
      await away.show(const AppNotice(id: 'b', title: 't'));
      attended.value = true;
      expect(browser.shown.every((s) => s.closed), isTrue);
    });

    test(
      'an attention that comes while show is under way leaves nothing',
      () async {
        final slow = _Slow(base);
        final one = NotifyWhenAway(notifier: slow, attended: attended);
        addTearDown(one.dispose);
        final result = one.show(const AppNotice(id: 'a', title: 't'));
        attended.value = true;
        slow.finish(true);
        expect(await result, isFalse);
        expect(slow.withdrawn, allOf(isNotEmpty, everyElement('a')));
      },
    );

    test('a notice after the attention went away is shown again', () async {
      await away.show(const AppNotice(id: 'a', title: 't'));
      attended.value = true;
      attended.value = false;
      expect(await away.show(const AppNotice(id: 'a', title: 'again')), isTrue);
      expect(browser.shown.last.closed, isFalse);
    });

    test(
      'a notice whose replacement was not shown is still withdrawn',
      () async {
        await away.show(const AppNotice(id: 'a', title: 't'));
        browser.createThrows = true;
        expect(
          await away.show(const AppNotice(id: 'a', title: 'new')),
          isFalse,
        );
        expect(browser.shown.single.closed, isFalse);
        attended.value = true;
        expect(browser.shown.single.closed, isTrue);
      },
    );

    test('a show that ends late leaves the newer notice of its id', () async {
      final slow = _Slow(base);
      final one = NotifyWhenAway(notifier: slow, attended: attended);
      addTearDown(one.dispose);
      final first = one.show(const AppNotice(id: 'a', title: 't'));
      attended.value = true;
      attended.value = false;
      final second = one.show(const AppNotice(id: 'a', title: 'new'));
      slow.withdrawn.clear();
      slow.finish(true, 0);
      expect(await first, isFalse);
      slow.finish(true, 1);
      expect(await second, isTrue);
      expect(slow.withdrawn, isEmpty);
      attended.value = true;
      expect(slow.withdrawn, ['a']);
    });

    test('a notice the notifier did not show is false', () async {
      browser.permission = 'denied';
      expect(await away.show(const AppNotice(id: 'a', title: 't')), isFalse);
      attended.value = true;
    });

    test('after dispose nothing is shown and no listener is left', () async {
      await away.show(const AppNotice(id: 'a', title: 't'));
      away.dispose();
      expect(attended.count, 0);
      attended.value = false;
      expect(await away.show(const AppNotice(id: 'b', title: 't')), isFalse);
      expect(browser.shown, hasLength(1));
    });

    test('dispose while show is under way leaves nothing', () async {
      final slow = _Slow(base);
      final one = NotifyWhenAway(notifier: slow, attended: attended);
      final result = one.show(const AppNotice(id: 'a', title: 't'));
      one.dispose();
      slow.finish(true);
      expect(await result, isFalse);
      expect(slow.withdrawn, allOf(isNotEmpty, everyElement('a')));
      expect(attended.count, 0);
    });
  });
}

/// An [AppNotifier] whose `show` answers when the test says.
final class _Slow implements AppNotifier {
  _Slow(this.inner);

  final AppNotifier inner;
  final _answers = <Completer<bool>>[];
  final withdrawn = <String>[];

  /// Ends the [call]th `show`.
  void finish(bool shown, [int call = 0]) => _answers[call].complete(shown);

  @override
  Future<bool> show(AppNotice notice) {
    final answer = Completer<bool>();
    _answers.add(answer);
    return answer.future;
  }

  @override
  void withdraw(String id) => withdrawn.add(id);

  @override
  ValueListenable<NotifyLeave> get leave => throw UnimplementedError();

  @override
  Future<NotifyLeave> ask() => throw UnimplementedError();

  @override
  Stream<String> get opened => const Stream.empty();

  @override
  String? get lastProblem => null;

  @override
  void dispose() {}
}
