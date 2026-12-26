// The clipboard of every kind: the rules that are the same on every system, over stand-ins, and `TestDesktopFiles` as an app uses it.
@TestOn('vm')
library;

import 'dart:async';

import 'package:caney/src/files/clipboard_system.dart';
import 'package:caney/testing.dart';
import 'package:caney/window_files.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final class _System extends ClipboardSystem {
  _System({
    this.tells = true,
    this.neverTaken = const {},
    this.later = LaterContents.pasted,
  });

  @override
  final bool tells;
  @override
  final Set<ClipKind> neverTaken;
  @override
  final LaterContents later;

  void Function(ClipboardNews?)? told;
  final wrote = <ClipboardOffer>[];
  int reads = 0;
  bool takes = true, fails = false;

  @override
  ClipboardOffer? held;

  /// What the app copies while a read waits for the system, and what the system says then.
  ClipboardOffer? copiedMeanwhile;
  ClipboardAnswer says = const ClipboardRead(ClipboardContents(text: 'theirs'));

  bool changed = false;
  int engine = 0;

  @override
  Future<ClipboardNote> noteChanges() async {
    changed = false;
    noted++;
    return ClipboardNote(() async => changed, end: () => noted--);
  }

  int noted = 0;

  @override
  void copiedByEngine() => engine++;

  @override
  set onChange(void Function(ClipboardNews? news)? told) => this.told = told;

  @override
  Future<ClipboardAnswer> read(ClipboardQuery query) async {
    reads++;
    if (fails) throw StateError('broken');
    held = copiedMeanwhile;
    return says;
  }

  @override
  Future<bool> write(ClipboardOffer offer) async {
    if (fails) throw StateError('broken');
    wrote.add(offer);
    return takes;
  }
}

const _all = (
  kinds: {ClipKind.text, ClipKind.html, ClipKind.picture, ClipKind.files},
  maxBytes: 1000,
  alsoPrivate: false,
);

Future<BuildContext> _context(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  return tester.element(find.byType(SizedBox));
}

void main() {
  group('the watch', () {
    test('nothing is watched before the first listener or after the last', () {
      final system = _System();
      final watch = WholeClipboard(system).watch;
      expect(system.told, isNull);
      void a() {}
      void b() {}
      watch
        ..addListener(a)
        ..addListener(b)
        ..removeListener(a);
      expect(system.told, isNotNull);
      watch.removeListener(b);
      expect(system.told, isNull);
    });

    test('each change of others is told, the app\'s own as nobody\'s', () {
      final system = _System();
      final watch = WholeClipboard(system).watch;
      final seen = <ClipboardNews?>[];
      watch.addListener(() => seen.add(watch.value));
      const news = ClipboardNews(kinds: {ClipKind.text}, isPrivate: false);
      system.told!(null);
      expect(seen, isEmpty, reason: 'nothing of others was there');
      system.told!(news);
      system.told!(news);
      system.told!(null);
      expect(seen, [news, news, null]);
    });

    test('where a system tells nothing it is not asked', () {
      final system = _System(tells: false);
      final watch = WholeClipboard(system).watch..addListener(() {});
      expect(watch.available, isFalse);
      expect(system.told, isNull);
    });
  });

  test(
    'what is fetched first is there before a paste, or not at all',
    () async {
      final system = _System();
      final clipboard = WholeClipboard(system);
      ClipboardOffer? there;
      var wanted = true;
      Future<ClipboardWriteAnswer> write(Future<String?> Function() fetch) =>
          clipboard.write(
            ClipboardOffer(text: ClipValue.later(fetch)),
            fetchNow: true,
            fetchFirst: true,
            wanted: () => wanted,
            onThere: (offer) => there = offer,
          );
      await write(() async => 'a');
      expect(there, same(system.wrote.single));
      expect(there!.text!.value, 'a');
      there = null;
      final refused = await write(() async {
        system.changed = true;
        return 'b';
      });
      expect(refused, isA<ClipboardWriteRefused>());
      expect([there, system.wrote.length], [null, 1]);
      await write(() async => null);
      final late = await write(() async {
        wanted = false;
        return 'c';
      });
      expect(late, isA<ClipboardWriteRefused>());
      expect([there, system.wrote.length, system.noted], [null, 1, 0]);
    },
  );

  group('a write', () {
    Future<Uint8List?> later() async => Uint8List(3);

    test('an offer that holds nothing is the caller\'s mistake', () {
      expect(
        () =>
            WholeClipboard(_System())
                .write(const ClipboardOffer(), fetchNow: false),
        throwsArgumentError,
      );
    });

    test('what a system never takes is said, and nothing written', () async {
      final system = _System(neverTaken: {ClipKind.files});
      final answer = await WholeClipboard(system).write(
        const ClipboardOffer(text: ClipValue('a'), files: ClipValue(['/f'])),
        fetchNow: true,
      );
      expect((answer as ClipboardWriteUnavailable).kinds, {ClipKind.files});
      expect(system.wrote, isEmpty);
    });

    for (final when in [LaterContents.never, LaterContents.written]) {
      test('contents for later are not fetched in secret ($when)', () async {
        var fetched = 0;
        final system = _System(later: when);
        final clipboard = WholeClipboard(system);
        final offer = ClipboardOffer(
          text: const ClipValue('a'),
          picture: ClipValue.later(() {
            fetched++;
            return later();
          }),
        );
        final answer = await clipboard.write(offer, fetchNow: false);
        expect((answer as ClipboardWriteUnavailable).later, {ClipKind.picture});
        expect([fetched, system.wrote], [0, isEmpty]);

        final now = await clipboard.write(offer, fetchNow: true);
        expect((now as ClipboardWritten).fetchedNow, {ClipKind.picture});
        final wrote = system.wrote.single;
        if (when == LaterContents.never) {
          expect(wrote.picture!.value, hasLength(3));
        } else {
          // A browser fetches it itself, with the click still counting; once in all.
          await wrote.picture!.fetch!();
          expect(
            [fetched, wrote.later],
            [
              1,
              {ClipKind.picture},
            ],
          );
        }
      });
    }

    test('what was read stays, whatever the app copied meanwhile', () async {
      for (final isPrivate in [false, true]) {
        final system = _System()
          ..copiedMeanwhile = ClipboardOffer(
            text: const ClipValue('newer'),
            isPrivate: isPrivate,
          );
        final answer = await WholeClipboard(system)
            .read((kinds: _all.kinds, maxBytes: 1000, alsoPrivate: true));
        expect((answer as ClipboardRead).contents.text, 'theirs');
      }
    });

    test('the app\'s own that landed as it was read is no refusal', () async {
      for (final says in [
        const ClipboardIsPrivate(),
        const ClipboardRefused(),
      ]) {
        final system = _System()
          ..says = says
          ..copiedMeanwhile = const ClipboardOffer(text: ClipValue('own'));
        final answer = await WholeClipboard(system).read(_all);
        expect((answer as ClipboardRead).contents.text, 'own');
      }
    });

    test('nothing fetched is a refusal, and the clipboard is left', () async {
      final system = _System(later: LaterContents.never);
      final answer = await WholeClipboard(system).write(
        ClipboardOffer(text: ClipValue.later(() async => null)),
        fetchNow: true,
      );
      expect(answer, isA<ClipboardWriteRefused>());
      expect(system.wrote, isEmpty);
    });

    for (final (who, copy) in [
      (
        'the app',
        (_System system, WholeClipboard clipboard) => clipboard.write(
          const ClipboardOffer(text: ClipValue('newer')),
          fetchNow: false,
        ),
      ),
      (
        'copyText',
        (_System system, WholeClipboard clipboard) =>
            clipboard.copyByEngine(() async {}),
      ),
      (
        'another program',
        (_System system, WholeClipboard clipboard) async =>
            system.changed = true,
      ),
    ]) {
      test('what $who copies while contents are fetched stays', () async {
        final system = _System(later: LaterContents.never);
        final clipboard = WholeClipboard(system);
        final come = Completer<String?>();
        final slow = clipboard.write(
          ClipboardOffer(text: ClipValue.later(() => come.future)),
          fetchNow: true,
        );
        await pumpEventQueue();
        await copy(system, clipboard);
        come.complete('older');
        expect(await slow, isA<ClipboardWriteRefused>());
        expect([
          for (final offer in system.wrote) offer.text!.value,
        ], isNot(contains('older')));
      });
    }

    test('a copyText not awaited comes before the write after it', () async {
      final system = _System(later: LaterContents.never);
      final clipboard = WholeClipboard(system);
      final engine = Completer<void>();
      final copied = clipboard.copyByEngine(() {
        // Somebody else's as far as the system tells, until the engine has answered.
        system.changed = true;
        return engine.future;
      });
      final wrote = clipboard.write(
        ClipboardOffer(text: ClipValue.later(() async => 'last')),
        fetchNow: true,
      );
      await pumpEventQueue();
      expect(system.wrote, isEmpty);
      engine.complete();
      expect(await wrote, isA<ClipboardWritten>());
      await copied;
      expect(system.engine, 1);
    });

    test('a copyText that fails holds up nothing', () async {
      final system = _System();
      final clipboard = WholeClipboard(system);
      final copied = clipboard.copyByEngine(
        () async => throw PlatformException(code: 'held'),
      );
      final wrote = clipboard.write(
        const ClipboardOffer(text: ClipValue('a')),
        fetchNow: false,
      );
      await expectLater(copied, throwsA(isA<PlatformException>()));
      expect(await wrote, isA<ClipboardWritten>());
      expect(system.engine, 0);
    });

    test('a kind a browser got nothing for is not told as fetched', () async {
      final clipboard = WholeClipboard(_System(later: LaterContents.written));
      final wrote = await clipboard.write(
        ClipboardOffer(
          text: ClipValue.later(() async => 'a'),
          html: ClipValue.later(() async => null),
        ),
        fetchNow: true,
      );
      expect((wrote as ClipboardWritten).fetchedNow, {ClipKind.text});
    });

    test(
      'contents for later are fetched once, and an error is reported',
      () async {
        var fetched = 0;
        final system = _System();
        await WholeClipboard(system).write(
          ClipboardOffer(
            text: ClipValue.later(() async {
              fetched++;
              return 'late';
            }),
            html: ClipValue.later(() async => throw StateError('gone')),
            isPrivate: true,
          ),
          fetchNow: false,
        );
        final wrote = system.wrote.single;
        expect(fetched, 0);
        expect(
          [await wrote.text!.fetch!(), await wrote.text!.fetch!()],
          ['late', 'late'],
        );
        expect([fetched, wrote.isPrivate], [1, true]);
        final errors = <Object>[];
        final before = FlutterError.onError;
        FlutterError.onError = (details) => errors.add(details.exception);
        expect(await wrote.html!.fetch!(), isNull);
        FlutterError.onError = before;
        expect(errors, [isStateError]);
      },
    );

    test('a system that fails is a refusal', () async {
      final before = FlutterError.onError;
      FlutterError.onError = (_) {};
      final clipboard = WholeClipboard(_System()..fails = true);
      final wrote = await clipboard.write(
        const ClipboardOffer(text: ClipValue('a')),
        fetchNow: false,
      );
      final read = await clipboard.read(_all);
      FlutterError.onError = before;
      expect(wrote, isA<ClipboardWriteRefused>());
      expect(read, isA<ClipboardRefused>());
    });
  });

  group('the app\'s own contents', () {
    test('are read from the app, not from the system', () async {
      final system = _System()
        ..held = ClipboardOffer(
          text: ClipValue.later(() async => 'mine'),
          html: ClipValue('<b>${'x' * 1000}'),
        );
      final answer = await WholeClipboard(system).read(_all) as ClipboardRead;
      expect(system.reads, 0);
      expect(answer.contents.text, 'mine');
      expect(
        [answer.contents.html, answer.tooLarge],
        [
          null,
          {ClipKind.html},
        ],
      );
    });

    test('that are private are read only when asked for', () async {
      final clipboard = WholeClipboard(
        _System()
          ..held = const ClipboardOffer(text: ClipValue('s'), isPrivate: true),
      );
      expect(await clipboard.read(_all), isA<ClipboardIsPrivate>());
      final answer = await clipboard.read((
        kinds: _all.kinds,
        maxBytes: 1000,
        alsoPrivate: true,
      ));
      expect((answer as ClipboardRead).contents.text, 's');
    });
  });

  group('an app\'s test', () {
    testWidgets('has no clipboard without a stand-in', (tester) async {
      final context = await _context(tester);
      expect(clipboardWatch.available, isFalse);
      clipboardWatch.addListener(() {});
      expect(await readClipboard(context), isA<ClipboardRefused>());
      expect(
        await writeClipboard(
          context,
          const ClipboardOffer(text: ClipValue('a')),
        ),
        isA<ClipboardWriteUnavailable>(),
      );
      expect(await clipboardFiles(context), isEmpty);
    });

    testWidgets('another program copies: told, and read', (tester) async {
      final files = TestDesktopFiles();
      addTearDown(files.dispose);
      final context = await _context(tester);
      final news = <ClipboardNews?>[];
      void hear() => news.add(clipboardWatch.value);
      clipboardWatch.addListener(hear);
      addTearDown(() => clipboardWatch.removeListener(hear));

      files.copy(paths: ['/a/b.txt'], text: 'b.txt', html: '<i>b</i>');
      expect(news.single!.kinds, {
        ClipKind.text,
        ClipKind.html,
        ClipKind.files,
      });
      expect(news.single!.isPrivate, isFalse);
      final read = await readClipboard(context) as ClipboardRead;
      expect(read.contents.text, 'b.txt');
      expect(read.contents.html, '<i>b</i>');
      expect(read.contents.files.single.path, '/a/b.txt');

      files.copy(text: 'hunter2', isPrivate: true);
      expect(news.last!.isPrivate, isTrue);
      expect(await readClipboard(context), isA<ClipboardIsPrivate>());
      final asked = await readClipboard(context, alsoPrivate: true);
      expect((asked as ClipboardRead).contents.text, 'hunter2');

      files.clipboardHeld = true;
      expect(await readClipboard(context), isA<ClipboardRefused>());
    });

    testWidgets('two clipboards linked by an app do not answer each other', (
      tester,
    ) async {
      final files = TestDesktopFiles();
      addTearDown(files.dispose);
      final context = await _context(tester);
      final sent = <Set<ClipKind>?>[];
      // The app sends what others copy, and writes what comes from the other side.
      void forward() {
        if (clipboardWatch.value case final news?) sent.add(news.kinds);
      }

      clipboardWatch.addListener(forward);
      addTearDown(() => clipboardWatch.removeListener(forward));
      files.copy(text: 'here');
      expect(sent, hasLength(1));
      await writeClipboard(
        context,
        ClipboardOffer(
          text: const ClipValue('there'),
          picture: ClipValue.later(() async => Uint8List(2)),
        ),
      );
      expect(sent, hasLength(1));
      expect(files.written!.text!.value, 'there');
      expect(await files.written!.picture!.fetch!(), hasLength(2));
      files.copy();
      expect(files.written, isNull);
    });

    testWidgets('the answers of macOS', (tester) async {
      final files = TestDesktopFiles(clipboardLike: TestClipboard.macOS);
      addTearDown(files.dispose);
      final context = await _context(tester);
      final offer = ClipboardOffer(
        text: ClipValue.later(() async => 'late'),
        files: const ClipValue(['/a']),
      );
      final refused = await writeClipboard(context, offer);
      expect((refused as ClipboardWriteUnavailable).later, {ClipKind.text});
      expect([refused.kinds, files.written], [isEmpty, isNull]);
      final now = await writeClipboard(context, offer, fetchNow: true);
      expect((now as ClipboardWritten).fetchedNow, {ClipKind.text});
      expect(files.written!.text!.value, 'late');
      expect(files.written!.files!.value, ['/a']);
    });

    testWidgets('the answers of a browser', (tester) async {
      final files = TestDesktopFiles(clipboardLike: TestClipboard.browser);
      addTearDown(files.dispose);
      final context = await _context(tester);
      final news = <ClipboardNews?>[];
      void hear() => news.add(clipboardWatch.value);
      clipboardWatch.addListener(hear);
      addTearDown(() => clipboardWatch.removeListener(hear));
      files.copy(text: 'a', paths: ['/a'], isPrivate: true);
      expect(
        [news.single!.kinds, news.single!.isPrivate],
        [
          {ClipKind.text},
          null,
        ],
      );
      final read = await readClipboard(context) as ClipboardRead;
      expect(
        [read.contents.kinds, read.contents.isPrivate],
        [
          {ClipKind.text},
          null,
        ],
      );
      final never = await writeClipboard(
        context,
        const ClipboardOffer(files: ClipValue(['/a'])),
        fetchNow: true,
      );
      expect((never as ClipboardWriteUnavailable).kinds, {ClipKind.files});
      final now = await writeClipboard(
        context,
        ClipboardOffer(
          text: ClipValue.later(() async => 'late'),
          html: ClipValue.later(() async => null),
          isPrivate: true,
        ),
        fetchNow: true,
      );
      expect((now as ClipboardWritten).fetchedNow, {ClipKind.text});
      expect(files.written!.kinds, {ClipKind.text});
      final own = await readClipboard(context) as ClipboardRead;
      expect([own.contents.text, own.contents.isPrivate], ['late', null]);
    });

    testWidgets('a read that nothing answers ends', (tester) async {
      final files = TestDesktopFiles();
      addTearDown(files.dispose);
      final context = await _context(tester);
      await writeClipboard(
        context,
        ClipboardOffer(text: ClipValue.later(() => Completer<String>().future)),
      );
      final read = readClipboard(context);
      await tester.pump(const Duration(seconds: 6));
      expect(await read, isA<ClipboardUnanswered>());
    });
  });
}
