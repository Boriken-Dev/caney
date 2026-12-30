// What the tests of fetching share: an app's fetcher that answers when the test says.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class FakeServer {
  /// The paths asked for, in order.
  final asked = <String>[];

  /// The paths whose fetch was told that nobody wants it.
  final dropped = <String>[];

  /// The headers each request had.
  final headers = <Map<String, String>>[];

  final _answers = <String, List<Completer<Uint8List>>>{};

  Future<Uint8List> fetch(
    Uri address,
    Map<String, String> sent,
    Future<void> unwanted,
  ) {
    asked.add(address.path);
    headers.add(sent);
    unwanted.then((_) => dropped.add(address.path));
    final answer = Completer<Uint8List>();
    (_answers[address.path] ??= []).add(answer);
    return answer.future;
  }

  void answer(String path, Uint8List bytes) =>
      _answers[path]!.removeAt(0).complete(bytes);

  void refuse(String path) =>
      _answers[path]!.removeAt(0).completeError(StateError('refused'));
}

Future<Uint8List> makePng(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF2266AA),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

/// Lets the engine's decodes finish outside the test's clock, then draws.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
  }
  await tester.pump();
}

Widget corner(Widget child) => MaterialApp(
  home: Scaffold(
    body: Align(alignment: Alignment.topLeft, child: child),
  ),
);
