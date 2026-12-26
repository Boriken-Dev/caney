// The runners of an app made into ones that start the engine alone, from the very templates of the Flutter that runs this: a template that
// changed fails here.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../bin/runner.dart';

void main() {
  late Directory app;
  final caney = Directory.current;

  final flutter = Directory(Platform.environment['FLUTTER_ROOT']!);
  RunnerChange change({bool write = true}) =>
      changeRunners(app, caney, flutter: flutter, write: write);

  // As `flutter create` does: nothing is written over.
  void create() {
    for (final platform in ['windows', 'macos', 'linux']) {
      final from = Directory(
        '${flutter.path}/packages/flutter_tools/templates/app/$platform.tmpl',
      );
      for (final file in from.listSync(recursive: true).whereType<File>()) {
        final path = file.path
            .substring(from.path.length)
            .replaceFirst(RegExp(r'\.tmpl$'), '');
        final to = File('${app.path}/$platform$path');
        if (path.endsWith('.img') || to.existsSync()) continue;
        to
          ..createSync(recursive: true)
          ..writeAsStringSync(
            file
                .readAsStringSync()
                .replaceAll('\r\n', '\n')
                .replaceAll('{{projectName}}', 'my_app'),
          );
      }
    }
  }

  setUp(() {
    app = Directory.systemTemp.createTempSync('caney_runner_');
    addTearDown(() => app.deleteSync(recursive: true));
    create();
  });

  File at(String path) => File('${app.path}/$path');
  Map<String, String> all() => {
    for (final file in app.listSync(recursive: true).whereType<File>())
      file.path: file.readAsStringSync(),
  };

  test('both start the engine and make no window', () {
    final linux = at('linux/runner/my_application.cc').readAsStringSync();
    final done = change();
    expect(done.problems, isEmpty);
    expect(done.changed, hasLength(10));

    final main = at('windows/runner/main.cpp').readAsStringSync();
    expect(main, contains('RegisterPlugins(engine.get());'));
    expect(main, contains('set_dart_entrypoint_arguments'));
    expect(main, isNot(contains('indow window')));
    expect(main, isNot(contains('flutter_window.h')));
    expect(
      at('windows/runner/CMakeLists.txt').readAsStringSync(),
      isNot(contains('_window.cpp')),
    );
    for (final name in ['flutter_window', 'win32_window']) {
      expect(at('windows/runner/$name.cpp').existsSync(), isFalse);
      expect(at('windows/runner/$name.h').existsSync(), isFalse);
    }

    expect(
      at('macos/Runner/AppDelegate.swift').readAsStringSync(),
      contains('engine.run(withEntrypoint: nil)'),
    );
    final menu = at('macos/Runner/Base.lproj/MainMenu.xib').readAsStringSync();
    expect(menu, isNot(contains('<window')));
    expect(menu, contains('title="Help"'));
    expect(menu.trimRight(), endsWith('</document>'));
    expect(
      at('macos/Runner.xcodeproj/project.pbxproj').readAsStringSync(),
      isNot(contains('MainFlutterWindow')),
    );
    expect(at('macos/Runner/MainFlutterWindow.swift').existsSync(), isFalse);
    expect(at('linux/runner/my_application.cc').readAsStringSync(), linux);
  });

  test('a second time changes nothing, nor does looking', () {
    expect(change(write: false).changed, isNotEmpty);
    expect(at('windows/runner/flutter_window.cpp').existsSync(), isTrue);
    change();
    final before = all();
    final again = change();
    expect([again.changed, again.problems], [isEmpty, isEmpty]);
    expect(all(), before);
  });

  test('an app with another name, and lines of Windows, is the same', () {
    final main = at('windows/runner/main.cpp');
    main.writeAsStringSync(
      main
          .readAsStringSync()
          .replaceAll('L"my_app"', 'L"My app"')
          .replaceAll('\n', '\r\n'),
    );
    expect(change().problems, isEmpty);
    expect(main.readAsStringSync(), contains('engine->Run()'));
  });

  for (final (path, from, to) in [
    ('windows/runner/main.cpp', 'window.SetQuitOnClose(true);', ''),
    ('windows/runner/main.cpp', '"flutter_window.h"', '"window.h"'),
    ('windows/runner/CMakeLists.txt', '"win32_window.cpp"', '"win32.cpp"'),
    ('macos/Runner/AppDelegate.swift', 'return true', 'return false'),
    ('macos/Runner/Base.lproj/MainMenu.xib', '</window>', '</panel>'),
    (
      'macos/Runner.xcodeproj/project.pbxproj',
      '33CC11122044BFA00003C045 /* MainFlutterWindow.swift */,',
      '',
    ),
  ]) {
    test(
      '$path as a template to come might have it changes nothing: $from',
      () {
        final file = at(path);
        final text = file.readAsStringSync();
        expect(text, contains(from));
        file.writeAsStringSync(text.replaceFirst(from, to));
        final before = all();
        final done = change();
        expect(done.problems, [
          '$path is not as this version of caney knows it',
        ]);
        expect(done.changed, isEmpty);
        expect(all(), before);
      },
    );
  }

  test('what the app has to do now is said, in its own words', () {
    final main = at('windows/runner/main.cpp');
    main.writeAsStringSync(
      main
          .readAsStringSync()
          .replaceFirst('L"my_app"', 'L"My app"')
          .replaceFirst('size(1280, 720)', 'size(900, 600)'),
    );
    expect(
      change().notes.single,
      contains("title: 'My app', size: Size(900, 600)"),
    );
    expect(change().notes, isEmpty);
  });

  test('what `flutter create` puts back goes again', () {
    change();
    final before = all();
    create();
    expect(all().length, before.length + 5);
    final again = change();
    expect(again.problems, isEmpty);
    expect(again.changed, hasLength(5));
    expect(all(), before);
  });

  for (final path in [
    'windows/runner/flutter_window.cpp',
    'windows/runner/win32_window.h',
    'macos/Runner/MainFlutterWindow.swift',
  ]) {
    test('$path with something of a person\'s in it stays, and so does all '
        'else', () {
      final file = at(path);
      file.writeAsStringSync('${file.readAsStringSync()}// mine\n');
      final before = all();
      final done = change();
      expect(done.problems.single, startsWith('$path would be deleted'));
      expect([done.changed, done.notes], [isEmpty, isEmpty]);
      expect(all(), before);
    });
  }

  test('the lines of Windows are nothing of a person\'s', () {
    final file = at('windows/runner/flutter_window.cpp');
    file.writeAsStringSync(file.readAsStringSync().replaceAll('\n', '\r\n'));
    expect(change().problems, isEmpty);
    expect(file.existsSync(), isFalse);
  });

  test('a window of macOS that a person made larger stays', () {
    final menu = at('macos/Runner/Base.lproj/MainMenu.xib');
    menu.writeAsStringSync(
      menu.readAsStringSync().replaceAll('width="800"', 'width="900"'),
    );
    final before = all();
    expect(change().problems, hasLength(1));
    expect(all(), before);
  });

  test('one that cannot be written puts the others back', () {
    void mayWrite(String path, bool may) {
      final name = at(path).path.replaceAll('/', Platform.pathSeparator);
      final done = Platform.isWindows
          ? Process.runSync('attrib', [may ? '-R' : '+R', name])
          : Process.runSync('chmod', [may ? 'u+w' : 'a-w', name]);
      expect(done.exitCode, 0);
    }

    const last = 'macos/Runner.xcodeproj/project.pbxproj';
    at('windows/runner/main.cpp').writeAsStringSync(
      at('windows/runner/main.cpp').readAsStringSync().replaceAll('\n', '\r\n'),
    );
    final before = all();
    mayWrite(last, false);
    addTearDown(() => mayWrite(last, true));
    final done = change();
    expect(done.problems.single, contains('could not be written'));
    expect(done.changed, isEmpty);
    expect(all(), before);
  });

  test(
    'a delegate of caney\'s from before gets what is new, and a person\'s own '
    'is left and told of',
    () {
      change();
      final delegate = at('macos/Runner/AppDelegate.swift');
      final now = delegate.readAsStringSync();
      expect(now, contains('applicationShouldHandleReopen'));
      final from = now.indexOf('  /// A press on');
      final before = now.replaceRange(
        from,
        now.indexOf('  override func applicationSupportsSecure'),
        '',
      );
      delegate.writeAsStringSync(before);
      expect(change().changed, ['macos/Runner/AppDelegate.swift']);
      expect(delegate.readAsStringSync(), now);

      delegate.writeAsStringSync('// mine\n$before');
      final done = change();
      expect(done.changed, isEmpty);
      expect(done.notes.single, contains('applicationShouldHandleReopen'));
    },
  );

  test('a delegate that does not start the engine is not taken for one that '
      'does', () {
    final delegate = at('macos/Runner/AppDelegate.swift');
    final stock = delegate.readAsStringSync();
    final end = stock.lastIndexOf('}');
    for (final more in [
      '  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {\n    return true\n  }\n',
      '  // let engine = FlutterEngine(name: "main", project: nil); engine.run(withEntrypoint: nil)\n',
    ]) {
      delegate.writeAsStringSync(stock.replaceRange(end, end, more));
      final before = all();
      final done = change();
      expect(done.problems.single, contains('AppDelegate.swift'));
      expect(done.changed, isEmpty);
      expect(all(), before);
    }
  });

  test('its exit codes, and what it says', () async {
    Future<(int, String)> run([List<String> more = const []]) async {
      final done = await Process.run(
        '${flutter.path}/bin/cache/dart-sdk/bin/dart',
        ['bin/runner.dart', app.path, ...more],
      );
      return (done.exitCode, '${done.stdout}${done.stderr}');
    }

    expect((await run(['--no'])).$1, 2);
    var (code, said) = await run(['--check']);
    expect([code, said], [1, contains('to change: windows/runner/main.cpp')]);
    (code, said) = await run();
    expect([code, said], [0, contains('WindowsHost.run(app, mainWindow:')]);
    (code, said) = await run(['--check']);
    expect([code, said], [0, contains('alone already')]);
    at('windows/runner/win32_window.h').writeAsStringSync('// mine');
    (code, said) = await run();
    expect([code, said], [1, contains('win32_window.h would be deleted')]);
    for (final name in ['windows', 'macos']) {
      Directory('${app.path}/$name').deleteSync(recursive: true);
    }
    (code, said) = await run();
    expect([code, said], [0, contains('the runner of Linux')]);
    Directory('${app.path}/linux').deleteSync(recursive: true);
    expect((await run()).$1, 2);
  });

  test('a missing file is said', () {
    at('windows/runner/main.cpp').deleteSync();
    expect(change().problems, ['windows/runner/main.cpp is not there']);
  });
}
