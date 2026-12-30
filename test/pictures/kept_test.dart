import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:caney/pictures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_server.dart';

/// A provider of [bytes] that counts its decodes.
class _Counted extends ImageProvider<_Counted> {
  _Counted(this.bytes);

  final Uint8List bytes;
  var decodes = 0;

  @override
  Future<_Counted> obtainKey(ImageConfiguration configuration) =>
      Future.value(this);

  @override
  ImageStreamCompleter loadImage(_Counted key, ImageDecoderCallback decode) {
    decodes++;
    return MultiFrameImageStreamCompleter(
      codec: ui.ImmutableBuffer.fromUint8List(bytes).then(decode),
      scale: 1,
    );
  }
}

void main() {
  late Uint8List small;
  late Uint8List large;

  setUpAll(() async {
    small = await makePng(120, 60);
    large = await makePng(1600, 1600);
  });
  tearDown(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  void screen(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 1000);
    addTearDown(tester.view.reset);
  }

  testWidgets('a picture at its full size is not decoded again as it grows', (
    tester,
  ) async {
    screen(tester);
    final provider = _Counted(small);
    Widget at(double side) =>
        corner(AppPicture.provider(provider, width: side, height: side));
    await tester.pumpWidget(at(200));
    await settle(tester);
    await tester.pumpWidget(at(900));
    await settle(tester);
    expect(provider.decodes, 1);
  });

  testWidgets('a box that shrinks decodes smaller only at half', (
    tester,
  ) async {
    screen(tester);
    Future<int> at(double side) async {
      await tester.pumpWidget(
        corner(AppPicture.bytes(large, width: side, height: side)),
      );
      await settle(tester);
      return tester.widget<RawImage>(find.byType(RawImage)).image!.width;
    }

    expect(await at(200), 256);
    expect(await at(150), 256);
    expect(await at(100), 128);
  });
}
