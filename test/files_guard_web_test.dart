// The drag and paste listeners of a window's document, against a real browser's events (`flutter test --platform chrome
// test/files_guard_web_test.dart`): the events are made by the test, so what a browser does with a file that is not cancelled
// (open it) is not seen here; `tool/browser_test/window_files.mjs` drives the browser's own input.
@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';

import 'package:caney/src/files/calls.dart';
import 'package:caney/src/files/listen_web.dart';
import 'package:caney/src/files/window_file.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

web.DataTransfer _files() {
  final transfer = web.DataTransfer();
  transfer.items.add(
    web.File(
      ['a note'.toJS].toJS,
      'note.txt',
      web.FilePropertyBag(type: 'text/plain'),
    ),
  );
  return transfer;
}

web.DataTransfer _text() => web.DataTransfer()..setData('text/plain', 'words');

/// Dispatches [type] with [transfer] on the page body; the result is whether a listener cancelled it, and the drop effect left (a
/// browser keeps a script-made transfer at none, so the effect is read in the browser test).
({bool cancelled, String effect}) _drag(
  String type,
  web.DataTransfer transfer,
) {
  final event = web.DragEvent(
    type,
    web.DragEventInit(
      bubbles: true,
      cancelable: true,
      dataTransfer: transfer,
      clientX: 10,
      clientY: 10,
    ),
  );
  final cancelled = !web.document.body!.dispatchEvent(event);
  return (cancelled: cancelled, effect: transfer.dropEffect);
}

void main() {
  test('a guarded document answers a drag of files: cancelled', () {
    final release = guardDocument(web.document);
    addTearDown(release);
    final over = _drag('dragover', _files());
    expect(over.cancelled, isTrue);
    expect(over.effect, 'none');
    expect(_drag('drop', _files()).cancelled, isTrue);
  });

  test('a drag of text is left to the browser', () {
    final release = guardDocument(web.document);
    addTearDown(release);
    expect(_drag('dragover', _text()).cancelled, isFalse);
    expect(_drag('drop', _text()).cancelled, isFalse);
  });

  test('the listeners go when the guard is released', () {
    final release = guardDocument(web.document);
    release();
    release();
    expect(_drag('dragover', _files()).cancelled, isFalse);
    expect(_drag('drop', _files()).cancelled, isFalse);
  });

  test('two guards on one document hold it until both are released', () {
    final first = guardDocument(web.document);
    final second = guardDocument(web.document);
    first();
    expect(_drag('dragover', _files()).cancelled, isTrue);
    second();
    expect(_drag('dragover', _files()).cancelled, isFalse);
  });

  test(
    'an area on the path takes the drop and the area is told of the drag',
    () {
      final given = <List<WindowFile>>[];
      final overs = <bool>[];
      final stop = listenFileDrops(
        null,
        hit: (_) => 0,
        onFiles: given.add,
        onOver: overs.add,
      );
      addTearDown(stop);
      final over = _drag('dragover', _files());
      expect(over.cancelled, isTrue);
      expect(overs, [true]);
      _drag('drop', _files());
      expect(given, hasLength(1));
      expect(given.single.single.name, 'note.txt');
      expect(given.single.single.size, 6);
      expect(overs, [true, false]);
    },
  );

  test('of two areas on the path the innermost takes the drop, once', () {
    final inner = <String>[];
    final outer = <String>[];
    final stopOuter = listenFileDrops(
      null,
      hit: (_) => 5,
      onFiles: (files) => outer.add(files.single.name),
      onOver: (_) {},
    );
    final stopInner = listenFileDrops(
      null,
      hit: (_) => 2,
      onFiles: (files) => inner.add(files.single.name),
      onOver: (_) {},
    );
    addTearDown(stopOuter);
    addTearDown(stopInner);
    _drag('drop', _files());
    expect(inner, ['note.txt']);
    expect(outer, isEmpty);
  });

  test('an area that is not on the path takes nothing', () {
    final given = <List<WindowFile>>[];
    final stop = listenFileDrops(
      null,
      hit: (_) => null,
      onFiles: given.add,
      onOver: (_) {},
    );
    addTearDown(stop);
    final over = _drag('dragover', _files());
    expect(over.effect, 'none');
    expect(_drag('drop', _files()).cancelled, isTrue);
    expect(given, isEmpty);
  });

  testWidgets(
    'an address nobody waits for may fail and is no unhandled error',
    (tester) async {
      await tester.pumpWidget(const SizedBox());
      final address = Completer<Uri>();
      // No click counts here, so the answer comes at once.
      expect(
        await openLinkWhen(
          tester.element(find.byType(SizedBox)),
          address.future,
        ),
        isFalse,
      );
      address.completeError(StateError('the server refused'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
