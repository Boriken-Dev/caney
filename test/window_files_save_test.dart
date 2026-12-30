// A saved file is whole or untouched, on real files in a folder of each test's own. A full disk and a share that goes are a failure put
// in after some bytes.
@TestOn('windows || linux || mac-os')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:caney/src/files/calls_io.dart' show writeNew;
import 'package:caney/src/files/whole_file.dart';
import 'package:caney/src/files/whole_file_win32.dart' show linkCount;
import 'package:caney/src/files/win32_files.dart' show withWide;
import 'package:caney/src/windows/app_end.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List bytes(String text) => utf8.encode(text);

Never diskFull() => throw const FileSystemException(
  'writeFrom failed',
  null,
  OSError('No space left on device', 28),
);

/// Stands for a path that takes two seconds to resolve. A function of its own, so that it can be sent to another isolate.
Future<void> resolvesLate(String path) =>
    Future<void>.delayed(const Duration(seconds: 2));

/// What a command says; the test fails when the command does.
String run(String command, List<String> arguments) {
  final done = Process.runSync(command, arguments);
  expect(
    done.exitCode,
    0,
    reason: '$command $arguments: ${done.stdout}${done.stderr}',
  );
  return (done.stdout as String).trim();
}

final bool isRoot =
    !Platform.isWindows && Process.runSync('id', ['-u']).stdout == '0\n';

/// The first letter `ls -l` gives what is at [path]: `c` a character device, `p` a pipe.
String kind(String path) => run('ls', ['-ld', path])[0];

/// A command run as root, without a password; the tests that need it are skipped where there is none.
final bool sudo =
    !Platform.isWindows &&
    !isRoot &&
    Process.runSync('sudo', ['-n', 'true']).exitCode == 0;

/// Whether access lists can be set and read here: `setfacl` and `getfacl` are a package of their own.
final bool lists =
    Platform.isLinux &&
    Process.runSync('sh', ['-c', 'command -v setfacl getfacl']).exitCode == 0;

String asRoot(List<String> command) => run('sudo', ['-n', ...command]);

/// Which file is at [path]: the same number after a save as before it, and the file was written in place.
String identity(String path) => Platform.isWindows
    ? run('fsutil', ['file', 'queryfileid', path]).split(' ').last
    : run('ls', ['-i', path]).split(' ').first;

/// Whether Windows marks what is at [path] hidden.
bool hidden(String path) =>
    run('attrib', [path]).substring(0, 12).contains('H');

/// [path] held open as another program would, sharing what [share] says: 1 reading, 2 writing, 4 removing.
void Function() hold(String path, int share) {
  final handle = holdHandle(path, share);
  return () => closeHandle(handle);
}

void closeHandle(int handle) => DynamicLibrary.open('kernel32.dll')
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
      'CloseHandle',
    )(handle);

/// Locks the first 64 KiB of what [handle] holds, so that no other handle writes there.
void lockStart(int handle) => expect(
  DynamicLibrary.open('kernel32.dll').lookupFunction<
    Int32 Function(IntPtr, Uint32, Uint32, Uint32, Uint32),
    int Function(int, int, int, int, int)
  >('LockFile')(handle, 0, 0, 0x10000, 0),
  isNot(0),
);

int holdHandle(String path, int share) {
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  final open = kernel32
      .lookupFunction<
        IntPtr Function(
          Pointer<Uint16>,
          Uint32,
          Uint32,
          Pointer<Void>,
          Uint32,
          Uint32,
          IntPtr,
        ),
        int Function(Pointer<Uint16>, int, int, Pointer<Void>, int, int, int)
      >('CreateFileW');
  const genericRead = 0x80000000, openExisting = 3, normal = 0x80;
  final handle = withWide(
    path,
    (wide) => open(wide, genericRead, share, nullptr, openExisting, normal, 0),
  );
  expect(handle, isNot(-1));
  return handle;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory work;

  // What the saves of a test are given.
  SaveStandIns? stand;
  Future<void> save(String path, Uint8List bytes) =>
      writeWhole(path, bytes, stand);
  Future<String> saveNew(String folder, String name, Uint8List bytes) =>
      writeWholeNew(folder, name, bytes, stand);

  setUp(() => work = Directory.systemTemp.createTempSync('caney-save-'));
  tearDown(() {
    stand = null;
    work.deleteSync(recursive: true);
  });

  String at(String name) => '${work.path}${Platform.pathSeparator}$name';
  Set<String> names() => {
    for (final entry in work.listSync(followLinks: false))
      entry.path.split(Platform.pathSeparator).last,
  };
  String there(String name, String text) {
    File(at(name)).writeAsStringSync(text);
    return at(name);
  }

  String read(String path) => File(path).readAsStringSync();
  void failAfter(int count, [void Function()? look]) => stand = SaveStandIns(
    partWay: (
      bytes: count,
      fail: () {
        look?.call();
        diskFull();
      },
    ),
  );
  Matcher failedFor(String path) => isA<FileSystemException>()
      .having((e) => e.path, 'path', path)
      .having((e) => e.osError?.errorCode, 'code', 28);
  // What a save threw, once it is over: the files are looked at before the error.
  Future<Object?> thrown(Future<void> save) =>
      save.then<Object?>((_) => null, onError: (Object error) => error);

  group('a write that fails part way', () {
    test('leaves the chosen file as it was, and nothing beside it', () async {
      final path = there('report.txt', 'the old report');
      String? meanwhile;
      failAfter(3, () => meanwhile = read(path));
      final error = await thrown(save(path, bytes('new')));
      expect(read(path), 'the old report');
      expect(meanwhile, 'the old report');
      expect(names(), {'report.txt'});
      expect(error, failedFor(path));
    });

    test('leaves no file where there was none', () async {
      failAfter(3);
      final error = await thrown(save(at('report.txt'), bytes('new report')));
      expect(names(), isEmpty);
      expect(error, failedFor(at('report.txt')));
    });

    test('leaves a folder as it was', () async {
      there('a.txt', 'one');
      failAfter(1);
      await expectLater(
        saveNew(work.path, 'a.txt', bytes('two')),
        throwsA(isA<FileSystemException>()),
      );
      expect(names(), {'a.txt'});
      expect(read(at('a.txt')), 'one');
    });
  });

  group('what the chosen file had stays its own', () {
    test('rights, attributes, streams and creation time', () async {
      final path = there('report.txt', 'old');
      File('$path:note').writeAsStringSync('a stream');
      run('icacls', [path, '/grant', '*S-1-5-32-546:R']);
      run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        "(Get-Item -LiteralPath '$path').CreationTimeUtc = [datetime]'2001-02-03T04:05:06Z'",
      ]);
      run('attrib', ['+h', '+s', path]);
      String all() => [
        run('icacls', [path]),
        run('attrib', [path]),
        FileStat.statSync(path).changed.toUtc().toIso8601String(),
      ].join('\n');
      final before = all();
      expect(before, contains('2001-02-03'));

      await save(path, bytes('new'));

      expect(read(path), 'new');
      expect(all(), before);
      expect(read('$path:note'), 'a stream');
      expect(names(), {'report.txt'});
    }, testOn: 'windows');

    test('its mode, and whoever has it open reads the old one', () async {
      final path = there('run.sh', 'old');
      run('chmod', ['750', path]);
      final open = File(path).openSync();
      addTearDown(open.closeSync);

      await save(path, bytes('new'));

      expect(read(path), 'new');
      expect(FileStat.statSync(path).mode & 0xFFF, 0x1E8); // 750
      expect(utf8.decode(open.readSync(8)), 'old');
      expect(names(), {'run.sh'});
    }, testOn: 'posix');

    test('what is being written is no more readable than it', () async {
      final path = there('secret.txt', 'old');
      run('chmod', ['600', path]);
      var mode = 0;
      failAfter(2, () {
        for (final name in names().difference({'secret.txt'})) {
          mode = FileStat.statSync(at(name)).mode & 0xFFF;
        }
      });
      final error = await thrown(save(path, bytes('new')));
      expect(mode, 0x180); // 600
      expect(error, failedFor(path));
    }, testOn: 'posix');

    test('its extended attributes', () async {
      final path = there('report.txt', 'old');
      run('setfattr', ['-n', 'user.caney', '-v', 'kept', path]);
      await save(path, bytes('new'));
      expect(read(path), 'new');
      expect(
        run('getfattr', ['--only-values', '-n', 'user.caney', path]),
        'kept',
      );
    }, testOn: 'linux');

    test('its access list', () async {
      if (!lists) return markTestSkipped('needs setfacl');
      final path = there('report.txt', 'old');
      run('setfacl', ['-m', 'u:nobody:r', path]);
      final rights = run('getfacl', ['--omit-header', path]);
      await save(path, bytes('new'));
      expect(read(path), 'new');
      expect(run('getfacl', ['--omit-header', path]), rights);
    }, testOn: 'linux');

    test('a file that may not be written is not replaced', () async {
      if (isRoot) return markTestSkipped('root may write any file');
      final path = there('report.txt', 'old');
      if (Platform.isWindows) {
        run('attrib', ['+r', path]);
        addTearDown(() => run('attrib', ['-r', path]));
      } else {
        run('chmod', ['400', path]);
      }

      final error = await thrown(save(path, bytes('new')));

      expect(read(path), 'old');
      expect(names(), {'report.txt'});
      expect(
        error,
        isA<PathAccessException>().having((e) => e.path, 'path', path),
      );
    });

    test('its owner, where whoever saves may give the file away', () async {
      if (!isRoot) return markTestSkipped('only root gives a file away');
      final path = there('report.txt', 'old');
      run('chown', ['65534:65534', path]);

      await save(path, bytes('new'));

      expect(run('stat', ['-c', '%u:%g', path]), '65534:65534');
    }, testOn: 'linux');

    test('its extended attributes and access list on macOS', () async {
      final path = there('report.txt', 'old');
      run('xattr', ['-w', 'dev.caney', 'kept', path]);
      run('chmod', ['+a', 'user:nobody allow read', path]);
      // The entries of the list, without the line of the file with its time and size.
      String rights() =>
          run('ls', ['-le', path]).split('\n').skip(1).join('\n');
      final before = rights();
      expect(before, contains('nobody'));

      await save(path, bytes('new'));

      expect(read(path), 'new');
      expect(run('xattr', ['-p', 'dev.caney', path]), 'kept');
      expect(rights(), before);
      expect(
        DateTime.now().difference(File(path).lastModifiedSync()).inMinutes,
        0,
      );
    }, testOn: 'mac-os');

    test('its group', () async {
      final path = there('report.txt', 'old');
      final own = run('id', ['-g']);
      final other = run('id', ['-G']).split(' ').where((g) => g != own);
      if (other.isEmpty) return markTestSkipped('in one group only');
      run('chgrp', [other.first, path]);

      await save(path, bytes('new'));

      expect(run('stat', ['-c', '%g', path]), other.first);
    }, testOn: 'linux');

    test('an entry it got from its folder, on macOS', () async {
      Directory(at('shared')).createSync();
      run('chmod', ['+a', 'user:nobody deny write,file_inherit', at('shared')]);
      run('chmod', [
        '+a',
        'group:everyone allow read,file_inherit',
        at('shared'),
      ]);
      final path = there('shared/report.txt', 'old');
      String rights() =>
          run('ls', ['-le', path]).split('\n').skip(1).join('\n');
      final before = rights();
      expect(
        before,
        allOf(
          contains('nobody inherited deny'),
          contains('everyone inherited allow'),
        ),
      );

      await save(path, bytes('new'));
      expect(rights(), before);

      // It does not take the folder to hand them down again.
      run('chmod', ['-N', at('shared')]);
      await save(path, bytes('newer'));
      expect(rights(), before);
      expect(read(path), 'newer');
    }, testOn: 'mac-os');

    test('nothing beside it, where it denies its removal, on macOS', () async {
      final path = there('report.txt', 'old');
      run('chmod', ['+a', 'everyone deny delete', path]);
      addTearDown(() => run('chmod', ['-N', path]));

      await save(path, bytes('new'));

      expect(read(path), 'new');
      expect(names(), {'report.txt'});
      expect(run('ls', ['-le', path]), contains('everyone deny delete'));
    }, testOn: 'mac-os');

    test('one name for a new file whose folder denies removals', () async {
      Directory(at('kept')).createSync();
      run('chmod', ['+a', 'everyone deny delete,file_inherit', at('kept')]);
      addTearDown(() => run('chmod', ['-RN', at('kept')]));
      final path = '${at('kept')}/report.txt';

      await save(path, bytes('new'));

      expect(read(path), 'new');
      expect(Directory(at('kept')).listSync(), hasLength(1));
      expect(run('stat', ['-f', '%l', path]), '1');
      expect(run('ls', ['-le', path]), contains('inherited deny delete'));
    }, testOn: 'mac-os');

    test('not its time of writing, even saved empty', () async {
      final path = there('report.txt', 'old');
      File(path).setLastModifiedSync(DateTime(2001));

      await save(path, Uint8List(0));

      expect(File(path).lengthSync(), 0);
      expect(File(path).lastModifiedSync().year, isNot(2001));
    });

    test(
      'a link stays a link, and the file it points at is replaced',
      () async {
        Directory(at('real')).createSync();
        final target = at('real${Platform.pathSeparator}report.txt');
        File(target).writeAsStringSync('old');
        final first = Link(at('first')), second = Link(at('second'));
        try {
          first.createSync('real${Platform.pathSeparator}report.txt');
          second.createSync(first.path);
        } on FileSystemException catch (error) {
          return markTestSkipped('no links can be made here: $error');
        }
        failAfter(1);
        final error = await thrown(save(second.path, bytes('new')));
        expect(read(target), 'old');
        expect(error, failedFor(second.path));
        stand = null;

        await save(second.path, bytes('new'));

        expect(FileSystemEntity.isLinkSync(first.path), isTrue);
        expect(second.targetSync(), first.path);
        expect(read(target), 'new');
        expect(names(), {'real', 'first', 'second'});
        expect(Directory(at('real')).listSync(), hasLength(1));
      },
    );

    test('a link to nothing makes the file it names', () async {
      final link = Link(at('link'));
      try {
        link.createSync('made.txt');
      } on FileSystemException catch (error) {
        return markTestSkipped('no links can be made here: $error');
      }
      await save(link.path, bytes('new'));
      expect(FileSystemEntity.isLinkSync(link.path), isTrue);
      expect(read(at('made.txt')), 'new');
    });

    test('links in a circle fail and stay', () async {
      Link(at('a')).createSync('b');
      Link(at('b')).createSync('a');
      await expectLater(
        save(at('a'), bytes('new')),
        throwsA(isA<FileSystemException>()),
      );
      expect(FileSystemEntity.isLinkSync(at('a')), isTrue);
      expect(names(), {'a', 'b'});
    }, testOn: 'posix');

    test('a path longer than 260 characters', () async {
      var folder = work.path;
      for (var i = 0; i < 6; i++) {
        folder = '$folder\\${'d' * 45}';
      }
      Directory(folder).createSync(recursive: true);
      final path = '$folder\\report.txt';
      File(path).writeAsStringSync('old');
      File('$path:note').writeAsStringSync('a stream');

      await save(path, bytes('new'));

      expect(path.length, greaterThan(260));
      expect(read(path), 'new');
      expect(read('$path:note'), 'a stream');
      // A folder this deep is listed only by this form of its path.
      expect(Directory('\\\\?\\$folder').listSync(), hasLength(1));
    }, testOn: 'windows');
  });

  group('the file beside', () {
    test('is hidden, in the same folder, and no other file', () async {
      final path = there('report.txt', 'old');
      there('.caney-0000000000000000.tmp', 'left by a crash');
      final before = names();
      var beside = <String>{};
      var attributes = '';
      failAfter(1, () {
        beside = names().difference(before);
        if (Platform.isWindows) attributes = run('attrib', [at(beside.single)]);
      });
      final error = await thrown(save(path, bytes('new')));
      expect(error, failedFor(path));
      expect(beside.single, startsWith('.caney-'));
      if (Platform.isWindows) {
        expect(attributes.substring(0, 12), contains('H'));
      }

      stand = null;
      await save(path, bytes('new'));
      expect(read(path), 'new');
      expect(names(), before);
      expect(read(at('.caney-0000000000000000.tmp')), 'left by a crash');
    });

    test('a new file is not hidden', () async {
      await save(at('report.txt'), bytes('new'));
      expect(
        run('attrib', [at('report.txt')]).substring(0, 12),
        isNot(contains('H')),
      );
    }, testOn: 'windows');

    test('a name of 255 characters is saved too', () async {
      final path = there('${'n' * 251}.txt', 'old');
      failAfter(1);
      final error = await thrown(save(path, bytes('new')));
      expect(read(path), 'old');
      expect(error, failedFor(path));
      stand = null;
      await save(path, bytes('new'));
      expect(read(path), 'new');
    }, testOn: 'posix');

    test('saves of one file at once all end, and the last one stays', () async {
      final path = there('report.txt', 'old');
      final texts = [for (var i = 0; i < 8; i++) '$i' * (1000 + i)];
      for (var round = 0; round < 5; round++) {
        await Future.wait([for (final text in texts) save(path, bytes(text))]);
        expect(read(path), texts.last);
        expect(names(), {'report.txt'});
      }
    });

    test('a save that fails does not hold up the next of its file', () async {
      final path = there('report.txt', 'old');
      failAfter(1);
      final first = thrown(save(path, bytes('one')));
      final second = thrown(save(path, bytes('two')));
      expect(await first, failedFor(path));
      expect(await second, failedFor(path));
      stand = null;
      await save(path, bytes('three'));
      expect(read(path), 'three');
    });
  });

  group('where nothing can be made beside it, it is written into', () {
    test('in a folder one may not write', () async {
      if (isRoot) return markTestSkipped('root may write any folder');
      Directory(at('closed')).createSync();
      final path = there('closed${Platform.pathSeparator}report.txt', 'old');
      if (Platform.isWindows) {
        run('icacls', [at('closed'), '/deny', '*S-1-1-0:(WD,AD)']);
        addTearDown(
          () => run('icacls', [at('closed'), '/remove:d', '*S-1-1-0']),
        );
      } else {
        run('chmod', ['500', at('closed')]);
        addTearDown(() => run('chmod', ['700', at('closed')]));
      }

      await save(path, bytes('new'));

      expect(read(path), 'new');
      expect(Directory(at('closed')).listSync(), hasLength(1));
    });

    test('where the file there may not be replaced', () async {
      final path = there('report.txt', 'old');
      run('icacls', [path, '/deny', '*S-1-1-0:(DE)']);
      run('icacls', [work.path, '/deny', '*S-1-1-0:(DC)']);
      addTearDown(() {
        run('icacls', [work.path, '/remove:d', '*S-1-1-0']);
        run('icacls', [path, '/remove:d', '*S-1-1-0']);
      });
      // An administrator's process with the restore privilege on, as Git Bash starts one, is denied nothing.
      final denied = there('denied.txt', '');
      run('icacls', [denied, '/deny', '*S-1-1-0:(DE)']);
      if (await thrown(File(denied).delete()) == null) {
        return markTestSkipped('this process may remove any file');
      }
      addTearDown(() => run('icacls', [denied, '/remove:d', '*S-1-1-0']));

      await save(path, bytes('new'));

      expect(read(path), 'new');
      // The file beside has that list too, so it may not be removed either: it is left empty and hidden.
      final left = names().difference({'report.txt', 'denied.txt'}).single;
      expect(left, matches(RegExp(r'^\.caney-[0-9a-f]+\.tmp$')));
      expect(File(at(left)).lengthSync(), 0);
      expect(hidden(at(left)), isTrue);
    }, testOn: 'windows');

    test('a device, which stays one', () async {
      await save('/dev/null', bytes('gone'));
      expect(kind('/dev/null'), 'c');
    }, testOn: 'posix');

    test('a device in a folder one may write, which stays one', () async {
      if (!isRoot) return markTestSkipped('only root makes a device');
      run('mknod', [at('null'), 'c', '1', '3']);
      // A temporary folder may be mounted so that no device in it opens: it stays a device either way.
      await thrown(save(at('null'), bytes('gone')));
      expect(kind(at('null')), 'c');
      expect(names(), {'null'});
    }, testOn: 'linux');

    test('a pipe, which stays one', () async {
      run('mkfifo', [at('pipe')]);
      // Held open here, so that what is written waits to be read.
      final held = await File(at('pipe')).open(mode: FileMode.write);
      addTearDown(held.close);

      await save(at('pipe'), bytes('through'));

      expect(kind(at('pipe')), 'p');
      expect(utf8.decode(await held.read(7)), 'through');
    }, testOn: 'posix');
  });

  group('a file another program holds open', () {
    const reading = 1, writing = 2, removing = 4;

    Future<void> held(int share, {required bool saved}) async {
      final path = there('report.txt', 'old');
      final let = hold(path, share);
      final error = await thrown(save(path, bytes('new')));
      let();
      expect(
        error,
        saved
            ? isNull
            : isA<FileSystemException>()
                  .having((e) => e.path, 'path', path)
                  .having((e) => e.osError?.errorCode, 'code', 32),
      );
      expect(read(path), saved ? 'new' : 'old');
      expect(names(), {'report.txt'});
    }

    test('and shares nothing: the save fails', () async {
      await held(0, saved: false);
    }, testOn: 'windows');

    test('and lets be written: written into', () async {
      await held(reading | writing, saved: true);
    }, testOn: 'windows');

    test('and lets be read only: the save fails', () async {
      await held(reading, saved: false);
    }, testOn: 'windows');

    test('and lets be removed too: replaced', () async {
      await held(reading | writing | removing, saved: true);
    }, testOn: 'windows');

    test('and lets be removed but not written: the save fails', () async {
      await held(reading | removing, saved: false);
    }, testOn: 'windows');
  });

  // The one name in the folder that is none of [known].
  String other(Set<String> known) => names().difference(known).single;
  // Counts the writes of a save; the one numbered [failing] stops after two bytes, as on a full disk.
  List<int> writes({int failing = 0, bool cannotGive = false}) {
    final count = <int>[0];
    stand = SaveStandIns(
      cannotGive: cannotGive,
      partWay: (
        bytes: 2,
        fail: () {
          if (++count[0] == failing) diskFull();
        },
      ),
    );
    return count;
  }

  String sep() => Platform.pathSeparator;
  // What the access list of a file says, without its path, its inheritance marks and the summary.
  Set<String> entries(String path) => {
    for (final line in run('icacls', [path]).split('\n'))
      if (line.contains(':('))
        line.replaceFirst(path, '').replaceAll('(I)', '').trim(),
  };

  group('a link the system refuses to follow', () {
    // A folder anyone may write, where only a file's owner removes it, with a link another user put there.
    String? planted(String to) {
      if (!sudo || run('cat', ['/proc/sys/fs/protected_symlinks']) != '1') {
        markTestSkipped('needs sudo and fs.protected_symlinks');
        return null;
      }
      final shared = at('shared');
      Directory(shared).createSync();
      final link = '$shared/report.txt';
      Link(link).createSync(to);
      asRoot(['chown', '-h', '65534:65534', link]);
      asRoot(['chown', '0:0', shared]);
      asRoot(['chmod', '1777', shared]);
      addTearDown(() => asRoot(['rm', '-rf', shared]));
      return link;
    }

    test('fails the save, and the file it names is untouched', () async {
      final mine = there('mine.txt', 'my own');
      final link = planted(mine);
      if (link == null) return;
      final error = await thrown(save(link, bytes('new')));
      expect(read(mine), 'my own');
      expect(
        error,
        isA<FileSystemException>()
            .having((e) => e.path, 'path', link)
            .having((e) => e.osError?.errorCode, 'code', 13),
      );
    }, testOn: 'linux');

    test('makes no file where it names none', () async {
      final link = planted(at('made.txt'));
      if (link == null) return;
      final error = await thrown(save(link, bytes('new')));
      expect(File(at('made.txt')).existsSync(), isFalse);
      expect(error, isA<FileSystemException>());
    }, testOn: 'linux');
  });

  test('a file beside that is gone has nothing written in place', () async {
    final path = there('report.txt', 'the old report');
    var writes = 0;
    stand = SaveStandIns(
      partWay: (
        bytes: 8,
        fail: () {
          if (++writes == 2) diskFull();
          File(at(other({'report.txt'}))).deleteSync();
        },
      ),
    );
    final error = await thrown(save(path, bytes('entirely other text')));
    expect(read(path), 'the old report');
    expect(names(), {'report.txt'});
    expect(error, isA<FileSystemException>());
  }, testOn: 'posix');

  group('where the chosen file itself is written', () {
    Matcher naming(String path, String kept, int code) =>
        isA<FileSystemException>()
            .having((e) => e.path, 'path', path)
            .having((e) => e.message, 'message', contains(kept))
            .having((e) => e.osError?.errorCode, 'code', code);

    test('the file beside is whole first, and stays when that fails', () async {
      final path = there('report.txt', 'the old report');
      final count = writes(failing: 2, cannotGive: true);
      final error = await thrown(save(path, bytes('new report')));
      expect(count.single, 2);
      final kept = other({'report.txt'});
      expect(kept, matches(RegExp(r'^report\.txt\.caney-[0-9A-Za-z]+\.new$')));
      expect(read(at(kept)), 'new report');
      if (Platform.isWindows) expect(hidden(at(kept)), isFalse);
      expect(error, naming(path, at(kept), 28));
    });

    test('a part of it another program locked keeps the new one', () async {
      final path = there('report.txt', 'old');
      final handle = holdHandle(path, 3);
      lockStart(handle);
      final error = await thrown(save(path, bytes('new report')));
      closeHandle(handle);
      expect(read(path), 'old');
      final kept = other({'report.txt'});
      expect(read(at(kept)), 'new report');
      expect(hidden(at(kept)), isFalse);
      expect(error, naming(path, at(kept), 33));
    }, testOn: 'windows');

    test('it stays itself where its owner cannot be given', () async {
      final path = there('report.txt', 'the old report, longer');
      final before = identity(path);
      stand = const SaveStandIns(cannotGive: true);
      await save(path, bytes('new'));
      expect(read(path), 'new');
      expect(identity(path), before);
      expect(names(), {'report.txt'});
    });

    test('a file with another name stays one file under both', () async {
      final path = there('report.txt', 'the old report, longer');
      if (Platform.isWindows) {
        run('cmd', ['/c', 'mklink', '/H', at('second.txt'), path]);
      } else {
        run('ln', [path, at('second.txt')]);
      }
      final before = identity(path);
      await save(path, bytes('new'));
      expect(read(path), 'new');
      expect(read(at('second.txt')), 'new');
      expect(identity(path), before);
      expect(names(), {'report.txt', 'second.txt'});
    });

    test('a file of another user stays theirs', () async {
      if (!sudo || !lists) return markTestSkipped('needs sudo and setfacl');
      final path = there('report.txt', 'old');
      run('setfacl', [
        '-m',
        'u:${run('id', ['-un'])}:rw',
        path,
      ]);
      asRoot(['chown', '65534:65534', path]);
      final before = identity(path);
      await save(path, bytes('new'));
      expect(read(path), 'new');
      expect(run('stat', ['-c', '%u:%g', path]), '65534:65534');
      expect(identity(path), before);
      expect(names(), {'report.txt'});
    }, testOn: 'linux');

    test('a group one is not in stays, and nobody else reads', () async {
      if (!sudo) return markTestSkipped('needs sudo');
      final path = there('report.txt', 'old');
      run('chmod', ['640', path]);
      asRoot(['chgrp', 'daemon', path]);
      final modes = <int>{};
      stand = SaveStandIns(
        partWay: (
          bytes: 1,
          fail: () {
            for (final name in names().difference({'report.txt'})) {
              modes.add(FileStat.statSync(at(name)).mode & 0xFFF);
            }
          },
        ),
      );
      await save(path, bytes('new'));
      expect(read(path), 'new');
      expect(run('stat', ['-c', '%G %a', path]), 'daemon 640');
      expect(modes, {0x180}); // 600
      expect(names(), {'report.txt'});
    }, testOn: 'linux');
  });

  group('a replacement Windows could not finish', () {
    // Stands for ReplaceFileW: the first call does [first] and answers its error, the next are the real one.
    void failsFirst(int Function(String target, String backup) first) {
      var calls = 0;
      stand = SaveStandIns(
        partWay: stand?.partWay,
        replace: (target, source, backup) =>
            calls++ == 0 ? first(target, backup) : null,
      );
    }

    for (final error in [1175, 1176]) {
      test('is tried again after error $error', () async {
        final path = there('report.txt', 'old');
        final before = identity(path);
        failsFirst((_, _) => error);
        await save(path, bytes('new'));
        expect(read(path), 'new');
        expect(identity(path), isNot(before));
        expect(names(), {'report.txt'});
      }, testOn: 'windows');
    }

    Matcher failed(String path) => isA<FileSystemException>()
        .having((e) => e.path, 'path', path)
        .having((e) => e.osError?.errorCode, 'code', 1177);

    test('with error 1177 puts the old file back, and fails', () async {
      final path = there('report.txt', 'old');
      final count = writes();
      failsFirst((target, backup) {
        File(target).renameSync(backup);
        return 1177;
      });
      final error = await thrown(save(path, bytes('new')));
      expect(read(path), 'old');
      expect(count.single, 1);
      expect(names(), {'report.txt'});
      expect(error, failed(path));
    }, testOn: 'windows');

    test('with the file beside gone, writes not one byte', () async {
      final path = there('report.txt', 'the old report');
      var writes = 0;
      stand = SaveStandIns(
        partWay: (
          bytes: 8,
          fail: () {
            if (++writes == 2) diskFull();
          },
        ),
        replace: (_, beside, _) {
          if (File(beside).existsSync()) File(beside).deleteSync();
          return 5;
        },
      );
      final error = await thrown(save(path, bytes('entirely other text')));
      expect(read(path), 'the old report');
      expect(names(), {'report.txt'});
      expect(
        error,
        isA<FileSystemException>()
            .having((e) => e.path, 'path', path)
            .having((e) => e.message, 'message', isNot(contains('.caney-'))),
      );
    }, testOn: 'windows');

    Future<void> both(void Function(String target, String backup) after) async {
      final path = there('report.txt', 'old');
      final count = writes();
      var old = '';
      failsFirst((target, backup) {
        File(target).renameSync(backup);
        old = backup.split(r'\').last;
        after(target, backup);
        return 1177;
      });
      final error = await thrown(save(path, bytes('new')));
      expect(count.single, 1);
      expect(old, matches(RegExp(r'^report\.txt\.caney-[0-9a-f]+\.old$')));
      final fresh = names().singleWhere((name) => name.endsWith('.new'));
      expect(read(at(old)), 'old');
      expect(read(at(fresh)), 'new');
      expect(hidden(at(old)), isFalse);
      expect(hidden(at(fresh)), isFalse);
      expect(error, failed(path));
      expect('$error', allOf(contains(at(old)), contains(at(fresh))));
    }

    test('with another file come meanwhile, keeps all three', () async {
      await both((target, _) => File(target).writeAsStringSync("another's"));
      expect(read(at('report.txt')), "another's");
      expect(names(), hasLength(3));
    }, testOn: 'windows');

    test('that cannot put the old file back keeps and names both', () async {
      void Function()? let;
      await both((_, backup) => let = hold(backup, 3));
      let!();
      expect(names(), hasLength(2));
    }, testOn: 'windows');

    test('with no error said and nothing moved, is written into', () async {
      final path = there('report.txt', 'old');
      final before = identity(path);
      stand = SaveStandIns(replace: (_, _, _) => 0);
      await save(path, bytes('new'));
      expect(read(path), 'new');
      expect(identity(path), before);
      expect(names(), {'report.txt'});
    }, testOn: 'windows');

    test('with no error said after the old file moved, fails', () async {
      final path = there('report.txt', 'old');
      final count = writes();
      failsFirst((target, backup) {
        File(target).renameSync(backup);
        return 0;
      });
      final error = await thrown(save(path, bytes('new')));
      expect(read(path), 'old');
      expect(count.single, 1);
      expect(names(), {'report.txt'});
      expect(
        error,
        isA<FileSystemException>().having((e) => e.path, 'path', path),
      );
    }, testOn: 'windows');

    test('with the chosen file gone meanwhile, is saved', () async {
      final path = there('report.txt', 'old');
      failsFirst((target, _) {
        File(target).deleteSync();
        return 0;
      });
      await save(path, bytes('new'));
      expect(read(path), 'new');
      expect(names(), {'report.txt'});
    }, testOn: 'windows');

    test('on a share that went, names both files', () async {
      Directory(at('share')).createSync();
      final path = there('share\\report.txt', 'old');
      var backup = '';
      stand = SaveStandIns(
        replace: (_, _, old) {
          backup = old.split(r'\').last;
          if (Directory(at('share')).existsSync()) {
            Directory(at('share')).renameSync(at('gone'));
          }
          return 59; // ERROR_UNEXP_NET_ERR
        },
      );
      final error = await thrown(save(path, bytes('new')));
      final left = Directory(at('gone'))
          .listSync()
          .map((entry) => entry.path.split(r'\').last)
          .singleWhere((name) => name != 'report.txt');
      expect(read(at('gone\\report.txt')), 'old');
      expect(read(at('gone\\$left')), 'new');
      expect(
        error,
        isA<FileSystemException>()
            .having((e) => e.path, 'path', path)
            .having((e) => e.message, 'old', contains(backup))
            .having((e) => e.message, 'new', contains(left)),
      );
    }, testOn: 'windows');
  });

  group('nobody reads the new contents who could not read the old', () {
    test('from the first moment of the file beside', () async {
      final path = there('report.txt', 'old');
      run('chmod', ['644', path]);
      var mode = 0;
      stand = SaveStandIns(
        made: (beside) => mode = FileStat.statSync(beside).mode & 0xFFF,
      );
      await save(path, bytes('new'));
      expect(mode, 0x180); // 600
      expect(run('ls', ['-l', path]), startsWith('-rw-r--r--'));
    }, testOn: 'posix');

    test('its access list is on the file beside before any byte', () async {
      final path = there('report.txt', 'old');
      run('icacls', [
        path,
        '/inheritance:r',
        '/grant:r',
        '${Platform.environment['USERNAME']}:F',
      ]);
      final rights = entries(path);
      expect(rights, hasLength(1));
      var beside = <String>{};
      var length = -1;
      stand = SaveStandIns(
        made: (made) {
          beside = entries(made);
          length = File(made).lengthSync();
        },
      );
      await save(path, bytes('new'));
      expect(length, 0);
      expect(beside, rights);
      expect(entries(path), rights);
    }, testOn: 'windows');

    test("a folder's default list is not given to the saved file", () async {
      if (!lists) return markTestSkipped('needs setfacl');
      Directory(at('shared')).createSync();
      run('setfacl', ['-d', '-m', 'u:nobody:rw', at('shared')]);
      final path = there('shared/report.txt', 'old');
      run('setfacl', ['-b', path]);
      run('chmod', ['640', path]);
      final rights = run('getfacl', ['--omit-header', path]);
      await save(path, bytes('new'));
      expect(run('getfacl', ['--omit-header', path]), rights);
    }, testOn: 'linux');

    test("a folder's inherited entry is not given to the saved file", () async {
      Directory(at('shared')).createSync();
      run('chmod', ['+a', 'user:nobody allow read,file_inherit', at('shared')]);
      final path = there('shared/report.txt', 'old');
      run('chmod', ['-N', path]);
      var beside = '';
      failAfter(1, () {
        beside = run('ls', ['-le', at('shared')]);
      });
      await thrown(save(path, bytes('new')));
      expect(beside, isNot(contains('nobody')));
      stand = null;
      await save(path, bytes('new'));
      expect(run('ls', ['-le', path]), isNot(contains('nobody')));
    }, testOn: 'mac-os');
  });

  group('two spellings of one path are one file', () {
    final large = Uint8List(32 * 1024 * 1024);

    Future<void> saved(String first, String second) async {
      await Future.wait([save(first, large), save(second, bytes('last'))]);
      expect(File(second).lengthSync(), 4);
      expect(read(second), 'last');
    }

    test('through a folder named twice over', () async {
      final path = there('report.txt', 'old');
      await saved('${work.path}${sep()}.${sep()}report.txt', path);
      expect(names(), {'report.txt'});
    });

    test('through a link', () async {
      final path = there('report.txt', 'old');
      try {
        Link(at('link')).createSync(path);
      } on FileSystemException catch (error) {
        return markTestSkipped('no links can be made here: $error');
      }
      await saved(at('link'), path);
      expect(names(), {'report.txt', 'link'});
    });
  });

  group('the file beside, once the save is done', () {
    test('is hidden where it cannot be removed', () async {
      final path = there('report.txt', 'old');
      var handle = 0;
      var made = '';
      // Held so that it cannot take the chosen file's place, nor be removed.
      stand = SaveStandIns(
        made: (beside) {
          made = beside;
          handle = holdHandle(beside, 3);
        },
      );
      await save(path, bytes('new'));
      closeHandle(handle);
      expect(read(path), 'new');
      expect(File(made).existsSync(), isTrue);
      expect(hidden(made), isTrue);
    }, testOn: 'windows');

    test('is removed once whoever holds it lets it go', () async {
      final path = there('report.txt', 'old');
      late Future<void> let;
      stand = SaveStandIns(
        made: (beside) {
          final held = holdHandle(beside, 3);
          let = Isolate.run(() {
            sleep(const Duration(milliseconds: 200));
            closeHandle(held);
          });
        },
      );
      await save(path, bytes('new'));
      await let;
      expect(read(path), 'new');
      expect(names(), {'report.txt'});
    }, testOn: 'windows');
  });

  group('a new file', () {
    test('does not replace one made meanwhile', () async {
      final path = at('report.txt');
      stand = SaveStandIns(
        partWay: (
          bytes: 1,
          fail: () => File(path).writeAsStringSync("another's"),
        ),
      );
      final error = await thrown(save(path, bytes('new')));
      expect(read(path), "another's");
      expect(names(), {'report.txt'});
      expect(
        error,
        isA<FileSystemException>().having((e) => e.path, 'path', path),
      );
    });
  });

  group('the folder', () {
    test('is flushed once a file took its place', () async {
      final folders = <String>[];
      stand = SaveStandIns(flushed: folders.add);
      await save(at('report.txt'), bytes('new'));
      await save(at('report.txt'), bytes('newer'));
      final folder = work.resolveSymbolicLinksSync();
      expect(folders.map((f) => Directory(f).resolveSymbolicLinksSync()), [
        folder,
        folder,
      ]);
    }, testOn: 'posix');
  });

  group('a share that is slow to answer', () {
    test('holds up no frame', () async {
      final path = there('report.txt', 'old');
      final since = Stopwatch()..start();
      var last = 0, longest = 0;
      void tick() {
        final now = since.elapsedMilliseconds;
        if (now - last > longest) longest = now - last;
        last = now;
      }

      final ticking = Timer.periodic(
        const Duration(milliseconds: 10),
        (_) => tick(),
      );
      addTearDown(ticking.cancel);
      stand = const SaveStandIns(slow: Duration(milliseconds: 600));
      await save(path, bytes('new'));
      tick();
      expect(since.elapsedMilliseconds, greaterThan(590));
      expect(longest, lessThan(400));
    });
  });

  group('a code the system lost, on the file beside', () {
    test('is asked for again', () async {
      final path = there('report.txt', 'old');
      final before = identity(path);
      var calls = 0;
      stand = SaveStandIns(create: () => calls++ == 0 ? 0 : null);
      await save(path, bytes('new'));
      expect(read(path), 'new');
      expect(identity(path), isNot(before));
    }, testOn: 'windows');

    test('each time, has the file written into', () async {
      final path = there('report.txt', 'old');
      final before = identity(path);
      var calls = 0;
      stand = SaveStandIns(
        create: () {
          calls++;
          return 0;
        },
      );
      await save(path, bytes('new'));
      expect(read(path), 'new');
      expect(identity(path), before);
      expect(calls, 5);
      expect(names(), {'report.txt'});
    }, testOn: 'windows');
  });

  group('the links a plain write follows', () {
    test('one to a path with no drive', () async {
      final path = there('report.txt', 'old');
      final link = Link(at('link'));
      try {
        link.createSync(path.substring(2));
      } on FileSystemException catch (error) {
        return markTestSkipped('no links can be made here: $error');
      }
      await save(link.path, bytes('new'));
      expect(read(path), 'new');
      expect(FileSystemEntity.isLinkSync(link.path), isTrue);
      expect(names(), {'report.txt', 'link'});
    }, testOn: 'windows');

    test("one that names a process's pipe", () async {
      final cat = await Process.start('cat', []);
      addTearDown(cat.kill);
      final out = cat.stdout.transform(utf8.decoder).join();
      await save('/proc/${cat.pid}/fd/0', bytes('through'));
      await cat.stdin.close();
      expect(await out, 'through');
    }, testOn: 'linux');
  });

  group('a save into a folder', () {
    test('has nothing under its name until all of it is there', () async {
      var seen = true;
      failAfter(3, () => seen = File(at('report.txt')).existsSync());
      await thrown(saveNew(work.path, 'report.txt', bytes('new report')));
      expect(seen, isFalse);
      expect(names(), isEmpty);
    });

    test('passes over a name taken meanwhile', () async {
      stand = SaveStandIns(
        partWay: (
          bytes: 1,
          fail: () => File(at('report.txt')).writeAsStringSync("another's"),
        ),
      );
      final path = await saveNew(work.path, 'report.txt', bytes('new'));
      expect(path, at('report (2).txt'));
      expect(read(path), 'new');
      expect(read(at('report.txt')), "another's");
      expect(names(), {'report.txt', 'report (2).txt'});
    });
  });

  group('the only whole copy has a name a person knows', () {
    test('from the first byte written into the chosen file', () async {
      final path = there('report.txt', 'the old report');
      var count = 0;
      var copy = '';
      var held = '';
      var shown = false;
      stand = SaveStandIns(
        cannotGive: true,
        partWay: (
          bytes: 2,
          fail: () {
            if (++count != 2) return;
            copy = other({'report.txt'});
            held = read(at(copy));
            shown = !Platform.isWindows || !hidden(at(copy));
          },
        ),
      );
      await save(path, bytes('new report'));
      expect(copy, matches(RegExp(r'^report\.txt\.caney-[0-9A-Za-z]+\.new$')));
      expect(held, 'new report');
      expect(shown, isTrue);
      expect(names(), {'report.txt'});
    });

    test('a file whose names cannot be counted is not taken for one', () {
      // Nothing to open, as where the system refuses the question.
      expect(linkCount(at('nothing')), isNull);
    }, testOn: 'windows');
  });

  group('an app that ends waits for a write that runs', () {
    final large = Uint8List(8 * 1024 * 1024)..fillRange(0, 8 * 1024 * 1024, 7);

    test('as it settles', () async {
      final path = there('report.bin', 'old');
      final saved = save(path, large);
      await appEnd.settle();
      expect(File(path).lengthSync(), large.length);
      await saved;
    });

    test('as the system asks it to end', () async {
      final saved = save(at('report.bin'), large);
      await TestWidgetsFlutterBinding.instance.handleRequestAppExit();
      expect(File(at('report.bin')).lengthSync(), large.length);
      await saved;
    });

    test('from the first step of a save into a folder', () async {
      final saved = writeNew(work.path, 'report.bin', large);
      await appEnd.settle();
      expect(File(at('report.bin')).lengthSync(), large.length);
      await saved;
    });
  });

  group('a share that does not answer to a path', () {
    test('holds up no save of another file', () async {
      final silent = there('silent.txt', 'old');
      final path = there('report.txt', 'old');
      stand = SaveStandIns(
        resolving: (asked) =>
            asked == silent ? Completer<void>().future : Future<void>.value(),
      );
      final first = save(silent, bytes('one'));
      await save(path, bytes('two')).timeout(const Duration(seconds: 10));
      expect(read(path), 'two');
      await first;
      expect(read(silent), 'one');
    });

    test('keeps the order of saves of one path, resolved in time or not', () async {
      there('report.txt', 'old');
      // Not as the system spells it, so that the two names of the path differ.
      final path = '${work.path}${sep()}.${sep()}report.txt';
      final first = writeWhole(
        path,
        bytes('one'),
        const SaveStandIns(resolving: resolvesLate, slow: Duration(seconds: 2)),
      );
      final second = writeWhole(
        path,
        bytes('two'),
        SaveStandIns(resolving: (_) => Completer<void>().future),
      );
      await Future.wait([first, second]);
      expect(read(path), 'two');
    });
  });
}
