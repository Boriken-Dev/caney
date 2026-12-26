import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'clipboard_system.dart';
import 'clipboard_types.dart';
import 'desktop_hub.dart' show desktopFilesOf;
import 'linux_files.dart';

// The clipboard of every kind on Linux, over GTK 3. GTK asks this isolate for what the app put there as a program pastes it. Contents still
// to be fetched hold GTK's event back; it is given to GTK again once they are there, and GTK answers the program then.

/// What KDE's password programs put beside a password, and what this clipboard puts beside private contents.
const linuxPrivateTarget = 'x-kde-passwordManagerHint';

const _html = 'text/html', _png = 'image/png';

/// The targets [kind] is offered as; a paste asks for one of them.
List<String> linuxTargetsOf(ClipKind kind) => switch (kind) {
  ClipKind.text => const ['UTF8_STRING', 'text/plain'],
  ClipKind.html => const [_html],
  ClipKind.picture => const [_png],
  ClipKind.files => const [linuxCopiedFiles, linuxUriList],
};

ClipKind? _kindOf(String target) => ClipKind.values
    .where((kind) => linuxTargetsOf(kind).contains(target))
    .firstOrNull;

/// The kinds a program offers with [targets].
Set<ClipKind> linuxKindsOf(List<String> targets) => {
  if (targets.any(linuxTextTargets.contains)) ClipKind.text,
  if (targets.contains(_html)) ClipKind.html,
  if (targets.any(linuxPictureTargets.contains)) ClipKind.picture,
  if (targets.contains(linuxCopiedFiles) || targets.contains(linuxUriList))
    ClipKind.files,
};

/// HTML as programs on Linux write it: UTF-8, or UTF-16 with its mark, and perhaps a zero at the end.
String linuxHtmlOf(Uint8List bytes) {
  final little = bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE;
  final big = bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF;
  final data = ByteData.sublistView(bytes);
  final text = little || big
      ? String.fromCharCodes([
          for (var at = 2; at + 1 < bytes.length; at += 2)
            data.getUint16(at, little ? Endian.little : Endian.big),
        ])
      : utf8.decode(bytes, allowMalformed: true);
  final end = text.indexOf('\u0000');
  return end < 0 ? text : text.substring(0, end);
}

/// The app's offer while GTK holds it.
final class LinuxOffer implements LinuxOwner {
  LinuxOffer(
    this.gtk,
    this.offer, {
    required this.onLost,
    this.patience = const Duration(seconds: 10),
  });

  final LinuxSelection gtk;
  final ClipboardOffer offer;
  final void Function(LinuxOffer offer) onLost;

  /// How long a program that pastes waits for contents that are fetched.
  final Duration patience;

  final _there = <ClipKind, Object?>{};
  final _waiting = <int>{};
  bool _lost = false;

  List<String> get targets => [
    for (final kind in const [
      ClipKind.files,
      ClipKind.html,
      ClipKind.text,
      ClipKind.picture,
    ])
      if (offer[kind] != null) ...linuxTargetsOf(kind),
    if (offer.isPrivate || offer.later.isNotEmpty) linuxPrivateTarget,
  ];

  @override
  bool holds(String target, int request) {
    final kind = _kindOf(target);
    final fetch = kind == null ? null : offer[kind]?.fetch;
    if (fetch == null || _there.containsKey(kind)) return false;
    _waiting.add(request);
    // GTK calls this outside the engine's tasks, and what a future does next runs only after one: a timer makes one.
    Zone.root.createTimer(Duration.zero, () async {
      Object? value;
      var came = true;
      try {
        value = await fetch().timeout(patience);
      } on TimeoutException {
        came = false;
      }
      if (!_waiting.remove(request)) return;
      _there[kind!] = value;
      gtk.resume(request);
      // Asked again by the next paste, which may find it there.
      if (!came) _there.remove(kind);
    });
    return true;
  }

  @override
  Uint8List? dataOf(String target) {
    if (target == linuxPrivateTarget) return utf8.encode('secret');
    final kind = _kindOf(target);
    if (kind == null) return null;
    final value = offer[kind]?.value ?? _there[kind];
    return switch (value) {
      null => null,
      final Uint8List png => png,
      // Without a charset several programs take it for another one.
      final String text when target == _html => utf8.encode(
        text.contains('charset')
            ? text
            : '<meta http-equiv="content-type" content="text/html; charset=utf-8">$text',
      ),
      final String text => utf8.encode(text),
      final List<String> paths => utf8.encode(_addresses(paths, target)),
      _ => null,
    };
  }

  static String _addresses(List<String> paths, String target) {
    final uris = paths.map((path) => Uri.file(path, windows: false));
    return target == linuxCopiedFiles
        ? 'copy\n${uris.join('\n')}'
        : uris.map((uri) => '$uri\r\n').join();
  }

  @override
  void lost() {
    if (_lost) return;
    _lost = true;
    final waiting = _waiting.toList();
    _waiting.clear();
    waiting.forEach(gtk.forget);
    onLost(this);
  }
}

/// The clipboard of a Linux app.
///
/// On Wayland a program hears of the clipboard, reads it and writes it only while a window of its own has the keyboard; on X11 at any time.
final class LinuxWholeClipboard implements ClipboardSystem {
  LinuxWholeClipboard(this.gtk);

  final LinuxSelection gtk;
  void Function(ClipboardNews?)? _told;
  bool _listening = false;
  int _asked = 0;
  LinuxOffer? _held;

  @override
  bool get tells => true;

  @override
  Set<ClipKind> get neverTaken => const {};

  @override
  LaterContents get later => LaterContents.pasted;

  @override
  ClipboardOffer? get held => _held?.offer;

  @override
  set onChange(void Function(ClipboardNews? news)? told) {
    _told = told;
    if (told == null || _listening) return;
    _listening = true;
    gtk.watchClipboard(_changed);
  }

  void _changed() {
    if (_told == null) return;
    final asked = ++_asked;
    // Whose it is is asked once the targets are there: a compositor may say that the app's own are gone after it tells of the others'.
    gtk.readClipboardTargets((targets) {
      if (asked != _asked) return;
      _told?.call(
        gtk.ownsClipboard
            ? null
            : ClipboardNews(
                kinds: linuxKindsOf(targets ?? const []),
                isPrivate: targets?.contains(linuxPrivateTarget) ?? false,
              ),
      );
    });
  }

  @override
  Future<bool> write(ClipboardOffer offer) async {
    if (!gtk.mayUseClipboard) return false;
    final before = _held;
    final made = _held = LinuxOffer(
      gtk,
      offer,
      onLost: (lost) {
        if (identical(_held, lost)) _held = null;
      },
    );
    if (gtk.own(made.targets, made)) return true;
    _held = before;
    return false;
  }

  Future<T?> _ask<T>(void Function(void Function(T?) answer) ask) {
    final done = Completer<T?>();
    ask(done.complete);
    Zone.root.createTimer(Duration.zero, () {});
    return done.future;
  }

  @override
  Future<ClipboardAnswer> read(ClipboardQuery query) async {
    // What GTK has then may be of before: the compositor tells only the program in use of a change.
    if (!gtk.mayUseClipboard) return const ClipboardRefused();
    final targets = await _ask<List<String>>(gtk.readClipboardTargets);
    // GTK says the same of an empty clipboard and of a program that does not answer.
    if (targets == null) return const ClipboardRead(ClipboardContents());
    final isPrivate = targets.contains(linuxPrivateTarget);
    if (isPrivate && !query.alsoPrivate) return const ClipboardIsPrivate();
    final tooLarge = <ClipKind>{};
    Future<(String, Uint8List)?> of(ClipKind kind, List<String> wanted) async {
      if (!query.kinds.contains(kind)) return null;
      final target = wanted.where(targets.contains).firstOrNull;
      if (target == null) return null;
      final data = await _ask<Uint8List>(
        (answer) => gtk.readClipboard(target, answer),
      );
      if (data == null || data.isEmpty) return null;
      if (data.length <= query.maxBytes) return (target, data);
      tooLarge.add(kind);
      return null;
    }

    // One at a time: GTK takes one question at a time.
    final text = await of(ClipKind.text, linuxTextTargets);
    final html = await of(ClipKind.html, const [_html]);
    final picture = await of(ClipKind.picture, linuxPictureTargets);
    final files = await of(ClipKind.files, const [
      linuxCopiedFiles,
      linuxUriList,
    ]);
    final convert = gtk.pngOf;
    return ClipboardRead(
      ClipboardContents(
        text: text == null
            ? null
            : someText(utf8.decode(text.$2, allowMalformed: true)),
        html: html == null ? null : someText(linuxHtmlOf(html.$2)),
        picture: switch (picture) {
          null => null,
          (_png, final data) => data,
          (_, final data) => await Isolate.run(() => convert(data)),
        },
        files: switch (files) {
          null => const [],
          (linuxCopiedFiles, final data) => desktopFilesOf(
            linuxPathsOfCopiedFiles(data),
          ),
          (_, final data) => desktopFilesOf(linuxPathsOfUriList(data)),
        },
        isPrivate: isPrivate,
      ),
      tooLarge: tooLarge,
    );
  }
}
