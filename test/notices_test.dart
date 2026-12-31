// `dart run caney:notices` over small crates made here. It needs `cargo` and `git`, and nothing from the network: the registry
// crates are a folder that stands for crates.io, in a cargo home of the test's own.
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

  /// A crate as one from crates.io.
  void published(
    String name, {
    String? license,
    String more = '',
    Map<String, String> files = const {},
  }) {
    write(
      'registry/$name/Cargo.toml',
      '[package]\nname = "$name"\nversion = "1.0.0"\nedition = "2021"\n'
          '${license == null ? '' : 'license = "$license"\n'}$more',
    );
    write('registry/$name/src/lib.rs', '');
    write(
      'registry/$name/.cargo-checksum.json',
      '{"files":{},"package":"${'0' * 64}"}',
    );
    files.forEach((file, text) => write('registry/$name/$file', text));
  }

  /// cargo's home for this test alone.
  Map<String, String> environment() => {'CARGO_HOME': '${work.path}/home'};

  void git(List<String> arguments) {
    final result = Process.runSync('git', [
      '-C',
      '${work.path}/repo',
      '-c',
      'user.name=test',
      '-c',
      'user.email=test@example.invalid',
      '-c',
      'commit.gpgsign=false',
      '-c',
      'core.autocrlf=false',
      ...arguments,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  }

  /// What `[dependencies]` says to take [name] from the repository made of the folder `repo`.
  String fromGit(String name) {
    if (!Directory('${work.path}/repo/.git').existsSync()) {
      git(['init', '--quiet']);
    }
    git(['add', '--all']);
    git(['commit', '--quiet', '--message', 'the crates']);
    return '$name = { git = "${Uri.directory('${work.path}/repo')}" }\n';
  }

  /// The app's Rust core, of the crates [normal] and whatever [more] says.
  void core(List<String> normal, {String more = '', bool offline = true}) {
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
      if (offline) '--offline',
      '--manifest-path',
      '${work.path}/app/rust/Cargo.toml',
    ], environment: environment());
    expect(lock.exitCode, 0, reason: '${lock.stderr}');
  }

  Future<int> notices([List<String> arguments = const []]) {
    out = StringBuffer();
    err = StringBuffer();
    return runNotices(
      ['--manifest', 'rust/Cargo.toml', ...arguments],
      app: app,
      environment: environment(),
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
    write(
      'home/config.toml',
      '[source.crates-io]\nreplace-with = "made"\n\n'
          '[source.made]\ndirectory = \'${work.path.replaceAll('\\', '/')}/registry\'\n',
    );
    Directory('${work.path}/registry').createSync();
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

  tearDown(() {
    // git's objects are read-only, which Windows does not delete.
    if (Platform.isWindows) {
      Process.runSync('attrib', ['-r', '${work.path}\\*', '/s', '/d']);
    }
    work.deleteSync(recursive: true);
  });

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
      // No workspace holds it, so nothing above it is its own.
      write('crates/LICENSE', 'of whatever lies above\n');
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

    test('a crate in a workspace takes the licence files above it', () async {
      write('LICENSE', 'past the workspace\n');
      write(
        'space/Cargo.toml',
        '[workspace]\nresolver = "2"\nmembers = ["group/bare"]\n',
      );
      write('space/LICENSE', 'the space\n');
      write('space/group/LICENSE-MIT', 'the group\n');
      write('space/group/NOTICE', 'the group\'s notice\n');
      write(
        'space/group/bare/Cargo.toml',
        '[package]\nname = "bare"\nversion = "1.0.0"\nedition = "2021"\nlicense = "MIT"\n',
      );
      write('space/group/bare/src/lib.rs', '');
      core([], more: 'bare = { path = "../../space/group/bare" }\n');

      expect(await notices(), 0, reason: '$err');
      expect(written(), contains('the group\n'));
      expect(written(), contains('the group\'s notice'));
      expect(written(), isNot(contains('the space')));
      expect('$out', contains('Crates with the text from above them: 1'));

      File('${work.path}/space/group/LICENSE-MIT').deleteSync();
      expect(await notices(), 0, reason: '$err');
      expect(entries(), {'bare': 'the space'});

      // A notice is no licence: a crate with only that, and no `license`, still takes what is above.
      write('space/group/bare/NOTICE', 'bare\'s own notice\n');
      write(
        'space/group/bare/Cargo.toml',
        '[package]\nname = "bare"\nversion = "1.0.0"\nedition = "2021"\n',
      );
      expect(await notices(), 0, reason: '$err');
      expect(written(), contains('the space'));
      expect(written(), contains('bare\'s own notice'));
      File('${work.path}/space/group/bare/NOTICE').deleteSync();

      File('${work.path}/space/LICENSE').deleteSync();
      expect(await notices(), 1);
      expect('$err', contains('bare 1.0.0'));
    });

    test('a crate from git takes the licence of its checkout', () async {
      write('repo/Cargo.toml', '[workspace]\nmembers = ["crates/deep"]\n');
      write('repo/LICENSE', 'the repository\n');
      write(
        'repo/crates/deep/Cargo.toml',
        '[package]\nname = "deep"\nversion = "1.0.0"\nedition = "2021"\nlicense = "MIT"\n',
      );
      write('repo/crates/deep/src/lib.rs', '');
      core([], more: fromGit('deep'), offline: false);
      expect(await notices(), 0, reason: '$err');
      expect(entries(), {'deep': 'the repository'});
    });

    test('a crate from git is given nothing from past its checkout', () async {
      write(
        'repo/Cargo.toml',
        '[package]\nname = "deep"\nversion = "1.0.0"\nedition = "2021"\nlicense = "MIT"\n',
      );
      write('repo/src/lib.rs', '');
      write('LICENSE', 'far above\n');
      write('home/git/LICENSE', 'above the checkout\n');
      write('home/git/checkouts/LICENSE', 'above the checkout\n');
      core([], more: fromGit('deep'), offline: false);
      expect(await notices(), 1);
      expect('$err', contains('deep 1.0.0'));
    });

    test('a registry crate with no file has the standard text, after what is known', () async {
      published(
        'dual',
        license: 'MIT OR Apache-2.0',
        more: 'authors = ["Ann <ann@example.org>", "Ben"]\nrepository = "https://example.org/dual"\n',
      );
      published('plain', license: 'Apache-2.0');
      core([], more: 'dual = "1.0.0"\nplain = "1.0.0"\n');
      expect(await notices(), 0, reason: '$err');
      expect(entries().keys, ['dual plain']);
      final text = entries().values.single;
      expect(
        text,
        startsWith(
          'dual 1.0.0 comes without a licence file. Its Cargo.toml says: licence MIT OR Apache-2.0; '
          'authors Ann <ann@example.org>, Ben; repository https://example.org/dual\n'
          'plain 1.0.0 comes without a licence file. Its Cargo.toml says: licence Apache-2.0\n\n',
        ),
      );
      expect(text, contains('Apache License'));
      expect(text, contains('END OF TERMS AND CONDITIONS'));
      expect(text, isNot(contains('Permission is hereby granted')));
      expect('$out', contains('Crates with a standard text: 2'));
    });

    test('which standard text a registry crate has', () async {
      published('mit', license: 'Unlicense OR MIT');
      published('both', license: 'ISC AND BSD-3-Clause');
      published('small', license: 'Zlib OR 0BSD');
      published(
        'mpl',
        license: 'MPL-2.0',
        more: 'repository = "https://example.org/mpl"\n',
      );
      core(
        [],
        more: 'mit = "1.0.0"\nboth = "1.0.0"\nsmall = "1.0.0"\nmpl = "1.0.0"\n',
      );
      expect(await notices(), 0, reason: '$err');
      final all = written();
      expect(all, contains('MIT License'));
      expect(all, contains('<copyright holders>'));
      expect(all, contains('ISC License'));
      expect(all, contains('Neither the name of'));
      expect(all, contains('Mozilla Public License Version 2.0'));
      expect(all, contains('repository https://example.org/mpl'));
      // 0BSD comes before Zlib.
      expect(
        all,
        contains(
          'Permission to use, copy, modify, and/or distribute this software for any purpose with or without fee is hereby granted.\n',
        ),
      );
      expect(all, isNot(contains('zlib License')));
      expect(all, isNot(contains('unlicense.org')));
    });

    test('Boost has a standard text, and a WHATWG file is of BSD', () async {
      published('boost', license: 'BSL-1.0');
      published(
        'coding',
        license: '(Apache-2.0 OR MIT) AND BSD-3-Clause',
        files: {
          'LICENSE-APACHE': 'apache\n',
          'LICENSE-MIT': 'mit\n',
          'LICENSE-WHATWG': 'whatwg\n',
        },
      );
      core([], more: 'boost = "1.0.0"\ncoding = "1.0.0"\n');
      expect(await notices(), 0, reason: '$err');
      expect(written(), contains('Boost Software License'));
      expect(written(), contains('coding\n\nmit\n'));
      expect(written(), contains('coding\n\nwhatwg\n'));
      expect(written(), isNot(contains('coding\n\napache\n')));
    });

    test('a licence with no standard text here ends with a fault', () async {
      published('where', license: 'MPL-2.0');
      published('other', license: 'Unicode-3.0');
      published('excepted', license: 'Apache-2.0 WITH LLVM-exception');
      published(
        'partly',
        license: 'MIT AND Unicode-3.0',
        files: {'LICENSE-UNICODE': 'unicode\n'},
      );
      published('gpl', license: 'GPL-3.0-only');
      published('unsaid');
      core(
        [],
        more:
            'where = "1.0.0"\nother = "1.0.0"\nexcepted = "1.0.0"\npartly = "1.0.0"\n'
            'gpl = "1.0.0"\nunsaid = "1.0.0"\n',
      );
      expect(await notices(), 1);
      for (final name in [
        'where',
        'other',
        'excepted',
        'partly',
        'gpl',
        'unsaid',
      ]) {
        expect('$err', contains('$name 1.0.0'));
      }
    });

    test(
      'the GPL family is named at the end, and is no fault with a text',
      () async {
        crate(
          'shipped',
          license: 'GPL-3.0-only',
          files: {'COPYING': 'the gpl\n'},
        );
        crate(
          'chosen',
          license: 'MIT OR GPL-2.0-only',
          files: {'LICENSE-MIT': _mit},
        );
        published('byhand', license: 'LGPL-2.1-or-later');
        published('free', license: 'AGPL-3.0-only OR MIT');
        core(['shipped', 'chosen'], more: 'byhand = "1.0.0"\nfree = "1.0.0"\n');
        write('app/licences/byhand.txt', 'the lgpl\n');
        for (final check in [false, true]) {
          expect(
            await notices(['--texts', 'licences', if (check) '--check']),
            0,
            reason: '$err',
          );
          expect(
            '$out'.split('\n').where((line) => line.startsWith('GPL family')),
            [
              'GPL family: byhand 1.0.0 (LGPL-2.1-or-later)',
              'GPL family: shipped 1.0.0 (GPL-3.0-only)',
            ],
          );
        }
      },
    );

    test('it says where the texts came from', () async {
      published('plain', license: 'MIT');
      core(['alpha', 'gamma'], more: 'plain = "1.0.0"\n');
      write('app/licences/gamma.txt', 'gamma, by hand\n');
      write('app/licences/libthing.txt', 'a native library\n');
      expect(await notices(['--texts', 'licences']), 0, reason: '$err');
      expect(
        '$out',
        endsWith(
          'Crates with their own text: 1\n'
          'Crates with the text from above them: 0\n'
          'Crates with a standard text: 1\n'
          'Texts from the app: 2\n',
        ),
      );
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
      ], environment: environment());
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
