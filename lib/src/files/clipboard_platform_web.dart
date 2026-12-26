import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import '../web/view_document_web.dart';
import 'clipboard_system.dart';
import 'clipboard_types.dart';

// A browser gives its clipboard to the window that has the focus and the person's click, so each window of the app has one of its own;
// the page's tells of changes for all.

const _types = {
  ClipKind.text: 'text/plain',
  ClipKind.html: 'text/html',
  ClipKind.picture: 'image/png',
};

final _page = WholeClipboard(BrowserClipboard(web.window));

ClipboardWatch get clipboardWatch => _page.watch;

WholeClipboard clipboardOf(BuildContext context) {
  final view = View.maybeOf(context)?.viewId;
  final window = (view == null ? null : documentOfView(view))?.defaultView;
  return window == null || window.strictEquals(web.window).toDart
      ? _page
      : WholeClipboard(BrowserClipboard(window));
}

// What this app wrote, in any of its windows: how many writes are under way, and until when a change is taken for one of them.
int _writing = 0;
final _since = Stopwatch()..start();
Duration _ownUntil = Duration.zero;

/// The clipboard as a script of [window] has it: no files, no private marks, and contents that come later are fetched as they are written.
final class BrowserClipboard implements ClipboardSystem {
  BrowserClipboard(this.window);

  final web.Window window;
  JSFunction? _listener;

  // None outside a secure context.
  JSObject? get _clipboard {
    final navigator = window.navigator as JSObject;
    return navigator.has('clipboard')
        ? navigator['clipboard'] as JSObject?
        : null;
  }

  @override
  bool get tells => _clipboard?.has('onclipboardchange') ?? false;

  @override
  set onChange(void Function(ClipboardNews? news)? told) {
    final clipboard = _clipboard as web.EventTarget?;
    if (_listener case final before?) {
      clipboard?.removeEventListener('clipboardchange', before);
      _listener = null;
    }
    if (told == null) return;
    final listener = _listener = ((web.Event event) {
      if (_writing > 0 || _since.elapsed < _ownUntil) return told(null);
      final types = (event as JSObject)['types'];
      told(
        ClipboardNews(
          kinds: types == null
              ? null
              : _kindsOf([
                  for (final type in (types as JSArray<JSString>).toDart)
                    type.toDart,
                ]),
        ),
      );
    }).toJS;
    clipboard?.addEventListener('clipboardchange', listener);
  }

  static Set<ClipKind> _kindsOf(List<String> types) => {
    for (final MapEntry(:key, :value) in _types.entries)
      if (types.contains(value)) key,
  };

  @override
  ClipboardOffer? get held => null;

  @override
  Set<ClipKind> get neverTaken => const {ClipKind.files};

  @override
  LaterContents get later => LaterContents.written;

  @override
  Future<ClipboardAnswer> read(ClipboardQuery query) async {
    if (!(_clipboard?.has('read') ?? false)) return const ClipboardRefused();
    final tooLarge = <ClipKind>{};
    try {
      // Asked before anything is awaited, while the click still counts.
      final items = (await window.navigator.clipboard.read().toDart).toDart;
      Future<web.Blob?> blobOf(ClipKind kind) async {
        final type = _types[kind];
        if (type == null || !query.kinds.contains(kind)) return null;
        for (final item in items) {
          if (!item.types.toDart.any((it) => it.toDart == type)) continue;
          final blob = await item.getType(type).toDart;
          if (blob.size <= query.maxBytes) return blob;
          tooLarge.add(kind);
        }
        return null;
      }

      final text = await blobOf(ClipKind.text);
      final html = await blobOf(ClipKind.html);
      final picture = await blobOf(ClipKind.picture);
      return ClipboardRead(
        ClipboardContents(
          text: text == null
              ? null
              : someText((await text.text().toDart).toDart),
          html: html == null
              ? null
              : someText((await html.text().toDart).toDart),
          picture: picture == null
              ? null
              : (await picture.arrayBuffer().toDart).toDart.asUint8List(),
        ),
        tooLarge: tooLarge,
      );
    } on Object {
      // A refusal (`NotAllowedError`), or a clipboard that changed under the read.
      return const ClipboardRefused();
    }
  }

  @override
  Future<bool> write(ClipboardOffer offer) async {
    if (!(_clipboard?.has('write') ?? false)) return false;
    // One promise each, so that the click still counts while contents are fetched.
    final item = JSObject();
    for (final MapEntry(key: kind, value: type) in _types.entries) {
      final value = offer[kind];
      if (value == null) continue;
      final blob = _blobOf(value, type).toJS;
      // A browser that refuses the write listens to it no more, and would tell the page of an error nobody caught.
      blob.toDart.ignore();
      item[type] = blob;
    }
    _writing++;
    try {
      await window.navigator.clipboard
          .write([web.ClipboardItem(item)].toJS)
          .toDart;
      return true;
    } on Object {
      return false;
    } finally {
      _writing--;
      // The browser tells of the change a moment after the write.
      _ownUntil = _since.elapsed + const Duration(milliseconds: 500);
    }
  }

  static Future<web.Blob> _blobOf(ClipValue<Object> value, String type) async {
    final got = value.value ?? await value.fetch!();
    if (got == null) throw StateError('nothing to put on the clipboard');
    return web.Blob(
      <JSAny>[got is Uint8List ? got.toJS : (got as String).toJS].toJS,
      web.BlobPropertyBag(type: type),
    );
  }
}
