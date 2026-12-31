// `dart run caney:fonts` against a server on loopback and the list of a made-up Flutter.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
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
        '--no-monospace',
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

  test('--no-roboto leaves Roboto out, with --only and without', () async {
    for (final only in [
      ['--only', 'arabic'],
      <String>[],
    ]) {
      expect(await fonts(['--yes', '--no-roboto', ...only]), 0, reason: '$err');
      expect(File(fallback(_arabic)).existsSync(), isTrue);
      expect(File(fallback(_roboto)).existsSync(), isFalse);
      expect(File(fallback('Roboto font.txt')).existsSync(), isFalse);
    }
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

  test(
    'a Flutter without its web engine, or with an empty list, is said',
    () async {
      expect(await fonts(['--flutter', '${work.path}/none']), 2);
      expect('$err', contains('flutter precache --web'));

      final engine =
          '${flutter.path}/bin/cache/flutter_web_sdk/lib/_engine/engine';
      File('$engine/font_fallback_data.dart').writeAsStringSync('');
      File('$engine/primitives/font_collection.dart').writeAsStringSync('');
      expect(await fonts(), 2);
      expect('$err', contains('No font files'));
    },
  );

  /// A folder of the app holding [files], by their paths.
  Directory folder(String name) {
    final from = Directory('${app.path}/$name');
    for (final MapEntry(key: path, value: bytes) in files.entries) {
      File('${from.path}/$path')
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes);
    }
    return from;
  }

  test('--from takes a folder, and asks no host', () async {
    files.remove(_emoji);
    files[_arabic] = _woff2(200).sublist(0, 60);
    folder('mirror');

    expect(await fonts(['--from', 'mirror']), 1, reason: '$err');
    expect('$out', allOf(contains('4 font files'), contains('--yes')));
    expect('$err', allOf(contains('Not in'), contains(_emoji)));
    expect(Directory('${app.path}/web').existsSync(), isFalse);

    expect(await fonts(['--from', '${app.path}/mirror', '--yes']), 1);
    expect('$err', allOf(contains(_emoji), contains(_arabic)));
    expect(File(fallback(_roboto)).readAsBytesSync(), files[_roboto]);
    expect(File(fallback(_japanese)).readAsBytesSync(), files[_japanese]);
    expect(File(fallback(_emoji)).existsSync(), isFalse);
    expect(File(fallback(_arabic)).existsSync(), isFalse);

    files[_emoji] = _woff2(100);
    files[_arabic] = _woff2(200);
    folder('mirror');
    expect(await fonts(['--from', 'mirror', '--yes']), 0, reason: '$err');
    expect(File(fallback(_emoji)).existsSync(), isTrue);
    expect(asked, isEmpty);

    expect(await fonts(['--from', 'nowhere']), 2);
    expect('$err', contains('nowhere'));
  });

  String digest(List<int> bytes) => '${sha256.convert(bytes)}';

  /// The list `sha256sum` would write of [files].
  String listed() => [
    for (final MapEntry(key: path, value: bytes) in files.entries)
      '${digest(bytes)}  $path\n',
  ].join();

  void list(String text) =>
      File('${app.path}/fonts.sha256').writeAsStringSync(text);

  test('--digests places what matches, however sha256sum wrote it', () async {
    list(
      '${digest(files[_emoji]!).toUpperCase()}  $_emoji\r\n'
      '${digest(files[_arabic]!)} *$_arabic\r\n'
      '${digest(files[_japanese]!)}  ./$_japanese\n'
      '\n'
      '${digest(files[_roboto]!)}  $_roboto\n'
      // Of another Flutter's list: not asked for, so not looked at.
      '${'0' * 64}  notosans/v1/old.woff2\n',
    );
    expect(
      await fonts(['--digests', 'fonts.sha256', '--yes']),
      0,
      reason: '$out$err',
    );
    for (final path in files.keys) {
      expect(File(fallback(path)).existsSync(), isTrue);
    }
    expect(await fonts(['--digests', 'fonts.sha256']), 0, reason: '$err');
  });

  test('--digests names what does not match, and places none of it', () async {
    final good = listed();
    list(
      good
          .replaceFirst(digest(files[_emoji]!), '1' * 64)
          .replaceFirst('${digest(files[_arabic]!)}  $_arabic\n', ''),
    );
    expect(await fonts(['--digests', 'fonts.sha256', '--yes']), 1);
    expect('$err', allOf(contains(_emoji), contains(_arabic)));
    expect(File(fallback(_emoji)).existsSync(), isFalse);
    expect(File('${fallback(_emoji)}.part').existsSync(), isFalse);
    expect(File(fallback(_arabic)).existsSync(), isFalse);
    expect(asked.where((each) => each.contains(_arabic)), isEmpty);
    expect(File(fallback(_roboto)).existsSync(), isTrue);

    // One already there has to match too, with --yes or without, and is left.
    list(good);
    expect(await fonts(['--digests', 'fonts.sha256', '--yes']), 0);
    File(fallback(_japanese)).writeAsStringSync('other');
    for (final arguments in [
      <String>[],
      ['--yes'],
    ]) {
      expect(await fonts(['--digests', 'fonts.sha256', ...arguments]), 1);
      expect('$err', contains(_japanese));
      expect(File(fallback(_japanese)).readAsStringSync(), 'other');
    }

    // One there that the list does not have is named as well.
    list(good.replaceFirst('${digest(files[_roboto]!)}  $_roboto\n', ''));
    File(fallback(_japanese)).writeAsBytesSync(files[_japanese]!);
    expect(await fonts(['--digests', 'fonts.sha256']), 1);
    expect('$err', contains(_roboto));
  });

  test('a list of digests that is not there or not one is said', () async {
    expect(await fonts(['--digests', 'none.sha256']), 2);
    expect('$err', contains('none.sha256'));
    list('${listed()}not a line of sha256sum\n');
    expect(await fonts(['--digests', 'fonts.sha256']), 2);
    expect('$err', contains('line 5'));
    list('${listed()}${'1' * 64}  $_roboto\n');
    expect(await fonts(['--digests', 'fonts.sha256']), 2);
    expect('$err', contains(_roboto));
    expect(await fonts(['--write-digests', '--yes']), 2);
    expect('$err', contains('--digests'));
    expect(asked, isEmpty);
  });

  test(
    '--write-digests writes the list of what this Flutter asks for',
    () async {
      final write = ['--digests', 'fonts.sha256', '--write-digests'];
      final written = File('${app.path}/fonts.sha256');
      final sorted = [
        for (final path in files.keys.toList()..sort())
          '${digest(files[path]!)}  $path\n',
      ].join();

      expect(await fonts(write), 1);
      expect('$out', contains('not written'));
      expect(written.existsSync(), isFalse);

      expect(await fonts([...write, '--yes']), 0, reason: '$out$err');
      expect(written.readAsStringSync(), sorted);

      // After an update: a line that is gone goes, and what changed under one path is said.
      list(
        '${sorted.replaceFirst(digest(files[_emoji]!), '1' * 64)}'
        '${'0' * 64}  notosans/v1/old.woff2\n',
      );
      expect(await fonts([...write, '--yes']), 0, reason: '$out$err');
      expect(written.readAsStringSync(), sorted);
      expect('$out', allOf(contains('1 dropped'), contains(_emoji)));

      // --only narrows the list with the files.
      expect(await fonts([...write, '--yes', '--only', 'ja']), 0);
      expect(written.readAsStringSync().trim().split('\n'), hasLength(2));
    },
  );

  test('--write-digests leaves the list when a font was not taken', () async {
    final before = '${'0' * 64}  old.woff2\n';
    list(before);
    files.remove(_emoji);
    folder('mirror');
    expect(
      await fonts([
        '--from',
        'mirror',
        '--digests',
        'fonts.sha256',
        '--write-digests',
        '--yes',
      ]),
      1,
    );
    expect('$out', contains('not written'));
    expect(File('${app.path}/fonts.sha256').readAsStringSync(), before);

    // A file that is no list of digests is not written over.
    list('mine\n');
    expect(
      await fonts(['--digests', 'fonts.sha256', '--write-digests', '--yes']),
      2,
    );
    expect(File('${app.path}/fonts.sha256').readAsStringSync(), 'mine\n');
  });

  group('the monospace face', () {
    const regular = 'monospace/regular.ttf';
    const bold = 'monospace/bold.ttf';
    // Bytes that are no UTF-8, as a font's are not.
    final made = {
      'Regular.ttf': [0, 1, 0, 0, 0xff, ...'a regular face'.codeUnits],
      'Bold.ttf': [0, 1, 0, 0, 0xfe, ...'a bold one'.codeUnits],
    };

    MonoFace face() => MonoFace(
      name: 'Made Up Mono',
      holder: 'Copyright 2000 The Made Up Authors',
      address: 'http://127.0.0.1:${server.port}/face/',
      files: {
        'regular.ttf': (
          name: 'Regular.ttf',
          sha256: '${sha256.convert(made['Regular.ttf']!)}',
        ),
        'bold.ttf': (
          name: 'Bold.ttf',
          sha256: '${sha256.convert(made['Bold.ttf']!)}',
        ),
      },
    );

    String placed(String path) => '${app.path}/web/assets/fonts/$path';

    /// A run that takes the face too, from the mirror.
    Future<int> both([List<String> arguments = const []]) {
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
        face: face(),
      );
    }

    setUp(() {
      files[regular] = made['Regular.ttf']!;
      files[bold] = made['Bold.ttf']!;
    });

    test('is named apart with its size, and how a page takes it', () async {
      expect(await both(), 1, reason: '$err');
      expect(
        '$out',
        allOf(
          contains('4 font files to fetch, 1.0 kB'),
          contains('Made Up Mono'),
          contains('2 files to fetch, 0.0 kB'),
          contains('web/assets/fonts/monospace/'),
          contains('--no-monospace'),
          contains('caneyStart({ monospace: true })'),
        ),
      );
      expect(asked.where((each) => each.startsWith('GET')), isEmpty);
      expect(Directory('${app.path}/web').existsSync(), isFalse);
    });

    test('--yes places it with its licence, for caney:notices', () async {
      expect(await both(['--yes']), 0, reason: '$out$err');
      expect(File(placed(regular)).readAsBytesSync(), files[regular]);
      expect(File(placed(bold)).readAsBytesSync(), files[bold]);
      final licence = File(placed('monospace/Made Up Mono font.txt'))
          .readAsStringSync();
      expect(licence, startsWith('Copyright 2000 The Made Up Authors\n'));
      expect(licence, contains('SIL OPEN FONT LICENSE Version 1.1'));

      final said = StringBuffer();
      expect(
        await runNotices(
          ['--texts', 'web/assets/fonts/monospace'],
          app: app,
          out: said,
          err: said,
        ),
        0,
        reason: '$said',
      );
      expect(
        File('${app.path}/assets/native_notices.txt').readAsStringSync(),
        startsWith('Made Up Mono font\n\n'),
      );

      // A page that asks for it is not told to; one that only mentions it in a comment is.
      final bootstrap = File('${app.path}/web/flutter_bootstrap.js')
        ..writeAsStringSync('  //   monospace: true\ncaneyStart();\n');
      expect(await both(), 0, reason: '$err');
      expect('$out', contains('caneyStart({ monospace: true })'));
      bootstrap.writeAsStringSync('caneyStart({ monospace: true });\n');
      asked.clear();
      expect(await both(), 0, reason: '$err');
      expect('$out', isNot(contains('caneyStart(')));
      expect(asked, isEmpty);
    });

    test('comes from its own address where --from names none', () async {
      // Neither a fallback font nor Roboto is asked for, so nothing goes to the font host.
      out = StringBuffer();
      err = StringBuffer();
      files = {};
      await server.close(force: true);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        asked.add('${request.method} ${request.uri.path}');
        final bytes = made[request.uri.pathSegments.last]!;
        request.response.contentLength = bytes.length;
        if (request.method == 'GET') request.response.add(bytes);
        request.response.close();
      });
      expect(
        await runFonts(
          [
            '--flutter',
            flutter.path,
            '--only',
            'monospace',
            '--no-roboto',
            '--yes',
          ],
          app: app,
          out: out,
          err: err,
          face: face(),
        ),
        0,
        reason: '$out$err',
      );
      expect(asked.where((each) => each.startsWith('GET')).toSet(), {
        'GET /face/Regular.ttf',
        'GET /face/Bold.ttf',
      });
      expect(File(placed(regular)).existsSync(), isTrue);
      expect(Directory(placed('fallback/roboto')).existsSync(), isFalse);
    });

    test('a file that is not that face is not placed', () async {
      files[regular] = 'something else, whole'.codeUnits;
      expect(await both(['--yes']), 1);
      expect('$err', allOf(contains(regular), contains('SHA-256')));
      expect(File(placed(regular)).existsSync(), isFalse);
      expect(File('${placed(regular)}.part').existsSync(), isFalse);
      expect(File(placed(bold)).existsSync(), isTrue);
    });

    test('a face of the app\'s own is left, with no licence of ours', () async {
      for (final path in [regular, bold]) {
        File(placed(path))
          ..createSync(recursive: true)
          ..writeAsStringSync('mine');
      }
      expect(await both(['--yes']), 0, reason: '$err');
      expect(File(placed(regular)).readAsStringSync(), 'mine');
      expect(
        File(placed('monospace/Made Up Mono font.txt')).existsSync(),
        isFalse,
      );
    });

    test('--digests lists it and holds it to the list', () async {
      final write = ['--digests', 'fonts.sha256', '--write-digests', '--yes'];
      expect(await both(write), 0, reason: '$out$err');
      final written = File('${app.path}/fonts.sha256').readAsStringSync();
      expect(written, contains('${sha256.convert(files[bold]!)}  $bold\n'));
      expect(await both(['--digests', 'fonts.sha256']), 0, reason: '$err');

      File(placed(bold)).writeAsStringSync('other');
      expect(await both(['--digests', 'fonts.sha256']), 1);
      expect('$err', contains(bold));
    });

    test('--no-monospace leaves it out', () async {
      expect(await both(['--yes', '--no-monospace']), 0, reason: '$err');
      expect(Directory(placed('monospace')).existsSync(), isFalse);
      expect(asked.where((each) => each.contains('monospace')), isEmpty);
      expect('$out', isNot(contains('monospace')));
    });

    test('is pinned to one commit, each file to its digest', () {
      expect(monoFace.address, matches(RegExp(r'/[0-9a-f]{40}/')));
      expect(monoFace.files.keys, ['regular.ttf', 'bold.ttf']);
      for (final (:name, sha256: digest) in monoFace.files.values) {
        expect(name, endsWith('.ttf'));
        expect(digest, matches(RegExp(r'^[0-9a-f]{64}$')));
      }
    });
  });
}
