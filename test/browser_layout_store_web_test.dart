// browserLayoutStore in a browser: flutter test --platform chrome test/browser_layout_store_web_test.dart
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:caney/shell.dart';
import 'package:caney/web.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

void main() {
  const key = 'caney test layout';
  tearDown(() => web.window.localStorage.removeItem(key));

  test('a layout is there again at once', () async {
    final first = ShellLayout(store: browserLayoutStore(key))..select('b');
    await first.flush();
    final again = ShellLayout(store: browserLayoutStore(key));
    expect(again.section, 'b');
    first.dispose();
    again.dispose();
  });

  test('refused by the browser: kept while the page is open', () async {
    final prototype = (web.window as JSObject)
        .getProperty<JSObject>('Storage'.toJS)
        .getProperty<JSObject>('prototype'.toJS);
    final set = prototype.getProperty<JSAny?>('setItem'.toJS);
    prototype.setProperty(
      'setItem'.toJS,
      ((JSAny? _, JSAny? _) => throw StateError('full')).toJS,
    );
    addTearDown(() => prototype.setProperty('setItem'.toJS, set));
    final store = browserLayoutStore(key);
    await store.write('{"section":"c"}');
    expect(web.window.localStorage.getItem(key), isNull);
    expect(store.readNow(), '{"section":"c"}');
  });
}
