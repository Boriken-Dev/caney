// The small form of tool/terminal_sweep.dart, in a program of its own under a limit of memory: a sequence that takes all of it, as one
// may after a new xterm2, ends that program and not the computer it runs on.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('no control sequence with a number no program sends takes all time or '
      'memory, throws, or changes the size', () async {
    final process = await Process.start(
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/dart-sdk/bin/dart',
      ['--old_gen_heap_size=600', 'tool/terminal_sweep.dart', '--small'],
    );
    final said = process.stdout.transform(utf8.decoder).join();
    final wrong = process.stderr.transform(utf8.decoder).join();
    final code = await process.exitCode.timeout(
      const Duration(seconds: 100),
      onTimeout: () {
        process.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
    expect(code, 0, reason: '${await said}${await wrong}');
    expect(await said, matches(RegExp(r'DONE tried \d{5} failed 0')));
  }, timeout: const Timeout(Duration(minutes: 2)));
}
