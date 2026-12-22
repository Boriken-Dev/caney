import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/web/fallback_fonts.dart';

void main() {
  late Directory work;
  late Directory flutter;
  late Directory from;
  late Directory to;

  setUp(() {
    work = Directory.systemTemp.createTempSync('caney_fonts_');
    flutter = Directory('${work.path}/flutter')..createSync();
    final engine = Directory(
      '${flutter.path}/bin/cache/flutter_web_sdk/lib/_engine/engine/primitives',
    )..createSync(recursive: true);
    File('${engine.parent.path}/font_fallback_data.dart').writeAsStringSync("""
List<NotoFont> getFallbackFontList() => <NotoFont>[
  NotoFont('Noto Sans 0', 'notosans/v36/aaa.ttf', index: 0),
  NotoFont('Noto Emoji 0', 'notocoloremoji/v39/bbb.0.woff2', index: 0),
];
""");
    File('${engine.path}/font_collection.dart').writeAsStringSync("""
String get _robotoUrl => Uri.parse(base).resolve('roboto/v32/ccc.woff2').toString();
""");
    from = Directory('${work.path}/from')..createSync();
    to = Directory('${work.path}/to')..createSync();
  });

  tearDown(() => work.deleteSync(recursive: true));

  test('the engine\'s own list is read from the SDK', () {
    expect(engineFontFiles(flutter), [
      'notocoloremoji/v39/bbb.0.woff2',
      'notosans/v36/aaa.ttf',
      'roboto/v32/ccc.woff2',
    ]);
  });

  test(
    'a folder\'s files go where the engine asks, and the rest is listed',
    () {
      for (final path in ['notosans/v36/aaa.ttf', 'roboto/v32/ccc.woff2']) {
        File('${from.path}/$path')
          ..createSync(recursive: true)
          ..writeAsBytesSync([1, 2, 3]);
      }
      File('${from.path}/other/x.ttf')
        ..createSync(recursive: true)
        ..writeAsBytesSync([9]);

      final missing = placeFallbackFonts(
        from: from,
        to: to,
        wanted: engineFontFiles(flutter),
      );

      expect(missing, ['notocoloremoji/v39/bbb.0.woff2']);
      final base = '${to.path}/assets/fonts/fallback';
      expect(File('$base/notosans/v36/aaa.ttf').readAsBytesSync(), [1, 2, 3]);
      expect(File('$base/roboto/v32/ccc.woff2').existsSync(), isTrue);
      expect(File('$base/other/x.ttf').existsSync(), isFalse);
      expect(
        File('$base/notocoloremoji/v39/bbb.0.woff2').existsSync(),
        isFalse,
      );
    },
  );

  test('a Flutter without the web engine is said so', () {
    expect(
      () => engineFontFiles(Directory('${work.path}/none')),
      throwsA(isA<FileSystemException>()),
    );
  });
}
