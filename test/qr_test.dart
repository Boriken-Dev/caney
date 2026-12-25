// The picture read back from its pixels: every module, the edge, in any size and scale, and no secret in what is heard.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:caney/qr.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr/qr.dart';

const _secret = 'otpauth://totp/a:b?secret=JBSWY3DPEHPK3PXP&issuer=a';

Widget _app(Widget child, Key key) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: RepaintBoundary(key: key, child: child),
  ),
);

void main() {
  for (final (size, ratio) in [
    (220.0, 1.0),
    (220.0, 1.5),
    (173.0, 1.25),
    (60.0, 3.0),
  ]) {
    testWidgets('$size at $ratio: whole modules of black and white', (
      tester,
    ) async {
      tester.view.devicePixelRatio = ratio;
      tester.view.physicalSize = Size.square(400 * ratio);
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        _app(QrPicture(_secret, label: 'For your app', size: size), key),
      );
      final expected = QrImage(
        QrCode.fromData(
          data: _secret,
          errorCorrectLevel: QrErrorCorrectLevel.M,
        ),
      );
      final box = key.currentContext!.findRenderObject()!;
      late ByteData data;
      late int width;
      await tester.runAsync(() async {
        final image = await (box as RenderRepaintBoundary).toImage(
          pixelRatio: ratio,
        );
        width = image.width;
        data = (await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        ))!;
      });
      int red(int x, int y) => data.getUint8((y * width + x) * 4);
      final dark = <Offset>[
        for (var y = 0; y < width; y++)
          for (var x = 0; x < width; x++)
            if (red(x, y) < 128) Offset(x.toDouble(), y.toDouble()),
      ];
      for (var at = 0; at < data.lengthInBytes; at += 4) {
        expect(data.getUint8(at), anyOf(0, 255), reason: 'no grey: a seam');
      }
      final left = dark.map((at) => at.dx).reduce((a, b) => a < b ? a : b);
      final right = dark.map((at) => at.dx).reduce((a, b) => a > b ? a : b);
      final top = dark.map((at) => at.dy).reduce((a, b) => a < b ? a : b);
      final count = expected.moduleCount;
      final side = (right - left + 1) / count;
      expect(side, side.roundToDouble());
      expect(left, greaterThanOrEqualTo(4 * side - 1));
      for (var row = 0; row < count; row++) {
        for (var column = 0; column < count; column++) {
          expect(
            red(
                  (left + (column + 0.5) * side).floor(),
                  (top + (row + 0.5) * side).floor(),
                ) <
                128,
            expected.isDark(row, column),
            reason: '$row $column',
          );
        }
      }
    });
  }

  testWidgets('is heard by its label and never by its data', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(const QrPicture(_secret, label: 'For your app'), GlobalKey()),
    );
    expect(find.bySemanticsLabel('For your app'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('JBSWY')), findsNothing);
    handle.dispose();
  });

  testWidgets('data that no code holds shows what the app gives', (
    tester,
  ) async {
    Widget code(int bytes) => _app(
      QrPicture('a' * bytes, label: 'x', tooLong: const Text('too long')),
      GlobalKey(),
    );
    await tester.pumpWidget(code(2331));
    expect(find.text('too long'), findsNothing);
    await tester.pumpWidget(code(2332));
    expect(find.text('too long'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(code(10));
    expect(find.text('too long'), findsNothing);
  });
}
