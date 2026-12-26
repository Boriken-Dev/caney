// The clipboard of every kind on Windows, over stand-ins for its calls: nothing here touches a clipboard. The last group runs the
// clipboard's own thread, with a window nobody sees, on Windows alone.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io' show Platform, sleep;
import 'dart:isolate';

import 'package:caney/src/files/clipboard.dart';
import 'package:caney/src/files/clipboard_types.dart';
import 'package:caney/src/files/dib_png.dart';
import 'package:caney/src/files/hdrop.dart';
import 'package:caney/src/files/secret_clearing.dart';
import 'package:caney/src/files/win32_clipboard.dart';
import 'package:caney/src/files/win32_clipboard_owner.dart';
import 'package:caney/src/files/win32_clipboard_thread.dart';
import 'package:caney/src/files/win32_files.dart' show WindowEnd, windowAnswers;
import 'package:caney/src/files/win32_formats.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

const _names = [
  htmlFormat,
  pngFormatName,
  excludeFromMonitors,
  viewerIgnore,
  mayBeInHistory,
  mayBeUploaded,
];

int _named(String name) => 0xC000 + _names.indexOf(name);

// The clipboard as a read sees it.
final class _Reads implements WholeClipboardCalls {
  _Reads(this.formats);

  final Map<int, Uint8List> formats;
  int busy = 0, opened = 0, closed = 0;
  final taken = <int>[];

  @override
  int owner = 0;

  @override
  int sequence = 1;

  int emptied = 0;

  @override
  bool empty() {
    emptied++;
    return true;
  }

  @override
  bool ownerAnswers = true;

  /// Whether [owner] is a window of this process, as after Flutter's own copy.
  bool ownerIsApp = false;

  @override
  bool openAway() => _open();

  @override
  int named(String name) => _named(name);
  @override
  int get pngFormat => _named(pngFormatName);
  // The thread of a read has no active window, and the app's own contents are not opened without one on the app's thread.
  @override
  bool open() => !ownerIsApp && _open();

  bool _open() {
    if (busy-- > 0) return false;
    opened++;
    return true;
  }

  @override
  void close() => closed++;
  @override
  void wait() {}
  @override
  bool available(int format) => formats.containsKey(format);
  @override
  bool textNotEmpty() => true;
  @override
  int size(int format) => formats[format]?.length ?? 0;
  @override
  Uint8List? data(int format) {
    taken.add(format);
    return formats[format];
  }

  @override
  String narrow(Uint8List bytes) => String.fromCharCodes(bytes);
}

// The clipboard as its owner's window sees it. A block is a number.
final class _Owner implements ClipboardOwnerCalls {
  _Owner({this.formats = const {}});

  Set<int> formats;
  final words = <int, int>{};
  int busy = 0;
  bool empties = true, takes = true;

  /// The clipboard's number as somebody else changed it last.
  @override
  int sequence = 0;

  /// Runs when the clipboard is tried and held: another program copies.
  void Function()? onBusy;
  final log = <String>[];
  void Function()? onEmpty;

  @override
  bool isOwn = false;
  @override
  bool owns = true;
  @override
  bool openedByApp = false;

  @override
  int named(String name) => _named(name);
  @override
  bool open() {
    final open = busy-- <= 0;
    log.add(open ? 'open' : 'busy');
    if (!open) onBusy?.call();
    return open;
  }

  @override
  bool changedSince(int sequence) => this.sequence != sequence;

  @override
  bool empty() {
    log.add('empty');
    onEmpty?.call();
    return empties;
  }

  @override
  bool put(int format, int block) {
    log.add('put $format $block');
    return takes;
  }

  @override
  void close() => log.add('close');
  @override
  void wait() {}
  @override
  void free(int block) => log.add('free $block');
  @override
  bool available(int format) => formats.contains(format);
  @override
  int? firstWord(int format) => words[format];
}

ClipboardOwner _ownerOf(
  _Owner calls, {
  List<ClipboardNews?>? news,
  List<int>? lost,
  int Function(int generation, int format)? fetch,
}) => ClipboardOwner(
  calls,
  onNews: (it) => news?.add(it),
  onLost: (it) => lost?.add(it),
  fetch: fetch ?? (_, _) => 0,
);

final class _Thread implements ClipboardThread {
  _Thread(this.start);

  final Future<Uint8List?> Function(int generation, int format) start;
  final wrote = <(int, List<(int, Uint8List?)>)>[];
  final since = <int>[];
  final watched = <bool>[];
  bool takes = true, ended = false;
  Completer<void>? hold;

  @override
  int get window => 77;
  @override
  int? number = 9;
  @override
  void watch(bool on) => watched.add(on);
  @override
  Future<bool> write(
    int generation,
    List<(int, Uint8List?)> formats, {
    required int since,
  }) async {
    await hold?.future;
    this.since.add(since);
    wrote.add((generation, formats));
    return takes;
  }

  final cleared = <int>[];

  @override
  Future<bool> clear(int generation) async {
    cleared.add(generation);
    return takes;
  }

  @override
  void end() => ended = true;
}

const _query = (
  kinds: {ClipKind.text, ClipKind.html, ClipKind.picture, ClipKind.files},
  maxBytes: 100000,
  alsoPrivate: false,
);

const _asked = (
  kinds: {ClipKind.text, ClipKind.html, ClipKind.picture, ClipKind.files},
  maxBytes: 100000,
  alsoPrivate: true,
);

final _png = encodePng(1, 1, Uint8List.fromList([1, 2, 3, 255]));

void main() {
  group('the formats', () {
    test('text ends at its zero', () {
      expect(textOfWide(wideText('año 日')), 'año 日');
      expect(textOfWide(Uint8List.fromList([97, 0, 0, 0, 98, 0])), 'a');
      expect(textOfWide(Uint8List.fromList([97])), '');
    });

    test('HTML has a header whose numbers count bytes', () {
      const html = '<b>año 日</b>';
      final block = htmlBlockOf(html);
      final header = latin1.decode(block.sublist(0, 110));
      int number(String name) =>
          int.parse(RegExp('$name:(\\d+)').firstMatch(header)!.group(1)!);
      String part(String name) =>
          utf8.decode(block.sublist(number('Start$name'), number('End$name')));
      expect(part('Fragment'), html);
      expect(part('HTML'), startsWith('<html>'));
      expect(part('HTML'), endsWith('</html>'));
      expect(block.last, 0);
      expect(htmlOfBlock(block), part('HTML'));
    });

    test('HTML that has the marks is put there as it is', () {
      const html = '<html>x<!--StartFragment-->y<!--EndFragment-->z</html>';
      expect(htmlOfBlock(htmlBlockOf(html)), html);
    });

    test('a header that lies gives nothing of outside the block', () {
      Uint8List block(String text) => Uint8List.fromList(latin1.encode(text));
      expect(
        htmlOfBlock(block('StartHTML:0000000005\r\nEndHTML:9999999999\r\nabc')),
        isNull,
      );
      expect(
        htmlOfBlock(block('StartHTML:0000000040\r\nEndHTML:0000000010\r\n')),
        isNull,
      );
      expect(htmlOfBlock(block('<b>no header</b>')), isNull);
      expect(htmlOfBlock(Uint8List(0)), isNull);
    });

    test('HTML with the marks the wrong way round is a piece like others', () {
      const html = 'a<!--EndFragment-->b<!--StartFragment-->c';
      final block = htmlBlockOf(html);
      final header = latin1.decode(block.sublist(0, 110));
      int number(String name) =>
          int.parse(RegExp('$name:(\\d+)').firstMatch(header)!.group(1)!);
      expect(number('EndFragment'), greaterThan(number('StartFragment')));
      expect(
        utf8.decode(
          block.sublist(number('StartFragment'), number('EndFragment')),
        ),
        html,
      );
    });

    test('the lines of a text end with CR-LF, once', () {
      expect(textOfWide(textBlockOf('a\nb\r\nc\n')), 'a\r\nb\r\nc\r\n');
    });

    test('files are a list a program reads', () {
      expect(dropFilesOf(hdropOf([r'C:\a b\ñ.txt', r'\\s\x'])), [
        r'C:\a b\ñ.txt',
        r'\\s\x',
      ]);
    });

    test('a bitmap has the picture\'s pixels, transparent ones too', () {
      final rgba = Uint8List.fromList([
        ...[10, 20, 30, 255, 40, 50, 60, 128],
        ...[70, 80, 90, 0, 11, 12, 13, 255],
      ]);
      final dib = dibV5Of(2, 2, rgba);
      expect(dibPixels(dib), 4);
      expect(pngOfDib(dib), encodePng(2, 2, rgba));
    });
  });

  group('a read', () {
    test('of every kind, the clipboard open once and closed', () {
      final calls = _Reads({
        cfUnicodeText: wideText('t'),
        _named(htmlFormat): htmlBlockOf('<i>h</i>'),
        _named(pngFormatName): _png,
        cfHdrop: hdropOf(['a']),
      });
      final found = readBlocks(calls, _query)!;
      expect(found.blocks.keys, _query.kinds);
      expect(found.isPrivate, isFalse);
      expect([calls.opened, calls.closed], [1, 1]);
    });

    test('text the app copied through Flutter is read', () {
      final calls = _Reads({cfUnicodeText: wideText('mine')})
        ..ownerIsApp = true;
      expect(readBlocks(calls, _query)!.blocks.keys, [ClipKind.text]);
    });

    test('a clipboard of a program that hangs is not opened', () {
      final calls = _Reads({cfUnicodeText: wideText('a')})
        ..ownerAnswers = false;
      expect(readBlocks(calls, _query), isNull);
      expect(calls.opened, 0);
    });

    test('a clipboard another program holds gives null', () {
      expect(readBlocks(_Reads({})..busy = 1000, _query), isNull);
    });

    test('a bitmap is made into a PNG where there is none', () {
      final dib = dibV5Of(1, 1, Uint8List.fromList([1, 2, 3, 255]));
      final found = readBlocks(_Reads({cfDibV5: dib}), _query)!;
      expect(found.blocks[ClipKind.picture], pngOfDib(dib));
    });

    test('what is too large is not copied, and said', () {
      final calls = _Reads({
        cfUnicodeText: Uint8List(200000),
        _named(htmlFormat): htmlBlockOf('h'),
      });
      final found = readBlocks(calls, _query)!;
      expect(found.tooLarge, {ClipKind.text});
      expect(found.blocks.keys, [ClipKind.html]);
      expect(calls.taken, isNot(contains(cfUnicodeText)));
    });

    test('a small bitmap of very many pixels is not worked out', () {
      // 32768 by 32768 pixels of one bit: 128 MB, and 4 GB once worked out.
      final dib = Uint8List(40 + 8 + 4096 * 32768);
      ByteData.sublistView(dib)
        ..setUint32(0, 40, Endian.little)
        ..setInt32(4, 32768, Endian.little)
        ..setInt32(8, 32768, Endian.little)
        ..setUint16(12, 1, Endian.little)
        ..setUint16(14, 1, Endian.little);
      final found = readBlocks(_Reads({cfDib: dib}), (
        kinds: _query.kinds,
        maxBytes: 1 << 30,
        alsoPrivate: false,
      ))!;
      expect(found.tooLarge, {ClipKind.picture});
      expect(found.blocks, isEmpty);
    });

    for (final (what, formats) in [
      ('kept from monitors', {_named(excludeFromMonitors): Uint8List(1)}),
      ('kept from viewers', {_named(viewerIgnore): Uint8List(1)}),
      ('kept from the history', {_named(mayBeInHistory): Uint8List(4)}),
      ('kept from other computers', {_named(mayBeUploaded): Uint8List(4)}),
    ]) {
      test('private contents ($what) are not read', () {
        final calls = _Reads({cfUnicodeText: wideText('secret'), ...formats});
        final found = readBlocks(calls, _query)!;
        expect([found.isPrivate, found.blocks], [true, isEmpty]);
        expect(calls.taken, isNot(contains(cfUnicodeText)));
        expect(readBlocks(calls, _asked)!.blocks.keys, [ClipKind.text]);
      });
    }

    test('contents that may be kept are not private', () {
      final yes = Uint8List(4)..[0] = 1;
      final calls = _Reads({_named(mayBeInHistory): yes});
      expect(readBlocks(calls, _query)!.isPrivate, isFalse);
    });
  });

  group('the window that owns the contents', () {
    test('puts blocks and promises there, in order', () {
      final calls = _Owner();
      expect(_ownerOf(calls).write(1, [(13, 500), (15, 0)], since: 0), isTrue);
      expect(calls.log, ['open', 'empty', 'put 13 500', 'put 15 0', 'close']);
    });

    test('a clipboard that is held is tried again, then left as it was', () {
      final calls = _Owner()..busy = 3;
      expect(_ownerOf(calls).write(1, [(13, 500)], since: 0), isTrue);
      final held = _Owner()..busy = 100;
      expect(_ownerOf(held).write(1, [(13, 500), (15, 0)], since: 0), isFalse);
      expect(held.log, isNot(contains('empty')));
      expect(held.log.last, 'free 500');
    });

    test('what is copied while the clipboard is held stays', () {
      final calls = _Owner()..busy = 3;
      calls.onBusy = () => calls.sequence = 1;
      expect(_ownerOf(calls).write(1, [(13, 500)], since: 0), isFalse);
      expect(calls.log, isNot(contains('empty')));
      expect(calls.log.sublist(3), ['open', 'close', 'free 500']);
    });

    test('a block the clipboard does not take is freed', () {
      final calls = _Owner()..takes = false;
      expect(_ownerOf(calls).write(1, [(13, 500)], since: 0), isFalse);
      expect(calls.log.last, 'free 500');
    });

    test('a paste gets what was promised, in the write it belongs to', () {
      final calls = _Owner();
      final asked = <(int, int)>[];
      final owner = _ownerOf(
        calls,
        fetch: (generation, format) {
          asked.add((generation, format));
          return 900;
        },
      )..write(7, [(13, 0)], since: 0);
      calls.log.clear();
      owner.render(13);
      expect(asked, [(7, 13)]);
      expect(calls.log, ['put 13 900'], reason: 'the paster holds it open');
    });

    test('nothing fetched puts nothing', () {
      final calls = _Owner();
      final owner = _ownerOf(calls)..write(1, [(13, 0)], since: 0);
      calls.log.clear();
      owner.render(13);
      expect(calls.log, isEmpty);
    });

    test('a paste by the app itself does not wait for the app', () {
      final calls = _Owner()..openedByApp = true;
      _ownerOf(calls, fetch: (_, _) => fail('the app waits for this call'))
        ..write(1, [(13, 0)], since: 0)
        ..render(13);
    });

    test('contents replaced by others are told once, by the app not', () {
      final calls = _Owner();
      final lost = <int>[];
      final owner = _ownerOf(calls, lost: lost);
      calls.onEmpty = owner.emptied;
      owner
        ..write(1, [(13, 0)], since: 0)
        ..write(2, [(13, 0)], since: 0);
      expect(lost, isEmpty);
      calls.onEmpty = null;
      owner
        ..emptied()
        ..emptied();
      expect(lost, [2]);
      owner.render(13);
    });

    test('a write is cleared while it is there, and nothing else is', () {
      final lost = <int>[];
      final calls = _Owner();
      final owner = _ownerOf(calls, lost: lost)..write(1, [(13, 7)], since: 0);
      calls
        ..log.clear()
        ..busy = 1000;
      expect(owner.clear(1), isFalse, reason: 'another program holds it');
      calls
        ..log.clear()
        ..busy = 0;
      expect(owner.clear(1), isTrue);
      expect(calls.log, ['open', 'empty', 'close']);
      expect(lost, [1]);

      owner.write(2, [(13, 8)], since: 0);
      calls.log.clear();
      expect(owner.clear(1), isTrue);
      expect(calls.log, isEmpty, reason: 'the app copied since');
      // Another program's copy, whose word has not come yet.
      calls.owns = false;
      expect(owner.clear(2), isTrue);
      expect(calls.log, ['open', 'close']);
    });

    test('the clipboard\'s number is known where the write is still there', () {
      final calls = _Owner()..sequence = 4;
      final owner = _ownerOf(calls)..write(1, [(13, 7)], since: 4);
      expect(owner.number, 4);
      // Another program was quick.
      calls.owns = false;
      owner.write(2, [(13, 7)], since: 4);
      expect(owner.number, isNull);
    });

    test('a clipboard emptied and not filled has lost what was there', () {
      final calls = _Owner();
      final lost = <int>[];
      final owner = _ownerOf(calls, lost: lost)..write(1, [(13, 0)], since: 0);
      calls.takes = false;
      expect(owner.write(2, [(13, 5)], since: 0), isFalse);
      expect(lost, [1]);
    });

    test('a change is told with its kinds and never read', () {
      final calls = _Owner(formats: {cfUnicodeText, _named(htmlFormat), cfDib});
      final news = <ClipboardNews?>[];
      final owner = _ownerOf(calls, news: news)..changed();
      expect(news.single!.kinds, {
        ClipKind.text,
        ClipKind.html,
        ClipKind.picture,
      });
      expect(news.single!.isPrivate, isFalse);
      expect(calls.log, isEmpty, reason: 'the clipboard is not opened');
      calls.isOwn = true;
      owner.changed();
      expect(news.last, isNull);
    });

    test('a mark that has a value is read for it', () {
      final news = <ClipboardNews?>[];
      final calls = _Owner(formats: {_named(mayBeInHistory)});
      final owner = _ownerOf(calls, news: news);
      calls.words[_named(mayBeInHistory)] = 1;
      owner.changed();
      calls.words[_named(mayBeInHistory)] = 0;
      owner.changed();
      // Who has just copied may hold it a moment longer; one that never opens is taken for private.
      calls.words[_named(mayBeInHistory)] = 1;
      calls.busy = 3;
      owner.changed();
      calls.busy = 1000;
      owner.changed();
      expect(
        [for (final it in news) it!.isPrivate],
        [false, true, false, true],
      );
    });
  });

  group('the wait of a paste', () {
    late Duration now;
    late PastePatience patience;
    setUp(() {
      now = Duration.zero;
      patience = PastePatience(const Duration(seconds: 10), now: () => now);
    });
    int left([int generation = 1]) => patience.left(generation).inSeconds;

    test('is one for all it asks for', () {
      expect(left(), 10);
      now += const Duration(seconds: 7);
      patience.ended(1, answered: true);
      expect(left(), 3);
    });

    test('begins again with a later paste', () {
      left();
      now += const Duration(seconds: 7);
      patience.ended(1, answered: true);
      now += const Duration(seconds: 2);
      expect(left(), 10);
    });

    test('is none while the app owes an answer', () {
      left();
      now += const Duration(seconds: 10);
      patience.ended(1, answered: false);
      now += const Duration(minutes: 1);
      expect(left(), 0);
      expect(left(2), 10, reason: 'the app has written: it runs');
      patience.ended(2, answered: false);
      patience.answered(2);
      now += const Duration(minutes: 1);
      expect(left(2), 10);
    });
  });

  group('the clipboard', () {
    late _Reads reads;
    late _Thread thread;
    late void Function(int) lost;
    late void Function(ClipboardNews?) tell;
    late void Function() gone;
    late Win32Clipboard clipboard;
    var starts = 0;
    Completer<void>? starting;

    setUp(() {
      starts = 0;
      starting = null;
      reads = _Reads({});
      clipboard = Win32Clipboard(
        reads,
        start:
            ({
              required onNews,
              required onRender,
              required onLost,
              required onGone,
            }) async {
              starts++;
              lost = onLost;
              tell = onNews;
              gone = onGone;
              await starting?.future;
              return thread = _Thread(onRender);
            },
        readAway: (calls, query) async => readBlocks(calls, query),
      );
    });

    test('starts its thread when needed and ends it when not', () async {
      expect(starts, 0);
      final heard = <ClipboardNews?>[];
      clipboard.onChange = heard.add;
      await pumpEventQueue();
      expect(
        [starts, thread.watched],
        [
          1,
          [true],
        ],
      );
      tell(const ClipboardNews());
      expect(heard, hasLength(1));
      await clipboard.write(const ClipboardOffer(text: ClipValue('a')));
      clipboard.onChange = null;
      expect(thread.ended, isFalse, reason: 'it owns what is there');
      lost(1);
      expect(thread.ended, isTrue);
    });

    test('a listener that comes and goes as it starts leaves one', () async {
      starting = Completer();
      void hear(ClipboardNews? _) {}
      clipboard
        ..onChange = hear
        ..onChange = null
        ..onChange = hear;
      starting!.complete();
      await pumpEventQueue();
      expect([starts, thread.ended, thread.watched.last], [1, false, true]);
    });

    test('one nobody wants any more ends once it has started', () async {
      starting = Completer();
      clipboard
        ..onChange = (_) {}
        ..onChange = null;
      starting!.complete();
      await pumpEventQueue();
      expect(thread.ended, isTrue);
      clipboard.onChange = (_) {};
      await pumpEventQueue();
      expect([starts, thread.ended], [2, false]);
    });

    test('a thread that ended by itself is started again', () async {
      await clipboard.write(const ClipboardOffer(text: ClipValue('a')));
      gone();
      expect(
        await clipboard.write(const ClipboardOffer(text: ClipValue('b'))),
        isTrue,
      );
      expect(starts, 2);
      clipboard.onChange = (_) {};
      tell(null);
      gone();
      await pumpEventQueue();
      expect(
        [starts, thread.watched],
        [
          3,
          [true],
        ],
      );
      gone();
      await pumpEventQueue();
      expect(starts, 3, reason: 'one that never told anything');
    });

    group('a picture that is still converted', () {
      late Future<bool> older;
      setUp(() {
        final large = encodePng(1500, 1500, Uint8List(1500 * 1500 * 4));
        older = clipboard.write(ClipboardOffer(picture: ClipValue(large)));
      });
      List<List<int>> wrote() => [
        for (final (_, formats) in thread.wrote)
          [for (final (format, _) in formats) format],
      ];

      test('does not take the place of what the app copies then', () async {
        await clipboard.write(const ClipboardOffer(text: ClipValue('newer')));
        expect(await older, isFalse);
        expect(wrote(), [
          [cfUnicodeText],
        ]);
      });

      test('nor of what another program copies then', () async {
        reads
          ..sequence += 1
          ..owner = 5;
        expect(await older, isFalse);
        expect(starts, 0);
      });

      test('its thread knows the number the clipboard had before', () async {
        expect(await older, isTrue);
        reads.sequence = 5;
        await clipboard.write(const ClipboardOffer(text: ClipValue('next')));
        expect(thread.since, [1, 5]);
      });

      test('but goes on after a write of the app\'s own before it', () async {
        reads.owner = 77;
        await clipboard.write(const ClipboardOffer(text: ClipValue('first')));
        final second = clipboard.write(
          ClipboardOffer(picture: ClipValue(_png)),
        );
        reads.sequence += 1;
        expect(await second, isTrue);
        await older;
      });
    });

    test('a secret is taken back by the number of its write', () async {
      const offer = ClipboardOffer(text: ClipValue('s'), isPrivate: true);
      await clipboard.write(offer);
      expect(await clipboard.takeBack(offer), isTrue);
      thread.takes = false;
      expect(await clipboard.takeBack(offer), isFalse);
      final number = thread.wrote.single.$1;
      expect(thread.cleared, [number, number]);
      lost(number);
      expect(await clipboard.takeBack(offer), isTrue);
      expect(thread.cleared, hasLength(2), reason: 'gone already');
    });

    group('a secret whose thread ended by itself', () {
      const offer = ClipboardOffer(text: ClipValue('s'), isPrivate: true);
      late List<SecretPlace> places;
      Future<void> write({int? number = 9}) async {
        places = [];
        final written = clipboard.follow(places.add);
        // Its thread is there by then.
        clipboard.onChange = (_) {};
        await pumpEventQueue();
        thread.number = number;
        await clipboard.write(offer);
        written(written: true);
        clipboard.onChange = null;
      }

      test('is still there, and taken off by its number', () async {
        await write();
        gone();
        reads
          ..sequence = 9
          ..busy = 1000;
        expect(await clipboard.takeBack(offer), isFalse);
        reads.busy = 0;
        expect(await clipboard.takeBack(offer), isTrue);
        expect([reads.emptied, reads.opened, reads.closed], [1, 1, 1]);
        expect(places, isEmpty);
      });

      test('is gone when the number is another', () async {
        await write();
        gone();
        reads.sequence = 10;
        expect(await clipboard.takeBack(offer), isTrue);
        expect([reads.emptied, reads.closed], [0, 1]);
      });

      test('stays, and is said to, where the number is not known', () async {
        await write(number: null);
        gone();
        expect(places, [SecretPlace.stays]);
        expect(await clipboard.takeBack(offer), isFalse);
        expect(await clipboard.takeBack(null), isFalse);
        expect(reads.emptied, 0);
      });
    });

    test('a secret is taken back at once by its number', () async {
      const offer = ClipboardOffer(text: ClipValue('s'), isPrivate: true);
      await clipboard.write(offer);
      reads.sequence = 10;
      clipboard.takeBackAtOnce(offer);
      expect(reads.emptied, 0, reason: 'another program copied');
      await clipboard.write(offer);
      reads.sequence = 9;
      clipboard.takeBackAtOnce(offer);
      expect([reads.emptied, reads.opened, reads.closed], [1, 2, 2]);
    });

    test('the clearing of one secret is no change under the next', () async {
      const first = ClipboardOffer(text: ClipValue('a'), isPrivate: true);
      await clipboard.write(first);
      final note = await clipboard.noteChanges();
      // Its time is up: the thread empties the clipboard, which is its window's then.
      await clipboard.takeBack(first);
      reads
        ..sequence += 1
        ..owner = thread.window;
      lost(1);
      expect(thread.ended, isFalse, reason: 'the clipboard would be nobody\'s');
      expect(await note.changed(), isFalse);
      reads.owner = 5;
      expect(await note.changed(), isTrue);
      note.end();
      await pumpEventQueue();
      expect(thread.ended, isTrue);
    });

    test('an empty path is left out of the files', () async {
      await clipboard.write(
        const ClipboardOffer(files: ClipValue(['', r'C:\x', ''])),
      );
      expect(dropFilesOf(thread.wrote.single.$2.single.$2!), [r'C:\x']);
      expect(
        await clipboard.write(const ClipboardOffer(files: ClipValue(['']))),
        isFalse,
      );
    });

    test('a write has each format, promises with no bytes', () async {
      await clipboard.write(
        ClipboardOffer(
          text: const ClipValue('a'),
          files: ClipValue.later(() async => [r'C:\x']),
        ),
      );
      final formats = {
        for (final (format, bytes) in thread.wrote.single.$2) format: bytes,
      };
      expect(formats[cfUnicodeText], wideText('a'));
      expect(formats.containsKey(cfHdrop), isTrue);
      expect(formats[cfHdrop], isNull);
      // The history of the clipboard would fetch them at once.
      expect(formats[_named(mayBeInHistory)], [0, 0, 0, 0]);
      expect(formats[_named(mayBeUploaded)], [0, 0, 0, 0]);
      expect(formats.containsKey(_named(excludeFromMonitors)), isFalse);
      expect(await thread.start(1, cfHdrop), hdropOf([r'C:\x']));
    });

    test('contents that are there are no secret, private ones are', () async {
      Future<List<int>> formats(ClipboardOffer offer) async {
        await clipboard.write(offer);
        return [for (final (format, _) in thread.wrote.last.$2) format];
      }

      expect(await formats(const ClipboardOffer(text: ClipValue('a'))), [
        cfUnicodeText,
      ]);
      expect(
        await formats(
          const ClipboardOffer(text: ClipValue('a'), isPrivate: true),
        ),
        containsAll([_named(excludeFromMonitors), _named(mayBeInHistory)]),
      );
    });

    test(
      'a paste gets the offer it asks for while another is written',
      () async {
        ClipboardOffer offer(String text) =>
            ClipboardOffer(text: ClipValue.later(() async => text));
        await clipboard.write(offer('one'));
        final hold = thread.hold = Completer();
        final second = clipboard.write(offer('two'));
        await pumpEventQueue();
        expect(await thread.start(1, cfUnicodeText), wideText('one'));
        hold.complete();
        await second;
        expect(await thread.start(1, cfUnicodeText), isNull);
        expect(await thread.start(2, cfUnicodeText), wideText('two'));
      },
    );

    test('a write that fails leaves the offer before it', () async {
      await clipboard.write(const ClipboardOffer(text: ClipValue('one')));
      reads.owner = thread.window;
      thread.takes = false;
      expect(
        await clipboard.write(const ClipboardOffer(text: ClipValue('two'))),
        isFalse,
      );
      expect(clipboard.held!.text!.value, 'one');
      reads.owner = 5;
      expect(clipboard.held, isNull, reason: 'another program has it');
    });

    test('reads what others put there', () async {
      reads.formats.addAll({
        cfUnicodeText: wideText('t'),
        _named(htmlFormat): htmlBlockOf('h'),
        cfHdrop: hdropOf([r'C:\x\y.txt']),
      });
      final answer = await clipboard.read(_query) as ClipboardRead;
      expect(answer.contents.text, 't');
      expect(answer.contents.html, contains('h'));
      expect(answer.contents.files.single.path, r'C:\x\y.txt');
      reads.formats[_named(viewerIgnore)] = Uint8List(1);
      expect(await clipboard.read(_query), isA<ClipboardIsPrivate>());
      reads.busy = 1000;
      expect(await clipboard.read(_query), isA<ClipboardRefused>());
    });
  });

  group('the clipboard\'s own thread', skip: !Platform.isWindows, () {
    // A message sent to the window from this thread, as a program's paste sends it: it returns once the window has answered.
    late final send = DynamicLibrary.open('user32.dll')
        .lookupFunction<
          IntPtr Function(Pointer<Void>, Uint32, UintPtr, IntPtr),
          int Function(Pointer<Void>, int, int, int)
        >('SendMessageW');

    test('takes a write, answers for it, and ends', () async {
      final lost = <int>[];
      final thread = await startClipboardThread(
        onNews: (_) {},
        onRender: (_, _) async => null,
        onLost: lost.add,
        onGone: () => fail('it was told to end'),
        calls: _Quiet.new,
        listens: false,
      );
      expect(thread, isNotNull);
      expect(
        await thread!.write(1, [(13, wideText('a')), (15, null)], since: 0),
        isTrue,
      );
      const destroyed = 0x0307;
      send(Pointer.fromAddress(thread.window), destroyed, 0, 0);
      await pumpEventQueue(times: 50);
      expect(lost, [1]);
      thread.end();
      expect(await thread.write(2, [(13, wideText('a'))], since: 0), isFalse);
    });

    test('clears what it wrote, and says so', () async {
      final lost = Completer<int>();
      final thread = await startClipboardThread(
        onNews: (_) {},
        onRender: (_, _) async => null,
        onLost: lost.complete,
        onGone: () {},
        calls: _Quiet.new,
        listens: false,
      );
      await thread!.write(4, [(13, wideText('a'))], since: 0);
      expect(await Future.wait([thread.clear(4), thread.clear(4)]), [
        true,
        true,
      ]);
      expect(await lost.future, 4);
      thread.end();
      expect(await thread.clear(4), isFalse);
    });

    test('a paste gives up on an app that does not answer', () async {
      final thread = await startClipboardThread(
        onNews: (_) {},
        // This isolate waits in the call below, as an app that hangs.
        onRender: (_, _) async => wideText('never'),
        onLost: (_) {},
        onGone: () {},
        patience: const Duration(milliseconds: 1000),
        calls: _Quiet.new,
        listens: false,
      );
      await thread!.write(1, [(13, null), (17, null), (8, null)], since: 0);
      final since = Stopwatch()..start();
      const render = 0x0305;
      send(Pointer.fromAddress(thread.window), render, 13, 0);
      expect(since.elapsedMilliseconds, inInclusiveRange(900, 5000));
      // The other formats of the same paste, and the next paste.
      since.reset();
      send(Pointer.fromAddress(thread.window), render, 17, 0);
      send(Pointer.fromAddress(thread.window), render, 8, 0);
      expect(since.elapsedMilliseconds, lessThan(500));
      // The app answers what it owes, and is asked again.
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      since.reset();
      send(Pointer.fromAddress(thread.window), render, 13, 0);
      expect(since.elapsedMilliseconds, inInclusiveRange(900, 5000));
      thread.end();
    });

    test('a window answers, one whose thread is busy does not', () async {
      final thread = await startClipboardThread(
        onNews: (_) {},
        onRender: (_, _) async => null,
        onLost: (_) {},
        onGone: () {},
        calls: _Quiet.new,
        listens: false,
      );
      expect((await _answersAway(thread!.window)).answers, isTrue);
      thread.end();
      // Of this thread, which then takes no message.
      final asked = _answersAway(_messageWindow());
      sleep(const Duration(seconds: 3));
      final (:answers, :ms) = await asked;
      expect(answers, isFalse);
      expect(ms, inInclusiveRange(400, 1500));
    });

    test('a paste inside the wait of another leaves it its answer', () async {
      final asked = <int, Completer<Uint8List?>>{};
      final both = Completer<void>();
      final thread = await startClipboardThread(
        onNews: (_) {},
        onRender: (_, format) {
          asked[format] = Completer();
          if (asked.length == 2) both.complete();
          return asked[format]!.future;
        },
        onLost: (_) {},
        onGone: () {},
        patience: const Duration(seconds: 8),
        calls: _Quiet.new,
        listens: false,
      );
      await thread!.write(1, [(13, null), (17, null)], since: 0);
      final since = Stopwatch()..start();
      final window = thread.window;
      final outer = _pasteAway(window, 13);
      await pumpEventQueue(times: 200);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final inner = _pasteAway(window, 17);
      await both.future.timeout(const Duration(seconds: 5));
      // The outer one is answered first, into the inner one's wait.
      asked[13]!.complete(wideText('a'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      asked[17]!.complete(wideText('b'));
      await inner;
      await outer;
      expect(since.elapsed, lessThan(const Duration(seconds: 6)));
      thread.end();
    });

    test('contents that throw answer the paste at once', () async {
      final reported = <Object>[];
      final before = FlutterError.onError;
      FlutterError.onError = (details) => reported.add(details.exception);
      addTearDown(() => FlutterError.onError = before);
      final thread = await startClipboardThread(
        onNews: (_) {},
        onRender: (_, format) async => format == 13
            ? throw const FormatException('broken')
            : wideText('a'),
        onLost: (_) {},
        onGone: () {},
        calls: _Quiet.new,
        listens: false,
      );
      await thread!.write(1, [(13, null)], since: 0);
      final window = thread.window;
      final since = Stopwatch()..start();
      await _pasteAway(window, 13);
      expect(since.elapsed, lessThan(const Duration(seconds: 5)));
      expect(reported.single, isFormatException);
      await _pasteAway(window, 17);
      expect(reported, hasLength(1));
      thread.end();
    });

    test('one that ends by itself is told', () async {
      final gone = Completer<void>();
      final thread = await startClipboardThread(
        onNews: (_) {},
        onRender: (_, _) async => null,
        onLost: (_) {},
        onGone: gone.complete,
        calls: _Breaks.new,
        listens: false,
      );
      expect(await thread!.write(1, [(13, wideText('a'))], since: 0), isFalse);
      expect(thread.number, isNull);
      await gone.future.timeout(const Duration(seconds: 5));
    });

    test('the end of a window is told before it, of that one alone', () {
      final (window, other) = (_messageWindow(), _messageWindow());
      final told = <bool>[];
      final end = WindowEnd(window, () => told.add(_isWindow(window)));
      _destroy(other);
      expect(told, isEmpty);
      _destroy(window);
      expect(told, [true]);
      end.stop();
      final third = _messageWindow();
      WindowEnd(third, () => told.add(false)).stop();
      _destroy(third);
      expect(told, hasLength(1));
    });
  });
}

void _destroy(int window) => DynamicLibrary.open('user32.dll')
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
      'DestroyWindow',
    )(window);

bool _isWindow(int window) =>
    DynamicLibrary.open('user32.dll')
        .lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsWindow')(
      window,
    ) !=
    0;

// A program's paste of [format], which the window [window] owns: it returns once that has answered.
void _paste(int window, int format) =>
    DynamicLibrary.open('user32.dll').lookupFunction<
      IntPtr Function(Pointer<Void>, Uint32, UintPtr, IntPtr),
      int Function(Pointer<Void>, int, int, int)
    >('SendMessageW')(Pointer.fromAddress(window), 0x0305, format, 0);

Future<void> _pasteAway(int window, int format) =>
    Isolate.run(() => _paste(window, format));

Future<({bool answers, int ms})> _answersAway(int window) => Isolate.run(() {
  final since = Stopwatch()..start();
  return (answers: windowAnswers(window), ms: since.elapsedMilliseconds);
});

// A window nobody sees (HWND_MESSAGE, -3), of the class of a label.
int _messageWindow() {
  final name = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<
        Pointer<Uint16> Function(Uint32, UintPtr),
        Pointer<Uint16> Function(int, int)
      >('GlobalAlloc')(0x40, 14);
  name.asTypedList(6).setAll(0, 'STATIC'.codeUnits);
  return DynamicLibrary.open('user32.dll').lookupFunction<
    IntPtr Function(
      Uint32,
      Pointer<Uint16>,
      Pointer<Uint16>,
      Uint32,
      Int32,
      Int32,
      Int32,
      Int32,
      IntPtr,
      IntPtr,
      IntPtr,
      IntPtr,
    ),
    int Function(
      int,
      Pointer<Uint16>,
      Pointer<Uint16>,
      int,
      int,
      int,
      int,
      int,
      int,
      int,
      int,
      int,
    )
  >('CreateWindowExW')(0, name, nullptr, 0, 0, 0, 0, 0, -3, 0, 0, 0);
}

// Ends its thread at the first write.
final class _Breaks extends _Quiet {
  _Breaks(super.window);

  @override
  bool open() => throw StateError('broken');
}

// Takes everything and touches no clipboard; made in the thread's own isolate.
base class _Quiet implements ClipboardOwnerCalls {
  _Quiet(int window);

  @override
  int named(String name) => 0;
  @override
  bool open() => true;
  @override
  bool empty() => true;
  @override
  bool put(int format, int block) => true;
  @override
  void close() {}
  @override
  void wait() {}
  @override
  void free(int block) {}
  @override
  bool available(int format) => false;
  @override
  int? firstWord(int format) => null;
  @override
  bool changedSince(int sequence) => sequence != 0;
  @override
  bool get isOwn => true;
  @override
  bool get owns => true;
  @override
  int get sequence => 9;
  @override
  bool get openedByApp => false;
}
