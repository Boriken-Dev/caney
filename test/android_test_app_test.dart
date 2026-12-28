// Makes the app of tool/android_test as its make.sh does, and analyzes it:
// `flutter test --run-skipped test/android_test_app_test.dart`.
@TestOn('vm')
@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the app of tool/android_test is analyzed clean over a new app', () async {
    final work = Directory.systemTemp.createTempSync('caney_android_app_');
    addTearDown(() => work.deleteSync(recursive: true));
    final app = Directory('${work.path}/caneycheck');
    Future<void> run(List<String> command, {String? folder}) async {
      final result = await Process.run(
        command.first,
        command.skip(1).toList(),
        workingDirectory: folder,
        runInShell: Platform.isWindows,
      );
      expect(
        result.exitCode,
        0,
        reason: '${command.join(' ')}\n${result.stdout}\n${result.stderr}',
      );
    }

    final bin = '${Platform.environment['FLUTTER_ROOT']}/bin/';
    final extension = Platform.isWindows ? '.bat' : '';
    await run([
      '${bin}dart$extension',
      'run',
      'caney',
      'create',
      app.path,
      '--name',
      'caneycheck',
      '--org',
      'dev.boriken',
      '--platforms',
      'android',
      '--caney',
      Directory.current.path,
    ]);
    for (final file in Directory('tool/android_test/app/lib').listSync()) {
      (file as File).copySync('${app.path}/lib/${file.uri.pathSegments.last}');
    }
    // make.sh empties the new app's test, which is of the files just replaced.
    File('${app.path}/test/app_test.dart')
        .writeAsStringSync('void main() {}\n');
    await run([
      '${bin}flutter$extension',
      'analyze',
      '--fatal-infos',
    ], folder: app.path);
  });
}
