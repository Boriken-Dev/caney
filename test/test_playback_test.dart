// TestKeepAwake and TestNowPlaying, as an app's own test uses them: nothing of src/ is imported.
import 'package:caney/playback.dart';
import 'package:caney/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TestKeepAwake', () {
    late TestKeepAwake awake;
    setUp(() => awake = TestKeepAwake());
    tearDown(() => awake.dispose());

    test('says what is held and why', () {
      expect(KeepAwake.available, isTrue);
      expect(awake.held, isEmpty);
      final film = KeepAwake.hold(why: 'A film');
      final book = KeepAwake.hold(why: 'A book');
      expect(awake.held, ['A film', 'A book']);
      expect((film.active.value, book.active.value), (true, true));
      film.release();
      film.release();
      expect(awake.held, ['A book']);
      expect((film.active.value, book.active.value), (false, true));
    });

    test('lets go, as a system may, and takes hold again', () {
      final film = KeepAwake.hold(why: 'A film');
      awake.keeps = false;
      expect(film.active.value, isFalse);
      expect(awake.held, ['A film']);
      final late = KeepAwake.hold(why: 'A book');
      expect(late.active.value, isFalse);
      awake.keeps = true;
      expect((film.active.value, late.active.value), (true, true));
    });

    test('stands for a system with no way', () {
      awake.dispose();
      awake = TestKeepAwake(available: false);
      expect(KeepAwake.available, isFalse);
      final film = KeepAwake.hold(why: 'A film');
      expect(film.active.value, isFalse);
      expect(awake.held, isEmpty);
    });

    test('is one at a time', () {
      expect(TestKeepAwake.new, throwsStateError);
    });

    test('takes away only itself, however often', () {
      awake.dispose();
      final newer = TestKeepAwake();
      awake.dispose();
      expect(TestKeepAwake.new, throwsStateError);
      awake = newer;
    });
  });

  group('TestNowPlaying', () {
    late TestNowPlaying system;
    setUp(() => system = TestNowPlaying());
    tearDown(() => system.dispose());

    test('says what was told to the system', () {
      expect(NowPlaying.available, isTrue);
      expect((system.info, system.keys, system.position), (null, null, null));
      const info = PlayingInfo(title: 'A title', artist: 'A person');
      final keys = PlayingKeys(play: () {});
      NowPlaying.show(info, keys);
      NowPlaying.position(
        at: const Duration(seconds: 3),
        length: const Duration(minutes: 2),
        playing: true,
      );
      expect(system.info, same(info));
      expect(system.keys, same(keys));
      expect(system.position, (
        at: const Duration(seconds: 3),
        length: const Duration(minutes: 2),
        rate: 1.0,
        playing: true,
      ));
      NowPlaying.clear();
      expect((system.info, system.keys, system.position), (null, null, null));
    });

    test('presses the keys the app offers, and no other', () {
      final pressed = <String>[];
      NowPlaying.show(
        const PlayingInfo(title: 'A title'),
        PlayingKeys(
          play: () => pressed.add('play'),
          pause: () => pressed.add('pause'),
          stop: () => pressed.add('stop'),
          next: () => pressed.add('next'),
          previous: () => pressed.add('previous'),
          skip: (by) => pressed.add('skip ${by.inSeconds}'),
          skipForward: const Duration(seconds: 30),
          seek: (to) => pressed.add('seek ${to.inSeconds}'),
        ),
      );
      system
        ..play()
        ..pause()
        ..stop()
        ..next()
        ..previous()
        ..skipBack()
        ..skipForward()
        ..seek(const Duration(seconds: 42));
      expect(pressed, [
        'play',
        'pause',
        'stop',
        'next',
        'previous',
        'skip -10',
        'skip 30',
        'seek 42',
      ]);
      NowPlaying.show(const PlayingInfo(title: 'A title'), const PlayingKeys());
      for (final press in [
        system.play,
        system.pause,
        system.stop,
        system.next,
        system.previous,
        system.skipBack,
        system.skipForward,
        () => system.seek(Duration.zero),
      ]) {
        expect(press, throwsStateError);
      }
      expect(pressed, hasLength(8));
    });

    test('stands for a system with no session', () {
      system.dispose();
      system = TestNowPlaying(available: false);
      expect(NowPlaying.available, isFalse);
      NowPlaying.show(const PlayingInfo(title: 'A title'), const PlayingKeys());
      expect(system.info, isNull);
    });

    test('is one at a time', () {
      expect(TestNowPlaying.new, throwsStateError);
    });

    test('takes away only itself, however often', () {
      system.dispose();
      final newer = TestNowPlaying();
      system.dispose();
      expect(TestNowPlaying.new, throwsStateError);
      system = newer;
    });
  });
}
