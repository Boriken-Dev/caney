import 'dart:convert';

import 'package:caney/pictures.dart';
import 'package:caney/src/pictures/address.dart';
import 'package:caney/src/pictures/provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

String _data(int bytes) =>
    'data:image/png;base64,${'A' * ((bytes * 4 ~/ 3 + 3) & ~3)}';

void main() {
  tearDown(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  Future<PictureFailure?> show(WidgetTester tester, String address) async {
    PictureFailure? why;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: AppPicture.address(
            address,
            width: 40,
            height: 40,
            failed: (_, failure) {
              why = failure;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return why;
  }

  testWidgets('a data address of more than 2 MiB is refused', (tester) async {
    final why = await show(tester, _data(3 * 1024 * 1024));
    expect(why?.kind, PictureFailureKind.tooLarge);
    expect(why?.bytes, greaterThan(2 * 1024 * 1024));
  });

  testWidgets('a huge one is refused by its length, unread', (tester) async {
    final address = _data(24 * 1024 * 1024);
    final watch = Stopwatch()..start();
    final why = await show(tester, address);
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    expect(why?.kind, PictureFailureKind.tooLarge);
  });

  test('the image cache keeps no data address as its key', () async {
    final address = 'data:image/png;base64,${base64Encode(List.filled(90, 1))}';
    final provider = SafeAddressPictureProvider(
      address: parsePictureAddress(address)!,
      headers: const {},
      fetch: null,
      bytes: PictureBytes(),
      ask: const PictureAsk(PictureLimits(), 64, 64, BoxFit.contain),
    );
    final key = await provider.obtainKey(ImageConfiguration.empty);
    expect(key, isNot(isA<SafeAddressPictureProvider>()));
    final again = await provider.obtainKey(ImageConfiguration.empty);
    expect(again, key);
    expect(again.hashCode, key.hashCode);
  });

  test('nothing but the origin of an address is told', () {
    const address = 'https://example.com:8443/ana/s3cr3t/a.png?ticket=t0ken';
    final widget = AppPicture.address(address);
    final provider = SafeAddressPictureProvider(
      address: parsePictureAddress(address)!,
      headers: const {'X-Token': 'h3ader'},
      fetch: null,
      bytes: PictureBytes(),
      ask: const PictureAsk(PictureLimits(), 64, 64, BoxFit.contain),
    );
    for (final said in [widget.toStringDeep(), '$provider']) {
      expect(said, contains('https://example.com:8443'));
      for (final secret in ['ana', 's3cr3t', 'a.png', 't0ken', 'h3ader']) {
        expect(said, isNot(contains(secret)));
      }
    }
  });
}
