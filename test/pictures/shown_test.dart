import 'dart:async';
import 'dart:typed_data';

import 'package:caney/pictures.dart';
import 'package:caney/src/pictures/budget.dart';
import 'package:caney/src/pictures/fetches.dart';
import 'package:caney/src/pictures/picture.dart' show debugPictureElement;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_server.dart';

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

void main() {
  late Uint8List wide;

  setUpAll(() async => wide = await makePng(800, 400));
  setUp(() {
    forgetPictureFetches();
    forgetPictureDecodes();
  });
  tearDown(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  RawImage raw(WidgetTester tester) =>
      tester.widget<RawImage>(find.byType(RawImage));

  testWidgets('an animation out of sight stands still', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.reset);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      corner(
        SingleChildScrollView(
          controller: scroll,
          child: Column(
            children: [
              AppPicture.bytes(_twoFrames, width: 40, height: 40),
              const SizedBox(height: 9000),
            ],
          ),
        ),
      ),
    );
    await settle(tester);

    /// The frames drawn over a second, a tenth at a time.
    Future<int> changes() async {
      var last = raw(tester).image;
      var changes = 0;
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 120));
        final now = raw(tester).image;
        if (!identical(now, last)) changes++;
        last = now;
      }
      return changes;
    }

    expect(await changes(), greaterThan(4));
    scroll.jumpTo(8000);
    await tester.pump();
    await tester.pump();
    expect(await changes(), lessThan(2));
    scroll.jumpTo(0);
    await tester.pump();
    expect(await changes(), greaterThan(4));
  });

  testWidgets('animations that have gone hold no turn to decode', (
    tester,
  ) async {
    // Kept by nobody: an animation that goes is disposed of.
    final cache = PaintingBinding.instance.imageCache;
    final size = cache.maximumSize;
    cache.maximumSize = 0;
    addTearDown(() => cache.maximumSize = size);
    for (var round = 0; round < 3; round++) {
      await tester.pumpWidget(
        corner(
          Wrap(
            children: [
              for (var i = 0; i < 6; i++)
                AppPicture.bytes(
                  Uint8List.fromList(_twoFrames),
                  width: 40,
                  height: 40,
                ),
            ],
          ),
        ),
      );
      await settle(tester);
      // The next frame is asked of the engine, and they go before it answers.
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpWidget(corner(const SizedBox()));
      await settle(tester);
    }
    var turn = false;
    // All there is: it runs only where nothing is held.
    unawaited(inDecodeTurn(32 * 1000 * 1000, () async => turn = true));
    await tester.pump();
    expect(turn, isTrue);
  });

  testWidgets('a later frame that cannot be decoded leaves the last good one', (
    tester,
  ) async {
    PictureFailure? why;
    await tester.pumpWidget(
      corner(
        AppPicture.bytes(
          _twoFrames.sublist(0, _twoFrames.length - 3),
          width: 40,
          height: 40,
          failed: (_, failure) {
            why = failure;
            return const SizedBox();
          },
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(why, isNull);
    expect(raw(tester).image, isNotNull);
  });

  testWidgets('a first frame that will not decode is unreadable', (
    tester,
  ) async {
    PictureFailure? why;
    await tester.pumpWidget(
      corner(
        AppPicture.bytes(
          // Cut in the first frame's data.
          _twoFrames.sublist(0, 58),
          width: 40,
          height: 40,
          failed: (_, failure) {
            why = failure;
            return const SizedBox();
          },
        ),
      ),
    );
    await settle(tester);
    expect(why?.kind, PictureFailureKind.unreadable);
  });

  testWidgets('scaleDown counts the picture\'s own scale', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.reset);
    // 800 pixels at 4 a point is 200 points wide: it fills a box of 90.
    await tester.pumpWidget(
      corner(
        AppPicture.provider(
          MemoryImage(wide, scale: 4),
          width: 90,
          height: 90,
          fit: BoxFit.scaleDown,
        ),
      ),
    );
    await settle(tester);
    final drawn = raw(tester);
    expect(drawn.image!.width / drawn.scale, greaterThanOrEqualTo(90));
    expect(drawn.image!.width, lessThan(800));
  });

  testWidgets('the label is read once while the element loads', (tester) async {
    final semantics = tester.ensureSemantics();
    debugPictureElement = true;
    addTearDown(() => debugPictureElement = false);
    await tester.pumpWidget(
      corner(
        const AppPicture.address(
          'https://example.com/a.png',
          width: 40,
          height: 40,
          webMode: PictureWebMode.elementFallback,
          label: 'A cat',
        ),
      ),
    );
    await settle(tester);
    expect(find.bySemanticsLabel(RegExp('A cat')), findsOneWidget);
    semantics.dispose();
  });

  group('a plate', () {
    const plate = BoxDecoration(color: Color(0xfff0f0f0));
    Finder drawn() => find.byWidgetPredicate(
      (widget) => widget is DecoratedBox && widget.decoration == plate,
    );

    testWidgets('is drawn with the picture, inside the box', (tester) async {
      Widget logo({Decoration? plate}) => AppPicture.bytes(
        wide,
        width: 60,
        height: 40,
        plate: plate,
        platePadding: const EdgeInsets.all(3),
      );
      await tester.pumpWidget(corner(logo(plate: plate)));
      expect(drawn(), findsNothing, reason: 'it loads');
      await settle(tester);
      expect(tester.getSize(drawn()), const Size(60, 40));
      expect(tester.getSize(find.byType(RawImage)), const Size(54, 34));
      await tester.pumpWidget(corner(logo()));
      expect(tester.getSize(find.byType(RawImage)), const Size(60, 40));
      expect(drawn(), findsNothing);
    });

    testWidgets('is not drawn for one that fails', (tester) async {
      await tester.pumpWidget(
        corner(
          AppPicture.bytes(
            Uint8List.fromList([1, 2, 3]),
            width: 60,
            height: 40,
            plate: plate,
          ),
        ),
      );
      await settle(tester);
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
      expect(drawn(), findsNothing);
    });

    testWidgets('waits for the element too', (tester) async {
      debugPictureElement = true;
      addTearDown(() => debugPictureElement = false);
      await tester.pumpWidget(
        corner(
          const AppPicture.address(
            'https://example.com/a.png',
            width: 40,
            height: 40,
            webMode: PictureWebMode.elementFallback,
            plate: plate,
          ),
        ),
      );
      await settle(tester);
      expect(find.byKey(const ValueKey('element')), findsOneWidget);
      expect(drawn(), findsNothing);
    });
  });
}
