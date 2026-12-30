@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:caney/pictures.dart';
import 'package:caney/src/pictures/fetches.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_server.dart';

/// A 1x1 ICO holding a bitmap: a format the header reader does not know and the engine decodes.
final _ico = base64Decode(
  'AAABAAEAAQEAAAEAIAAwAAAAFgAAACgAAAABAAAAAgAAAAEAIAAAAAAABAAAAAAAAAAAAAAAAAAA'
  'AAAAAAD/AAD/AAAAAA==',
);

class _Assets extends CachingAssetBundle {
  _Assets(this.bytes);

  final Uint8List bytes;

  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(bytes);
}

/// An app's provider whose key comes, or fails, when [key] says.
class _Keyed extends ImageProvider<Object> {
  _Keyed(this.key);

  final Future<Object> Function() key;

  @override
  Future<Object> obtainKey(ImageConfiguration configuration) => key();

  @override
  ImageStreamCompleter loadImage(Object key, ImageDecoderCallback decode) =>
      throw UnimplementedError();
}

const _words = 'no key for https://example.com/a.png?ticket=secret';

void main() {
  setUp(forgetPictureFetches);
  tearDown(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  /// Real time and a pump, until [done]: a file or a socket takes many rounds.
  Future<void> until(WidgetTester tester, bool Function() done) async {
    await tester.pump();
    for (var i = 0; i < 300 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
  }

  /// What [image] ends as: null where it is drawn.
  Future<PictureFailure?> show(
    WidgetTester tester,
    ImageProvider image, [
    PictureLimits limits = const PictureLimits(),
  ]) async {
    PictureFailure? why;
    await tester.pumpWidget(
      corner(
        AppPicture.provider(
          image,
          width: 40,
          height: 40,
          limits: limits,
          failed: (_, failure) {
            why = failure;
            return const SizedBox();
          },
        ),
      ),
    );
    await until(
      tester,
      () => why != null || find.byType(RawImage).evaluate().isNotEmpty,
    );
    if (why == null) expect(find.byType(RawImage), findsOneWidget);
    return why;
  }

  testWidgets('bytes in memory are read by their header', (tester) async {
    final why = await show(tester, MemoryImage(_ico));
    expect(why?.kind, PictureFailureKind.unreadable);
  });

  testWidgets('so are an asset\'s', (tester) async {
    final why = await show(
      tester,
      ExactAssetImage('a.ico', bundle: _Assets(_ico)),
    );
    expect(why?.kind, PictureFailureKind.unreadable);
  });

  testWidgets('so are a file\'s', (tester) async {
    final folder = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('caney-picture-'),
    ))!;
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/a.ico')..writeAsBytesSync(_ico);
    final why = await show(tester, FileImage(file));
    expect(why?.kind, PictureFailureKind.unreadable);
  });

  testWidgets('a resized one is no larger than it asks', (tester) async {
    final png = (await tester.runAsync(() => makePng(800, 400)))!;
    expect(
      await show(tester, ResizeImage(MemoryImage(png), width: 20)),
      isNull,
    );
    expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 20);
  });

  testWidgets('a key that fails is a load that fails', (tester) async {
    for (final key in <Future<Object> Function()>[
      () => Future.error(StateError(_words)),
      () => throw StateError(_words),
    ]) {
      final why = await show(tester, _Keyed(key));
      expect(why?.kind, PictureFailureKind.loadFailed);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('and nothing of it reaches the app once its picture is gone', (
    tester,
  ) async {
    final key = Completer<Object>();
    await tester.pumpWidget(
      corner(AppPicture.provider(_Keyed(() => key.future))),
    );
    await tester.pump();
    await tester.pumpWidget(corner(const SizedBox()));
    key.completeError(StateError(_words));
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an address of a NetworkImage is fetched here', (tester) async {
    HttpOverrides.global = null;
    var asked = 0;
    final server = (await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    ))!;
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      asked++;
      request.response
        ..add(request.uri.path == '/big' ? List.filled(100, 0) : _ico)
        ..close();
    });
    final at = 'http://127.0.0.1:${server.port}';
    final why = await show(tester, NetworkImage('$at/a.ico'));
    expect(why?.kind, PictureFailureKind.unreadable);
    // Only this part's own request holds the bytes to a limit as they arrive.
    final over = await show(
      tester,
      NetworkImage('$at/big'),
      const PictureLimits(maxBytes: 10),
    );
    expect(over?.kind, PictureFailureKind.tooLarge);
    expect(asked, 2);
    // The client keeps its idle connections a while.
    await tester.pump(const Duration(seconds: 30));
  });
}
