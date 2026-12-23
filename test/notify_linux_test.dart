import 'dart:async';

import 'package:caney/notify.dart';
import 'package:caney/src/notify/linux_notifier.dart';
import 'package:flutter_test/flutter_test.dart';

final class FakeNotificationBus implements NotificationBus {
  String? reason;
  bool serverPresent = true;
  Set<String> serverCapabilities = {'actions', 'body', 'body-markup'};
  BusFailure? hasServerFails;
  BusFailure? capabilitiesFails;
  BusFailure? notifyFails;
  bool bringToFrontThrows = false;
  int nextId = 1;
  bool reuseReplacedId = true;
  Completer<void>? holdNotify;
  Completer<void>? holdCapabilities;

  final calls = <String>[];
  final sent =
      <
        ({
          String appName,
          int replacesId,
          String title,
          String body,
          List<String> actions,
          String? desktopEntry,
          bool silent,
          int returnedId,
        })
      >[];

  void Function(int id, String token)? _onToken;
  void Function(int id, String actionKey)? _onAction;
  void Function(int id, int reason)? _onClosed;
  void Function()? _onServerChanged;

  @override
  String? get unavailable => reason;

  @override
  void watch({
    required void Function(int id, String token) onActivationToken,
    required void Function(int id, String actionKey) onActionInvoked,
    required void Function(int id, int reason) onNotificationClosed,
    required void Function() onServerChanged,
  }) {
    _onToken = onActivationToken;
    _onAction = onActionInvoked;
    _onClosed = onNotificationClosed;
    _onServerChanged = onServerChanged;
  }

  @override
  Future<bool> hasServer() async {
    calls.add('hasServer');
    if (hasServerFails case final failure?) throw failure;
    return serverPresent;
  }

  @override
  Future<Set<String>> capabilities() async {
    calls.add('capabilities');
    if (holdCapabilities case final hold?) await hold.future;
    if (capabilitiesFails case final failure?) throw failure;
    return Set.of(serverCapabilities);
  }

  @override
  Future<int> notify({
    required String appName,
    required int replacesId,
    required String title,
    required String body,
    required List<String> actions,
    required String? desktopEntry,
    required bool silent,
  }) async {
    calls.add('notify:$title:$replacesId');
    if (holdNotify case final hold?) await hold.future;
    if (notifyFails case final failure?) throw failure;
    final id = (replacesId != 0 && reuseReplacedId) ? replacesId : nextId++;
    sent.add((
      appName: appName,
      replacesId: replacesId,
      title: title,
      body: body,
      actions: actions,
      desktopEntry: desktopEntry,
      silent: silent,
      returnedId: id,
    ));
    return id;
  }

  @override
  Future<void> closeNotification(int id) async {
    calls.add('close:$id');
  }

  @override
  void bringToFront({String? activationToken}) {
    calls.add('front:${activationToken ?? ''}');
    if (bringToFrontThrows) {
      throw StateError('no window');
    }
  }

  @override
  Future<void> close() async {
    calls.add('busClose');
  }

  void sendToken(int id, String token) => _onToken?.call(id, token);

  void sendAction(int id, [String key = 'default']) => _onAction?.call(id, key);

  void sendClosed(int id, [int closeReason = 2]) =>
      _onClosed?.call(id, closeReason);

  void sendServerChanged() => _onServerChanged?.call();
}

void main() {
  late FakeNotificationBus bus;
  late LinuxNotifier n;

  setUp(() {
    bus = FakeNotificationBus();
    n = LinuxNotifier(bus, appName: 'App', appId: 'org.example.App');
  });
  tearDown(() => n.dispose());

  group('the Linux notifier', () {
    test('does nothing on the bus before ask or show', () {
      expect(n.leave.value, NotifyLeave.given);
      bus.reason = 'No session bus.';
      expect(n.leave.value, NotifyLeave.unavailable);
      expect(bus.calls, isEmpty);
      expect(n.lastProblem, isNull);
    });

    test('ask puts no question and checks server presence', () async {
      expect(await n.ask(), NotifyLeave.given);
      expect(n.leave.value, NotifyLeave.given);
      expect(n.lastProblem, isNull);
      expect(bus.calls, ['hasServer']);

      bus.serverPresent = false;
      expect(await n.ask(), NotifyLeave.unavailable);
      expect(n.leave.value, NotifyLeave.unavailable);
      expect(n.lastProblem, isNotEmpty);

      bus.serverPresent = true;
      bus.hasServerFails = const BusFailure('NameHasOwner timed out.');
      expect(await n.ask(), NotifyLeave.unavailable);
      expect(n.lastProblem, 'NameHasOwner timed out.');
    });

    test('ask reports bus unavailable without calling hasServer', () async {
      bus.reason = 'No D-Bus session bus address.';
      expect(await n.ask(), NotifyLeave.unavailable);
      expect(n.lastProblem, 'No D-Bus session bus address.');
      expect(bus.calls, isEmpty);
    });

    test('leave tells its listeners when ask or show changes it', () async {
      final told = <NotifyLeave>[];
      n.leave.addListener(() => told.add(n.leave.value));
      await n.ask();
      bus.serverPresent = false;
      await n.ask();
      bus.serverPresent = true;
      await n.show(const AppNotice(id: 'a', title: 't'));
      bus.reason = 'gone';
      await n.show(const AppNotice(id: 'a', title: 't'));
      expect(told, [
        NotifyLeave.unavailable,
        NotifyLeave.given,
        NotifyLeave.unavailable,
      ]);
    });

    test(
      'show sends appName, body markup escaped, default action, and hints',
      () async {
        expect(
          await n.show(
            const AppNotice(
              id: 'job-1',
              title: 'Done <ok>',
              body: 'A & B <tag> > 0',
              silent: true,
            ),
          ),
          isTrue,
        );
        expect(n.lastProblem, isNull);
        expect(bus.sent.single.appName, 'App');
        expect(bus.sent.single.replacesId, 0);
        expect(bus.sent.single.title, 'Done <ok>');
        expect(bus.sent.single.body, 'A &amp; B &lt;tag&gt; &gt; 0');
        expect(bus.sent.single.actions, ['default', '']);
        expect(bus.sent.single.desktopEntry, 'org.example.App');
        expect(bus.sent.single.silent, isTrue);

        await n.show(const AppNotice(id: 'job-2', title: 'No body'));
        expect(bus.calls.where((c) => c == 'capabilities'), hasLength(1));
        expect(bus.sent.last.body, '');
        expect(bus.sent.last.silent, isFalse);
      },
    );

    test(
      'body is plain without body-markup and omitted without body capability',
      () async {
        bus.serverCapabilities = {'body'};
        await n.show(const AppNotice(id: 'a', title: 'T', body: 'A & B <tag>'));
        expect(bus.sent.single.body, 'A & B <tag>');
        expect(bus.sent.single.actions, isEmpty);

        final plainNotifier = LinuxNotifier(bus, appName: 'App');
        addTearDown(plainNotifier.dispose);
        bus.serverCapabilities = const {};
        await plainNotifier.show(
          const AppNotice(id: 'b', title: 'T', body: 'ignored'),
        );
        expect(bus.sent.last.body, '');
        expect(bus.sent.last.desktopEntry, isNull);
        expect(bus.sent.last.actions, isEmpty);
      },
    );

    test('same id sends replaces_id and forgets old server id if server assigns a new one', () async {
      bus.reuseReplacedId = false;
      await n.show(const AppNotice(id: 'a', title: 'one'));
      await n.show(const AppNotice(id: 'a', title: 'two'));
      expect(bus.sent[0].replacesId, 0);
      expect(bus.sent[0].returnedId, 1);
      expect(bus.sent[1].replacesId, 1);
      expect(bus.sent[1].returnedId, 2);

      final opened = <String>[];
      final sub = n.opened.listen(opened.add);
      bus.sendAction(1);
      await pumpEventQueue();
      expect(opened, isEmpty);
      bus.sendAction(2);
      await pumpEventQueue();
      expect(opened, ['a']);
      await sub.cancel();
    });

    test('shows run one after another and outdated ones before their turn are skipped', () async {
      bus.holdNotify = Completer<void>();
      final first = n.show(const AppNotice(id: 'a', title: 'one'));
      final second = n.show(const AppNotice(id: 'a', title: 'two'));
      await pumpEventQueue();
      expect(bus.calls.where((c) => c.startsWith('notify:')), hasLength(1));
      bus.holdNotify!.complete();
      expect(await first, isFalse);
      expect(await second, isTrue);
      expect(bus.sent.single.title, 'two');
    });

    test('withdraw while show is under way leaves nothing', () async {
      bus.holdNotify = Completer<void>();
      final shown = n.show(const AppNotice(id: 'a', title: 'one'));
      await pumpEventQueue();
      n.withdraw('a');
      bus.holdNotify!.complete();
      expect(await shown, isFalse);
      expect(bus.calls, contains('close:1'));
    });

    test('ActionInvoked brings main window forward with token, emits id once, then closes notice', () async {
      await n.show(const AppNotice(id: 'a', title: 'one'));
      final events = <String>[];
      n.opened.listen((id) {
        expect(bus.calls.last, 'front:tok-123');
        expect(bus.calls, isNot(contains('close:1')));
        events.add('opened:$id');
      });

      bus.sendToken(1, 'tok-123');
      bus.sendAction(1);
      bus.sendAction(1);
      await pumpEventQueue();

      expect(events, ['opened:a']);
      expect(bus.calls.last, 'close:1');
      expect(
        bus.calls.indexOf('front:tok-123'),
        lessThan(bus.calls.indexOf('close:1')),
      );
    });

    test(
      'ActionInvoked still emits id if bringing window forward fails',
      () async {
        bus.bringToFrontThrows = true;
        await n.show(const AppNotice(id: 'a', title: 'one'));
        final opened = <String>[];
        n.opened.listen(opened.add);
        bus.sendAction(1);
        await pumpEventQueue();
        expect(opened, ['a']);
        expect(bus.calls, contains('close:1'));
      },
    );

    test(
      'NotificationClosed forgets the id and ignores later signals for it',
      () async {
        await n.show(const AppNotice(id: 'a', title: 'one'));
        final opened = <String>[];
        n.opened.listen(opened.add);

        bus.sendClosed(1);
        bus.sendToken(1, 'late');
        bus.sendAction(1);
        await pumpEventQueue();
        expect(opened, isEmpty);
        expect(bus.calls.where((c) => c.startsWith('front:')), isEmpty);

        await n.show(const AppNotice(id: 'a', title: 'two'));
        expect(bus.sent.last.replacesId, 0);
      },
    );

    test('signals for ids not ours are ignored', () async {
      await n.show(const AppNotice(id: 'a', title: 'one'));
      final opened = <String>[];
      n.opened.listen(opened.add);

      bus.sendToken(999, 'other');
      bus.sendClosed(999);
      bus.sendAction(999);
      await pumpEventQueue();

      expect(opened, isEmpty);
      expect(bus.calls.where((c) => c.startsWith('front:')), isEmpty);
      n.withdraw('a');
      expect(bus.calls, contains('close:1'));
    });

    test(
      'NameOwnerChanged drops tracked server ids and re-reads capabilities',
      () async {
        await n.show(const AppNotice(id: 'a', title: 'one'));
        bus.sendServerChanged();

        final opened = <String>[];
        n.opened.listen(opened.add);
        bus.sendAction(1);
        await pumpEventQueue();
        expect(opened, isEmpty);

        bus.serverCapabilities = {'body'};
        await n.show(const AppNotice(id: 'a', title: 'two', body: 'A & B'));
        expect(bus.sent.last.replacesId, 0);
        expect(bus.sent.last.body, 'A & B');
        expect(bus.calls.where((c) => c == 'capabilities'), hasLength(2));
      },
    );

    test('bus errors during show return false with lastProblem', () async {
      bus.capabilitiesFails = const BusFailure('GetCapabilities failed.');
      expect(await n.show(const AppNotice(id: 'a', title: 'one')), isFalse);
      expect(n.lastProblem, 'GetCapabilities failed.');

      bus.capabilitiesFails = null;
      bus.notifyFails = const BusFailure('Notify timed out.');
      expect(await n.show(const AppNotice(id: 'a', title: 'one')), isFalse);
      expect(n.lastProblem, 'Notify timed out.');

      bus.notifyFails = null;
      expect(await n.show(const AppNotice(id: 'a', title: 'one')), isTrue);
      expect(n.lastProblem, isNull);
    });

    test('one notice refused does not make notices unavailable', () async {
      final told = <NotifyLeave>[];
      n.leave.addListener(() => told.add(n.leave.value));
      bus.notifyFails = const BusFailure('Created too many notifications.');
      expect(await n.show(const AppNotice(id: 'a', title: 'one')), isFalse);
      expect(n.lastProblem, 'Created too many notifications.');
      expect(n.leave.value, NotifyLeave.given);
      expect(told, isEmpty);
    });

    test('a null character, which D-Bus refuses, is sent as U+FFFD', () async {
      await n.show(
        const AppNotice(id: 'a', title: 'a\u0000b', body: 'c\u0000d'),
      );
      expect(bus.sent.single.title, 'a\uFFFDb');
      expect(bus.sent.single.body, 'c\uFFFDd');
    });

    test('withdraw of unknown or already withdrawn id does nothing', () async {
      n.withdraw('missing');
      await n.show(const AppNotice(id: 'a', title: 'one'));
      n.withdraw('a');
      final countAfterWithdraw = bus.calls.length;
      n.withdraw('a');
      expect(bus.calls, hasLength(countAfterWithdraw));
    });

    test(
      'dispose closes shown notices, finishes in-flight show, and closes bus',
      () async {
        await n.show(const AppNotice(id: 'a', title: 'one'));
        bus.holdNotify = Completer<void>();
        final inFlight = n.show(const AppNotice(id: 'b', title: 'two'));
        await pumpEventQueue();

        var done = false;
        n.opened.listen(null, onDone: () => done = true);
        n.dispose();
        expect(bus.calls, contains('close:1'));
        expect(bus.calls, isNot(contains('busClose')));

        bus.holdNotify!.complete();
        expect(await inFlight, isFalse);
        await pumpEventQueue();
        expect(done, isTrue);
        expect(bus.calls, contains('close:2'));
        expect(bus.calls, contains('busClose'));
        expect(await n.show(const AppNotice(id: 'c', title: 'three')), isFalse);
      },
    );
  });
}
