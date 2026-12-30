// Makes an app with `caney create`, and analyzes and tests it: `flutter test --run-skipped test/create_app_test.dart`.
// With CANEY_NEW_APP set to a folder that is not there yet, the app is made in it and stays, to be built; the one with --forms, which
// needs Rust, in a folder of that name and `_forms`.
@TestOn('vm')
@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../bin/create.dart' show hasCargo;

void main() {
  group('an app', () => _checks(forms: false));
  // Not a skip, which --run-skipped would run.
  if (hasCargo(Platform.environment)) {
    group('an app with forms', () => _checks(forms: true));
  }
}

void _checks({required bool forms}) {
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
      app = Directory(forms ? '${kept}_forms' : kept);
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
      '${forms ? '' : 'web,'}windows,macos,linux,android,ios',
      if (forms) '--forms',
    ], inApp: false);
    expect(said, contains('README.md there says what each file is for.'));
    expect(File('${app.path}/.caney_create').existsSync(), isFalse);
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

  test('its own tests pass', () => run([flutter, 'test', '-j', '1']));

  if (!forms) {
    test('the files of its page are the ones of its caney', () async {
      await run([dart, 'run', 'caney:web', '--check']);
    });
  }

  test('nothing in it has the names of the template or of the stock app', () {
    final files = [
      File('${app.path}/README.md'),
      for (final folder in [
        'lib',
        'test',
        if (!forms) 'web',
        'macos',
        'windows',
        'linux',
      ])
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
    expect(
      File('${app.path}/pubspec.yaml').readAsStringSync(),
      forms
          ? allOf(contains('caney_forms:'), contains('guatiao_intake:'))
          : allOf(isNot(contains('caney_forms:')), isNot(contains('guatiao'))),
    );
    for (final file in files) {
      final text = file.readAsStringSync();
      for (final word in [
        'new_app',
        'New app',
        'MainFlutterWindow',
        if (!forms) 'guatiao',
      ]) {
        expect(text, isNot(contains(word)), reason: file.path);
      }
    }
  });
}
