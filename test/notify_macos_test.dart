import 'dart:async';

import 'package:caney/notify.dart';
import 'package:caney/src/notify/macos_notices.dart';
import 'package:caney/src/notify/macos_notifier.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The notification centre as the notifier sees it, keeping what it was asked.
final class FakeCentre implements MacNoticeCentre {
  MacNoticeSettings now = const MacNoticeSettings(status: macNotDetermined);

  /// What an `ask` turns a centre not determined into.
  MacNoticeSettings answer = const MacNoticeSettings(status: macAuthorized);
  MacNoticeFailure? askFails;
  MacNoticeFailure? showFails;
  Object? frontFails;

  /// Bringing the window forward waits for this, when set.
  Completer<void>? frontHold;
  final calls = <String>[];
  final listeners = <MacNoticeListener>[];

  /// Shows wait for this, when set.
  Completer<void>? hold;

  @override
  void listen(MacNoticeListener listener) {
    calls.add('listen');
    listeners.add(listener);
  }

  @override
  void unlisten(MacNoticeListener listener) {
    calls.add('unlisten');
    listeners.remove(listener);
  }

  @override
  Future<MacNoticeSettings> settings() async {
    calls.add('settings');
    return now;
  }

  @override
  Future<MacNoticeSettings> ask() async {
    calls.add('ask');
    if (askFails case final failure?) throw failure;
    if (now.unavailable == null && now.status == macNotDetermined) now = answer;
    return now;
  }

  @override
  Future<void> show(
    String id, {
    required String title,
    String? body,
    required bool silent,
  }) async {
    calls.add('show:$id:$title:$body:$silent');
    if (hold case final hold?) await hold.future;
    if (showFails case final failure?) throw failure;
  }

  @override
  void remove(String id) => calls.add('remove:$id');

  @override
  Future<void> forget() async => calls.add('forget');

  @override
  Future<void> bringToFront() async {
    calls.add('front');
    if (frontHold case final hold?) await hold.future;
    if (frontFails case final failure?) throw failure;
  }

  void click(String id) {
    for (final listener in listeners.toList()) {
      listener.clicked(id);
    }
  }

  void change(MacNoticeSettings settings) {
    now = settings;
    for (final listener in listeners.toList()) {
      listener.changed(settings);
    }
  }
}

const given = MacNoticeSettings(status: macAuthorized);

void main() {
  late FakeCentre centre;
  late MacNotifier n;
  setUp(() {
    centre = FakeCentre();
    n = MacNotifier(centre);
  });
  tearDown(() => n.dispose());

  Future<void> settle() => pumpEventQueue();

  group('the macOS notifier', () {
    test('touches nothing until it is used', () {
      expect(centre.calls, isEmpty);
      expect(n.lastProblem, isNull);
    });

    test('leave is notAsked until the centre answers, then tells', () async {
      centre.now = given;
      var told = 0;
      n.leave.addListener(() => told++);
      expect(n.leave.value, NotifyLeave.notAsked);
      await settle();
      expect(n.leave.value, NotifyLeave.given);
      expect(told, 1);
      expect(centre.calls.where((call) => call == 'settings'), hasLength(1));
      expect(centre.calls, isNot(contains('ask')));
    });

    test(
      'a read of leave asks the centre once, and puts no question',
      () async {
        expect(n.leave.value, NotifyLeave.notAsked);
        expect(n.leave.value, NotifyLeave.notAsked);
        await settle();
        expect(n.leave.value, NotifyLeave.notAsked);
        expect(centre.calls, ['listen', 'settings']);
      },
    );

    test('each answer of the centre is a leave, refusals named', () async {
      // The person closes the question without answering.
      centre.answer = const MacNoticeSettings(status: macNotDetermined);
      final cases = {
        const MacNoticeSettings(status: macNotDetermined): NotifyLeave.notAsked,
        const MacNoticeSettings(status: macDenied): NotifyLeave.refused,
        const MacNoticeSettings(status: macAuthorized): NotifyLeave.given,
        const MacNoticeSettings(status: macProvisional): NotifyLeave.given,
        const MacNoticeSettings(status: macEphemeral): NotifyLeave.given,
        const MacNoticeSettings(
          status: macAuthorized,
          alerts: macAlertsDisabled,
        ): NotifyLeave.refused,
        const MacNoticeSettings(status: macAuthorized, style: macStyleNone):
            NotifyLeave.refused,
        const MacNoticeSettings(
          status: macProvisional,
          alerts: macAlertsDisabled,
          style: macStyleNone,
        ): NotifyLeave.given,
        const MacNoticeSettings(status: 9): NotifyLeave.unavailable,
        const MacNoticeSettings.unavailable('no bundle'):
            NotifyLeave.unavailable,
      };
      final problems = <String?>[];
      for (final MapEntry(key: settings, value: leave) in cases.entries) {
        centre.now = settings;
        expect(await n.ask(), leave, reason: '$settings');
        expect(n.leave.value, leave, reason: '$settings');
        if (leave == NotifyLeave.given || leave == NotifyLeave.notAsked) {
          expect(n.lastProblem, isNull, reason: '$settings');
        } else {
          expect(n.lastProblem, isNotNull, reason: '$settings');
          problems.add(n.lastProblem);
        }
      }
      expect(problems.toSet(), hasLength(problems.length));
      expect(problems.last, 'no bundle');
    });

    test('ask asks the centre and answers what it says', () async {
      expect(await n.ask(), NotifyLeave.given);
      expect(centre.calls, contains('ask'));
      expect(n.leave.value, NotifyLeave.given);
      expect(n.lastProblem, isNull);
    });

    test(
      'a question macOS would not put is unavailable, its error said',
      () async {
        centre.askFails = const MacNoticeFailure(
          'Notifications are not allowed for this application',
        );
        expect(await n.ask(), NotifyLeave.unavailable);
        expect(n.lastProblem, contains('Notifications are not allowed'));
        expect(n.leave.value, NotifyLeave.unavailable);
      },
    );

    test('a refusal is told to the listeners of leave', () async {
      centre.now = given;
      expect(await n.ask(), NotifyLeave.given);
      var told = 0;
      n.leave.addListener(() => told++);
      centre.now = const MacNoticeSettings(status: macDenied);
      expect(await n.show(const AppNotice(id: 'a', title: 'A')), isFalse);
      expect(told, 1);
      expect(n.leave.value, NotifyLeave.refused);
    });

    test(
      'a change the centre tells as the app becomes active is told',
      () async {
        centre.now = given;
        await n.ask();
        final heard = <NotifyLeave>[];
        n.leave.addListener(() => heard.add(n.leave.value));
        centre.change(const MacNoticeSettings(status: macDenied));
        centre.change(const MacNoticeSettings(status: macDenied));
        centre.change(given);
        expect(heard, [NotifyLeave.refused, NotifyLeave.given]);
      },
    );

    test(
      'show before the person was asked is false, says so, and asks nothing',
      () async {
        expect(await n.show(const AppNotice(id: 'a', title: 'A')), isFalse);
        expect(n.lastProblem, contains('ask'));
        expect(
          centre.calls.where(
            (call) => call.startsWith('show') || call == 'ask',
          ),
          isEmpty,
        );
      },
    );

    test('show reads the centre each time and shows the words', () async {
      centre.now = given;
      expect(
        await n.show(
          const AppNotice(id: 'a', title: 'T', body: 'B', silent: true),
        ),
        isTrue,
      );
      expect(await n.show(const AppNotice(id: 'b', title: 'U')), isTrue);
      expect(n.lastProblem, isNull);
      expect(centre.calls, [
        'listen',
        'settings',
        'show:a:T:B:true',
        'settings',
        'show:b:U:null:false',
      ]);
    });

    test(
      'a show that is refused or unavailable is false and says why',
      () async {
        centre.now = const MacNoticeSettings(status: macDenied);
        expect(await n.show(const AppNotice(id: 'a', title: 'A')), isFalse);
        expect(n.lastProblem, contains('System Settings'));
        centre.now = const MacNoticeSettings.unavailable(
          'This app was built without caney\'s macOS plug-in.',
        );
        expect(await n.show(const AppNotice(id: 'a', title: 'A')), isFalse);
        expect(n.lastProblem, contains('plug-in'));
        expect(n.leave.value, NotifyLeave.unavailable);
        expect(centre.calls.where((call) => call.startsWith('show')), isEmpty);
      },
    );

    test(
      'a show the centre refuses is false, and the one shown before stays',
      () async {
        centre.now = given;
        expect(await n.show(const AppNotice(id: 'a', title: 'A')), isTrue);
        centre.showFails = const MacNoticeFailure('too many');
        expect(await n.show(const AppNotice(id: 'a', title: 'B')), isFalse);
        expect(n.lastProblem, contains('too many'));
        expect(centre.calls, isNot(contains('remove:a')));
        n.withdraw('a');
        expect(centre.calls.last, 'remove:a');
      },
    );

    test('shows run one after another, the latest for an id wins', () async {
      centre.now = given;
      centre.hold = Completer<void>();
      final first = n.show(const AppNotice(id: 'a', title: '1'));
      final second = n.show(const AppNotice(id: 'b', title: '2'));
      final third = n.show(const AppNotice(id: 'b', title: '3'));
      await settle();
      expect(centre.calls.where((call) => call.startsWith('show')), [
        'show:a:1:null:false',
      ]);
      centre.hold!.complete();
      expect(await first, isTrue);
      expect(await second, isFalse);
      expect(await third, isTrue);
      expect(centre.calls.where((call) => call.startsWith('show')), [
        'show:a:1:null:false',
        'show:b:3:null:false',
      ]);
    });

    test('a withdraw while a show is under way leaves nothing', () async {
      centre.now = given;
      centre.hold = Completer<void>();
      final shown = n.show(const AppNotice(id: 'a', title: 'A'));
      await settle();
      n.withdraw('a');
      expect(centre.calls, isNot(contains('remove:a')));
      centre.hold!.complete();
      expect(await shown, isFalse);
      expect(centre.calls.last, 'remove:a');
      centre.calls.clear();
      n.withdraw('a');
      expect(centre.calls, isEmpty);
    });

    test(
      'withdraw takes away what was shown, and an unknown id is nothing',
      () async {
        centre.now = given;
        await n.show(const AppNotice(id: 'a', title: 'A'));
        centre.calls.clear();
        n.withdraw('b');
        expect(centre.calls, isEmpty);
        n.withdraw('a');
        expect(centre.calls, ['remove:a']);
        n.withdraw('a');
        expect(centre.calls, ['remove:a']);
      },
    );

    test(
      'a click brings the main window forward, then gives the id once',
      () async {
        centre.now = given;
        await n.show(const AppNotice(id: 'a', title: 'A'));
        final opened = <String>[];
        n.opened.listen(opened.add);
        centre.calls.clear();
        centre.frontHold = Completer<void>();
        centre.click('a');
        centre.click('a');
        await settle();
        expect(opened, isEmpty);
        centre.frontHold!.complete();
        await settle();
        expect(opened, ['a']);
        expect(centre.calls, ['remove:a', 'front']);
      },
    );

    test('a window that cannot come forward still gives the id', () async {
      centre.now = given;
      await n.show(const AppNotice(id: 'a', title: 'A'));
      centre.frontFails = const MacNoticeFailure('no window');
      final opened = <String>[];
      n.opened.listen(opened.add);
      centre.click('a');
      await settle();
      expect(opened, ['a']);
    });

    test('a click on a notice it did not show gives nothing', () async {
      centre.now = given;
      final opened = <String>[];
      n.opened.listen(opened.add);
      await n.show(const AppNotice(id: 'a', title: 'A'));
      centre.calls.clear();
      centre.click('from an earlier run');
      await settle();
      expect(opened, isEmpty);
      expect(centre.calls, isEmpty);
    });

    test(
      'a click that comes after the withdrawal it caused gives its id',
      () async {
        // macOS brings the app forward for a click, and that may be told first: a window is attended, and the notice withdrawn.
        centre.now = given;
        final attended = ValueNotifier(false);
        final away = NotifyWhenAway(notifier: n, attended: attended);
        final opened = <String>[];
        n.opened.listen(opened.add);
        expect(await away.show(const AppNotice(id: 'a', title: 'A')), isTrue);
        attended.value = true;
        expect(centre.calls.last, 'remove:a');
        centre.click('a');
        centre.click('a');
        await settle();
        expect(opened, ['a']);
        expect(centre.calls, contains('front'));
        away.dispose();
      },
    );

    test('ask after dispose puts no question', () async {
      n.dispose();
      centre.calls.clear();
      expect(await n.ask(), NotifyLeave.notAsked);
      expect(centre.calls, isEmpty);
    });

    test('dispose withdraws what it showed and shows nothing after', () async {
      centre.now = given;
      await n.show(const AppNotice(id: 'a', title: 'A'));
      await n.show(const AppNotice(id: 'b', title: 'B'));
      final opened = <String>[];
      n.opened.listen(opened.add);
      centre.calls.clear();
      n.dispose();
      expect(
        centre.calls,
        unorderedEquals(['remove:a', 'remove:b', 'unlisten']),
      );
      expect(await n.show(const AppNotice(id: 'c', title: 'C')), isFalse);
      centre.click('a');
      await settle();
      expect(opened, isEmpty);
      n.dispose();
    });

    test('dispose while a show is under way leaves nothing', () async {
      centre.now = given;
      centre.hold = Completer<void>();
      final shown = n.show(const AppNotice(id: 'a', title: 'A'));
      await settle();
      n.dispose();
      centre.hold!.complete();
      expect(await shown, isFalse);
      expect(centre.calls.last, 'remove:a');
    });

    test(
      'forget takes away what is delivered of ours, and nothing else',
      () async {
        MacNotifier.forgetWith(centre);
        await settle();
        expect(centre.calls, ['forget']);
      },
    );
  });

  group('the plug-in channel', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('caney/notices');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test(
      'an app without the plug-in is unavailable, never an exception',
      () async {
        final notices = MacPluginNotices();
        final settings = await notices.settings();
        expect(settings.unavailable, contains('plug-in'));
        final asked = await notices.ask();
        expect(asked.unavailable, contains('plug-in'));
        final notifier = MacNotifier(notices);
        expect(
          await notifier.show(const AppNotice(id: 'a', title: 'A')),
          isFalse,
        );
        expect(notifier.lastProblem, contains('plug-in'));
        expect(notifier.leave.value, NotifyLeave.unavailable);
        notifier.dispose();
      },
    );

    test('carries the calls and their answers', () async {
      final heard = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        heard.add(call);
        return switch (call.method) {
          'settings' => {'status': 2, 'alerts': 1, 'style': 1},
          'ask' => {'unavailable': 'no bundle'},
          'show' when (call.arguments as Map)['id'] == 'bad' =>
            throw PlatformException(code: 'failed', message: 'refused'),
          _ => null,
        };
      });
      final notices = MacPluginNotices();
      final settings = await notices.settings();
      expect(
        (
          settings.status,
          settings.alerts,
          settings.style,
          settings.unavailable,
        ),
        (macAuthorized, macAlertsDisabled, macStyleBanner, null),
      );
      expect((await notices.ask()).unavailable, 'no bundle');
      await notices.show('a', title: 'T', body: null, silent: true);
      await expectLater(
        notices.show('bad', title: 'T', silent: false),
        throwsA(
          isA<MacNoticeFailure>().having(
            (f) => f.message,
            'message',
            'refused',
          ),
        ),
      );
      notices.remove('a');
      await notices.forget();
      await pumpEventQueue();
      expect(heard.map((call) => call.method), [
        'settings',
        'ask',
        'show',
        'show',
        'remove',
        'forget',
      ]);
      expect(heard[2].arguments, {
        'id': 'a',
        'title': 'T',
        'body': null,
        'silent': true,
      });
      expect(heard[4].arguments, {'id': 'a'});
    });

    test('an ask macOS fails is a failure with its words', () async {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => {'failed': 'not signed'},
      );
      await expectLater(
        MacPluginNotices().ask(),
        throwsA(
          isA<MacNoticeFailure>().having(
            (f) => f.message,
            'message',
            'not signed',
          ),
        ),
      );
    });

    test(
      'hears clicks and settings from the plug-in, for each listener',
      () async {
        final notices = MacPluginNotices();
        final a = _Listener(), b = _Listener();
        notices.listen(a);
        notices.listen(b);
        Future<void> send(String method, Object arguments) =>
            messenger.handlePlatformMessage(
              'caney/notices',
              const StandardMethodCodec().encodeMethodCall(
                MethodCall(method, arguments),
              ),
              (_) {},
            );
        await send('clicked', {'id': 'x'});
        await send('settings', {'status': 1, 'alerts': 2, 'style': 2});
        notices.unlisten(b);
        await send('clicked', {'id': 'y'});
        expect(a.heard, ['x', 'settings 1', 'y']);
        expect(b.heard, ['x', 'settings 1']);
        notices.unlisten(a);
      },
    );

    test('with no window of Flutter\'s, bringing one forward fails', () async {
      await expectLater(
        MacPluginNotices().bringToFront(),
        throwsA(isA<MacNoticeFailure>()),
      );
    });
  });
}

final class _Listener implements MacNoticeListener {
  final heard = <String>[];

  @override
  void clicked(String id) => heard.add(id);

  @override
  void changed(MacNoticeSettings settings) =>
      heard.add('settings ${settings.status}');
}
