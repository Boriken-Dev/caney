// The clipboard of every kind on Windows, over stand-ins for its calls: nothing here touches a clipboard. The last group runs the
// clipboard's own thread, with a window nobody sees, on Windows alone.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:caney/src/files/clipboard.dart';
import 'package:caney/src/files/clipboard_types.dart';
import 'package:caney/src/files/dib_png.dart';
import 'package:caney/src/files/hdrop.dart';
import 'package:caney/src/files/win32_clipboard.dart';
import 'package:caney/src/files/win32_clipboard_owner.dart';
import 'package:caney/src/files/win32_clipboard_thread.dart';
import 'package:caney/src/files/win32_formats.dart';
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
  int named(String name) => _named(name);
  @override
  int get pngFormat => _named(pngFormatName);
  @override
  bool open() {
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
  final log = <String>[];
  void Function()? onEmpty;

  @override
  bool isOwn = false;
  @override
  bool openedByApp = false;

  @override
  int named(String name) => _named(name);
  @override
  bool open() {
    final open = busy-- <= 0;
    log.add(open ? 'open' : 'busy');
    return open;
  }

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
  final watched = <bool>[];
  bool takes = true, ended = false;
  Completer<void>? hold;

  @override
  int get window => 77;
  @override
  void watch(bool on) => watched.add(on);
  @override
  Future<bool> write(int generation, List<(int, Uint8List?)> formats) async {
    await hold?.future;
    wrote.add((generation, formats));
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
      expect(_ownerOf(calls).write(1, [(13, 500), (15, 0)]), isTrue);
      expect(calls.log, ['open', 'empty', 'put 13 500', 'put 15 0', 'close']);
    });

    test('a clipboard that is held is tried again, then left as it was', () {
      final calls = _Owner()..busy = 3;
      expect(_ownerOf(calls).write(1, [(13, 500)]), isTrue);
      final held = _Owner()..busy = 100;
      expect(_ownerOf(held).write(1, [(13, 500), (15, 0)]), isFalse);
      expect(held.log, isNot(contains('empty')));
      expect(held.log.last, 'free 500');
    });

    test('a block the clipboard does not take is freed', () {
      final calls = _Owner()..takes = false;
      expect(_ownerOf(calls).write(1, [(13, 500)]), isFalse);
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
      )..write(7, [(13, 0)]);
      calls.log.clear();
      owner.render(13);
      expect(asked, [(7, 13)]);
      expect(calls.log, ['put 13 900'], reason: 'the paster holds it open');
    });

    test('nothing fetched puts nothing', () {
      final calls = _Owner();
      final owner = _ownerOf(calls)..write(1, [(13, 0)]);
      calls.log.clear();
      owner.render(13);
      expect(calls.log, isEmpty);
    });

    test('a paste by the app itself does not wait for the app', () {
      final calls = _Owner()..openedByApp = true;
      _ownerOf(calls, fetch: (_, _) => fail('the app waits for this call'))
        ..write(1, [(13, 0)])
        ..render(13);
    });

    test('contents replaced by others are told once, by the app not', () {
      final calls = _Owner();
      final lost = <int>[];
      final owner = _ownerOf(calls, lost: lost);
      calls.onEmpty = owner.emptied;
      owner
        ..write(1, [(13, 0)])
        ..write(2, [(13, 0)]);
      expect(lost, isEmpty);
      calls.onEmpty = null;
      owner
        ..emptied()
        ..emptied();
      expect(lost, [2]);
      owner.render(13);
    });

    test('a clipboard emptied and not filled has lost what was there', () {
      final calls = _Owner();
      final lost = <int>[];
      final owner = _ownerOf(calls, lost: lost)..write(1, [(13, 0)]);
      calls.takes = false;
      expect(owner.write(2, [(13, 5)]), isFalse);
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
      // One that does not open is taken for private.
      calls.busy = 1;
      calls.words[_named(mayBeInHistory)] = 1;
      owner.changed();
      expect([for (final it in news) it!.isPrivate], [false, true, true]);
    });
  });

  group('the clipboard', () {
    late _Reads reads;
    late _Thread thread;
    late void Function(int) lost;
    late void Function(ClipboardNews?) tell;
    late Win32Clipboard clipboard;
    var starts = 0;

    setUp(() {
      starts = 0;
      reads = _Reads({});
      clipboard = Win32Clipboard(
        reads,
        start: ({required onNews, required onRender, required onLost}) async {
          starts++;
          lost = onLost;
          tell = onNews;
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
        calls: _Quiet.new,
        listens: false,
      );
      expect(thread, isNotNull);
      expect(await thread!.write(1, [(13, wideText('a')), (15, null)]), isTrue);
      const destroyed = 0x0307;
      send(Pointer.fromAddress(thread.window), destroyed, 0, 0);
      await pumpEventQueue(times: 50);
      expect(lost, [1]);
      thread.end();
      expect(await thread.write(2, [(13, wideText('a'))]), isFalse);
    });

    test('a paste gives up on an app that does not answer', () async {
      final thread = await startClipboardThread(
        onNews: (_) {},
        // This isolate waits in the call below, as an app that hangs.
        onRender: (_, _) async => wideText('never'),
        onLost: (_) {},
        patience: const Duration(milliseconds: 400),
        calls: _Quiet.new,
        listens: false,
      );
      await thread!.write(1, [(13, null)]);
      final since = Stopwatch()..start();
      const render = 0x0305;
      send(Pointer.fromAddress(thread.window), render, 13, 0);
      expect(since.elapsedMilliseconds, inInclusiveRange(350, 5000));
      thread.end();
    });
  });
}

// Takes everything and touches no clipboard; made in the thread's own isolate.
final class _Quiet implements ClipboardOwnerCalls {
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
  bool get isOwn => true;
  @override
  bool get openedByApp => false;
}
