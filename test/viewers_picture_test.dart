// A picture in a FileView: fitted, at its own size, zoomed and moved by buttons, keys and a drag, and refused where it
// is too large to decode.
library;

import 'package:caney/pictures.dart';
import 'package:caney/shell.dart' show ShellMenuItem;
import 'package:caney/viewers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'pictures/fake_server.dart';

Widget host(Widget child, {double width = 600, double height = 400}) =>
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

/// A PNG's signature and header alone, for a size no test draws.
Uint8List header(int width, int height) => Uint8List.fromList([
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, //
  ...'IHDR'.codeUnits,
  ...(ByteData(8)
        ..setUint32(0, width)
        ..setUint32(4, height))
      .buffer
      .asUint8List(),
  8, 6, 0, 0, 0, 0, 0, 0, 0,
]);

Rect drawn(WidgetTester tester) => tester.getRect(find.byType(AppPicture));

/// The room the picture is shown in.
Rect room(WidgetTester tester) => tester.getRect(
  find
      .ancestor(of: find.byType(AppPicture), matching: find.byType(ClipRect))
      .first,
);

Future<void> pump(WidgetTester tester, Widget view) async {
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(view);
  await settle(tester);
}

Future<void> press(WidgetTester tester, String tooltip) async {
  await tester.tap(find.byTooltip(tooltip));
  // Past a double tap's wait.
  await tester.pump(const Duration(milliseconds: 400));
  await settle(tester);
}

void main() {
  testWidgets('a large picture is fitted, and shown at its own size', (
    tester,
  ) async {
    final png = (await tester.runAsync(() => makePng(1200, 600)))!;
    await pump(tester, host(FileView(name: 'a.png', bytes: png)));
    var at = drawn(tester);
    expect(at.width, closeTo(600, 1));
    expect(at.height, closeTo(300, 1));
    expect(at.center.dy, closeTo(room(tester).center.dy, 1));
    await press(tester, 'Actual size');
    at = drawn(tester);
    expect(at.size, const Size(1200, 600));
    expect(at.center, offsetMoreOrLessEquals(room(tester).center, epsilon: 1));
    // Dragged past its edge it stops there.
    await tester.drag(find.byType(AppPicture), const Offset(2000, 0));
    await settle(tester);
    expect(drawn(tester).left, closeTo(room(tester).left, 1));
    await press(tester, 'Fit');
    expect(drawn(tester).width, closeTo(600, 1));
  });

  testWidgets('buttons and keys zoom and move it', (tester) async {
    final png = (await tester.runAsync(() => makePng(1200, 600)))!;
    await pump(tester, host(FileView(name: 'a.png', bytes: png)));
    await press(tester, 'Zoom in');
    expect(drawn(tester).width, closeTo(750, 1));
    await press(tester, 'Zoom out');
    await press(tester, 'Zoom out');
    expect(drawn(tester).width, closeTo(600, 1), reason: 'no less than fitted');
    await tester.tapAt(room(tester).center);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await settle(tester);
    expect(drawn(tester).width, 1200);
    final left = drawn(tester).left;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle(tester);
    expect(drawn(tester).left, lessThan(left));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
    await settle(tester);
    expect(drawn(tester).width, closeTo(600, 1));
  });

  testWidgets('a small picture is not made larger', (tester) async {
    final png = (await tester.runAsync(() => makePng(50, 20)))!;
    await pump(tester, host(FileView(name: 'a.png', bytes: png), width: 300));
    expect(drawn(tester).size, const Size(50, 20));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a picture too large to decode says so, with the app\'s actions',
    (tester) async {
      var opened = 0;
      await pump(
        tester,
        host(
          FileView(
            name: 'a.png',
            bytes: header(20000, 20000),
            actions: [ShellMenuItem(label: 'Open', onPressed: () => opened++)],
          ),
        ),
      );
      expect(find.text('Picture is too large (20000 × 20000)'), findsOneWidget);
      await tester.tap(find.text('Open').last);
      expect(opened, 1);
    },
  );

  testWidgets('a picture cut off says it could not be read', (tester) async {
    final png = (await tester.runAsync(() => makePng(40, 40)))!;
    await pump(
      tester,
      host(FileView(name: 'a.png', bytes: png.sublist(0, 20), cut: true)),
    );
    expect(find.text('Picture could not be read'), findsOneWidget);
    expect(find.text('Only a part of this file was read'), findsOneWidget);
  });

  testWidgets('an SVG is its source', (tester) async {
    await pump(
      tester,
      host(const FileView(name: 'a.svg', text: '<svg></svg>\n')),
    );
    expect(find.byType(AppPicture), findsNothing);
    expect(find.textContaining('<svg>', findRichText: true), findsOneWidget);
  });
}
