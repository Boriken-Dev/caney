// KeepAwake on Android over a stand-in for the plug-in: what is asked of it, and what a hold says of its answers. What the plug-in does
// to the window was tried on a device: tool/android_test/MEASURED.md.
import 'package:caney/playback.dart';
import 'package:caney/src/playback/android_awake.dart';
import 'package:caney/src/playback/keep_awake_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const channel = MethodChannel('caney/awake');
  final asked = <Object?>[];

  /// What the plug-in says of the window.
  Future<void> say(WidgetTester tester, bool active) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('active', active)),
        (_) {},
      );

  void start(WidgetTester tester, {bool plugin = true}) {
    asked.clear();
    debugAwakeSystem = AndroidAwake();
    addTearDown(() => debugAwakeSystem = null);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMessageHandler(channel.name, (message) async {
      // No answer is what a channel without a plug-in gives.
      if (!plugin) return null;
      final call = channel.codec.decodeMethodCall(message);
      expect(call.method, 'hold');
      asked.add(call.arguments);
      return channel.codec.encodeSuccessEnvelope(null);
    });
    addTearDown(() => messenger.setMockMessageHandler(channel.name, null));
  }

  testWidgets('the first hold asks and the last one gives back', (
    tester,
  ) async {
    start(tester);
    final film = KeepAwake.hold(why: 'a film');
    expect(film.active.value, isFalse);
    await say(tester, true);
    expect(film.active.value, isTrue);
    final book = KeepAwake.hold(why: 'a book');
    expect(book.active.value, isTrue);
    film.release();
    expect((film.active.value, book.active.value), (false, true));
    expect(asked, [true]);
    book.release();
    expect(asked, [true, false]);
    // The answer to the first, late: it is of no hold.
    await say(tester, true);
    final next = KeepAwake.hold(why: 'the next film');
    expect(next.active.value, isFalse);
    expect(asked, [true, false, true]);
    await say(tester, true);
    expect(next.active.value, isTrue);
    next.release();
    final last = KeepAwake.hold(why: 'the last film');
    expect(last.active.value, isFalse, reason: 'not asked for yet');
    last.release();
  });

  testWidgets('a hold is not active while the app does not show, nor without '
      'a window', (tester) async {
    start(tester);
    final film = KeepAwake.hold(why: 'a film');
    await say(tester, true);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    for (final (state, active) in [
      (AppLifecycleState.inactive, true),
      (AppLifecycleState.hidden, false),
      (AppLifecycleState.paused, false),
      (AppLifecycleState.resumed, true),
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      expect(film.active.value, active, reason: '$state');
    }
    await say(tester, false);
    expect(film.active.value, isFalse);
    await say(tester, true);
    expect(film.active.value, isTrue);
    film.release();
  });

  testWidgets('without the plug-in nothing throws and nothing is active', (
    tester,
  ) async {
    start(tester, plugin: false);
    final film = KeepAwake.hold(why: 'a film');
    await tester.pump();
    expect(film.active.value, isFalse);
    film.release();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
