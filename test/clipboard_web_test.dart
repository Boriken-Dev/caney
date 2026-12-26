// The clipboard as a page's script has it, over a stand-in for the browser's: nothing here reaches the clipboard of whoever runs it.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:caney/src/files/clipboard_platform_web.dart';
import 'package:caney/src/files/clipboard_types.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

void main() {
  test(
    'a write refused before its contents are there leaves no error of nobody',
    () async {
      final clipboard = JSObject()
        ..['write'] = ((JSAny? items) => Future<JSAny?>.error(
          StateError('refused'),
        ).toJS).toJS;
      final window = JSObject()
        ..['navigator'] = (JSObject()..['clipboard'] = clipboard);
      final uncaught = <String>[];
      final listener = ((web.PromiseRejectionEvent event) {
        event.preventDefault();
        uncaught.add('${event.reason}');
      }).toJS;
      web.window.addEventListener('unhandledrejection', listener);
      addTearDown(
        () => web.window.removeEventListener('unhandledrejection', listener),
      );

      final wrote = await BrowserClipboard(window as web.Window).write(
        ClipboardOffer(
          picture: ClipValue.later(
            () => Future.delayed(const Duration(milliseconds: 50), () => null),
          ),
        ),
      );
      expect(wrote, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(uncaught, isEmpty);
    },
  );
}
