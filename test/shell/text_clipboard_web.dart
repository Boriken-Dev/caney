import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

/// The page's `navigator.clipboard.writeText` for one test, which tells [copied] and writes nothing; its
/// `document.execCommand` does nothing, and no `copy` of the page's goes on either: a test writes no clipboard.
void standForTheBrowsers(void Function(String text) copied) {
  final clipboard = web.window.navigator.clipboard as JSObject;
  clipboard['writeText'] = ((JSString text) {
    copied(text.toDart);
    // Done at once: a real promise would wait for the browser's own turn, which a widget test does not give.
    return JSObject()
      // Written in JavaScript: what Dart passes here is no `JSFunction` to the type check of a debug build.
      ..['then'] = (globalContext['Function']! as JSFunction)
          .callAsConstructor<JSFunction>('done'.toJS, 'done(null)'.toJS);
  }).toJS;
  final document = web.document as JSObject;
  document['execCommand'] = ((JSString command) => false).toJS;
  final refuse = ((web.Event event) => event.preventDefault()).toJS;
  web.document.addEventListener(
    'copy',
    refuse,
    web.AddEventListenerOptions(capture: true),
  );
  addTearDown(() {
    clipboard.delete('writeText'.toJS);
    document.delete('execCommand'.toJS);
    web.document.removeEventListener(
      'copy',
      refuse,
      web.EventListenerOptions(capture: true),
    );
  });
}
