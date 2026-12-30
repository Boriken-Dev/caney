import 'dart:convert';
import 'dart:typed_data';

import 'package:caney/pictures.dart';
import 'package:caney/src/pictures/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'made_pictures.dart';

/// A 1x1 ICO holding a bitmap: a format the header reader does not know and the engine decodes.
final _ico = base64Decode(
  'AAABAAEAAQEAAAEAIAAwAAAAFgAAACgAAAABAAAAAgAAAAEAIAAAAAAABAAAAAAAAAAAAAAAAAAA'
  'AAAAAAD/AAD/AAAAAA==',
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
  }
  await tester.pump();
}

void main() {
  tearDown(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  test('the defaults pass a 48 megapixel photograph', () {
    const limits = PictureLimits();
    expect(limits.check(width: 8064, height: 6048), isNull);
    expect(
      limits.check(width: 8064, height: 6300)?.kind,
      PictureFailureKind.tooLarge,
    );
  });

  test('frames are counted, and not multiplied into the pixels', () {
    const limits = PictureLimits();
    expect(limits.check(width: 640, height: 360, frames: 200), isNull);
    expect(limits.check(width: 10, height: 10, frames: 2000), isNull);
    expect(
      limits.check(width: 10, height: 10, frames: 2001)?.kind,
      PictureFailureKind.tooLarge,
    );
  });

  test('the checks are not an app\'s to call', () {
    const dynamic limits = PictureLimits();
    expect(() => limits.check(width: 1, height: 1), throwsNoSuchMethodError);
    expect(() => limits.checkBytes(1), throwsNoSuchMethodError);
  });

  Future<PictureFailure?> show(
    WidgetTester tester,
    Uint8List bytes, [
    PictureLimits limits = const PictureLimits(),
  ]) async {
    PictureFailure? why;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: AppPicture.bytes(
            bytes,
            width: 40,
            height: 40,
            limits: limits,
            failed: (_, failure) {
              why = failure;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    await _settle(tester);
    return why;
  }

  testWidgets('a format whose size cannot be read here is refused', (
    tester,
  ) async {
    expect((await show(tester, _ico))?.kind, PictureFailureKind.unreadable);
    expect(find.byType(RawImage), findsNothing);
  });

  testWidgets('unless the app allows it', (tester) async {
    expect(
      await show(tester, _ico, const PictureLimits(allowUnreadSizes: true)),
      isNull,
    );
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('a header that hides its size is refused all the same', (
    tester,
  ) async {
    const allowed = PictureLimits(allowUnreadSizes: true);
    final why = await show(tester, hidingGif(70000, 1), allowed);
    expect(why?.kind, PictureFailureKind.unreadable);
  });

  testWidgets('an AVIF that claims too much is refused before the engine', (
    tester,
  ) async {
    final why = await show(
      tester,
      madeHeif('avif', sizes: [(60000, 60000)]),
      const PictureLimits(allowUnreadSizes: true),
    );
    expect(why?.kind, PictureFailureKind.tooLarge);
    expect(why?.width, 60000);
  });
}
