@TestOn('linux')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Run by a Dart of its own: its handler of C's `exit` prints, as a library's clean-up would run, and it writes to C's own stream at the very
// last, as a runner or a plug-in may.
String _program({required bool leaves, required bool reads}) =>
    '''
import 'dart:ffi';
import 'dart:isolate';
import '${File('lib/src/windows/linux_exit.dart').absolute.uri}';

final c = DynamicLibrary.process();

Pointer<Void> memory() => c.lookupFunction<
  Pointer<Void> Function(Size, Size),
  Pointer<Void> Function(int, int)
>('calloc')(64, 1);

void read(SendPort reads) {
  final gets = c.lookupFunction<
    Pointer<Void> Function(Pointer<Void>, Int, Pointer<Void>),
    Pointer<Void> Function(Pointer<Void>, int, Pointer<Void>)
  >('fgets');
  final from = c.lookup<Pointer<Void>>('stdin').value;
  // It has the first line, and waits for one that never comes.
  gets(memory(), 60, from);
  reads.send(null);
  gets(memory(), 60, from);
}

void main() async {
  ${reads ? '''
  final port = ReceivePort();
  await Isolate.spawn(read, port.sendPort);
  await port.first;
  await Future<void>.delayed(const Duration(milliseconds: 300));
  ''' : ''}
  final text = memory();
  text.cast<Uint8>().asTypedList(4).setAll(0, 'late'.codeUnits);
  // `dprintf(status, text)`: the exit code 1 is the standard output.
  c.lookupFunction<
    Int Function(Pointer<Void>, Pointer<Void>),
    int Function(Pointer<Void>, Pointer<Void>)
  >('on_exit')(c.lookup('dprintf'), text);
  final puts = c.lookupFunction<
    Int Function(Pointer<Void>),
    int Function(Pointer<Void>)
  >('puts');
  puts(text);
  ${leaves ? 'leaveLibrariesUp();' : ''}
  puts(text);
  // C's own, as after the runner's `main`: Dart's `exit` runs no handler.
  c.lookupFunction<Void Function(Int), void Function(int)>('exit')(1);
}
''';

void main() {
  Future<(int?, String, String)> run({
    required bool leaves,
    bool reads = false,
  }) async {
    final folder = await Directory.systemTemp.createTemp('caney_exit');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/main.dart')
      ..writeAsStringSync(_program(leaves: leaves, reads: reads));
    final process = await Process.start(
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/dart-sdk/bin/dart',
      [file.path],
    );
    final out = process.stdout.transform(systemEncoding.decoder).join();
    final errors = process.stderr.transform(systemEncoding.decoder).join();
    process.stdin.writeln('one');
    await process.stdin.flush();
    int? code = await process.exitCode.timeout(
      const Duration(seconds: 20),
      onTimeout: () => -1000,
    );
    if (code == -1000) {
      process.kill(ProcessSignal.sigkill);
      code = null;
    }
    return (code, await out, await errors);
  }

  test('no library is taken down, and code and output stay', () async {
    final (_, without, errors) = await run(leaves: false);
    // The handler's word comes first, then what waited in the stream.
    expect(without, startsWith('latelate'), reason: errors);

    final (code, out, more) = await run(leaves: true);
    expect((code, out), (1, 'late\nlate\n'), reason: more);
  });

  test('also while a thread waits for a line of the standard input', () async {
    final (code, out, errors) = await run(leaves: true, reads: true);
    expect((code, out), (1, 'late\nlate\n'), reason: errors);
  });
}
