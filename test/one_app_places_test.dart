// The places of the system itself, with names of the test's own: a named pipe on Windows, a locked file and a socket elsewhere.
import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:caney/src/one_app/one_app.dart';
import 'package:caney/src/one_app/place.dart';
import 'package:caney/src/one_app/place_io.dart';
import 'package:caney/src/one_app/unix_place.dart';
import 'package:caney/src/one_app/win32_place.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final run = Stopwatch()..start();
  late String name;
  late Directory folder;
  setUp(() {
    name = placeName(['test $pid ${Random.secure().nextInt(1 << 32)}']);
    folder = Directory.systemTemp.createTempSync('c');
    if (!Platform.isWindows) Process.runSync('chmod', ['700', folder.path]);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  String socket() => '${folder.path}/caney-${name.substring(0, 16)}';

  AppPlace place() =>
      Platform.isWindows ? Win32Place(name) : UnixPlace(folder.path, name);

  test(
    'one is first, bytes go both ways, and the place is free again',
    () async {
      final first = await place().attempt() as PlaceTaken;
      final arrived = StreamIterator(first.seconds);
      final held = await place().attempt() as PlaceHeld;
      expect(await arrived.moveNext(), isTrue);
      final there = arrived.current;
      final large = Uint8List.fromList([
        for (var i = 0; i < 40000; i++) i & 0xFF,
      ]);
      await held.channel.send(Uint8List.fromList([1]));
      await held.channel.send(large);
      await held.channel.send(Uint8List.fromList([2, 3]));
      final heard = StreamIterator(there.incoming);
      final got = <Uint8List>[];
      for (var i = 0; i < 3; i++) {
        expect(await heard.moveNext(), isTrue);
        got.add(heard.current);
      }
      expect(got, [
        [1],
        large,
        [2, 3],
      ]);
      await there.send(Uint8List.fromList([9]));
      await there.close();
      // What was sent before the end is still read.
      expect(await held.channel.incoming.toList(), [
        [9],
      ]);
      await first.release();
      final next = await place().attempt();
      expect(next, isA<PlaceTaken>());
      await (next as PlaceTaken).release();
    },
  );

  test(
    'twelve at once reach the first, one after another or together',
    () async {
      final first = await place().attempt() as PlaceTaken;
      first.seconds.listen((channel) async {
        final message = await channel.incoming.first;
        await channel.send(message);
        await channel.close();
      });
      Future<int> ask(int number) async {
        for (;;) {
          final attempt = await place().attempt();
          if (attempt is PlaceHeld) {
            await attempt.channel.send(Uint8List.fromList([number]));
            return (await attempt.channel.incoming.first).single;
          }
          expect(attempt, isA<PlaceBusy>());
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }

      expect(await Future.wait([for (var i = 1; i <= 12; i++) ask(i)]), [
        for (var i = 1; i <= 12; i++) i,
      ]);
      await first.release();
    },
  );

  test('the whole claim over the system', () async {
    placeForTesting = place();
    final first = await OneApp.claim(app: 'test') as OneAppFirst;
    placeForTesting = null;
    first.starts.listen((start) => start.take());
    final args = ['--open', 'número ✓', 'x' * 30000];
    expect(
      await OneApp.claimBeside(place(), args, const Duration(seconds: 5)),
      isA<OneAppHandedOver>(),
    );
    await first.release();
  });

  test('a start that is taken as the first goes is done once', () async {
    for (var i = 0; i < 5; i++) {
      placeForTesting = place();
      final first = await OneApp.claim(app: 'test') as OneAppFirst;
      placeForTesting = null;
      final gone = Completer<void>();
      first.starts.listen((start) {
        start.take();
        gone.complete(first.release());
      });
      expect(
        await OneApp.claimBeside(place(), ['quit'], const Duration(seconds: 5)),
        isA<OneAppHandedOver>(),
      );
      await gone.future;
    }
  });

  test('one that waits has the place as the first gives it up', () async {
    placeForTesting = place();
    final first = await OneApp.claim(app: 'test') as OneAppFirst;
    placeForTesting = null;
    final next = OneApp.claimBeside(place(), [
      'x',
    ], const Duration(seconds: 25));
    // Its link is there.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final since = Stopwatch()..start();
    await first.release();
    final answer = await next;
    expect(answer, isA<OneAppFirst>());
    expect(since.elapsed, lessThan(const Duration(seconds: 20)));
    await (answer as OneAppFirst).release();
  });

  test('a place of fewer rights is not trusted, nor one of more', () async {
    final self = thisSelf()!;
    expect(self.person, startsWith('S-1-'));
    final rank = int.parse(self.level.split('-').last);
    expect(rank, greaterThanOrEqualTo(0x2000));
    // As a program in a sandbox makes it.
    final low = await Win32Place(name, (
      person: self.person,
      level: 'S-1-16-4096',
    )).attempt();
    expect(low, isA<PlaceTaken>());
    expect(await place().attempt(), isA<PlaceDenied>());
    await (low as PlaceTaken).release();

    final mine = await place().attempt() as PlaceTaken;
    mine.seconds.listen((channel) => channel.close());
    // As an administrator asks.
    final high = Win32Place(name, (
      person: self.person,
      level: 'S-1-16-${rank + 0x1000}',
    ));
    placeForTesting = null;
    final answer = await OneApp.claimBeside(high, [
      'x',
    ], const Duration(seconds: 5));
    expect((answer as OneAppNotAnswering).why, OneAppTrouble.otherRights);
    expect(await place().attempt(), isA<PlaceHeld>());
    await mine.release();
  }, testOn: 'windows');

  test('a place that another person made is not trusted', () async {
    final self = thisSelf()!;
    // Where the pipe of this name is, to learn the number of the session.
    final here = await place().attempt() as PlaceTaken;
    final path = Directory(r'\\.\pipe\')
        .listSync()
        .map((each) => each.path)
        .firstWhere((path) => path.endsWith(name));
    await here.release();
    final session = path.split('-').reversed.elementAt(1);
    // The same pipe by both, and its owner is not who the later start is.
    final first =
        await Win32Place('other-$session-$name', self).attempt() as PlaceTaken;
    first.seconds.listen((channel) => channel.close());
    final later = Win32Place(name, (
      person: '${self.person}-$session-other',
      level: self.level,
    ));
    expect(await later.attempt(), isA<PlaceDenied>());
    await first.release();
  }, testOn: 'windows');

  test('a later start is told how old the first is', () async {
    if (!Platform.isWindows) {
      // As an earlier first left it.
      File('${socket()}.lock')
        ..createSync()
        ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 1)));
    }
    final first = await place().attempt() as PlaceTaken;
    final held = await place().attempt() as PlaceHeld;
    final age = DateTime.now().difference(held.since!);
    // Of the process on Windows, and of the place elsewhere.
    expect(age, greaterThan(Platform.isWindows ? run.elapsed : Duration.zero));
    expect(age, lessThan(const Duration(hours: 1)));
    await held.channel.close();
    await first.release();
  });

  test('a pipe that Windows does not make is no first', () async {
    expect(await Win32Place('x' * 300).attempt(), isA<PlaceMissing>());
  }, testOn: 'windows');

  test('a failure that Windows gives no reason for is asked again', () async {
    // Nobody has such a name: both calls fail, and the reasons are the test's.
    for (final reasons in [
      [0, 2],
      [123, 0],
    ]) {
      final given = reasons.iterator;
      final place = Win32Place('x' * 300, null, () {
        given.moveNext();
        return given.current;
      });
      expect(await place.attempt(), isA<PlaceBusy>(), reason: '$reasons');
    }
  }, testOn: 'windows');

  test(
    'what was sent is read, though the first gives the place up at once',
    () async {
      final first = await place().attempt() as PlaceTaken;
      final arrived = first.seconds.first;
      final held = await place().attempt() as PlaceHeld;
      final there = await arrived;
      for (var i = 0; i < 20; i++) {
        await there.send(Uint8List.fromList([i]));
      }
      unawaited(there.close());
      await first.release();
      expect(await held.channel.incoming.toList(), [
        for (var i = 0; i < 20; i++) [i],
      ]);
    },
  );

  test('the name is there as those that asked go', () async {
    final first = await place().attempt() as PlaceTaken;
    first.seconds.listen((channel) => channel.close());
    final path = Directory(r'\\.\pipe\')
        .listSync()
        .map((each) => each.path)
        .firstWhere((path) => path.endsWith(name));
    final asking = Isolate.run(() => _openAndGo(path));
    var over = false;
    unawaited(asking.whenComplete(() => over = true));
    var tries = 0;
    while (!over) {
      final attempt = await place().attempt();
      expect(attempt, isNot(isA<PlaceTaken>()));
      if (attempt is PlaceHeld) await attempt.channel.close();
      tries++;
    }
    expect(await asking, greaterThan(100));
    expect(tries, greaterThan(20));
    await first.release();
  }, testOn: 'windows');

  test('a folder that others may open is none', () async {
    Process.runSync('chmod', ['755', folder.path]);
    expect(await place().attempt(), isA<PlaceMissing>());
    expect(await UnixPlace(null, name).attempt(), isA<PlaceMissing>());
    expect(
      await UnixPlace('${folder.path}/none', name).attempt(),
      isA<PlaceMissing>(),
    );
  }, testOn: '!windows');

  test('what a dead one left is cleared', () async {
    File(socket()).writeAsStringSync('');
    final first = await place().attempt();
    expect(first, isA<PlaceTaken>());
    await (first as PlaceTaken).release();
  }, testOn: '!windows');

  test('a lock that may not be opened is another one\'s', () async {
    File('${socket()}.lock').writeAsStringSync('');
    Process.runSync('chmod', ['000', '${socket()}.lock']);
    expect(await place().attempt(), isA<PlaceDenied>());
  }, testOn: '!windows');

  test('a socket that may not be used is another one\'s', () async {
    final first = await place().attempt() as PlaceTaken;
    Process.runSync('chmod', ['000', socket()]);
    expect(await place().attempt(), isA<PlaceDenied>());
    await first.release();
  }, testOn: '!windows');

  test(
    'a lock that nobody holds is cleared, though it is another one\'s',
    () async {
      final lock = File('${socket()}.lock')..writeAsStringSync('');
      Process.runSync('chmod', ['444', lock.path]);
      expect(await place().attempt(), isA<PlaceBusy>());
      final first = await place().attempt();
      expect(first, isA<PlaceTaken>());
      expect(lock.statSync().modeString(), startsWith('rw'));
      expect(await place().attempt(), isA<PlaceHeld>());
      await (first as PlaceTaken).release();
    },
    testOn: '!windows',
  );

  test('a lock that is held stays, until it is not', () async {
    final lock = File('${socket()}.lock')..writeAsStringSync('');
    final other = await _lockElsewhere(lock.path, mode: '444');
    expect(await place().attempt(), isA<PlaceDenied>());
    expect(lock.existsSync(), isTrue);
    await other();
    expect(await place().attempt(), isA<PlaceBusy>());
    final first = await place().attempt();
    expect(first, isA<PlaceTaken>());
    await (first as PlaceTaken).release();
  }, testOn: '!windows');

  test('one start at a time clears a lock', () async {
    final lock = File('${socket()}.lock')..writeAsStringSync('');
    Process.runSync('chmod', ['444', lock.path]);
    final turn = File('${lock.path}.clear')..writeAsStringSync('');
    final other = await _lockElsewhere(turn.path);
    expect(await place().attempt(), isA<PlaceBusy>());
    expect(lock.statSync().modeString(), 'r--r--r--');
    await other();
    expect(await place().attempt(), isA<PlaceBusy>());
    expect(lock.existsSync(), isFalse);
  }, testOn: '!windows');

  test(
    'a lock that another start has just cleared is no missing one',
    () async {
      var gone = 1;
      final attempt = await IOOverrides.runZoned(
        () => place().attempt(),
        createFile: (path) =>
            gone-- > 0 ? _Gone() : Zone.root.run(() => File(path)),
      );
      expect(attempt, isA<PlaceBusy>());
    },
    testOn: '!windows',
  );

  test('a lock of a file that was deleted makes no first', () async {
    final lock = File('${socket()}.lock')..writeAsStringSync('');
    final other = await _lockElsewhere(lock.path);
    final late = place();
    // It has the file open now.
    expect(await late.attempt(), isA<PlaceBusy>());
    lock.deleteSync();
    await other();
    final first = await place().attempt();
    expect(first, isA<PlaceTaken>());
    await (first as PlaceTaken).release();
    expect(await late.attempt(), isA<PlaceBusy>());
    final next = await late.attempt();
    expect(next, isA<PlaceTaken>());
    await (next as PlaceTaken).release();
  }, testOn: '!windows');

  test('the files are given new times while the place is held', () async {
    final first = await UnixPlace(
      folder.path,
      name,
      renewal: const Duration(milliseconds: 1200),
    ).attempt();
    final old = DateTime.now().subtract(const Duration(days: 2));
    final late = old.add(const Duration(days: 1));
    for (final path in [socket(), '${socket()}.lock']) {
      File(path)
        ..setLastAccessedSync(old)
        ..setLastModifiedSync(old);
      expect(FileStat.statSync(path).modified.isBefore(late), isTrue);
    }
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    for (final path in [socket(), '${socket()}.lock']) {
      final stat = FileStat.statSync(path);
      expect(stat.modified.isAfter(late), isTrue, reason: path);
      expect(stat.accessed.isAfter(late), isTrue, reason: path);
    }
    await (first as PlaceTaken).release();
  }, testOn: '!windows');

  test('a folder of 80 bytes has room for the socket', () async {
    final under = Directory('${folder.path}/${'x' * (79 - folder.path.length)}')
      ..createSync();
    Process.runSync('chmod', ['700', under.path]);
    expect(under.path, hasLength(80));
    final first = await UnixPlace(under.path, name).attempt();
    expect(first, isA<PlaceTaken>());
    await (first as PlaceTaken).release();
  }, testOn: '!windows');

  test('names are told apart, and the token is found', () {
    expect(placeName(['a', 'b']), isNot(placeName(['ab', ''])));
    expect(placeName(['a', 'b']), hasLength(32));
    expect(
      tokenIn(['A=1', 'DESKTOP_STARTUP_ID=x', 'XDG_ACTIVATION_TOKEN=y']),
      'y',
    );
    expect(tokenIn(['XDG_ACTIVATION_TOKEN=', 'DESKTOP_STARTUP_ID=x']), 'x');
    expect(tokenIn(['A=1']), isNull);
  });
}

/// A file that may not be opened, and is deleted as it is asked for.
final class _Gone implements File {
  @override
  RandomAccessFile openSync({FileMode mode = FileMode.read}) =>
      throw const FileSystemException('Not allowed.');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Locks the file from another process, since the lock is a process's own, and gives it [mode] then. What it answers ends that.
Future<Future<void> Function()> _lockElsewhere(
  String path, {
  String mode = '644',
}) async {
  final process = await Process.start('python3', [
    '-I',
    '-c',
    'import fcntl, os, sys; f = open(sys.argv[1], "rb+"); fcntl.lockf(f, fcntl.LOCK_EX); os.chmod(sys.argv[1], int(sys.argv[2], 8)); '
        'print("locked", flush=True); sys.stdin.read()',
    path,
    mode,
  ]);
  await process.stdout.first;
  return () async {
    await process.stdin.close();
    await process.exitCode;
  };
}

/// Opens the pipe and closes it at once, for two seconds: how often it did.
int _openAndGo(String path) {
  final kernel = DynamicLibrary.open('kernel32.dll');
  final open = kernel
      .lookupFunction<
        IntPtr Function(
          Pointer<Uint16>,
          Uint32,
          Uint32,
          IntPtr,
          Uint32,
          Uint32,
          IntPtr,
        ),
        int Function(Pointer<Uint16>, int, int, int, int, int, int)
      >('CreateFileW');
  final close = kernel
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
  final name = kernel
      .lookupFunction<
        Pointer<Uint16> Function(Uint32, UintPtr),
        Pointer<Uint16> Function(int, int)
      >('GlobalAlloc')(0x40, path.length * 2 + 2);
  name.asTypedList(path.length).setAll(0, path.codeUnits);
  var count = 0;
  final since = Stopwatch()..start();
  while (since.elapsedMilliseconds < 2000) {
    // GENERIC_READ and GENERIC_WRITE, OPEN_EXISTING.
    final pipe = open(name, 0xC0000000, 0, 0, 3, 0, 0);
    if (pipe == -1) continue;
    close(pipe);
    count++;
  }
  return count;
}
