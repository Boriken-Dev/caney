@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../bin/create.dart';

void main() {
  test('the package is named after the folder, unless it is given a name', () {
    expect(parseCreate(['some/My-App']).name, 'my_app');
    expect(parseCreate(['some/my_app/']).name, 'my_app');
    expect(parseCreate(['x', '--name', 'field_notes']).name, 'field_notes');
    expect(parseCreate(['--org=dev.example', 'x']).org, 'dev.example');
    expect(titleOf('field_notes'), 'Field notes');
  });

  test('an app with forms has every platform but the web', () {
    expect(parseCreate(['x']).forms, isFalse);
    final asked = parseCreate(['--forms', 'x']);
    expect((asked.forms, asked.folder), (true, 'x'));
    expect(parseCreate(['x']).platforms, 'web,${asked.platforms}');
  });

  test(
    'without Rust an app with forms is refused, with nothing made',
    () async {
      final home = Directory.systemTemp.createTempSync('caney_create_');
      addTearDown(() => home.deleteSync(recursive: true));
      final bare = {'PATH': '', 'HOME': home.path, 'USERPROFILE': home.path};
      expect(hasCargo(bare), isFalse);
      final run = await Process.run(
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/dart-sdk/bin/dart',
        ['bin/create.dart', '${home.path}/app', '--forms', '--caney', '.'],
        environment: bare,
      );
      expect(run.exitCode, 1, reason: '${run.stderr}');
      expect(run.stderr, contains('https://rustup.rs'));
      expect(Directory('${home.path}/app').existsSync(), isFalse);
      File('${home.path}/.cargo/bin/cargo${Platform.isWindows ? '.exe' : ''}')
          .createSync(recursive: true);
      expect(hasCargo(bare), isTrue);
    },
  );

  test('the forms package comes from the same checkout as caney', () {
    final app = Directory.current.createTempSync('.create_forms_test_');
    const config = '.dart_tool/package_config.json';
    Directory('${app.path}/.dart_tool').createSync();
    File(config).copySync('${app.path}/$config');
    addTearDown(() => app.deleteSync(recursive: true));
    const ref = '51af29a73e2152446ce13b2281599e10196210d1';
    const dependency =
        '    git:\n'
        '      url: https://github.com/Boriken-Dev/caney.git\n'
        '      ref: $ref';
    expect(
      fillApp(
        app,
        Directory.current,
        name: 'sample',
        dependency: dependency,
        forms: true,
      ),
      isEmpty,
    );
    final manifest = File('${app.path}/pubspec.yaml').readAsStringSync();
    expect(
      manifest,
      contains(
        '  caney_forms:\n$dependency\n'
        '      path: packages/caney_forms',
      ),
    );
    expect(manifest, isNot(contains('  guatiao_flutter:')));
    final host = File('packages/caney_forms/pubspec.yaml').readAsStringSync();
    final pinned = RegExp(r'ref: ([a-f0-9]{40})')
        .allMatches(host)
        .map((match) => match[1]!)
        .toSet()
        .single;
    expect('ref: $pinned'.allMatches(manifest), hasLength(2));
  });

  test('what cannot be made is said, with nothing done', () {
    for (final (arguments, words) in [
      (<String>[], 'Name a folder'),
      (['a', 'b'], 'not also b'),
      (['a', '--nme', 'b'], 'no option --nme'),
      (['a', '--name'], 'needs a value'),
      (['2048'], 'name of a package'),
      (['a', '--name', 'My App'], 'name of a package'),
      (['a', '--forms', '--platforms', 'web,windows'], '--forms has no web'),
    ]) {
      expect(
        () => parseCreate(arguments),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains(words),
          ),
        ),
        reason: '$arguments',
      );
    }
  });

  test('the commit is read from where pub and dart run put a git package', () {
    const sha = '51af29a73e2152446ce13b2281599e10196210d1';
    expect(commitIn('/home/a/.pub-cache/git/caney-$sha/'), sha);
    expect(
      commitIn(
        r'D:\a\Dart\install\app-bundles\caney\git\'
        '$sha'
        r'\bundle\bin\caney.exe',
      ),
      sha,
    );
    expect(commitIn('/home/a/devel/caney/'), isNull);
  });

  test('on Android the system draws no focus of its own around the app', () {
    final app = Directory.systemTemp.createTempSync('caney_create_android');
    addTearDown(() => app.deleteSync(recursive: true));
    final files = [
      for (final folder in ['values', 'values-night'])
        File('${app.path}/android/app/src/main/res/$folder/styles.xml')
          ..createSync(recursive: true)
          // As flutter create writes it, without the comments.
          ..writeAsStringSync('''
<resources>
    <style name="LaunchTheme" parent="@android:style/Theme.Light.NoTitleBar">
        <item name="android:windowBackground">@drawable/launch_background</item>
    </style>
    <style name="NormalTheme" parent="@android:style/Theme.Light.NoTitleBar">
        <item name="android:windowBackground">?android:colorBackground</item>
    </style>
</resources>
'''),
    ];
    // Which Flutter the app has, as pub writes it there.
    const packages = '.dart_tool/package_config.json';
    Directory('${app.path}/.dart_tool').createSync();
    File(packages).copySync('${app.path}/$packages');
    List<String> fill() => fillApp(
      app,
      Directory.current,
      name: 'my_app',
      dependency: '    path: caney',
    );
    expect(fill(), isEmpty);
    for (final file in files) {
      final [launch, normal] = file.readAsStringSync().split('</style>')
        ..removeLast();
      const line =
          '\n        <item name="android:defaultFocusHighlightEnabled">false</item>\n';
      expect(launch, isNot(contains(line)));
      expect(normal, contains(line));
      file.writeAsStringSync('<resources/>');
    }
    expect(fill(), hasLength(2));
  });

  test('one that a run left half made is said to be that', () async {
    final folder = Directory.systemTemp.createTempSync('caney_create_test');
    addTearDown(() => folder.deleteSync(recursive: true));
    File('${folder.path}/.caney_create').createSync();
    File('${folder.path}/pubspec.yaml').writeAsStringSync('half');
    final said = _Said();
    expect(
      await IOOverrides.runZoned(
        () => runCreate([folder.path, '--caney', '.']),
        stderr: () => said,
      ),
      1,
    );
    expect('${said.text}', contains('is half made'));
    expect(folder.listSync(), hasLength(2));
  });

  test('a folder with anything a new app has is left alone', () async {
    final folder = Directory.systemTemp.createTempSync('caney_create_');
    addTearDown(() => folder.deleteSync(recursive: true));
    expect(inTheWay(Directory('${folder.path}/none')), isNull);
    // A repository just made has these.
    File('${folder.path}/README.md').writeAsStringSync('mine');
    Directory('${folder.path}/.git').createSync();
    expect(inTheWay(folder), isNull);
    File('${folder.path}/pubspec.yaml').writeAsStringSync('mine');
    expect(inTheWay(folder), 'pubspec.yaml');
    expect(await runCreate([folder.path, '--caney', '.']), 1);
    expect(folder.listSync(), hasLength(3));
    expect(File('${folder.path}/pubspec.yaml').readAsStringSync(), 'mine');
  });
}

class _Said implements Stdout {
  final text = StringBuffer();

  @override
  void writeln([Object? object = '']) => text.writeln(object);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
