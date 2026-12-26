// The clipboard of every kind on macOS, over a stand-in for caney's plug-in: these run on every platform.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';

import 'package:caney/src/files/clipboard_system.dart';
import 'package:caney/src/files/clipboard_types.dart';
import 'package:caney/src/files/macos_clipboard.dart';
import 'package:caney/src/files/macos_plugin.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

Uint8List? _png(Uint8List tiff) => _bytes('png of ${utf8.decode(tiff)}');

final class _Calls implements MacClipboardCalls {
  bool built = true, takes = true;
  int count = 5, asked = 0, bits = 0;
  Uint8List? parts = Uint8List.fromList([0]);
  Map<MacPart, Uint8List?>? wrote;
  bool? wrotePrivate;
  ({int kinds, int maxBytes, bool alsoPrivate})? query;

  void copied(int bits) {
    count++;
    this.bits = bits;
  }

  @override
  Future<bool> load() async => built;

  @override
  ({int count, int? kinds}) state(int last) {
    asked++;
    return (count: count, kinds: last == count ? null : bits);
  }

  @override
  Uint8List? readParts({
    required int kinds,
    required int maxBytes,
    required bool alsoPrivate,
  }) {
    query = (kinds: kinds, maxBytes: maxBytes, alsoPrivate: alsoPrivate);
    return parts;
  }

  @override
  int writeParts(Uint8List parts, {required bool isPrivate}) {
    if (!takes) return -1;
    wrote = macPartsOf(parts);
    wrotePrivate = isPrivate;
    return ++count;
  }

  @override
  Uint8List? Function(Uint8List tiff) get pngOfTiff => _png;
}

const _all = (
  kinds: {ClipKind.text, ClipKind.html, ClipKind.picture, ClipKind.files},
  maxBytes: 1000,
  alsoPrivate: false,
);

void main() {
  late _Calls calls;
  late MacClipboard clipboard;
  setUp(() => clipboard = MacClipboard(calls = _Calls()));

  testWidgets('a change is told by the count, asked for only while heard', (
    tester,
  ) async {
    final news = <ClipboardNews?>[];
    await tester.pump(const Duration(seconds: 5));
    expect(calls.asked, 0);
    clipboard.onChange = news.add;
    await tester.pump(const Duration(seconds: 2));
    expect(news, isEmpty, reason: 'what was there before is no change');
    calls.copied(1 | 8);
    await tester.pump(const Duration(milliseconds: 600));
    expect(news.single!.kinds, {ClipKind.text, ClipKind.files});
    expect(news.single!.isPrivate, isFalse);
    calls.copied(1 | 16);
    await tester.pump(const Duration(milliseconds: 600));
    expect(news.last!.isPrivate, isTrue);
    clipboard.onChange = null;
    final asked = calls.asked;
    await tester.pump(const Duration(seconds: 5));
    expect(calls.asked, asked);
  });

  testWidgets('a change is told once all its kinds are there', (tester) async {
    final news = <ClipboardNews?>[];
    clipboard.onChange = news.add;
    await tester.pump(const Duration(milliseconds: 460));
    calls.copied(1);
    await tester.pump(const Duration(milliseconds: 80));
    expect(news, isEmpty);
    // The same copy, and the same count.
    calls.bits = 1 | 16;
    await tester.pump(const Duration(milliseconds: 80));
    expect(news, isEmpty);
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      [news.single!.kinds, news.single!.isPrivate],
      [
        {ClipKind.text},
        true,
      ],
    );
    calls.copied(1);
    await tester.pump(const Duration(milliseconds: 330));
    clipboard.onChange = null;
    await tester.pump(const Duration(seconds: 1));
    expect(news, hasLength(1));
  });

  testWidgets('the app\'s own contents are told as nobody\'s', (tester) async {
    final news = <ClipboardNews?>[];
    clipboard.onChange = news.add;
    await tester.pump();
    await clipboard.write(const ClipboardOffer(text: ClipValue('a')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(news, [null]);
    // Text the engine copied for the app.
    calls.copied(1);
    clipboard.copiedByEngine();
    await tester.pump(const Duration(milliseconds: 600));
    expect(news, [null, null]);
    clipboard.onChange = null;
  });

  test('a write has each kind, and its mark', () async {
    expect(
      await clipboard.write(
        ClipboardOffer(
          text: const ClipValue('año'),
          html: const ClipValue('<b>'),
          picture: ClipValue(_bytes('png')),
          files: const ClipValue(['/a b', '/c']),
          isPrivate: true,
        ),
      ),
      isTrue,
    );
    expect(calls.wrote, {
      MacPart.text: _bytes('año'),
      MacPart.html: _bytes('<b>'),
      MacPart.png: _bytes('png'),
      MacPart.paths: _bytes('/a b\u0000/c\u0000'),
    });
    expect(calls.wrotePrivate, isTrue);
    await clipboard.write(const ClipboardOffer(files: ClipValue(['', '/a'])));
    expect(calls.wrote, {MacPart.paths: _bytes('/a\u0000')});
    calls.takes = false;
    expect(
      await clipboard.write(const ClipboardOffer(text: ClipValue('b'))),
      isFalse,
    );
  });

  test('contents for later are said to be unavailable', () async {
    final answer = await WholeClipboard(clipboard).write(
      ClipboardOffer(text: ClipValue.later(() async => 'a')),
      fetchNow: false,
    );
    expect((answer as ClipboardWriteUnavailable).later, {ClipKind.text});
    expect(calls.wrote, isNull);
  });

  test('a read has each kind that is there, a TIFF as a PNG', () async {
    calls.parts = Uint8List.fromList([
      0,
      ...macBytesOf({
        MacPart.text: _bytes('año'),
        MacPart.tiff: _bytes('tiff'),
        MacPart.paths: _bytes('/a/b.txt\u0000'),
      }),
      // HTML left out for its size.
      ...[MacPart.html.index, 1, 0, 0, 0, 0, 0, 0, 0, 0],
    ]);
    final answer = await clipboard.read(_all) as ClipboardRead;
    expect(calls.query, (kinds: 15, maxBytes: 1000, alsoPrivate: false));
    expect(answer.contents.text, 'año');
    expect(answer.contents.picture, _bytes('png of tiff'));
    expect(answer.contents.files.single.path, '/a/b.txt');
    expect(
      [answer.contents.html, answer.tooLarge],
      [
        null,
        {ClipKind.html},
      ],
    );
  });

  test('private contents, no pasteboard, and no plug-in', () async {
    calls.parts = Uint8List.fromList([1]);
    expect(await clipboard.read(_all), isA<ClipboardIsPrivate>());
    calls.parts = null;
    expect(await clipboard.read(_all), isA<ClipboardRefused>());
    calls.built = false;
    expect(await clipboard.read(_all), isA<ClipboardRefused>());
    expect(
      await clipboard.write(const ClipboardOffer(text: ClipValue('b'))),
      isFalse,
    );
  });

  test(
    'what another program copies while contents are fetched stays',
    () async {
      final whole = WholeClipboard(clipboard);
      await whole.read(_all);
      final wrote = await whole.write(
        ClipboardOffer(
          text: ClipValue.later(() async {
            calls.copied(1);
            return 'older';
          }),
        ),
        fetchNow: true,
      );
      expect(wrote, isA<ClipboardWriteRefused>());
      expect(calls.wrote, isNull);
    },
  );

  test('a write of the app\'s own that comes first does not count', () async {
    final whole = WholeClipboard(clipboard);
    final come = Completer<String?>();
    final first = whole.write(
      const ClipboardOffer(text: ClipValue('first')),
      fetchNow: false,
    );
    final last = whole.write(
      ClipboardOffer(text: ClipValue.later(() => come.future)),
      fetchNow: true,
    );
    expect(await first, isA<ClipboardWritten>());
    come.complete('last');
    expect(await last, isA<ClipboardWritten>());
    expect(calls.wrote, {MacPart.text: _bytes('last')});
  });

  test('nor what the engine copied for it before', () async {
    final whole = WholeClipboard(clipboard);
    await whole.read(_all);
    final copied = whole.copyByEngine(() async => calls.copied(1));
    final wrote = whole.write(
      ClipboardOffer(text: ClipValue.later(() async => 'last')),
      fetchNow: true,
    );
    await copied;
    expect(await wrote, isA<ClipboardWritten>());
  });

  group('a read a moment after a copy', () {
    setUp(() {
      calls
        ..copied(1)
        ..parts = Uint8List.fromList([
          0,
          ...macBytesOf({MacPart.text: _bytes('secret')}),
        ]);
    });
    void mark() {
      calls
        ..bits = 1 | 16
        ..parts = Uint8List.fromList([1]);
    }

    test('gives nothing of one whose mark comes later', () async {
      final read = clipboard.read(_all);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      mark();
      expect(await read, isA<ClipboardIsPrivate>());
    });

    test('waits once for a copy, and not after the watch has', () async {
      Future<int> took() async {
        final since = Stopwatch()..start();
        final answer = await clipboard.read(_all);
        expect((answer as ClipboardRead).contents.text, 'secret');
        return since.elapsedMilliseconds;
      }

      expect(await took(), greaterThanOrEqualTo(95));
      final asked = calls.asked;
      await took();
      expect(calls.asked, asked + 1, reason: 'it is not looked at again');
      final told = Completer<void>();
      clipboard.onChange = (_) => told.complete();
      await pumpEventQueue();
      calls.copied(1);
      await told.future;
      clipboard.onChange = null;
      final before = calls.asked;
      await took();
      expect(calls.asked, before + 1);
    });

    test('is refused when it changes again and again', () async {
      final busy = Timer.periodic(
        const Duration(milliseconds: 40),
        (_) => calls.copied(1),
      );
      addTearDown(busy.cancel);
      expect(await clipboard.read(_all), isA<ClipboardRefused>());
    });
  });

  test('a secret is taken back only while the count is its own', () async {
    const offer = ClipboardOffer(text: ClipValue('s'), isPrivate: true);
    await clipboard.write(offer);
    calls.takes = false;
    expect(await clipboard.takeBack(offer), isFalse);
    calls.takes = true;
    expect(await clipboard.takeBack(offer), isTrue);
    expect(calls.wrote, {MacPart.text: isEmpty});
    expect(calls.wrotePrivate, isFalse);

    await clipboard.write(offer);
    calls
      ..copied(1)
      ..wrote = null;
    expect(await clipboard.takeBack(offer), isTrue);
    expect(calls.wrote, isNull);
  });

  test('parts that are not whole are left out', () {
    final whole = macBytesOf({MacPart.text: _bytes('abc')});
    expect(macPartsOf(whole), {MacPart.text: _bytes('abc')});
    expect(macPartsOf(Uint8List.sublistView(whole, 0, 12)), isEmpty);
    expect(macPartsOf(Uint8List.fromList([9, ...whole])), isEmpty);
  });

  test('a pasteboard with no name is a mistake, not the general one', () {
    expect(() => MacPluginCalls(pasteboard: ''), throwsArgumentError);
  });
}
