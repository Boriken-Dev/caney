import 'dart:async';
import 'dart:ui' show Offset, PlatformDispatcher;

import 'package:flutter/foundation.dart';

import 'clipboard_system.dart';
import 'clipboard_types.dart';
import 'desktop_hub.dart';
import 'listen_io.dart';
import 'pasted_picture.dart';
import 'window_file.dart';

/// Drops and pastes on a desktop for an app's widget tests, in place of the system's until [dispose].
///
/// The app's `FileDropArea`s and `FilePasteArea`s and caney's rules run as in the app: the innermost area at a point, the
/// innermost focused area for a paste, files alone kept from the field, text beside them given only with `alsoWithText`. Nothing
/// of the system is registered or read. Make one in `setUp` and dispose it in `tearDown`; one at a time.
///
/// A drop: [over] as the drag moves, [leave] as it goes, [drop] to let go, each at a point of a view in its logical pixels. Pump
/// after them for an area's `builder` to be drawn again. A paste: [copy] what the clipboard holds, then press the platform's paste
/// key with the `WidgetTester` (Ctrl+V or Shift+Insert, Cmd+V where `defaultTargetPlatform` was macOS as this was made);
/// `clipboardFiles` reads the same clipboard.
///
/// The clipboard of every kind is the same one: [copy] is another program's, which `clipboardWatch` tells and `readClipboard` reads, and
/// [written] is what `writeClipboard` put there. Without a [TestDesktopFiles] `flutter test` has no clipboard: it is not watched, reads
/// are refused and writes unavailable.
final class TestDesktopFiles {
  /// Puts the stand-ins in place. [filesOf] makes the files of the paths dropped and pasted; by default each is the file at its
  /// path, its size read from the disk when there is one.
  ///
  /// With [answersLate] the clipboard answers as Linux's does: a paste key that may carry files is held from the field, and
  /// `clipboardFiles` waits, until [answer]. A test may let the key go before that, as a quick tap does.
  TestDesktopFiles({
    List<WindowFile> Function(List<String> paths)? filesOf,
    this.answersLate = false,
  }) : _filesOf = filesOf ?? desktopFilesOf {
    if (_current != null) {
      throw StateError('another TestDesktopFiles is in place: dispose it');
    }
    _current = this;
    _files = DesktopFiles(
      drops: _drops,
      clipboard: _clipboard,
      pasteKeys: defaultTargetPlatform == TargetPlatform.macOS
          ? macPasteKeys
          : windowsPasteKeys,
      say: said.add,
      filesOf: _filesOf,
    );
    desktopFilesForTesting = _files;
    wholeClipboardForTesting = WholeClipboard(_whole, filesOf: _filesOf);
  }

  static TestDesktopFiles? _current;

  /// Whether the clipboard answers only at [answer].
  final bool answersLate;

  final List<WindowFile> Function(List<String> paths) _filesOf;
  late final DesktopFiles _files;
  late final _drops = _Drops();
  late final _whole = _WholeClipboard(this);
  late final _clipboard = answersLate ? _LateClipboard(this) : _Clipboard(this);

  /// What caney said for the developer (a drop target another plug-in holds, say), in order.
  final said = <String>[];

  /// The view of a call that names none: the implicit view, the one a `WidgetTester` draws in.
  static int get _defaultView =>
      PlatformDispatcher.instance.implicitView?.viewId ?? 0;

  /// Whether an area of the view [viewId] listens for drops (the default view when null).
  bool listening({int? viewId}) =>
      _drops.sinks.containsKey(viewId ?? _defaultView);

  /// A drag of [paths] over [where] in the view [viewId]: entering, or moving when it is over the view already. Answers whether an
  /// area would take it there; [copyAllowed] false is a source that only moves, which no area takes.
  bool over(
    List<String> paths,
    Offset where, {
    int? viewId,
    bool copyAllowed = true,
  }) {
    final view = viewId ?? _defaultView;
    final sink = _drops.sinks[view];
    if (sink == null) return false;
    _drops.at = where;
    final allowed = copyAllowed ? dropEffectCopy : 2;
    final effect = _drops.entered.add(view)
        ? sink.enter(_Paths(paths), 0, 0, allowed)
        : sink.over(0, 0, allowed);
    return effect == dropEffectCopy;
  }

  /// The drag leaves the view [viewId] without a drop.
  void leave({int? viewId}) {
    final view = viewId ?? _defaultView;
    if (_drops.entered.remove(view)) _drops.sinks[view]?.leave();
  }

  /// Drops [paths] at [where] in the view [viewId], entering there first if the drag was not over it. Answers whether an area
  /// took them; that area's `onFiles` has run by then.
  bool drop(
    List<String> paths,
    Offset where, {
    int? viewId,
    bool copyAllowed = true,
  }) {
    final view = viewId ?? _defaultView;
    final sink = _drops.sinks[view];
    if (sink == null) return false;
    if (!_drops.entered.contains(view)) {
      over(paths, where, viewId: view, copyAllowed: copyAllowed);
    }
    _drops.entered.remove(view);
    _drops.at = where;
    final effect = sink.drop(
      _Paths(paths),
      0,
      0,
      copyAllowed ? dropEffectCopy : 2,
    );
    return effect == dropEffectCopy;
  }

  /// Puts on the clipboard, as another program does, files by their [paths], else a PNG [picture], and [text] and [html] beside either or
  /// alone; an empty call empties it. [isPrivate] marks them as a password manager does.
  void copy({
    List<String> paths = const [],
    Uint8List? picture,
    String? text,
    String? html,
    bool isPrivate = false,
  }) {
    _clipboard
      ..paths = paths
      ..picture = paths.isEmpty ? picture : null
      ..text = text ?? ''
      ..held = false;
    _whole.copied(html: html, isPrivate: isPrivate);
  }

  /// What `writeClipboard` put on the clipboard, until something else is copied. Contents that come later are fetched by its `fetch`, as a
  /// program that pastes does.
  ClipboardOffer? get written => _whole.held;

  /// Whether another program holds the clipboard open: a paste then gives no files and the key goes on to the field, and reads and writes
  /// are refused.
  set clipboardHeld(bool held) => _clipboard.held = held;

  /// Answers every read that waits, with what the clipboard held as it was asked; pump after it. An area's `onFiles` runs then,
  /// and in the same turn the field gets the key when the paste is its own too. A [StateError] when nothing waits.
  void answer() {
    final clipboard = _clipboard;
    if (clipboard is! _LateClipboard || clipboard.waiting.isEmpty) {
      throw StateError('no paste waits for the clipboard');
    }
    clipboard.answer();
  }

  /// How many times a paste read the clipboard.
  int get clipboardReads => _clipboard.reads;

  /// Puts the system's drops and pastes back.
  void dispose() {
    if (!identical(_current, this)) return;
    _current = null;
    if (identical(desktopFilesForTesting, _files)) {
      desktopFilesForTesting = null;
    }
    wholeClipboardForTesting = null;
  }
}

final class _Paths implements DropData {
  const _Paths(this.paths);

  @override
  final List<String> paths;

  @override
  bool get hasFiles => paths.isNotEmpty;
}

// A window is its view's id; points are given as they are, in the view's logical pixels.
final class _Drops implements DropSystem {
  final sinks = <int, DropSink>{};
  final entered = <int>{};
  Offset at = Offset.zero;

  @override
  int windowOf(int viewId) => viewId + 1;

  @override
  bool onWindowThread(int window) => true;

  @override
  int register(int window, DropSink sink) {
    sinks[window - 1] = sink;
    return 0;
  }

  @override
  String failure(int result) => 'failed $result';

  @override
  void revoke(int window) {
    sinks.remove(window - 1);
    entered.remove(window - 1);
  }

  @override
  Offset toView(int window, int x, int y) => at;
}

final class _WholeClipboard implements ClipboardSystem {
  _WholeClipboard(this.owner);

  final TestDesktopFiles owner;
  void Function(ClipboardNews? news)? _told;
  String? _html;
  bool _isPrivate = false;

  @override
  ClipboardOffer? held;

  @override
  bool get tells => true;

  @override
  Set<ClipKind> get neverTaken => const {};

  @override
  LaterContents get later => LaterContents.pasted;

  @override
  set onChange(void Function(ClipboardNews? news)? told) => _told = told;

  ClipboardContents get _contents => ClipboardContents(
    text: someText(owner._clipboard.text),
    html: _html,
    picture: owner._clipboard.picture,
    files: owner._filesOf(owner._clipboard.paths),
    isPrivate: _isPrivate,
  );

  void copied({required String? html, required bool isPrivate}) {
    held = null;
    _html = html;
    _isPrivate = isPrivate;
    _told?.call(ClipboardNews(kinds: _contents.kinds, isPrivate: isPrivate));
  }

  @override
  Future<ClipboardAnswer> read(ClipboardQuery query) async {
    if (owner._clipboard.held) return const ClipboardRefused();
    if (_isPrivate && !query.alsoPrivate) return const ClipboardIsPrivate();
    final all = _contents;
    final tooLarge = <ClipKind>{};
    T? of<T>(ClipKind kind, T? value, int size) {
      if (value == null || !query.kinds.contains(kind)) return null;
      if (size <= query.maxBytes) return value;
      tooLarge.add(kind);
      return null;
    }

    return ClipboardRead(
      ClipboardContents(
        text: of(ClipKind.text, all.text, (all.text?.length ?? 0) * 2),
        html: of(ClipKind.html, all.html, (all.html?.length ?? 0) * 2),
        picture: of(ClipKind.picture, all.picture, all.picture?.length ?? 0),
        files: of(ClipKind.files, all.files, 0) ?? const [],
        isPrivate: _isPrivate,
      ),
      tooLarge: tooLarge,
    );
  }

  @override
  Future<bool> write(ClipboardOffer offer) async {
    if (owner._clipboard.held) return false;
    held = offer;
    owner._clipboard
      ..paths = offer.files?.value ?? const []
      ..picture = offer.files?.value == null ? offer.picture?.value : null
      ..text = offer.text?.value ?? '';
    _told?.call(null);
    return true;
  }
}

base class _Clipboard implements ClipboardReader {
  _Clipboard(this.owner);

  final TestDesktopFiles owner;
  List<String> paths = const [];
  Uint8List? picture;
  String text = '';
  bool held = false;
  int reads = 0;

  @override
  ClipContents? read({required bool withText}) {
    reads++;
    if (held) return null;
    final hasText = text.isNotEmpty;
    final hasFiles = paths.isNotEmpty || picture != null;
    if (!hasFiles || (hasText && !withText)) {
      return (hasText: hasText, hasFiles: hasFiles, files: const []);
    }
    return (
      hasText: hasText,
      hasFiles: true,
      files: paths.isNotEmpty
          ? owner._filesOf(paths)
          : [PastedPicture.png(picture!)],
    );
  }
}

final class _LateClipboard extends _Clipboard implements LaterClipboardReader {
  _LateClipboard(super.owner);

  final waiting = <void Function()>[];

  void answer() {
    final all = waiting.toList();
    waiting.clear();
    for (final each in all) {
      each();
    }
  }

  @override
  bool get mayHoldFiles => paths.isNotEmpty || picture != null;

  @override
  Future<ClipContents?> readLater({required bool withText}) {
    final held = read(withText: withText);
    final done = Completer<ClipContents?>();
    waiting.add(() => done.complete(held));
    return done.future;
  }
}
