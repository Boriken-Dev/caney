import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _findDart() {
  final exe = Platform.isWindows ? 'dart.exe' : 'dart';
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    final candidate = File('$root/bin/cache/dart-sdk/bin/$exe');
    if (candidate.existsSync()) return candidate.path;
  }
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    for (final path in [
      '${dir.path}/bin/cache/dart-sdk/bin/$exe',
      '${dir.path}/dart-sdk/bin/$exe',
    ]) {
      if (File(path).existsSync()) return path;
    }
    dir = dir.parent;
  }
  return exe;
}

void main() {
  const sharedFiles = [
    'caney_bootstrap.js',
    'caney_mode.js',
    'caney_splash.css',
    'caney_splash.js',
  ];

  late Directory work;
  late Directory app;
  late String dartExe;

  setUp(() {
    work = Directory.systemTemp.createTempSync('caney_web_cli_');
    app = Directory('${work.path}/app')..createSync(recursive: true);
    final sourceConfig = File('.dart_tool/package_config.json');
    final configDir = Directory.current.uri.resolve('.dart_tool/');
    final parsed =
        jsonDecode(sourceConfig.readAsStringSync()) as Map<String, Object?>;
    final packages = (parsed['packages'] as List<Object?>)
        .cast<Map<String, Object?>>();
    for (final pkg in packages) {
      final raw = pkg['rootUri'] as String;
      pkg['rootUri'] = configDir.resolve(raw).toString();
    }
    Directory('${app.path}/.dart_tool').createSync(recursive: true);
    File('${app.path}/.dart_tool/package_config.json')
        .writeAsStringSync(jsonEncode(parsed));
    File('${app.path}/pubspec.yaml').writeAsStringSync(
      'name: temp_app\nenvironment:\n  sdk: ">=3.15.0-173.0.dev <4.0.0"\ndependencies:\n  caney:\n    path: ${Directory.current.path.replaceAll(r'\', '/')}\n',
    );
    dartExe = _findDart();
  });

  tearDown(() => work.deleteSync(recursive: true));

  ProcessResult runCli(List<String> args, {String? workingDirectory}) =>
      Process.runSync(dartExe, [
        'run',
        'caney:web',
        ...args,
      ], workingDirectory: workingDirectory ?? app.path);

  test('copies shared files to web/ in LF and leaves app files alone', () {
    final webDir = Directory('${app.path}/web')..createSync();
    File('${webDir.path}/flutter_bootstrap.js').writeAsStringSync('app-boot');
    File('${webDir.path}/index.html').writeAsStringSync('app-index');

    final result = runCli([]);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');

    for (final name in sharedFiles) {
      final copied = File('${webDir.path}/$name');
      expect(copied.existsSync(), isTrue, reason: name);
      final bytes = copied.readAsBytesSync();
      expect(bytes, isNot(contains(13)), reason: '$name must be LF');
      final source = File('tool/web/$name')
          .readAsStringSync()
          .replaceAll('\r\n', '\n');
      expect(copied.readAsStringSync(), source, reason: name);
    }
    expect(
      File('${webDir.path}/flutter_bootstrap.js').readAsStringSync(),
      'app-boot',
    );
    expect(File('${webDir.path}/index.html').readAsStringSync(), 'app-index');
  });

  test('--check passes when matching and treats CRLF as equal', () {
    expect(runCli(['--to', '${app.path}/custom_web']).exitCode, 0);
    for (final name in sharedFiles) {
      final file = File('${app.path}/custom_web/$name');
      file.writeAsStringSync(file.readAsStringSync().replaceAll('\n', '\r\n'));
    }

    final check = runCli(['--check', '--to', '${app.path}/custom_web']);
    expect(check.exitCode, 0, reason: '${check.stdout}\n${check.stderr}');
  });

  test(
    '--check writes nothing, names missing or different files, and exits 1',
    () {
      final missingDir = Directory('${app.path}/missing_web');
      final missingCheck = runCli(['--check', '--to', missingDir.path]);
      expect(missingCheck.exitCode, 1);
      expect(missingDir.existsSync(), isFalse);
      final missingOut = '${missingCheck.stdout}\n${missingCheck.stderr}';
      for (final name in sharedFiles) {
        expect(missingOut, contains(name));
      }

      expect(runCli([]).exitCode, 0);
      File('${app.path}/web/caney_bootstrap.js').deleteSync();
      File('${app.path}/web/caney_splash.js').writeAsStringSync('edited\n');

      final badCheck = runCli(['--check']);
      expect(badCheck.exitCode, 1);
      final badOut = '${badCheck.stdout}\n${badCheck.stderr}';
      expect(badOut, contains('caney_bootstrap.js'));
      expect(badOut, contains('caney_splash.js'));
      expect(badOut, isNot(contains('caney_splash.css')));
      expect(File('${app.path}/web/caney_bootstrap.js').existsSync(), isFalse);
      expect(
        File('${app.path}/web/caney_splash.js').readAsStringSync(),
        'edited\n',
      );
    },
  );

  test('resolves package files through Isolate.resolvePackageUri', () {
    final source = File('bin/web.dart').readAsStringSync();
    expect(source, contains('Isolate.resolvePackageUri'));
  });
}
