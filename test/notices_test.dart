// `dart run caney:notices` over small crates made here. It needs `cargo`, and nothing from a registry.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../bin/notices.dart';

const _mit =
    'MIT License\n\nPermission is hereby granted to alpha and gamma.\n';
const _apache = 'Apache License, Version 2.0\n\nThe terms of Apache.\n';
final _line = '\n${'-' * 80}\n';

final _hasCargo = () {
  try {
    return Process.runSync('cargo', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}();

void main() {
  late Directory work;
  late Directory app;
  late StringBuffer out;
  late StringBuffer err;

  void write(String path, String text) {
    File('${work.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
  }

  void crate(
    String name, {
    String? license,
    Map<String, String> files = const {},
    String more = '',
    bool macro = false,
  }) {
    write(
      'crates/$name/Cargo.toml',
      '[package]\nname = "$name"\nversion = "1.0.0"\nedition = "2021"\n'
          '${license == null ? '' : 'license = "$license"\n'}'
          '${macro ? '\n[lib]\nproc-macro = true\n' : ''}\n$more',
    );
    write('crates/$name/src/lib.rs', '');
    files.forEach((file, text) => write('crates/$name/$file', text));
  }

  /// The app's Rust core, of the crates [normal] and whatever [more] says.
  void core(List<String> normal, {String more = ''}) {
    write(
      'app/rust/Cargo.toml',
      '[package]\nname = "core"\nversion = "0.1.0"\nedition = "2021"\npublish = false\n\n'
          '[dependencies]\n'
          '${normal.map((name) => '$name = { path = "../../crates/$name" }\n').join()}'
          '\n$more',
    );
    write('app/rust/src/lib.rs', '');
    final lock = Process.runSync('cargo', [
      'generate-lockfile',
      '--offline',
      '--manifest-path',
      '${work.path}/app/rust/Cargo.toml',
    ]);
    expect(lock.exitCode, 0, reason: '${lock.stderr}');
  }

  Future<int> notices([List<String> arguments = const []]) {
    out = StringBuffer();
    err = StringBuffer();
    return runNotices(
      ['--manifest', 'rust/Cargo.toml', ...arguments],
      app: app,
      out: out,
      err: err,
    );
  }

  String written([String path = 'assets/native_notices.txt']) =>
      File('${app.path}/$path').readAsStringSync();

  /// The entries of the file: the names of each, and its text.
  Map<String, String> entries() => {
    for (final entry in written().split(_line))
      entry.substring(0, entry.indexOf('\n\n')).replaceAll('\n', ' '): entry
          .substring(entry.indexOf('\n\n') + 2)
          .trimRight(),
  };

  setUp(() {
    work = Directory.systemTemp.createTempSync('caney_notices_');
    app = Directory('${work.path}/app')..createSync();
    crate(
      'alpha',
      license: 'MIT OR Apache-2.0',
      files: {'LICENSE-MIT': _mit, 'LICENSE-APACHE': _apache},
    );
    crate(
      'gamma',
      license: 'MIT',
      files: {'LICENSE': _mit.replaceAll('\n', '\r\n')},
    );
  });

  tearDown(() => work.deleteSync(recursive: true));

  group('notices', skip: _hasCargo ? null : 'no cargo here', () {
    test('each text once, with the crates it is for, MIT first', () async {
      core(['alpha', 'gamma']);
      expect(await notices(), 0, reason: '$err');
      expect(entries(), {'alpha gamma': _mit.trimRight()});
      expect(written(), isNot(contains('\r')));
    });

    test('a proc macro, a build and a dev dependency are not linked', () async {
      crate('inside', license: 'MIT', files: {'LICENSE': 'inside\n'});
      crate(
        'macros',
        license: 'MIT',
        files: {'LICENSE': 'macros\n'},
        macro: true,
        more: '[dependencies]\ninside = { path = "../inside" }\n',
      );
      crate('builder', license: 'MIT', files: {'LICENSE': 'builder\n'});
      crate('tester', license: 'MIT', files: {'LICENSE': 'tester\n'});
      core(
        ['alpha', 'macros'],
        more:
            '[build-dependencies]\nbuilder = { path = "../../crates/builder" }\n'
            '[dev-dependencies]\ntester = { path = "../../crates/tester" }\n',
      );
      expect(await notices(), 0, reason: '$err');
      expect(entries().keys, ['alpha']);
    });

    test('--target leaves out what another platform links', () async {
      crate('windows_only', license: 'MIT', files: {'LICENSE': 'windows\n'});
      core(
        ['alpha'],
        more: '[target.\'cfg(windows)\'.dependencies]\nwindows_only = { path = "../../crates/windows_only" }\n',
      );
      expect(await notices(), 0, reason: '$err');
      expect(entries().keys, ['alpha', 'windows_only']);
      expect(await notices(['--target', 'x86_64-unknown-linux-gnu']), 0);
      expect(entries().keys, ['alpha']);
      expect(
        await notices([
          '--target',
          'x86_64-unknown-linux-gnu',
          '--target',
          'x86_64-pc-windows-msvc',
        ]),
        0,
      );
      expect(entries().keys, ['alpha', 'windows_only']);
    });

    test('the Apache text comes with its NOTICE, and needs no MIT', () async {
      crate(
        'noticed',
        license: 'MIT/Apache-2.0',
        files: {'LICENSE-APACHE': _apache, 'NOTICE': 'Made by the noticed.\n'},
      );
      core(['noticed']);
      expect(await notices(), 0, reason: '$err');
      expect(written(), contains('The terms of Apache.'));
      expect(written(), contains('Made by the noticed.'));
    });

    test('AND needs every part, and another file is kept', () async {
      crate(
        'tables',
        license: '(MIT OR Apache-2.0) AND Unicode-3.0',
        files: {
          'LICENSE-MIT': 'tables mit\n',
          'LICENSE-APACHE': _apache,
          'LICENSE-UNICODE': 'tables unicode\n',
          'LICENSE-THIRD-PARTY': 'third party\n',
        },
      );
      core(['tables']);
      expect(await notices(), 0, reason: '$err');
      expect(written(), contains('tables mit'));
      expect(written(), contains('tables unicode'));
      expect(written(), contains('third party'));
      expect(written(), isNot(contains('The terms of Apache.')));
    });

    test('a version in a file\'s name, and notices under any name', () async {
      crate(
        'versions',
        license: 'Apache-2.0 OR GPL-2.0-only',
        files: {
          'LICENSE.Apache2': 'the apache\n',
          'LICENSE-GPLv2': 'the gpl\n',
          'THIRDPARTYNOTICES': 'taken from elsewhere\n',
        },
      );
      core(['versions']);
      expect(await notices(), 0, reason: '$err');
      expect(written(), contains('the apache'));
      expect(written(), contains('taken from elsewhere'));
      expect(written(), isNot(contains('the gpl')));
    });

    test('neither MIT nor Apache: the app says which', () async {
      crate(
        'either',
        license: 'Zlib OR BSD-3-Clause',
        files: {'LICENSE-ZLIB': 'the zlib\n', 'LICENSE-BSD': 'the bsd\n'},
      );
      core(['either']);
      expect(await notices(), 1);
      expect('$err', allOf(contains('either'), contains('--prefer')));
      expect(
        File('${app.path}/assets/native_notices.txt').existsSync(),
        isFalse,
      );
      expect(await notices(['--prefer', 'BSD-3-Clause']), 0, reason: '$err');
      expect(entries(), {'either': 'the bsd'});
    });

    test('a crate with no text is named, unless the app gives one', () async {
      crate('bare', license: 'MIT');
      core(['alpha', 'bare']);
      expect(await notices(), 1);
      expect('$err', contains('bare 1.0.0'));
      expect('$err', isNot(contains('alpha')));
      write('app/licences/bare.txt', 'bare, by hand\n');
      write('app/licences/libthing.txt', 'a native library\n');
      expect(await notices(['--texts', 'licences']), 0, reason: '$err');
      expect(entries(), {
        'alpha': _mit.trimRight(),
        'bare': 'bare, by hand',
        'libthing': 'a native library',
      });
    });

    test('a text that is a path to another, as git leaves a link', () async {
      crate(
        'linked',
        license: 'MIT',
        files: {'LICENSE': '../alpha/LICENSE-MIT'},
      );
      core(['linked']);
      expect(await notices(), 0, reason: '$err');
      expect(entries(), {'linked': _mit.trimRight()});
    });

    test('the same bytes again, and --check says whether', () async {
      core(['alpha', 'gamma']);
      expect(await notices(['--check']), 1);
      expect(
        File('${app.path}/assets/native_notices.txt').existsSync(),
        isFalse,
      );
      expect(await notices(), 0);
      final first = written();
      expect(await notices(), 0);
      expect(written(), first);
      expect(await notices(['--check']), 0, reason: '$err');
      File('${app.path}/assets/native_notices.txt')
          .writeAsStringSync(first.replaceAll('\n', '\r\n'));
      expect(await notices(['--check']), 0, reason: '$err');
      write('crates/gamma/LICENSE', 'another text\n');
      expect(await notices(['--check']), 1);
    });

    test('a workspace says what is linked with --package', () async {
      write(
        'app/rust/Cargo.toml',
        '[workspace]\nresolver = "2"\nmembers = ["core"]\n',
      );
      write(
        'app/rust/core/Cargo.toml',
        '[package]\nname = "core"\nversion = "0.1.0"\nedition = "2021"\npublish = false\n\n'
            '[dependencies]\nalpha = { path = "../../../crates/alpha" }\n',
      );
      write('app/rust/core/src/lib.rs', '');
      Process.runSync('cargo', [
        'generate-lockfile',
        '--offline',
        '--manifest-path',
        '${work.path}/app/rust/Cargo.toml',
      ]);
      expect(await notices(), 2);
      expect('$err', contains('--package'));
      expect(await notices(['--package', 'core']), 0, reason: '$err');
      expect(entries().keys, ['alpha']);
    });
  });

  test('with nothing to write from, it says what to give', () async {
    final said = StringBuffer();
    expect(await runNotices([], app: app, out: said, err: said), 2);
    expect('$said', allOf(contains('--manifest'), contains('--texts')));
  });

  test('parts of the app alone need no Rust', () async {
    write('app/licences/A font.txt', 'the font\'s terms\n\n\n');
    final said = StringBuffer();
    expect(
      await runNotices(
        ['--texts', 'licences', '--to', 'out.txt'],
        app: app,
        out: said,
        err: said,
      ),
      0,
      reason: '$said',
    );
    expect(written('out.txt'), 'A font\n\nthe font\'s terms\n');
  });
}
