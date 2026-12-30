import 'dart:async';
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

/// A 1x1 GIF of two frames, red then blue, a tenth of a second each.
final _twoFrames = Uint8List.fromList([
  ...'GIF89a'.codeUnits,
  1, 0, 1, 0, 0x80, 0, 0, //
  0xff, 0, 0, 0, 0, 0xff,
  0x21, 0xff, 0x0b, ...'NETSCAPE2.0'.codeUnits, 3, 1, 0, 0, 0,
  for (final data in [0x44, 0x4c]) ...[
    0x21, 0xf9, 4, 0, 10, 0, 0, 0, //
    0x2c, 0, 0, 0, 0, 1, 0, 1, 0, 0,
    2, 2, data, 1, 0,
  ],
  0x3b,
]);

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

Widget _corner(Widget child) =>
    _app(Align(alignment: Alignment.topLeft, child: child));

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
  }
  await tester.pump();
}

ui.Image? _drawn(WidgetTester tester, [Finder? inside]) {
  final raw = inside == null
      ? find.byType(RawImage)
      : find.descendant(of: inside, matching: find.byType(RawImage));
  return raw.evaluate().isEmpty
      ? null
      : tester.widget<RawImage>(raw.first).image;
}

void _screen(WidgetTester tester, {double ratio = 1}) {
  tester.view.devicePixelRatio = ratio;
  tester.view.physicalSize = Size(800 * ratio, 600 * ratio);
  addTearDown(tester.view.reset);
}

void main() {
  late Uint8List wide;
  late Uint8List small;

  setUpAll(() async {
    wide = await _makePng(800, 400);
    small = await _makePng(120, 60);
  });

  tearDown(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  testWidgets('a picture already decoded is drawn in a second place', (
    tester,
  ) async {
    _screen(tester);
    Widget both(bool second) => _corner(
      Row(
        children: [
          AppPicture.bytes(wide, width: 100, height: 50),
          if (second)
            AppPicture.bytes(
              wide,
              key: const Key('second'),
              width: 100,
              height: 50,
            ),
        ],
      ),
    );
    await tester.pumpWidget(both(false));
    await _settle(tester);
    await tester.pumpWidget(both(true));
    await _settle(tester);
    expect(_drawn(tester, find.byKey(const Key('second'))), isNotNull);
  });

  testWidgets('its size is the box, never the picture: no jump as it loads', (
    tester,
  ) async {
    _screen(tester);
    final bytes = Completer<Uint8List>();
    await tester.pumpWidget(
      _corner(
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 200, maxHeight: 180),
          child: AppPicture.address(
            'https://example.com/a.png',
            fetch: (_, _, _) => bytes.future,
          ),
        ),
      ),
    );
    await _settle(tester);
    expect(tester.getSize(find.byType(AppPicture)), const Size(200, 180));
    bytes.complete(small);
    await _settle(tester);
    expect(_drawn(tester), isNotNull);
    expect(tester.getSize(find.byType(AppPicture)), const Size(200, 180));
  });

  testWidgets('an axis with no bound takes the other side', (tester) async {
    _screen(tester);
    await tester.pumpWidget(
      _app(
        ListView(
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: AppPicture.bytes(wide, width: 90),
            ),
          ],
        ),
      ),
    );
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(AppPicture)), const Size(90, 90));

    await tester.pumpWidget(
      _corner(
        UnconstrainedBox(child: AppPicture.bytes(wide, key: const Key('none'))),
      ),
    );
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(AppPicture)), const Size(48, 48));
  });

  testWidgets('can be asked for its intrinsic size', (tester) async {
    _screen(tester);
    await tester.pumpWidget(
      _corner(
        IntrinsicHeight(
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('A title as wide as the dialog'),
                AppPicture.bytes(wide, height: 40),
              ],
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(_drawn(tester), isNotNull);
  });

  testWidgets('its intrinsic size is the size it takes', (tester) async {
    await tester.pumpWidget(
      _corner(
        IntrinsicWidth(
          child: IntrinsicHeight(child: AppPicture.bytes(wide, height: 40)),
        ),
      ),
    );
    await tester.pump();
    expect(tester.getSize(find.byType(AppPicture)), const Size(40, 40));
    await tester.pumpWidget(
      _corner(
        IntrinsicHeight(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [AppPicture.bytes(wide, width: 40)],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.getSize(find.byType(AppPicture)), const Size(40, 40));
  });

  testWidgets('fill decodes enough for both sides', (tester) async {
    _screen(tester);
    await tester.pumpWidget(
      _corner(
        AppPicture.bytes(wide, width: 192, height: 192, fit: BoxFit.fill),
      ),
    );
    await _settle(tester);
    expect(_drawn(tester)!.height, 192);
    expect(_drawn(tester)!.width, 384);
  });

  testWidgets(
    'a screen under one pixel a point decodes no smaller than the box',
    (tester) async {
      _screen(tester, ratio: 0.5);
      await tester.pumpWidget(
        _corner(
          AppPicture.bytes(
            wide,
            width: 384,
            height: 192,
            fit: BoxFit.scaleDown,
          ),
        ),
      );
      await _settle(tester);
      expect(_drawn(tester)!.width, 384);
    },
  );

  testWidgets(
    'fetched when a change of layout brings it near, with no scroll',
    (tester) async {
      _screen(tester);
      var fetches = 0;
      final top = ValueNotifier<double>(2000);
      addTearDown(top.dispose);
      Future<Uint8List> fetch(
        Uri _,
        Map<String, String> _,
        Future<void> _,
      ) async {
        fetches++;
        return small;
      }

      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<double>(
            valueListenable: top,
            builder: (_, at, _) => Stack(
              children: [
                Positioned(
                  top: at,
                  left: 0,
                  child: AppPicture.address(
                    'https://example.com/a.png',
                    fetch: fetch,
                    width: 100,
                    height: 50,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await _settle(tester);
      expect(fetches, 0);
      top.value = 10;
      await _settle(tester);
      expect(fetches, 1);
    },
  );

  testWidgets('not fetched while a stack or Visibility hides it', (
    tester,
  ) async {
    _screen(tester);
    final fetched = <String>[];
    Future<Uint8List> fetch(
      Uri address,
      Map<String, String> _,
      Future<void> _,
    ) async {
      fetched.add(address.path);
      return small;
    }

    Widget picture(String path) => AppPicture.address(
      'https://example.com/$path',
      fetch: fetch,
      width: 100,
      height: 50,
    );
    Widget tree(bool shown) => _corner(
      Column(
        children: [
          IndexedStack(
            index: shown ? 1 : 0,
            children: [const SizedBox(), picture('stacked')],
          ),
          Visibility.maintain(visible: shown, child: picture('unseen')),
        ],
      ),
    );
    await tester.pumpWidget(tree(false));
    await _settle(tester);
    expect(fetched, isEmpty);
    await tester.pumpWidget(tree(true));
    await _settle(tester);
    expect(fetched, unorderedEquals(['/stacked', '/unseen']));
  });

  testWidgets('a box that grows decodes larger without fetching again', (
    tester,
  ) async {
    _screen(tester);
    var fetches = 0;
    Future<Uint8List> fetch(
      Uri _,
      Map<String, String> _,
      Future<void> _,
    ) async {
      fetches++;
      return wide;
    }

    Widget at(double side) => _corner(
      AppPicture.address(
        'https://example.com/a.png',
        fetch: fetch,
        width: side,
        height: side,
      ),
    );
    await tester.pumpWidget(at(100));
    await _settle(tester);
    expect(_drawn(tester)!.width, 128);
    await tester.pumpWidget(at(500));
    await _settle(tester);
    expect(_drawn(tester)!.width, 512);
    expect(fetches, 1);
  });

  testWidgets('new headers keep what is drawn and try again what failed', (
    tester,
  ) async {
    _screen(tester);
    final sent = <String?>[];
    Future<Uint8List> fetch(
      Uri _,
      Map<String, String> headers,
      Future<void> _,
    ) async {
      sent.add(headers['Authorization']);
      if (headers['Authorization'] == 'old') throw StateError('refused');
      return small;
    }

    Widget with_(String token) => _corner(
      AppPicture.address(
        'https://example.com/a.png',
        headers: {'Authorization': token},
        fetch: fetch,
        width: 100,
        height: 50,
      ),
    );
    await tester.pumpWidget(with_('old'));
    await _settle(tester);
    expect(sent, ['old']);
    await tester.pumpWidget(with_('new'));
    await _settle(tester);
    expect(sent, ['old', 'new']);
    expect(_drawn(tester), isNotNull);
    await tester.pumpWidget(with_('newer'));
    await tester.pump();
    expect(_drawn(tester), isNotNull);
    await _settle(tester);
    expect(sent, ['old', 'new']);
  });

  testWidgets('a label stays with the app\'s own placeholder, which is heard', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _corner(
        const AppPicture.bytes(
          null,
          width: 60,
          height: 30,
          label: 'Channel logo',
          empty: Text('none'),
        ),
      ),
    );
    expect(
      find.bySemanticsLabel(RegExp('Channel logo[\\s\\S]*none')),
      findsOneWidget,
    );
    await tester.pumpWidget(
      _corner(
        AppPicture.bytes(
          Uint8List.fromList([1, 2, 3]),
          width: 60,
          height: 30,
          label: 'Channel logo',
        ),
      ),
    );
    await _settle(tester);
    expect(
      find.bySemanticsLabel('Channel logo: Picture could not be read'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  group('animation', () {
    Future<int> red(WidgetTester tester) async {
      final data = await tester.runAsync(
        () => _drawn(tester)!.toByteData(format: ui.ImageByteFormat.rawRgba),
      );
      return data!.getUint8(0);
    }

    /// The colours seen over a second, a tenth at a time.
    Future<Set<int>> watched(WidgetTester tester) async {
      final seen = <int>{};
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 120));
        seen.add(await red(tester));
      }
      return seen;
    }

    testWidgets('plays, and rests while its tickers are off', (tester) async {
      _screen(tester);
      Widget at(bool ticking) => _corner(
        TickerMode(
          enabled: ticking,
          child: AppPicture.bytes(_twoFrames, width: 40, height: 40),
        ),
      );
      await tester.pumpWidget(at(true));
      await _settle(tester);
      expect(await watched(tester), {0, 255});
      await tester.pumpWidget(at(false));
      await tester.pump();
      expect(await watched(tester), hasLength(1));
      await tester.pumpWidget(at(true));
      expect(await watched(tester), {0, 255});
    });

    testWidgets('keeps its first frame where motion is turned off', (
      tester,
    ) async {
      _screen(tester);
      await tester.pumpWidget(
        _corner(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: AppPicture.bytes(_twoFrames, width: 40, height: 40),
          ),
        ),
      );
      await _settle(tester);
      expect(await watched(tester), {255});
    });

    testWidgets('of more frames than allowed is refused', (tester) async {
      _screen(tester);
      PictureFailure? failure;
      await tester.pumpWidget(
        _corner(
          AppPicture.bytes(
            _twoFrames,
            width: 40,
            height: 40,
            limits: const PictureLimits(maxFrames: 1),
            failed: (_, why) {
              failure = why;
              return const Text('refused');
            },
          ),
        ),
      );
      await _settle(tester);
      expect(failure?.frames, 2);
    });
  });
}
