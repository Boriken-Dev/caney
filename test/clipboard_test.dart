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

final class _System implements ClipboardSystem {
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

  @override
  set onChange(void Function(ClipboardNews? news)? told) => this.told = told;

  @override
  Future<ClipboardAnswer> read(ClipboardQuery query) async {
    reads++;
    if (fails) throw StateError('broken');
    return const ClipboardRead(ClipboardContents(text: 'theirs'));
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
          // A browser fetches it itself, with the click still counting.
          expect(
            [fetched, wrote.later],
            [
              0,
              {ClipKind.picture},
            ],
          );
        }
      });
    }

    test('nothing fetched is a refusal, and the clipboard is left', () async {
      final system = _System(later: LaterContents.never);
      final answer = await WholeClipboard(system).write(
        ClipboardOffer(text: ClipValue.later(() async => null)),
        fetchNow: true,
      );
      expect(answer, isA<ClipboardWriteRefused>());
      expect(system.wrote, isEmpty);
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
