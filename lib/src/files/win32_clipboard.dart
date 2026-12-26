import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'clipboard.dart';
import 'clipboard_system.dart';
import 'clipboard_types.dart';
import 'desktop_hub.dart' show desktopFilesOf;
import 'dib_png.dart';
import 'hdrop.dart';
import 'win32_clipboard_owner.dart';
import 'win32_clipboard_thread.dart';
import 'win32_formats.dart';

/// The calls a read of every kind makes beside those of a paste.
abstract interface class WholeClipboardCalls implements ClipboardCalls {
  /// The number of the registered format [name].
  int named(String name);

  /// The bytes of the open clipboard's [format], 0 for none.
  int size(int format);

  /// The window that put the contents there, 0 for none.
  int get owner;
}

/// What was read of the clipboard, a picture as a PNG; null when another program held it open.
typedef ReadBlocks = ({
  bool isPrivate,
  Map<ClipKind, Uint8List> blocks,
  Set<ClipKind> tooLarge,
});

/// Reads the clipboard with [calls]. A program that is slow to give what it promised holds this call up.
ReadBlocks? readBlocks(WholeClipboardCalls calls, ClipboardQuery query) {
  if (!openClipboard(calls)) return null;
  final tooLarge = <ClipKind>{};
  final blocks = <ClipKind, Uint8List>{};
  final bool isPrivate;
  var bitmap = false;
  try {
    isPrivate = privateOnWindows(
      named: calls.named,
      available: calls.available,
      firstWord: (format) {
        final block = calls.data(format);
        return block == null || block.length < 4
            ? null
            : ByteData.sublistView(block).getUint32(0, Endian.little);
      },
      open: () => true,
      close: () {},
    );
    if (!isPrivate || query.alsoPrivate) {
      for (final kind in query.kinds) {
        for (final format in formatsOf(kind, calls.named)) {
          if (!calls.available(format)) continue;
          if (calls.size(format) > query.maxBytes) {
            tooLarge.add(kind);
            continue;
          }
          final block = calls.data(format);
          if (block == null || block.isEmpty) continue;
          final isBitmap = format == cfDib || format == cfDibV5;
          if (isBitmap && !dibReadable(block)) continue;
          if (isBitmap && dibPixels(block) > mostPixels) {
            tooLarge.add(kind);
            continue;
          }
          bitmap |= isBitmap;
          blocks[kind] = block;
          tooLarge.remove(kind);
          break;
        }
      }
    }
  } finally {
    calls.close();
  }
  if (bitmap) {
    final png = pngOfDib(blocks.remove(ClipKind.picture)!);
    if (png != null) blocks[ClipKind.picture] = png;
  }
  return (isPrivate: isPrivate, blocks: blocks, tooLarge: tooLarge);
}

/// [readBlocks] in an isolate of its own, so that the app goes on meanwhile.
Future<ReadBlocks?> readBlocksAway(
  WholeClipboardCalls calls,
  ClipboardQuery query,
) => Isolate.run(
  () => readBlocks(calls, query),
  debugName: 'caney clipboard read',
);

/// The clipboard of Windows.
///
/// What the app puts there belongs to a window of a second thread, the clipboard's: it answers a program that pastes contents still to be
/// fetched while the app fetches them, and still answers when the app hangs.
final class Win32Clipboard implements ClipboardSystem {
  Win32Clipboard(
    this.calls, {
    this.start = startClipboardThread,
    this.readAway = readBlocksAway,
  });

  final WholeClipboardCalls calls;
  final StartClipboardThread start;
  final Future<ReadBlocks?> Function(
    WholeClipboardCalls calls,
    ClipboardQuery query,
  )
  readAway;

  ClipboardThread? _thread;
  Future<ClipboardThread?>? _starting;
  void Function(ClipboardNews?)? _told;

  // The offers on the clipboard or on their way there, by the number of their write: a paste may still ask for the one that goes.
  final _offers = <int, ClipboardOffer>{};
  int _generation = 0;

  @override
  bool get tells => true;

  @override
  Set<ClipKind> get neverTaken => const {};

  @override
  LaterContents get later => LaterContents.pasted;

  @override
  ClipboardOffer? get held {
    final window = _thread?.window;
    return _offers.isEmpty || window == null || calls.owner != window
        ? null
        : _offers.values.last;
  }

  @override
  set onChange(void Function(ClipboardNews? news)? told) {
    _told = told;
    if (told == null) {
      _thread?.watch(false);
      _rest();
      return;
    }
    unawaited(_started().then((thread) => thread?.watch(_told != null)));
  }

  Future<ClipboardThread?> _started() => _starting ??=
      start(
        onNews: (news) => _told?.call(news),
        onRender: (generation, format) async => switch (_offers[generation]) {
          final offer? => _bytes(offer, format),
          null => null,
        },
        onLost: _drop,
      ).then((thread) {
        _thread = thread;
        if (thread == null) _starting = null;
        return thread;
      });

  void _drop(int generation) {
    _offers.remove(generation);
    _rest();
  }

  // The thread goes when nothing is watched and nothing on the clipboard is the app's.
  void _rest() {
    if (_told != null || _offers.isNotEmpty) return;
    _thread?.end();
    _thread = null;
    _starting = null;
  }

  @override
  Future<bool> write(ClipboardOffer offer) async {
    final formats = <(int, Uint8List?)>[];
    // HTML before text: a program that looks for the first it knows takes the richer one.
    for (final kind in const [
      ClipKind.files,
      ClipKind.html,
      ClipKind.text,
      ClipKind.picture,
    ]) {
      final value = offer[kind];
      if (value == null) continue;
      for (final format in formatsOf(kind, calls.named)) {
        // Windows makes a CF_DIB of a CF_DIBV5 itself.
        if (format == cfDib) continue;
        if (value.fetch != null) {
          formats.add((format, null));
        } else if (await _bytes(offer, format) case final bytes?) {
          formats.add((format, bytes));
        }
      }
    }
    if (formats.isEmpty) return false;
    if (offer.isPrivate) {
      formats.add((calls.named(excludeFromMonitors), Uint8List(4)));
    }
    if (offer.isPrivate || offer.later.isNotEmpty) {
      // The clipboard's history would fetch everything as it comes.
      final no = Uint8List(4);
      formats
        ..add((calls.named(mayBeInHistory), no))
        ..add((calls.named(mayBeUploaded), no));
    }
    final generation = ++_generation;
    _offers[generation] = offer;
    final thread = await _started();
    if (thread != null && await thread.write(generation, formats)) {
      _offers.removeWhere((earlier, _) => earlier < generation);
      return true;
    }
    _drop(generation);
    return false;
  }

  static Future<T?> _value<T extends Object>(ClipValue<T>? of) async =>
      of?.value ?? await of?.fetch?.call();

  // The block of [offer] in [format], fetched where it is still to be.
  Future<Uint8List?> _bytes(ClipboardOffer offer, int format) async {
    if (format == cfUnicodeText) {
      final text = await _value(offer.text);
      return text == null ? null : wideText(text);
    }
    if (format == cfHdrop) {
      final paths = await _value(offer.files);
      return paths == null || paths.isEmpty ? null : hdropOf(paths);
    }
    if (format == calls.named(htmlFormat)) {
      final html = await _value(offer.html);
      return html == null ? null : htmlBlockOf(html);
    }
    final png = await _value(offer.picture);
    return png == null || format != cfDibV5 ? png : dibOfPng(png);
  }

  @override
  Future<ClipboardAnswer> read(ClipboardQuery query) async {
    final found = await readAway(calls, query);
    if (found == null) return const ClipboardRefused();
    if (found.isPrivate && !query.alsoPrivate) {
      return const ClipboardIsPrivate();
    }
    final text = found.blocks[ClipKind.text];
    final html = found.blocks[ClipKind.html];
    final paths = found.blocks[ClipKind.files];
    return ClipboardRead(
      ClipboardContents(
        text: text == null ? null : someText(textOfWide(text)),
        html: html == null ? null : someText(htmlOfBlock(html)),
        picture: found.blocks[ClipKind.picture],
        files: paths == null
            ? const []
            : desktopFilesOf(dropFilesOf(paths, narrow: calls.narrow)),
        isPrivate: found.isPrivate,
      ),
      tooLarge: found.tooLarge,
    );
  }
}
