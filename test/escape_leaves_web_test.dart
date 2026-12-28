@TestOn('chrome')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

@JS('Object.defineProperty')
external void _define(JSObject on, String name, JSObject how);

// A test has no click to enter full screen with: the document is made to say it is.
void _sayFullScreen(WidgetTester tester) {
  final document = web.document as JSObject;
  final how = JSObject()
    ..setProperty('configurable'.toJS, true.toJS)
    ..setProperty('get'.toJS, (() => web.document.body).toJS);
  _define(document, 'fullscreenElement', how);
  addTearDown(() => document.delete('fullscreenElement'.toJS));
}

void main() {
  testWidgets("in a browser's full screen Escape is the browser's", (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const Scaffold(body: Text('home')),
      ),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(
          body: EscapeLeaves(child: TextField(autofocus: true)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    _sayFullScreen(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    // Out of it again, the page is left.
    (web.document as JSObject).delete('fullscreenElement'.toJS);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });
}
