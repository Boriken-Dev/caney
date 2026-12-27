// NowPlaying in a browser, over the browser's own media session: what it is given is read back from the session, and its action
// handlers and position states are noted on their way to the browser, which still refuses what it refuses. A key pressed is its
// handler called. An iframe stands for the window of the app an element moved to; a pop-up is now_playing.mjs's.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:caney/playback.dart';
import 'package:caney/src/playback/now_playing_web.dart'
    show pictureCrossed, pictureGone;
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

const _actions = [
  'play',
  'pause',
  'stop',
  'previoustrack',
  'nexttrack',
  'seekbackward',
  'seekforward',
  'seekto',
];

/// What one window's media session was given, noted on the way to the browser's own.
final class _Session {
  _Session(this.window) : session = window.navigator.mediaSession {
    final object = session as JSObject;
    final handle = object['setActionHandler'] as JSFunction;
    final place = object['setPositionState'] as JSFunction;
    object['setActionHandler'] = ((JSString action, JSFunction? handler) {
      // The browser may refuse, as it refuses an action it does not know.
      handle.callAsFunction(session as JSObject, action, handler);
      handlers[action.toDart] = handler;
    }).toJS;
    object['setPositionState'] = (([JSObject? state]) {
      if (state == null) {
        place.callAsFunction(session as JSObject);
      } else {
        place.callAsFunction(session as JSObject, state);
      }
      positions.add(
        state == null
            ? null
            : (state.dartify()! as Map).cast<String, Object?>(),
      );
    }).toJS;
  }

  final web.Window window;
  final web.MediaSession session;
  final handlers = <String, JSFunction?>{};
  final positions = <Map<String, Object?>?>[];

  /// The actions that have a handler now.
  Set<String> get offered => {
    for (final action in _actions)
      if (handlers[action] != null) action,
  };

  web.MediaMetadata? get metadata => session.metadata;

  // Read property by property: an array of another window is no array of this one.
  List<String> get artwork {
    final images = (metadata! as JSObject)['artwork']! as JSObject;
    final count = (images['length']! as JSNumber).toDartInt;
    return [
      for (var i = 0; i < count; i++)
        ((images['$i']! as JSObject)['src']! as JSString).toDart,
    ];
  }

  void press(String action, [Map<String, Object?> details = const {}]) {
    handlers[action]!.callAsFunction(
      null,
      {'action': action, ...details}.jsify(),
    );
  }

  void restore() {
    final object = session as JSObject;
    object.delete('setActionHandler'.toJS);
    object.delete('setPositionState'.toJS);
  }
}

Future<bool> _reads(String address) async {
  try {
    await web.window.fetch(address.toJS).toDart;
    return true;
  } on Object {
    return false;
  }
}

PlayingInfo _info([String title = 'A title', List<PlayingPicture>? pictures]) =>
    PlayingInfo(
      title: title,
      artist: 'An artist',
      collection: 'A collection',
      pictures: pictures ?? const [],
    );

void main() {
  late _Session page;

  setUp(() => page = _Session(web.window));
  tearDown(() {
    NowPlaying.clear();
    page.restore();
  });

  PlayingKeys all(List<String> pressed) => PlayingKeys(
    play: () => pressed.add('play'),
    pause: () => pressed.add('pause'),
    stop: () => pressed.add('stop'),
    next: () => pressed.add('next'),
    previous: () => pressed.add('previous'),
    skip: (by) => pressed.add('skip ${by.inMilliseconds}'),
    seek: (to) => pressed.add('seek ${to.inMilliseconds}'),
  );

  test('is available, and the session says what plays', () {
    expect(NowPlaying.available, isTrue);
    NowPlaying.show(
      _info('A title', [
        PlayingPicture.address(Uri.parse('https://example.org/art.png')),
      ]),
      const PlayingKeys(),
    );
    final metadata = page.metadata!;
    expect(
      (metadata.title, metadata.artist, metadata.album),
      ('A title', 'An artist', 'A collection'),
    );
    expect(page.artwork, ['https://example.org/art.png']);
  });

  test('every key the app gives has a handler that is it', () {
    final pressed = <String>[];
    NowPlaying.show(_info(), all(pressed));
    expect(page.offered, _actions.toSet());
    for (final action in _actions) {
      page.press(action, {if (action == 'seekto') 'seekTime': 12.5});
    }
    expect(pressed, [
      'play',
      'pause',
      'stop',
      'previous',
      'next',
      'skip -10000',
      'skip 10000',
      'seek 12500',
    ]);
  });

  test('a key not given has no handler, and one that goes is taken off', () {
    NowPlaying.show(_info(), all([]));
    final pressed = <String>[];
    NowPlaying.show(_info(), PlayingKeys(play: () => pressed.add('again')));
    expect(page.offered, {'play'});
    page.press('play');
    expect(pressed, ['again']);
    NowPlaying.show(_info(), const PlayingKeys());
    expect(page.offered, isEmpty);
  });

  test('a skip is by the app\'s steps, not the browser\'s offset', () {
    final skipped = <Duration>[];
    NowPlaying.show(
      _info(),
      PlayingKeys(
        skip: skipped.add,
        skipForward: const Duration(seconds: 30),
        skipBack: const Duration(seconds: 7),
      ),
    );
    page.press('seekbackward', {'seekOffset': 99});
    page.press('seekforward', {'seekOffset': 99});
    expect(skipped, const [Duration(seconds: -7), Duration(seconds: 30)]);
  });

  test('a position is told with its length, rate and state', () {
    NowPlaying.show(_info(), const PlayingKeys());
    NowPlaying.position(
      at: const Duration(milliseconds: 1500),
      length: const Duration(seconds: 60),
      rate: 1.5,
      playing: true,
    );
    expect(page.positions.last, {
      'duration': 60,
      'position': 1.5,
      'playbackRate': 1.5,
    });
    expect(page.session.playbackState, 'playing');
    NowPlaying.position(
      at: const Duration(seconds: 2),
      length: const Duration(seconds: 60),
      playing: false,
    );
    expect(page.session.playbackState, 'paused');
  });

  test('no position a browser would refuse throws', () {
    NowPlaying.show(_info(), const PlayingKeys());
    const minute = Duration(seconds: 60);
    void say(Duration at, Duration? length, [double rate = 1]) =>
        NowPlaying.position(at: at, length: length, rate: rate, playing: true);

    // A length that says nothing: no position is shown.
    for (final length in [null, Duration.zero, const Duration(seconds: -1)]) {
      say(const Duration(seconds: 5), length);
      expect(page.positions.last, isNull, reason: '$length');
    }
    say(const Duration(seconds: 61), minute);
    expect(page.positions.last!['position'], 60);
    say(const Duration(seconds: -1), minute);
    expect(page.positions.last!['position'], 0);
    for (final rate in [double.nan, double.infinity]) {
      say(const Duration(seconds: 1), minute, rate);
      expect(page.positions.last!['playbackRate'], 1, reason: '$rate');
      expect(page.session.playbackState, 'playing');
    }
    // A picture that stands still is told as paused: the browser takes no rate of 0.
    say(const Duration(seconds: 1), minute, 0);
    expect(page.positions.last!['playbackRate'], 1);
    expect(page.session.playbackState, 'paused');
    say(const Duration(seconds: 1), minute, -2);
    expect(page.positions.last!['playbackRate'], -2);
  });

  test('caney makes the address of a picture of bytes, and frees it', () async {
    final bytes = Uint8List.fromList([137, 80, 78, 71]);
    final picture = PlayingPicture.bytes(bytes, type: 'image/png');
    NowPlaying.show(_info('One', [picture]), const PlayingKeys());
    final first = page.artwork.single;
    expect(first, startsWith('blob:'));
    expect(page.metadata!.artwork.toDart.single.type, 'image/png');
    expect(await _reads(first), isTrue);

    // The same bytes again, with other keys: the address stays.
    NowPlaying.show(_info('One', [picture]), PlayingKeys(play: () {}));
    expect(page.artwork.single, first);
    expect(await _reads(first), isTrue);

    NowPlaying.show(
      _info('Two', [
        PlayingPicture.bytes(Uint8List.fromList([1, 2]), type: 'image/png'),
      ]),
      const PlayingKeys(),
    );
    final second = page.artwork.single;
    expect(second, isNot(first));
    expect(await _reads(first), isFalse);
    expect(await _reads(second), isTrue);

    NowPlaying.clear();
    expect(await _reads(second), isFalse);
  });

  test('a picture the browser refuses is left out, alone', () {
    NowPlaying.show(
      _info('Some', [
        PlayingPicture.address(Uri.parse('https://example.org/one.png')),
        // A port past 65535: a browser takes it for no address.
        PlayingPicture.address(
          Uri(scheme: 'http', host: 'example.org', port: 99999),
        ),
        PlayingPicture.bytes(Uint8List.fromList([1]), type: 'image/png'),
      ]),
      const PlayingKeys(),
    );
    expect(page.metadata!.title, 'Some');
    expect(page.artwork, hasLength(2));
    expect(page.artwork.first, 'https://example.org/one.png');
    expect(page.artwork.last, startsWith('blob:'));
  });

  test('clear takes off the words, the keys, the state and the position', () {
    NowPlaying.show(_info(), all([]));
    NowPlaying.position(
      at: Duration.zero,
      length: const Duration(seconds: 9),
      playing: true,
    );
    NowPlaying.clear();
    expect(page.metadata, isNull);
    expect(page.offered, isEmpty);
    expect(page.session.playbackState, 'none');
    expect(page.positions.last, isNull);
  });

  group('the session follows the element to another window', () {
    late web.HTMLIFrameElement frame;
    late _Session window;
    late web.Element element;

    setUp(() {
      frame = web.document.createElement('iframe') as web.HTMLIFrameElement;
      web.document.body!.append(frame);
      window = _Session(frame.contentWindow!);
      element = web.document.createElement('video');
      web.document.body!.append(element);
    });
    tearDown(() {
      NowPlaying.clear();
      pictureGone(element);
      element.remove();
      frame.remove();
    });

    void move(web.Element what, web.Document to) {
      to.body!.append(what);
      pictureCrossed(what);
    }

    test('what is shown goes with it, and comes back with it', () async {
      final pressed = <String>[];
      final picture = PlayingPicture.bytes(
        Uint8List.fromList([137, 80]),
        type: 'image/png',
      );
      NowPlaying.show(_info('Moving', [picture]), all(pressed));
      NowPlaying.position(
        at: const Duration(seconds: 1),
        length: const Duration(seconds: 60),
        playing: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 120));

      move(element, window.window.document);
      expect(window.metadata!.title, 'Moving');
      expect(window.artwork.single, startsWith('blob:'));
      expect(window.offered, _actions.toSet());
      expect(window.session.playbackState, 'playing');
      // Where it was, and the time played since it was said.
      expect(window.positions.last!['position']! as num, greaterThan(1.05));
      expect(window.positions.last!['position']! as num, lessThan(3));
      expect(page.metadata, isNull);
      expect(page.offered, isEmpty);
      expect(page.session.playbackState, 'none');

      // Shown again while it is there: the window's session has it.
      NowPlaying.show(_info('There'), PlayingKeys(pause: () {}));
      expect(window.metadata!.title, 'There');
      expect(window.offered, {'pause'});
      expect(page.metadata, isNull);

      move(element, web.document);
      expect(page.metadata!.title, 'There');
      expect(page.offered, {'pause'});
      expect(window.metadata, isNull);
      expect(window.offered, isEmpty);
    });

    test('shown after the element is there, it is shown there', () {
      move(element, window.window.document);
      NowPlaying.show(_info('Later'), const PlayingKeys());
      expect(window.metadata!.title, 'Later');
      expect(page.metadata, isNull);
    });

    test('another element that comes to the page takes nothing along', () {
      final other = web.document.createElement('video');
      move(element, window.window.document);
      NowPlaying.show(_info('Stays'), const PlayingKeys());
      web.document.body!.append(other);
      pictureCrossed(other);
      expect(window.metadata!.title, 'Stays');
      expect(page.metadata, isNull);
      pictureGone(other);
      expect(window.metadata!.title, 'Stays');
      other.remove();
    });

    test('of several elements out, the last still out has it', () {
      final otherFrame =
          web.document.createElement('iframe') as web.HTMLIFrameElement;
      web.document.body!.append(otherFrame);
      final otherWindow = _Session(otherFrame.contentWindow!);
      final other = web.document.createElement('video');
      web.document.body!.append(other);
      addTearDown(() {
        pictureGone(other);
        other.remove();
        otherFrame.remove();
      });
      NowPlaying.show(_info('Two'), const PlayingKeys());

      move(element, window.window.document);
      move(other, otherWindow.window.document);
      expect(otherWindow.metadata!.title, 'Two');
      expect(window.metadata, isNull);
      move(other, web.document);
      expect(window.metadata!.title, 'Two');
      expect(page.metadata, isNull);

      // The first to leave comes back first: the session stays with the other.
      move(other, otherWindow.window.document);
      move(element, web.document);
      expect(otherWindow.metadata!.title, 'Two');
      expect(page.metadata, isNull);
      pictureGone(other);
      expect(page.metadata!.title, 'Two');
      expect(otherWindow.metadata, isNull);
    });

    test('a host disposed leaves the session to the page', () {
      move(element, window.window.document);
      NowPlaying.show(_info('Gone'), const PlayingKeys());
      pictureGone(element);
      expect(page.metadata!.title, 'Gone');
      expect(window.metadata, isNull);
    });

    test('with nothing shown, a move touches no session', () {
      page.session.metadata = web.MediaMetadata(
        web.MediaMetadataInit(title: 'The app\'s own'),
      );
      move(element, window.window.document);
      move(element, web.document);
      expect(page.metadata!.title, 'The app\'s own');
      expect(page.handlers, isEmpty);
      page.session.metadata = null;
    });
  });
}
