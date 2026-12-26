import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'clipboard_system.dart';
import 'clipboard_types.dart';
import 'desktop_hub.dart' show desktopFilesOf;
import 'macos_files.dart' show macPathsOf;

// The clipboard of every kind on macOS, through caney's plug-in (`CaneyClipboard.swift`). macOS tells nobody of a change: the pasteboard's
// count is asked for, twice a second while somebody watches.

/// The kinds of the plug-in's parts, by index.
enum MacPart { text, html, png, tiff, paths }

/// The plug-in's calls for contents of every kind.
abstract interface class MacClipboardCalls {
  /// Whether the plug-in has answered; false for an app built without it.
  Future<bool> load();

  /// The pasteboard's change count, and its kinds where that is not [last] any more: a bit for each [ClipKind], and 16 for private.
  ({int count, int? kinds}) state(int last);

  /// 1 for private contents, then the parts that are there.
  /// Null when there is no pasteboard to read.
  Uint8List? readParts({
    required int kinds,
    required int maxBytes,
    required bool alsoPrivate,
  });

  /// Puts [parts] there: the change count after it, or -1.
  int writeParts(Uint8List parts, {required bool isPrivate});

  /// Makes a PNG of a TIFF, or null; it runs in another isolate, so it holds nothing of this one.
  Uint8List? Function(Uint8List tiff) get pngOfTiff;
}

/// The parts [bytes] hold, null for one left out for its size. What is not whole is left out.
Map<MacPart, Uint8List?> macPartsOf(Uint8List bytes) {
  final parts = <MacPart, Uint8List?>{};
  final data = ByteData.sublistView(bytes);
  var at = 0;
  while (bytes.length - at >= 10 && bytes[at] < MacPart.values.length) {
    final part = MacPart.values[bytes[at]];
    final tooLarge = bytes[at + 1] != 0;
    final length = data.getUint64(at + 2, Endian.little);
    at += 10;
    if (length < 0 || length > bytes.length - at) break;
    parts[part] = tooLarge
        ? null
        : Uint8List.sublistView(bytes, at, at + length);
    at += length;
  }
  return parts;
}

/// [parts] as the plug-in reads them.
Uint8List macBytesOf(Map<MacPart, Uint8List> parts) {
  final out = BytesBuilder(copy: false);
  for (final MapEntry(key: part, value: bytes) in parts.entries) {
    out
      ..add([part.index, 0])
      ..add(
        (ByteData(
          8,
        )..setUint64(0, bytes.length, Endian.little)).buffer.asUint8List(),
      )
      ..add(bytes);
  }
  return out.toBytes();
}

Set<ClipKind> _kindsOf(int bits) => {
  for (final kind in ClipKind.values)
    if (bits & (1 << kind.index) != 0) kind,
};

/// The general pasteboard.
///
/// Contents are never fetched as they are pasted: AppKit wants them before its call returns, on the thread Dart would fetch them on.
final class MacClipboard implements ClipboardSystem {
  MacClipboard(this.calls, {this.every = const Duration(milliseconds: 500)});

  final MacClipboardCalls calls;

  /// How often the change count is asked for.
  final Duration every;

  int _seen = -1, _own = -1;
  Timer? _timer;
  void Function(ClipboardNews?)? _told;

  @override
  bool get tells => true;

  @override
  Set<ClipKind> get neverTaken => const {};

  @override
  LaterContents get later => LaterContents.never;

  @override
  ClipboardOffer? get held => null;

  @override
  set onChange(void Function(ClipboardNews? news)? told) {
    _told = told;
    _timer?.cancel();
    _timer = null;
    if (told != null) unawaited(_watch());
  }

  Future<void> _watch() async {
    if (!await calls.load() || _told == null || _timer != null) return;
    _seen = calls.state(-1).count;
    _timer = Timer.periodic(every, (_) => _look());
  }

  void _look() {
    final (:count, :kinds) = calls.state(_seen);
    if (kinds == null) return;
    _seen = count;
    _told?.call(
      count == _own
          ? null
          : ClipboardNews(kinds: _kindsOf(kinds), isPrivate: kinds & 16 != 0),
    );
  }

  /// What is there now was put there by this app, by another way than [write].
  void tookAnotherWay() {
    if (_timer != null) _own = calls.state(-1).count;
  }

  @override
  Future<bool> write(ClipboardOffer offer) async {
    if (!await calls.load()) return false;
    Uint8List? text(ClipValue<String>? of) =>
        of == null ? null : utf8.encode(of.value!);
    final count = calls.writeParts(
      macBytesOf({
        MacPart.text: ?text(offer.text),
        MacPart.html: ?text(offer.html),
        MacPart.png: ?offer.picture?.value,
        MacPart.paths: ?switch (offer.files?.value) {
          final paths? => utf8.encode(paths.map((it) => '$it\u0000').join()),
          null => null,
        },
      }),
      isPrivate: offer.isPrivate,
    );
    if (count < 0) return false;
    _own = count;
    return true;
  }

  @override
  Future<ClipboardAnswer> read(ClipboardQuery query) async {
    if (!await calls.load()) return const ClipboardRefused();
    final bytes = calls.readParts(
      kinds: query.kinds.fold(0, (bits, kind) => bits | 1 << kind.index),
      maxBytes: query.maxBytes,
      alsoPrivate: query.alsoPrivate,
    );
    if (bytes == null) return const ClipboardRefused();
    final isPrivate = bytes.first != 0;
    if (isPrivate && !query.alsoPrivate) return const ClipboardIsPrivate();
    final parts = macPartsOf(Uint8List.sublistView(bytes, 1));
    String? text(MacPart part) => switch (parts[part]) {
      final it? => someText(utf8.decode(it, allowMalformed: true)),
      null => null,
    };
    final convert = calls.pngOfTiff;
    final tiff = parts[MacPart.tiff], paths = parts[MacPart.paths];
    return ClipboardRead(
      ClipboardContents(
        text: text(MacPart.text),
        html: text(MacPart.html),
        picture: tiff == null
            ? parts[MacPart.png]
            : await Isolate.run(() => convert(tiff)),
        files: paths == null ? const [] : desktopFilesOf(macPathsOf(paths)),
        isPrivate: isPrivate,
      ),
      tooLarge: {
        for (final MapEntry(key: part, value: bytes) in parts.entries)
          if (bytes == null)
            switch (part) {
              MacPart.text => ClipKind.text,
              MacPart.html => ClipKind.html,
              MacPart.png || MacPart.tiff => ClipKind.picture,
              MacPart.paths => ClipKind.files,
            },
      },
    );
  }
}
