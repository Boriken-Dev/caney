// The clipboard as a page's script has it, over a stand-in for the browser's: nothing here reaches the clipboard of whoever runs it.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:caney/src/files/clipboard_platform_web.dart';
import 'package:caney/src/files/clipboard_types.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

// A browser's clipboard: it waits for each part, and takes none when one does not come.
final class _Clipboard {
  _Clipboard({bool refuses = false}) {
    target
      ..['onclipboardchange'] = null
      ..['write'] =
          ((JSArray<web.ClipboardItem> items) =>
                  (refuses
                          ? Future<JSAny?>.error(StateError('refused'))
                          : _write(items.toDart.single))
                      .toJS)
              .toJS;
  }

  final target = web.EventTarget() as JSObject;
  final wrote = <List<String>>[];

  Future<JSAny?> _write(web.ClipboardItem item) async {
    final types = [for (final type in item.types.toDart) type.toDart];
    for (final type in types) {
      await item.getType(type).toDart;
    }
    wrote.add(types);
    return null;
  }

  BrowserClipboard get clipboard => BrowserClipboard(
    (JSObject()..['navigator'] = (JSObject()..['clipboard'] = target))
        as web.Window,
  );

  void change() => (target as web.EventTarget).dispatchEvent(
    web.Event('clipboardchange')
      ..setProperty('types'.toJS, ['text/plain'.toJS].toJS),
  );
}

ClipValue<T> _after<T extends Object>(int milliseconds, T? value) =>
    ClipValue.later(
      () => Future.delayed(Duration(milliseconds: milliseconds), () => value),
    );

void main() {
  test(
    'a write refused before its contents are there leaves no error of nobody',
    () async {
      final uncaught = <String>[];
      final listener = ((web.PromiseRejectionEvent event) {
        event.preventDefault();
        uncaught.add('${event.reason}');
      }).toJS;
      web.window.addEventListener('unhandledrejection', listener);
      addTearDown(
        () => web.window.removeEventListener('unhandledrejection', listener),
      );

      final wrote = await _Clipboard(refuses: true).clipboard
          .write(ClipboardOffer(picture: _after(50, null)));
      expect(wrote, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(uncaught, isEmpty);
    },
  );

  test('a kind that gives nothing leaves the others there', () async {
    final browser = _Clipboard();
    final wrote = await browser.clipboard.write(
      ClipboardOffer(
        text: const ClipValue('a'),
        html: _after(10, null),
        picture: _after(50, Uint8List.fromList([1])),
      ),
    );
    expect(wrote, isTrue);
    expect(browser.wrote.single.toSet(), {'text/plain', 'image/png'});
    expect(
      await browser.clipboard.write(ClipboardOffer(text: _after(10, null))),
      isFalse,
    );
    expect(browser.wrote, hasLength(1));
  });

  for (final (how, copy) in [
    (
      'another window',
      (_Clipboard browser) => browser.clipboard.write(
        const ClipboardOffer(text: ClipValue('newer')),
      ),
    ),
    (
      'copyText',
      (_Clipboard browser) async {
        copiesElsewhere();
        return true;
      },
    ),
  ]) {
    test('what the app copies by $how stays while a write waits', () async {
      final browser = _Clipboard();
      final slow = browser.clipboard.write(
        ClipboardOffer(
          text: _after(60, 'older'),
          html: const ClipValue('older'),
        ),
      );
      expect(await copy(_Clipboard()), isTrue);
      expect(await slow, isFalse);
      expect(browser.wrote, isEmpty);
    });
  }

  test('a change is the app\'s own only once its contents are there', () async {
    // The half second after a write of the tests before this one.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final browser = _Clipboard();
    final clipboard = browser.clipboard;
    final news = <ClipboardNews?>[];
    clipboard.onChange = news.add;
    addTearDown(() => clipboard.onChange = null);

    final refuses = _Clipboard(refuses: true);
    await refuses.clipboard.write(const ClipboardOffer(text: ClipValue('a')));
    browser.change();
    expect(news, [isNotNull], reason: 'the write before it was refused');

    final slow = clipboard.write(ClipboardOffer(text: _after(200, 'late')));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    browser.change();
    expect(news, [isNotNull, isNotNull], reason: 'nothing is there to write');
    expect(await slow, isTrue);
    browser.change();
    expect(news.last, isNull);
  });
}
