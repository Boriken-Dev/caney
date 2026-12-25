// Makes an app with `caney create`, and analyzes and tests it: `flutter test --run-skipped test/create_app_test.dart`.
// With CANEY_NEW_APP set to a folder that is not there yet, the app is made in it and stays, to be built.
@TestOn('vm')
@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory app;

  Future<String> run(List<String> command, {bool inApp = true}) async {
    final result = await Process.run(
      command.first,
      command.skip(1).toList(),
      workingDirectory: inApp ? app.path : null,
      runInShell: Platform.isWindows,
      // The app says itself that it wants windows.
      environment: {'FLUTTER_WINDOWING': 'false'},
    );
    final said = '${result.stdout}\n${result.stderr}';
    expect(result.exitCode, 0, reason: '${command.join(' ')}\n$said');
    return said;
  }

  final bin = '${Platform.environment['FLUTTER_ROOT']}/bin/';
  final extension = Platform.isWindows ? '.bat' : '';
  final flutter = '${bin}flutter$extension', dart = '${bin}dart$extension';

  setUpAll(() async {
    if (Platform.environment['CANEY_NEW_APP'] case final kept?) {
      app = Directory(kept);
    } else {
      final work = Directory.systemTemp.createTempSync('caney_new_app_');
      addTearDown(() => work.deleteSync(recursive: true));
      app = Directory('${work.path}/field_notes');
    }
    final said = await run([
      dart,
      'run',
      'caney',
      'create',
      app.path,
      '--caney',
      Directory.current.path,
      '--platforms',
      'web,windows,macos,linux,android,ios',
    ], inApp: false);
    expect(said, contains('README.md there says what each file is for.'));
    expect(said, isNot(contains('is not as this version of caney knows it')));
  });

  test('it is analyzed and formatted clean', () async {
    await run([flutter, 'analyze', '--fatal-infos']);
    await run([
      dart,
      'format',
      '--output=none',
      '--set-exit-if-changed',
      'lib',
      'test',
    ]);
  });

  test('its own tests pass', () => run([flutter, 'test']));

  test('the files of its page are the ones of its caney', () async {
    await run([dart, 'run', 'caney:web', '--check']);
  });

  test('nothing in it has the names of the template or of the stock app', () {
    final files = [
      File('${app.path}/README.md'),
      for (final folder in ['lib', 'test', 'web', 'macos', 'windows', 'linux'])
        ...Directory('${app.path}/$folder')
            // The packages' own files are linked in from there.
            .listSync(recursive: true, followLinks: false)
            .whereType<File>()
            .where((file) => !file.path.contains('ephemeral'))
            .where(
              (file) =>
                  RegExp(r'\.(dart|html|json|swift|xib|pbxproj|cc|cpp|md)$')
                      .hasMatch(file.path),
            ),
    ];
    for (final file in files) {
      final text = file.readAsStringSync();
      for (final word in ['new_app', 'New app', 'MainFlutterWindow']) {
        expect(text, isNot(contains(word)), reason: file.path);
      }
    }
  });
}
