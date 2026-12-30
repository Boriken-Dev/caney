// What a browser does differently: its engine's sized decode, a fetch by the page, and a path of the page's own server.
// Another server's picture and the `<img>` element are `tool/browser_test/picture.mjs`'s.
@TestOn('browser')
library;

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:caney/pictures.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<Uint8List> _makePng(int width, int height) async {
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

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
  }
  await tester.pump();
}

void main() {
  late Uint8List wide;
  setUpAll(() async => wide = await _makePng(800, 400));
  tearDown(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  Future<PictureFailure?> show(
    WidgetTester tester,
    Widget Function(Widget Function(BuildContext, PictureFailure) failed)
    picture,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.reset);
    PictureFailure? why;
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 180,
            height: 180,
            child: picture((_, failure) {
              why = failure;
              return const SizedBox();
            }),
          ),
        ),
      ),
    );
    await _settle(tester);
    return why;
  }

  (int, int) drawn(WidgetTester tester) {
    final image = tester.widget<RawImage>(find.byType(RawImage)).image!;
    return (image.width, image.height);
  }

  testWidgets('bytes are decoded for the box', (tester) async {
    await show(tester, (failed) => AppPicture.bytes(wide, failed: failed));
    expect(drawn(tester), (192, 96));
  });

  testWidgets('a data address is decoded for the box', (tester) async {
    final address = 'data:image/png;base64,${base64Encode(wide)}';
    await show(tester, (failed) => AppPicture.address(address, failed: failed));
    expect(drawn(tester), (192, 96));
  });

  testWidgets('the engine\'s size is held to the limits', (tester) async {
    final why = await show(
      tester,
      (failed) => AppPicture.provider(
        MemoryImage(wide),
        limits: const PictureLimits(maxWidth: 400),
        failed: failed,
      ),
    );
    expect(why?.kind, PictureFailureKind.tooLarge);
    expect(why?.width, 800);
  });

  testWidgets('a path of the page\'s server is fetched, with its headers', (
    tester,
  ) async {
    final why = await show(
      tester,
      (failed) => AppPicture.address(
        'no-such-picture.png',
        headers: const {'X-Token': 'a'},
        failed: failed,
      ),
    );
    expect(why?.kind, PictureFailureKind.loadFailed);
    expect(why?.statusCode, 404);
    expect(why?.corsBlocked, isFalse);
  });
}
