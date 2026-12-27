// NowPlaying on Android over a stand-in for the plug-in: what is told to the media session, and which key of the app a pressed one is.
// What the system makes of it was tried on a device: tool/android_test/MEASURED.md.
@TestOn('vm')
library;

import 'package:caney/playback.dart';
import 'package:caney/src/playback/android_playing.dart';
import 'package:caney/src/playback/now_playing_io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const channel = MethodChannel('caney/playing');
  final told = <MethodCall>[];

  void start(WidgetTester tester, {bool plugin = true}) {
    told.clear();
    addTearDown(debugUseSession(AndroidPlaying()));
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMessageHandler(channel.name, (message) async {
      // No answer is what a channel without a plug-in gives.
      if (!plugin) return null;
      told.add(channel.codec.decodeMethodCall(message));
      return channel.codec.encodeSuccessEnvelope(null);
    });
    addTearDown(() => messenger.setMockMessageHandler(channel.name, null));
  }

  Map<Object?, Object?> last(String method) =>
      told.lastWhere((call) => call.method == method).arguments
          as Map<Object?, Object?>;

  Future<void> press(WidgetTester tester, String key, [Object? to]) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(key, to)),
        (_) {},
      );

  testWidgets('a live channel has no length and no place, and next and '
      'previous are its keys', (tester) async {
    start(tester);
    expect(NowPlaying.available, isTrue);
    final pressed = <String>[];
    NowPlaying.show(
      const PlayingInfo(title: 'The news', artist: 'Channel 7'),
      PlayingKeys(
        play: () => pressed.add('play'),
        pause: () => pressed.add('pause'),
        stop: () => pressed.add('stop'),
        next: () => pressed.add('next'),
        previous: () => pressed.add('previous'),
      ),
    );
    NowPlaying.position(at: Duration.zero, length: null, playing: true);
    expect(last('show'), {
      'title': 'The news',
      'artist': 'Channel 7',
      'collection': '',
      'length': -1,
    });
    // Stop, pause, play, previous, next, and the one key for play and pause.
    expect(last('state'), {
      'state': 3,
      'at': -1,
      'rate': 1.0,
      'actions': 1 | 2 | 4 | 16 | 32 | 512,
    });
    for (final key in ['play', 'pause', 'stop', 'next', 'previous']) {
      await press(tester, key);
    }
    // Not offered, and pressed all the same.
    await press(tester, 'back');
    await press(tester, 'seek', 4000);
    expect(pressed, ['play', 'pause', 'stop', 'next', 'previous']);
  });

  testWidgets('a film has a place, counted on to when its words change', (
    tester,
  ) async {
    start(tester);
    final went = <Duration>[];
    final keys = PlayingKeys(
      skip: went.add,
      skipBack: const Duration(seconds: 15),
      skipForward: const Duration(seconds: 30),
      seek: went.add,
    );
    NowPlaying.show(const PlayingInfo(title: 'A film'), keys);
    expect(last('state'), containsPair('state', 0));
    const length = Duration(hours: 2);
    NowPlaying.position(
      at: const Duration(minutes: 10),
      length: length,
      rate: 2,
      playing: true,
    );
    expect(last('show'), containsPair('length', 7200000));
    expect(last('state'), {
      'state': 3,
      'at': 600000,
      'rate': 2.0,
      'actions': 8 | 64 | 256,
    });
    await tester.pump(const Duration(seconds: 5));
    NowPlaying.show(const PlayingInfo(title: 'A film, part two'), keys);
    expect(last('state'), containsPair('at', 610000));
    await tester.pump(const Duration(hours: 2));
    NowPlaying.show(const PlayingInfo(title: 'The end'), keys);
    expect(last('state'), containsPair('at', 7200000));
    await press(tester, 'back');
    await press(tester, 'forward');
    await press(tester, 'seek', 4000);
    expect(went, const [
      Duration(seconds: -15),
      Duration(seconds: 30),
      Duration(seconds: 4),
    ]);
  });

  testWidgets('a place out of the film, and a rate that is none', (
    tester,
  ) async {
    start(tester);
    NowPlaying.show(const PlayingInfo(title: 'A film'), const PlayingKeys());
    const length = Duration(minutes: 1);
    for (final (at, rate, state, place, told) in [
      (const Duration(minutes: 2), 1.0, 3, 60000, 1.0),
      (const Duration(minutes: -2), 1.0, 3, 0, 1.0),
      (Duration.zero, 0.0, 2, 0, 1.0),
      (Duration.zero, double.nan, 3, 0, 1.0),
    ]) {
      NowPlaying.position(at: at, length: length, rate: rate, playing: true);
      expect(last('state'), {
        'state': state,
        'at': place,
        'rate': told,
        'actions': 0,
      });
    }
  });

  testWidgets(
    'pictures of bytes go once, the largest first, an address never',
    (tester) async {
      start(tester);
      final small = Uint8List(10), large = Uint8List(20);
      final info = PlayingInfo(
        title: 'A film',
        pictures: [
          PlayingPicture.bytes(small, type: 'image/png'),
          PlayingPicture.bytes(large, type: 'image/png'),
          PlayingPicture.bytes(Uint8List(30), type: 'image/svg+xml'),
          PlayingPicture.address(Uri.parse('https://tv.test/a?ticket=secret')),
        ],
      );
      NowPlaying.show(info, const PlayingKeys());
      NowPlaying.show(info, const PlayingKeys());
      final pictures = told.where((call) => call.method == 'picture');
      expect(pictures.single.arguments, [large, small]);
      expect(told.map((call) => call.method).take(3), [
        'clear',
        'picture',
        'show',
      ], reason: 'after what a hot restart left');
      expect(told.join(), isNot(contains('secret')));
      NowPlaying.show(const PlayingInfo(title: 'Another'), const PlayingKeys());
      expect(pictures.last.arguments, isEmpty);
    },
  );

  testWidgets('clear ends the session once, and without the plug-in nothing '
      'throws', (tester) async {
    start(tester);
    NowPlaying.clear();
    expect(told, isEmpty);
    NowPlaying.show(const PlayingInfo(title: 'A film'), const PlayingKeys());
    told.clear();
    NowPlaying.clear();
    NowPlaying.clear();
    expect(told.single.method, 'clear');

    start(tester, plugin: false);
    NowPlaying.show(const PlayingInfo(title: 'A film'), const PlayingKeys());
    NowPlaying.clear();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('after clear a position makes no session, and the next item '
      'has nothing of the last', (tester) async {
    start(tester);
    var pressed = 0;
    final info = PlayingInfo(
      title: 'A film',
      pictures: [PlayingPicture.bytes(Uint8List(10), type: 'image/png')],
    );
    NowPlaying.show(info, PlayingKeys(play: () => pressed++));
    NowPlaying.position(
      at: const Duration(minutes: 1),
      length: const Duration(hours: 1),
      playing: true,
    );
    NowPlaying.clear();
    await press(tester, 'play');
    expect(pressed, 0);
    told.clear();
    NowPlaying.position(at: Duration.zero, length: null, playing: false);
    expect(told, isEmpty);
    NowPlaying.clear();
    expect(told, isEmpty);
    NowPlaying.show(info, const PlayingKeys());
    expect(told.map((call) => call.method), ['picture', 'show', 'state']);
    expect(last('show'), containsPair('length', -1));
    expect(last('state'), containsPair('state', 0));
  });
}
