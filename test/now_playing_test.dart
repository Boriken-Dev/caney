// NowPlaying off the web, where there is nothing to show it on: every call does nothing. What it does in a browser is in
// now_playing_web_test.dart.
@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:caney/playback.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('is not available off the web, and every call does nothing', () {
    expect(NowPlaying.available, isFalse);
    NowPlaying.show(
      PlayingInfo(
        title: 'A title',
        pictures: [
          PlayingPicture.bytes(Uint8List.fromList([1]), type: 'image/png'),
        ],
      ),
      PlayingKeys(play: () => fail('a key was pressed')),
    );
    NowPlaying.position(
      at: const Duration(seconds: 1),
      length: const Duration(seconds: 2),
      playing: true,
    );
    NowPlaying.clear();
  });

  test('an info has a title, and the rest is empty until given', () {
    const info = PlayingInfo(title: 'A title');
    expect((info.title, info.artist, info.collection), ('A title', '', ''));
    expect(info.pictures, isEmpty);
  });

  test('the app says its skip steps; both are ten seconds until it does', () {
    const keys = PlayingKeys();
    expect(keys.skipBack, const Duration(seconds: 10));
    expect(keys.skipForward, const Duration(seconds: 10));
  });

  test('the address of a picture is in no toString: it may carry a ticket', () {
    final picture = PlayingPicture.address(
      Uri.parse('https://example.org/art.png?ticket=s3cret'),
    );
    final info = PlayingInfo(title: 'A title', pictures: [picture]);
    for (final said in ['$picture', '$info', '${info.pictures}']) {
      expect(said, isNot(contains('s3cret')));
      expect(said, isNot(contains('example.org')));
    }
  });
}
