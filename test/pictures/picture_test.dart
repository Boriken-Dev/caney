import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Generates a real valid PNG of [width] x [height] pixels (solid colour) using dart:ui.
Future<Uint8List> _makePng(int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF2266AA),
  );
  final pic = recorder.endRecording();
  final img = await pic.toImage(width, height);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  pic.dispose();
  return data!.buffer.asUint8List();
}

/// Minimal PNG header claiming huge dimensions without valid image data.
Uint8List _fakeHugePng(int width, int height) {
  final out = Uint8List(33);
  out.setAll(0, const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  final bd = ByteData.sublistView(out);
  bd.setUint32(8, 13, Endian.big);
  out.setAll(12, 'IHDR'.codeUnits);
  bd.setUint32(16, width, Endian.big);
  bd.setUint32(20, height, Endian.big);
  out[24] = 8;
  out[25] = 6;
  return out;
}

/// An ImageProvider whose [decode] calls can be counted and whose backing bytes are given.
class _CountingBytesProvider extends ImageProvider<_CountingBytesProvider> {
  _CountingBytesProvider(this.bytes, this.onDecode);

  final Uint8List bytes;
  final void Function(int? targetW, int? targetH) onDecode;

  @override
  Future<_CountingBytesProvider> obtainKey(ImageConfiguration configuration) =>
      Future.value(this);

  @override
  ImageStreamCompleter loadImage(
    _CountingBytesProvider key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: () async {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      return decode(
        buffer,
        getTargetSize: (w, h) {
          onDecode(w, h);
          return const ui.TargetImageSize();
        },
      );
    }(),
    scale: 1,
  );

  @override
  bool operator ==(Object other) =>
      other is _CountingBytesProvider && identical(other.bytes, bytes);

  @override
  int get hashCode => bytes.hashCode;
}

Widget _app(Widget child, {TextDirection direction = TextDirection.ltr}) =>
    MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Scaffold(body: child),
      ),
    );

/// Lets native `dart:ui` image decoding complete outside FakeAsync, then pumps frames.
Future<void> _pumpImages(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pump();
}

void main() {
  late Uint8List png800x400;
  late Uint8List png120x60;

  setUpAll(() async {
    png800x400 = await _makePng(800, 400);
    png120x60 = await _makePng(120, 60);
  });

  tearDown(() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  group('sized decode and stepping', () {
    testWidgets(
      'decodes no larger than stepped box * dpr keeping aspect ratio, does not re-decode inside a step, and decodes larger when box grows',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1000, 800);
        addTearDown(tester.view.reset);

        var fetchCount = 0;
        Future<Uint8List> fetch(
          Uri uri,
          Map<String, String> headers,
          Future<void> _,
        ) async {
          fetchCount++;
          return png800x400;
        }

        final boxWidth = ValueNotifier<double>(180);
        addTearDown(boxWidth.dispose);

        await tester.pumpWidget(
          _app(
            ValueListenableBuilder<double>(
              valueListenable: boxWidth,
              builder: (_, w, _) => Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: w,
                  height: w,
                  child: AppPicture.address(
                    'https://example.com/photo.png',
                    fetch: fetch,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
          ),
        );
        await _pumpImages(tester);

        final raw1 = tester.widget<RawImage>(find.byType(RawImage));
        // 180px -> step 192; 800x400 (2:1) contained in 192x192 -> 192x96.
        expect(raw1.image, isNotNull);
        expect(raw1.image!.width, 192);
        expect(raw1.image!.height, 96);
        expect(fetchCount, 1);

        // Dragging within the 192 step (180 -> 185 -> 192) does not re-decode or re-fetch.
        boxWidth.value = 185;
        await _pumpImages(tester);
        boxWidth.value = 192;
        await _pumpImages(tester);
        expect(fetchCount, 1);
        final rawSame = tester.widget<RawImage>(find.byType(RawImage));
        expect(rawSame.image!.width, 192);

        // Growing past 192 (to 300 -> step 384) decodes larger (384x192).
        boxWidth.value = 300;
        await _pumpImages(tester);
        final raw2 = tester.widget<RawImage>(find.byType(RawImage));
        expect(raw2.image!.width, 384);
        expect(raw2.image!.height, 192);
      },
    );

    testWidgets(
      'accounts for devicePixelRatio and works for bytes and ImageProvider',
      (tester) async {
        tester.view.devicePixelRatio = 2;
        tester.view.physicalSize = const Size(1000, 800);
        addTearDown(tester.view.reset);

        // 100 logical px * 2 dpr = 200 physical px -> step 256 -> 256x128.
        await tester.pumpWidget(
          _app(
            Align(
              alignment: Alignment.topLeft,
              child: AppPicture.bytes(png800x400, width: 100, height: 100),
            ),
          ),
        );
        await _pumpImages(tester);
        final bytesImg = tester.widget<RawImage>(find.byType(RawImage)).image!;
        expect(bytesImg.width, 256);
        expect(bytesImg.height, 128);

        // Arbitrary ImageProvider is also stepped & sized.
        var providerDecoded = 0;
        final provider = _CountingBytesProvider(
          png800x400,
          (_, _) => providerDecoded++,
        );
        await tester.pumpWidget(
          _app(
            Align(
              alignment: Alignment.topLeft,
              child: AppPicture.provider(provider, width: 100, height: 100),
            ),
          ),
        );
        await _pumpImages(tester);
        final provImg = tester.widget<RawImage>(find.byType(RawImage)).image!;
        expect(provImg.width, 256);
        expect(provImg.height, 128);
        expect(providerDecoded, 1);
      },
    );

    testWidgets(
      'does not upscale past intrinsic size or re-decode once at full size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1000, 800);
        addTearDown(tester.view.reset);

        var fetches = 0;
        final width = ValueNotifier<double>(200);
        addTearDown(width.dispose);

        await tester.pumpWidget(
          _app(
            ValueListenableBuilder<double>(
              valueListenable: width,
              builder: (_, w, _) => Align(
                alignment: Alignment.topLeft,
                child: AppPicture.address(
                  'https://example.com/small.png',
                  fetch: (_, _, _) async {
                    fetches++;
                    return png120x60;
                  },
                  width: w,
                  height: w,
                ),
              ),
            ),
          ),
        );
        await _pumpImages(tester);
        final img = tester.widget<RawImage>(find.byType(RawImage)).image!;
        expect(img.width, 120);
        expect(img.height, 60);
        expect(fetches, 1);

        // Growing further does not re-fetch because it is already at intrinsic size.
        width.value = 500;
        await _pumpImages(tester);
        expect(fetches, 1);
      },
    );
  });

  group('limits and header refusal before decode', () {
    testWidgets(
      'refuses header over limits before decode and gives structured failure',
      (tester) async {
        PictureFailure? seen;
        String? localized;

        await tester.pumpWidget(
          _app(
            AppPicture.bytes(
              _fakeHugePng(50000, 40000),
              width: 200,
              height: 200,
              failed: (context, failure) {
                seen = failure;
                localized = failure.message(context);
                return Text(localized!);
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(seen?.kind, PictureFailureKind.tooLarge);
        expect(seen?.width, 50000);
        expect(seen?.height, 40000);
        expect(localized, contains('50000'));
        expect(localized, contains('40000'));
        expect(find.byType(RawImage), findsNothing);
      },
    );

    testWidgets('refuses ImageProvider exceeding limits inside getTargetSize', (
      tester,
    ) async {
      PictureFailure? seen;
      final provider = _CountingBytesProvider(png800x400, (_, _) {});

      await tester.pumpWidget(
        _app(
          AppPicture.provider(
            provider,
            width: 100,
            height: 100,
            limits: const PictureLimits(maxWidth: 400, maxHeight: 400),
            failed: (_, failure) {
              seen = failure;
              return const Text('too big');
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(seen?.kind, PictureFailureKind.tooLarge);
      expect(seen?.width, 800);
      expect(seen?.height, 400);
      expect(find.text('too big'), findsOneWidget);
      expect(find.byType(RawImage), findsNothing);
    });

    testWidgets('decodes data:image/png safely and refuses data:text/html', (
      tester,
    ) async {
      final dataUrl = 'data:image/png;base64,${base64Encode(png120x60)}';
      await tester.pumpWidget(
        _app(AppPicture.address(dataUrl, width: 120, height: 60)),
      );
      await _pumpImages(tester);
      expect(find.byType(RawImage), findsOneWidget);

      PictureFailure? refused;
      await tester.pumpWidget(
        _app(
          AppPicture.address(
            'data:text/html,<h1>hi</h1>',
            width: 120,
            height: 60,
            failed: (_, f) {
              refused = f;
              return const Text('refused');
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(refused?.kind, PictureFailureKind.refusedAddress);
    });
  });

  group('states, layout stability, and no retry loop', () {
    testWidgets(
      'shows loading, loaded, empty, and failed with no layout jump',
      (tester) async {
        final completer = Completer<Uint8List>();
        final key = GlobalKey();

        await tester.pumpWidget(
          _app(
            Center(
              child: KeyedSubtree(
                key: key,
                child: AppPicture.address(
                  'https://example.com/a.png',
                  fetch: (_, _, _) => completer.future,
                  width: 160,
                  height: 90,
                  loading: const Text('loading'),
                  empty: const Text('empty'),
                  failed: (_, _) => const Text('failed'),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('loading'), findsOneWidget);
        expect(tester.getSize(find.byKey(key)), const Size(160, 90));

        completer.complete(png120x60);
        await _pumpImages(tester);
        expect(find.byType(RawImage), findsOneWidget);
        expect(tester.getSize(find.byKey(key)), const Size(160, 90));

        // Null address shows empty at the exact same size.
        await tester.pumpWidget(
          _app(
            Center(
              child: KeyedSubtree(
                key: key,
                child: const AppPicture.address(
                  null,
                  width: 160,
                  height: 90,
                  empty: Text('empty'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('empty'), findsOneWidget);
        expect(tester.getSize(find.byKey(key)), const Size(160, 90));
      },
    );

    testWidgets(
      'does not retry in a loop on rebuilds, retries when address changes',
      (tester) async {
        var calls = 0;
        final url = ValueNotifier<String>('https://example.com/broken.png');
        final tick = ValueNotifier<int>(0);
        addTearDown(url.dispose);
        addTearDown(tick.dispose);

        await tester.pumpWidget(
          _app(
            ListenableBuilder(
              listenable: Listenable.merge([url, tick]),
              builder: (_, _) => AppPicture.address(
                url.value,
                width: 100,
                height: 100,
                fetch: (uri, _, _) async {
                  calls++;
                  if (uri.path.contains('broken')) {
                    throw StateError('network down');
                  }
                  return png120x60;
                },
                failed: (_, _) => Text('failed ${tick.value}'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(calls, 1);
        expect(find.text('failed 0'), findsOneWidget);

        // Unrelated rebuilds must NOT re-fetch.
        tick.value = 1;
        await tester.pumpAndSettle();
        tick.value = 2;
        await tester.pumpAndSettle();
        expect(calls, 1);

        // Changing the address retries and succeeds.
        url.value = 'https://example.com/good.png';
        await _pumpImages(tester);
        expect(calls, 2);
        expect(find.byType(RawImage), findsOneWidget);
      },
    );
  });

  group('lazy fetching, headers, and privacy', () {
    testWidgets(
      'does not fetch while off-screen or hidden by KeptAlive, fetches when scrolled near',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(400, 600);
        addTearDown(tester.view.reset);

        var offscreenFetches = 0;
        var hiddenFetches = 0;
        final scroll = ScrollController();
        final shown = ValueNotifier<bool>(false);
        addTearDown(scroll.dispose);
        addTearDown(shown.dispose);

        await tester.pumpWidget(
          _app(
            Stack(
              children: [
                SingleChildScrollView(
                  controller: scroll,
                  child: Column(
                    children: [
                      const SizedBox(height: 1500, width: 400),
                      AppPicture.address(
                        'https://example.com/below.png',
                        width: 100,
                        height: 100,
                        preloadMargin: 200,
                        fetch: (_, _, _) async {
                          offscreenFetches++;
                          return png120x60;
                        },
                      ),
                    ],
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: shown,
                  builder: (_, isShown, _) => KeptAlive(
                    shown: isShown,
                    child: AppPicture.address(
                      'https://example.com/hidden.png',
                      width: 100,
                      height: 100,
                      fetch: (_, _, _) async {
                        hiddenFetches++;
                        return png120x60;
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(offscreenFetches, 0);
        expect(hiddenFetches, 0);

        // Scroll so the picture is within preloadMargin (1500 - 800 = 700, 600+200=800 -> at 750 it is 150px below viewport).
        scroll.jumpTo(750);
        await _pumpImages(tester);
        expect(offscreenFetches, 1);
        expect(hiddenFetches, 0);

        // Show KeptAlive -> fetches now.
        shown.value = true;
        await _pumpImages(tester);
        expect(hiddenFetches, 1);
      },
    );

    testWidgets('passes request headers and never logs tokens or query strings', (
      tester,
    ) async {
      final errors = <FlutterErrorDetails>[];
      final oldOnError = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = oldOnError);

      Map<String, String>? sentHeaders;
      PictureFailure? failure;

      const secretHeader = 'Bearer super-secret-token-xyz';
      const secretQuery = 'ticket=top-secret-query-999';
      final widget = AppPicture.address(
        'https://example.com/private.png?$secretQuery',
        headers: const {'Authorization': secretHeader},
        width: 100,
        height: 100,
        fetch: (_, headers, _) async {
          sentHeaders = headers;
          throw Exception(
            'failed for https://example.com/private.png?$secretQuery $secretHeader',
          );
        },
        failed: (_, f) {
          failure = f;
          return const Text('err');
        },
      );

      await tester.pumpWidget(_app(widget));
      await tester.pumpAndSettle();

      expect(sentHeaders, {'Authorization': secretHeader});
      expect(failure?.kind, PictureFailureKind.loadFailed);
      expect(failure.toString(), isNot(contains(secretHeader)));
      expect(failure.toString(), isNot(contains(secretQuery)));
      expect(widget.toStringDeep(), isNot(contains(secretHeader)));
      expect(widget.toStringDeep(), isNot(contains(secretQuery)));
      expect(errors, isEmpty);
    });
  });

  group('semantics and accessibility', () {
    testWidgets(
      'exposes image semantics when labelled and excludes when decorative',
      (tester) async {
        final handle = tester.ensureSemantics();

        await tester.pumpWidget(
          _app(
            Row(
              children: [
                AppPicture.bytes(
                  png120x60,
                  width: 60,
                  height: 30,
                  label: 'Channel logo',
                ),
                AppPicture.bytes(png120x60, width: 60, height: 30),
              ],
            ),
          ),
        );
        await _pumpImages(tester);

        expect(find.bySemanticsLabel('Channel logo'), findsOneWidget);
        final node = tester.getSemantics(find.bySemanticsLabel('Channel logo'));
        expect(node.flagsCollection.isImage, isTrue);

        // Decorative image has no semantics label of its own.
        final allRaw = find.byType(RawImage);
        expect(allRaw, findsNWidgets(2));
        expect(tester.widget<RawImage>(allRaw.last).image, isNotNull);
        handle.dispose();
      },
    );
  });
}
