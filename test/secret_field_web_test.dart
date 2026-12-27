// The copy and the cut a browser makes of a field by itself, over a stand-in for its clipboard: nothing here reaches the clipboard of whoever
// runs it. The engine's field is a stand-in too, since a widget test types into none.
@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:caney/secret.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

const _secret = 'hunter2 zebra';

void main() {
  late List<String> written;
  // How many events were over before the clipboard was written to: it is to be written inside the event.
  late List<bool> inside;
  var during = false;
  var refuses = false;

  setUp(() {
    written = [];
    inside = [];
    refuses = false;
    Future<JSAny?> write(web.ClipboardItem item) async {
      if (refuses) throw StateError('refused');
      final blob = await item.getType('text/plain').toDart;
      written.add((await blob.text().toDart).toDart);
      return null;
    }

    final clipboard = (web.EventTarget() as JSObject)
      ..['write'] = ((JSArray<web.ClipboardItem> items) {
        inside.add(during);
        return write(items.toDart.single).toJS;
      }).toJS
      ..['writeText'] = ((JSString text) {
        written.add(text.toDart);
        return Future<JSAny?>.value().toJS;
      }).toJS;
    (globalContext['Object'] as JSObject).callMethod<JSAny?>(
      'defineProperty'.toJS,
      web.window.navigator as JSObject,
      'clipboard'.toJS,
      JSObject()
        ..['value'] = clipboard
        ..['configurable'] = true.toJS,
    );
  });
  tearDown(() {
    forget();
    (web.window.navigator as JSObject).delete('clipboard'.toJS);
  });

  // The engine's own field, or with no [host] one that a script made.
  web.HTMLElement field({
    String? host = 'flt-text-editing-host',
    String kind = 'input',
    int start = 0,
    int end = _secret.length,
    String text = _secret,
  }) {
    final around = web.document.createElement(host ?? 'div');
    // In the view, as the engine's is: a focus that leaves the view leaves the app's field.
    (web.document.querySelector('flutter-view') ?? web.document.body!).append(
      around,
    );
    addTearDown(() => around.remove());
    final element = web.document.createElement(kind) as web.HTMLElement;
    around.append(element);
    (element as JSObject)['value'] = text.toJS;
    element.callMethod<JSAny?>('setSelectionRange'.toJS, start.toJS, end.toJS);
    return element;
  }

  // Whether the browser was kept from its own copy.
  bool send(String type, web.HTMLElement to) {
    final event = web.ClipboardEvent(
      type,
      web.ClipboardEventInit(bubbles: true, cancelable: true),
    );
    during = true;
    to.dispatchEvent(event);
    during = false;
    return event.defaultPrevented;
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

  Future<TextEditingController> show(
    WidgetTester tester, {
    bool obscured = false,
    FocusNode? other,
  }) async {
    final text = TextEditingController(text: _secret);
    addTearDown(text.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Column(
            children: [
              SecretField(
                builder: (context, menu) => TextField(
                  controller: text,
                  autofocus: true,
                  obscureText: obscured,
                  contextMenuBuilder: menu,
                ),
              ),
              TextField(focusNode: other),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    return text;
  }

  for (final (host, kind) in [
    ('flt-text-editing-host', 'input'),
    ('flt-text-editing-host', 'textarea'),
    ('flt-semantics-host', 'input'),
  ]) {
    testWidgets('a copy and a cut are the secret\'s, in the event: $kind in '
        '$host', (tester) async {
      final text = await show(tester);
      final element = field(host: host, kind: kind, end: 7);
      expect(send('copy', element), isTrue);
      await settle(tester);
      expect(
        [written, text.text],
        [
          ['hunter2'],
          _secret,
        ],
      );
      expect(send('cut', element), isTrue);
      expect(text.text, _secret);
      await settle(tester);
      expect(
        [written, text.text],
        [
          ['hunter2', 'hunter2'],
          ' zebra',
        ],
      );
      expect(inside, [true, true]);
    });
  }

  testWidgets('a cut that is refused leaves the text', (tester) async {
    final text = await show(tester);
    refuses = true;
    expect(send('cut', field()), isTrue);
    await settle(tester);
    expect([written, text.text], [<String>[], _secret]);
  });

  testWidgets('without a secure clipboard browser copy and cut are stopped', (
    tester,
  ) async {
    final text = await show(tester);
    (globalContext['Object'] as JSObject).callMethod<JSAny?>(
      'defineProperty'.toJS,
      web.window.navigator as JSObject,
      'clipboard'.toJS,
      JSObject()
        ..['value'] = null
        ..['configurable'] = true.toJS,
    );
    expect(send('copy', field()), isTrue);
    expect(send('cut', field()), isTrue);
    await settle(tester);
    expect([written, text.text], [<String>[], _secret]);
  });

  testWidgets('one revealed as it is typed in is a password to the browser no '
      'more, before a key or its menu copies', (tester) async {
    for (final type in ['keydown', 'contextmenu']) {
      for (final obscured in [true, false]) {
        await tester.pumpWidget(const SizedBox());
        await show(tester, obscured: obscured);
        final element = field(start: 2, end: 7) as web.HTMLInputElement
          ..type = 'password'
          ..focus();
        element.setSelectionRange(2, 7, 'backward');
        element.dispatchEvent(
          web.Event(type, web.EventInit(bubbles: true, cancelable: true)),
        );
        expect(element.type, obscured ? 'password' : 'text', reason: type);
        expect([element.selectionStart, element.selectionEnd], [2, 7]);
        expect(element.selectionDirection, 'backward');
      }
    }
  });

  testWidgets('dots are copied by nobody', (tester) async {
    await show(tester, obscured: true);
    expect(send('copy', field()), isTrue);
    await settle(tester);
    expect(written, isEmpty);
  });

  testWidgets('another field, and what a script copies, are the browser\'s', (
    tester,
  ) async {
    final other = FocusNode();
    addTearDown(other.dispose);
    await show(tester, other: other);
    expect(send('copy', field(host: null, kind: 'textarea')), isFalse);
    other.requestFocus();
    await tester.pump();
    expect(send('copy', field(text: 'ana', end: 3)), isFalse);
    expect(send('cut', field(text: 'ana', end: 3)), isFalse);
    await settle(tester);
    expect(written, isEmpty);
  });

  // As after a window of the app was in use: the browser types in the page's field again before Flutter's focus is there.
  testWidgets('it is a secret also where the browser alone is in the field', (
    tester,
  ) async {
    final other = FocusNode();
    addTearDown(other.dispose);
    final text = await show(tester, other: other);
    other.requestFocus();
    await tester.pump();
    expect(send('copy', field()), isTrue);
    await settle(tester);
    expect(written, [_secret]);
    expect(send('cut', field()), isTrue);
    await settle(tester);
    expect(text.text, isEmpty);
  });

  testWidgets('of fields with the same text, the one with the focus is copied '
      'and cut', (tester) async {
    final texts = [
      for (var each = 0; each < 3; each++) TextEditingController(text: _secret),
    ];
    final nodes = [for (var each = 0; each < 3; each++) FocusNode()];
    for (final each in texts) {
      addTearDown(each.dispose);
    }
    for (final each in nodes) {
      addTearDown(each.dispose);
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Column(
            children: [
              for (final (at, text) in texts.indexed)
                if (at == 0)
                  TextField(controller: text, focusNode: nodes[at])
                else
                  SecretField(
                    builder: (context, menu) => TextField(
                      controller: text,
                      focusNode: nodes[at],
                      contextMenuBuilder: menu,
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
    nodes[2].requestFocus();
    await tester.pump();
    expect(send('cut', field()), isTrue);
    await settle(tester);
    expect(written, [_secret]);
    expect([for (final text in texts) text.text], [_secret, _secret, '']);
    nodes[0].requestFocus();
    await tester.pump();
    expect(send('copy', field()), isFalse);
    await settle(tester);
    expect(written, [_secret]);
  });

  testWidgets('one that is gone hears nothing', (tester) async {
    await show(tester);
    await tester.pumpWidget(const SizedBox());
    expect(send('copy', field()), isFalse);
  });
}

// Leaves no timer of a copy to the next test.
void forget() => unawaited(clearSecretCopy());
