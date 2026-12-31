// `dart run caney:fonts` against a server on loopback and the list of a made-up Flutter.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../bin/fonts.dart';
import '../bin/notices.dart';

const _emoji = 'notocoloremoji/v39/emoji.0.woff2';
const _arabic = 'notosansarabic/v28/arabic.woff2';
const _japanese = 'notosansjp/v54/jp.0.woff2';
const _roboto = 'roboto/v32/roboto.woff2';

/// A woff2 as far as its first bytes: the mark, and the length of the whole file.
List<int> _woff2(int length) {
  final bytes = Uint8List(length);
  bytes.setAll(0, 'wOF2'.codeUnits);
  ByteData.sublistView(bytes).setUint32(8, length);
  return bytes;
}

void main() {
  late Directory work;
  late Directory flutter;
  late Directory app;
  late HttpServer server;
  late Map<String, List<int>> files;
  late List<String> asked;
  late StringBuffer out;
  late StringBuffer err;

  String fallback(String path) => '${app.path}/web/assets/fonts/fallback/$path';

  Future<int> fonts([List<String> arguments = const []]) {
    out = StringBuffer();
    err = StringBuffer();
    return runFonts(
      [
        '--flutter',
        flutter.path,
        '--from',
        'http://127.0.0.1:${server.port}/s/',
        ...arguments,
      ],
      app: app,
      out: out,
      err: err,
    );
  }

  setUp(() async {
    work = Directory.systemTemp.createTempSync('caney_fonts_cli_');
    app = Directory('${work.path}/app')..createSync();
    flutter = Directory('${work.path}/flutter');
    final engine =
        '${flutter.path}/bin/cache/flutter_web_sdk/lib/_engine/engine';
    Directory('$engine/primitives').createSync(recursive: true);
    File('$engine/font_fallback_data.dart').writeAsStringSync("""
List<NotoFont> getFallbackFontList() => <NotoFont>[
  NotoFont(
    'Noto Color Emoji 0',
    '$_emoji',
    index: 0,
  ),
  NotoFont('Noto Sans Arabic', '$_arabic', index: 1),
  NotoFont('Noto Sans JP 0', '$_japanese', index: 2),
];
""");
    File('$engine/primitives/font_collection.dart').writeAsStringSync("""
String get _robotoUrl => Uri.parse(base).resolve('$_roboto').toString();
""");
    File('$engine/font_fallback_service.dart').writeAsStringSync("""
  static const Map<String, List<String>> _kLanguageFontPreferences = <String, List<String>>{
    'ja': <String>['Noto Sans JP'],
    'zh-HK': <String>['Noto Sans HK', 'Noto Sans TC'],
  };
""");

    files = {
      _emoji: _woff2(100),
      _arabic: _woff2(200),
      _japanese: _woff2(300),
      _roboto: _woff2(400),
    };
    asked = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      final path = request.uri.path.replaceFirst('/s/', '');
      asked.add('${request.method} $path');
      final bytes = files[path];
      if (bytes == null) {
        request.response.statusCode = 404;
      } else {
        request.response.contentLength = bytes.length;
        if (request.method == 'GET') request.response.add(bytes);
      }
      request.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    work.deleteSync(recursive: true);
  });

  test('without --yes it says how much from where, and fetches none', () async {
    expect(await fonts(), 1, reason: '$err');
    expect(
      '$out',
      allOf(
        contains('4 font files'),
        contains('1.0 kB'),
        contains('http://127.0.0.1:${server.port}/s/'),
        contains('--yes'),
      ),
    );
    expect(asked.where((each) => each.startsWith('GET')), isEmpty);
    expect(Directory('${app.path}/web').existsSync(), isFalse);
  });

  test('a host that does not give a size is said why', () async {
    files.remove(_emoji);
    expect(await fonts(), 1);
    expect('$out', contains('1 of a size the host did not say'));
    expect('$err', allOf(contains(_emoji), contains('404')));
  });

  test(
    '--yes fetches what is missing, leaves the rest, writes licences',
    () async {
      File(fallback(_arabic))
        ..createSync(recursive: true)
        ..writeAsStringSync('mine');
      expect(await fonts(['--yes']), 0, reason: '$out$err');
      expect('$out', contains('3 font files'));
      for (final path in [_emoji, _japanese, _roboto]) {
        expect(File(fallback(path)).readAsBytesSync(), files[path]);
      }
      expect(File(fallback(_arabic)).readAsStringSync(), 'mine');
      expect(asked, isNot(contains('GET $_arabic')));

      final noto = File(fallback('Noto fonts.txt')).readAsStringSync();
      expect(noto, contains('SIL OPEN FONT LICENSE Version 1.1'));
      expect(noto, contains('The Noto Project Authors'));
      expect(noto, contains('Adobe'));
      expect(noto, contains('Google Inc.'));
      expect(
        File(fallback('Roboto font.txt')).readAsStringSync(),
        contains('The Roboto Project Authors'),
      );

      // Nothing is written without --yes, and with it a licence that is gone comes back.
      final licence = File(fallback('Roboto font.txt'))..deleteSync();
      asked.clear();
      expect(await fonts(), 0, reason: '$err');
      expect(licence.existsSync(), isFalse);
      expect(await fonts(['--yes']), 0, reason: '$err');
      expect(licence.existsSync(), isTrue);
      expect(asked, isEmpty);

      final said = StringBuffer();
      expect(
        await runNotices(
          ['--texts', 'web/assets/fonts/fallback'],
          app: app,
          out: said,
          err: said,
        ),
        0,
        reason: '$said',
      );
      final notices = File('${app.path}/assets/native_notices.txt')
          .readAsStringSync();
      expect(notices, startsWith('Noto fonts\n\n'));
      expect(notices, contains('\nRoboto font\n\n'));
    },
  );

  test('--only takes scripts and languages, and Roboto with them', () async {
    expect(await fonts(['--yes', '--only', 'arabic,ja']), 0, reason: '$err');
    expect(File(fallback(_arabic)).existsSync(), isTrue);
    expect(File(fallback(_japanese)).existsSync(), isTrue);
    expect(File(fallback(_roboto)).existsSync(), isTrue);
    expect(File(fallback(_emoji)).existsSync(), isFalse);
    expect(
      File(fallback('Noto fonts.txt')).readAsStringSync(),
      isNot(contains('Google Inc.')),
    );

    expect(await fonts(['--yes', '--only', 'emoji']), 0, reason: '$err');
    expect(File(fallback(_emoji)).existsSync(), isTrue);
  });

  test('a name the list does not have is said, with those it has', () async {
    expect(await fonts(['--only', 'klingon']), 2);
    expect(
      '$err',
      allOf(contains('klingon'), contains('arabic'), contains('ja')),
    );
    expect(asked, isEmpty);
  });

  test('a file that is not whole is not kept', () async {
    files[_emoji] = _woff2(100).sublist(0, 60);
    files[_arabic] = 'no font at all, a page'.codeUnits;
    files.remove(_japanese);
    expect(await fonts(['--yes']), 1);
    for (final path in [_emoji, _arabic, _japanese]) {
      expect('$err', contains(path));
      expect(File(fallback(path)).existsSync(), isFalse);
      expect(File('${fallback(path)}.part').existsSync(), isFalse);
    }
    expect(File(fallback(_roboto)).existsSync(), isTrue);
  });

  test('dart run in an app reads the list of that app\'s Flutter', () async {
    // As web_cli_test makes an app: caney's own packages, with their places said in full.
    final here = Directory.current.uri.resolve('.dart_tool/');
    final config = jsonDecode(
      File('.dart_tool/package_config.json').readAsStringSync(),
    ) as Map<String, Object?>;
    for (final package
        in (config['packages']! as List<Object?>)
            .cast<Map<String, Object?>>()) {
      package['rootUri'] = here
          .resolve(package['rootUri']! as String)
          .toString();
    }
    File('${app.path}/.dart_tool/package_config.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(config));
    File('${app.path}/pubspec.yaml').writeAsStringSync(
      'name: temp_app\nenvironment:\n  sdk: ">=3.15.0-173.0.dev <4.0.0"\ndependencies:\n'
      '  caney:\n    path: ${Directory.current.path.replaceAll(r'\', '/')}\n',
    );
    final dart =
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/dart-sdk/bin/dart';

    final result = await Process.run(Platform.isWindows ? '$dart.exe' : dart, [
      'run',
      'caney:fonts',
      '--only',
      'ja,emoji',
      '--from',
      'http://127.0.0.1:${server.port}/s/',
    ], workingDirectory: app.path);

    // The server has none of them: each is asked for its size alone.
    expect(result.exitCode, 1, reason: '${result.stdout}\n${result.stderr}');
    expect('${result.stdout}', matches(RegExp(r'\d{3} font files to fetch')));
    expect(asked, contains(startsWith('HEAD roboto/')));
    expect(asked, contains(startsWith('HEAD notosansjp/')));
    expect(asked, contains(startsWith('HEAD notocoloremoji/')));
    expect(asked.where((each) => !each.startsWith('HEAD ')), isEmpty);
    expect(asked.where((each) => each.contains('notosansarabic')), isEmpty);
  });

  test('--to names the web folder', () async {
    expect(await fonts(['--yes', '--to', 'build/web']), 0, reason: '$err');
    expect(
      File('${app.path}/build/web/assets/fonts/fallback/$_roboto').existsSync(),
      isTrue,
    );
  });
}
