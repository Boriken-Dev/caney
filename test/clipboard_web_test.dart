// The clipboard as a page's script has it, over a stand-in for the browser's: nothing here reaches the clipboard of whoever runs it.
@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:caney/src/files/calls.dart';
import 'package:caney/src/files/clipboard_calls.dart' show readClipboard;
import 'package:caney/src/files/clipboard_platform_web.dart';
import 'package:caney/src/files/clipboard_types.dart';
import 'package:caney/src/files/secret_clearing.dart';
import 'package:caney/src/files/window_file.dart';
import 'package:caney/src/windows/attention_web.dart' show pageAttention;
import 'package:flutter/widgets.dart';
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
    await slowWrite?.future;
    wrote.add(types);
    onWrite?.call();
    return null;
  }

  BrowserClipboard get clipboard => BrowserClipboard(
    (JSObject()..['navigator'] = (JSObject()..['clipboard'] = target))
        as web.Window,
  );

  final texts = <String>[];

  /// Called as a write is done, before the page hears of it.
  void Function()? onWrite;

  /// Holds a write, once its contents are there.
  Completer<void>? slowWrite;

  /// Holds a `writeText`.
  Completer<void>? slow;
  bool focused = true, takesText = true;

  // The clipboard in a window with the focus.
  BrowserClipboard get used {
    target['writeText'] = ((JSString text) {
      if (!takesText) {
        return Future<JSAny?>.error(StateError('refused')).toJS;
      }
      texts.add(text.toDart);
      return (slow?.future ?? Future<void>.value())
          .then<JSAny?>((_) => null)
          .toJS;
    }).toJS;
    final window = web.EventTarget() as JSObject;
    window
      ..['closed'] = false.toJS
      ..['document'] = (JSObject()..['hasFocus'] = (() => focused.toJS).toJS)
      ..['navigator'] = (JSObject()..['clipboard'] = target);
    return BrowserClipboard(window as web.Window);
  }

  void change() => (target as web.EventTarget).dispatchEvent(
    web.Event('clipboardchange')
      ..setProperty('types'.toJS, ['text/plain'.toJS].toJS),
  );
}

ClipValue<T> _after<T extends Object>(int milliseconds, T? value) =>
    ClipValue.later(
      () => Future.delayed(Duration(milliseconds: milliseconds), () => value),
    );

// Puts a clipboard in the page's place whose reads the person is asked about: they are answered as the completer is.
Completer<String> _asks() {
  final answer = Completer<String>();
  answer.future.ignore();
  JSPromise<T> read<T extends JSAny?>(T Function(String text) of) =>
      answer.future.then(of).toJS;
  final clipboard = JSObject()
    ..['readText'] = (() => read((text) => text.toJS)).toJS
    ..['read'] = (() => read(
      (text) => [
        web.ClipboardItem(
          JSObject()
            ..['image/png'] = web.Blob(
              [text.toJS].toJS,
              web.BlobPropertyBag(type: 'image/png'),
            ),
        ),
      ].toJS,
    )).toJS;
  final object = globalContext['Object'] as JSObject;
  object.callMethod<JSAny?>(
    'defineProperty'.toJS,
    web.window.navigator as JSObject,
    'clipboard'.toJS,
    JSObject()
      ..['value'] = clipboard
      ..['configurable'] = true.toJS,
  );
  addTearDown(
    () => (web.window.navigator as JSObject).delete('clipboard'.toJS),
  );
  return answer;
}

void main() {
  group('a browser asks the person before it reads', () {
    for (final (name, ask, given, none)
        in <(String, Future<Object> Function(BuildContext), Object, Object)>[
          (
            'clipboardText',
            clipboardText,
            isA<PastedText>(),
            isA<PasteUnanswered>(),
          ),
          (
            'readClipboard',
            readClipboard,
            isA<ClipboardRead>(),
            isA<ClipboardUnanswered>(),
          ),
          ('clipboardFiles', clipboardFiles, hasLength(1), isEmpty),
        ]) {
      Future<List<Object>> asked(WidgetTester tester) async {
        await tester.pumpWidget(const SizedBox());
        final heard = <Object>[];
        unawaited(ask(tester.element(find.byType(SizedBox))).then(heard.add));
        return heard;
      }

      // The browser's promises are answered in real time.
      Future<void> settle(WidgetTester tester) async {
        for (var turn = 0; turn < 5; turn++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
      }

      testWidgets('$name: who reads the question first is given it', (
        tester,
      ) async {
        final answer = _asks();
        final heard = await asked(tester);
        await tester.pump(const Duration(seconds: 25));
        expect(heard, isEmpty);
        answer.complete('a');
        await settle(tester);
        expect(heard.single, given);
      });

      testWidgets('$name: left alone it ends, and nothing comes late', (
        tester,
      ) async {
        final answer = _asks();
        final heard = await asked(tester);
        await tester.pump(const Duration(seconds: 31));
        expect(heard.single, none);
        answer.complete('a');
        await settle(tester);
        expect(heard, hasLength(1));
      });
    }
  });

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
    ('copyText', (_Clipboard browser) => copyElsewhere(() async => true)),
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

  group('a secret', () {
    const secret = ClipboardOffer(text: ClipValue('s'));
    late _Clipboard browser;
    late BrowserClipboard clipboard;
    late List<SecretPlace> places;

    Future<SecretClearing> copied({bool told = true}) async {
      places = [];
      final written = clipboard.follow(places.add);
      await clipboard.write(secret);
      if (told) browser.change();
      return written(written: true);
    }

    void leave() {
      for (final told in pageAttention.onLeft.toList()) {
        told();
      }
    }

    setUp(() async {
      browser = _Clipboard();
      clipboard = browser.used;
      expect(await copied(), SecretClearing.ifFocused);
    });

    test('is written over while its window has kept the focus', () async {
      expect(await clipboard.takeBack(secret), isTrue);
      expect(browser.texts, hasLength(1));
      expect(await clipboard.takeBack(secret), isFalse);
      expect(browser.texts, hasLength(1), reason: 'nothing is followed');
    });

    test(
      'stays once its window was left, whatever the browser tells',
      () async {
        leave();
        expect(places, [SecretPlace.stays]);
        // Something else is copied elsewhere, and the page is not told.
        expect(await clipboard.takeBack(secret), isFalse);
        expect(browser.texts, isEmpty);
        leave();
        expect(places, hasLength(1));
        expect(await clipboard.takeBack(null, asked: true), isTrue);
        expect(browser.texts, hasLength(1));
      },
    );

    test('stays without the focus, though nothing told of its loss', () async {
      browser.focused = false;
      expect(await clipboard.takeBack(secret), isFalse);
      browser.focused = true;
      expect(await clipboard.takeBack(secret), isFalse);
      expect(places, [SecretPlace.stays]);
      expect(browser.texts, isEmpty);
    });

    test('stays when the browser refuses', () async {
      browser.takesText = false;
      expect(await clipboard.takeBack(secret), isFalse);
      expect(places, [SecretPlace.stays]);
    });

    test('may be asked for in another window while it is fetched', () async {
      final come = Completer<String?>();
      final asked = <SecretPlace>[];
      final written = clipboard.follow(asked.add);
      final wrote = clipboard.write(
        ClipboardOffer(text: ClipValue.later(() => come.future)),
      );
      leave();
      come.complete('s');
      expect(await wrote, isTrue);
      expect(written(written: true), SecretClearing.ifFocused);
      expect(asked, isEmpty);
      leave();
      expect(asked, [SecretPlace.stays]);
    });

    test('is not said to be gone for a change that was told late', () async {
      final asked = <SecretPlace>[];
      final written = clipboard.follow(asked.add);
      browser.onWrite = browser.change;
      await clipboard.write(secret);
      expect(written(written: true), SecretClearing.ifFocused);
      browser.change();
      expect(asked, [SecretPlace.stays]);
    });

    test('is said to stay where its window has no focus as it comes', () async {
      final written = clipboard.follow(places.add);
      await clipboard.write(
        ClipboardOffer(
          text: ClipValue.later(() async {
            browser.focused = false;
            return 's';
          }),
        ),
      );
      browser.focused = true;
      expect(written(written: true), SecretClearing.never);
    });

    test('is cleared while a newer copy is still fetched', () async {
      final come = Completer<String?>();
      final newer = clipboard.write(
        ClipboardOffer(text: ClipValue.later(() => come.future)),
      );
      expect(await clipboard.takeBack(secret), isTrue);
      expect(browser.texts, hasLength(1));
      come.complete('b');
      expect(await newer, isTrue);
    });

    test('its clearing gives way to a newer copy that is written', () async {
      final slow = browser.slowWrite = Completer();
      final newer = clipboard.write(const ClipboardOffer(text: ClipValue('b')));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(await clipboard.takeBack(secret), isFalse);
      expect([browser.texts, places], [isEmpty, isEmpty]);
      slow.complete();
      expect(await newer, isTrue);
      expect(places, [SecretPlace.gone]);

      expect(await copied(), SecretClearing.ifFocused);
      final slowText = Completer<bool>();
      final text = copyElsewhere(() => slowText.future);
      expect(await clipboard.takeBack(secret), isFalse);
      slowText.complete(true);
      await text;
      expect(places, [SecretPlace.gone]);
      expect(browser.texts, isEmpty);
    });

    test('a newer copy waits for a clearing that began under it', () async {
      final come = Completer<String?>();
      final newer = clipboard.write(
        ClipboardOffer(text: ClipValue.later(() => come.future)),
      );
      final slow = browser.slow = Completer();
      final taken = clipboard.takeBack(secret);
      final before = browser.wrote.length;
      come.complete('b');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(browser.wrote, hasLength(before));
      slow.complete();
      expect([await taken, await newer], [true, true]);
    });

    test('a newer copy waits for a clearing under way', () async {
      final slow = browser.slow = Completer();
      final taken = clipboard.takeBack(secret);
      final before = browser.wrote.length;
      final newer = clipboard.write(
        const ClipboardOffer(text: ClipValue('newer')),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(browser.wrote, hasLength(before));
      slow.complete();
      expect([await taken, await newer], [true, true]);
      expect(browser.wrote, hasLength(before + 1));
    });

    test('is gone once others copied, however soon after it', () async {
      browser.change();
      expect(places, [SecretPlace.gone]);
      expect(await clipboard.takeBack(secret), isFalse);
      expect(browser.texts, isEmpty);
    });

    test('stays when the first word of a change comes late', () async {
      expect(await copied(told: false), SecretClearing.ifFocused);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      browser.change();
      expect(places, [SecretPlace.stays]);
      expect(await clipboard.takeBack(secret), isFalse);
      expect(browser.texts, isEmpty);
    });

    test('is gone once the app copied, in whatever way', () async {
      await _Clipboard().clipboard.write(
        const ClipboardOffer(text: ClipValue('b')),
      );
      expect(places, [SecretPlace.gone]);
      await copied();
      await copyElsewhere(() async => true);
      expect(places, [SecretPlace.gone]);
      expect(await clipboard.takeBack(secret), isFalse);
      expect(browser.texts, isEmpty);
    });

    test('a write that is refused leaves the one before it followed', () async {
      final written = clipboard.follow((_) => fail('it was not written'));
      expect(written(written: false), SecretClearing.never);
      expect(await clipboard.takeBack(secret), isTrue);
    });
  });

  test('a browser with no word of changes clears by a press alone', () async {
    final browser = _Clipboard();
    final clipboard = browser.used;
    browser.target.delete('onclipboardchange'.toJS);
    final written = clipboard.follow((_) {});
    expect(written(written: true), SecretClearing.never);
    expect(await clipboard.takeBack(null), isFalse);
    expect(browser.texts, isEmpty);
    expect(await clipboard.takeBack(null, asked: true), isTrue);
    expect(browser.texts, hasLength(1));
  });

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
