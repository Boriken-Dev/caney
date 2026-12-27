// The Run key of Windows, in keys of the test's own under the person's: no sign-in reads them, and they are gone after it.
@TestOn('windows')
library;

import 'dart:io';

import 'package:caney/login_start.dart';
import 'package:caney/src/login_start/win32_login_start.dart';
import 'package:flutter_test/flutter_test.dart';

final _own = 'Software\\caney_test_$pid';

Future<String> _reg(List<String> arguments) async {
  final done = await Process.run('reg', arguments);
  return '${done.stdout}';
}

void main() {
  final run = '$_own\\Run', approved = '$_own\\Approved';
  tearDown(() => _reg(['delete', 'HKCU\\$_own', '/f']));

  Win32LoginStart entry([
    String program = r'C:\Program Files\Notes\notes.exe',
  ]) => Win32LoginStart(
    app: 'dev.example.notes',
    program: program,
    word: '--background',
    run: run,
    approved: approved,
  );

  // The person turns it off, or on again, in the Task Manager.
  Future<void> person(String first) => _reg([
    'add',
    'HKCU\\$approved',
    '/v',
    'dev.example.notes',
    '/t',
    'REG_BINARY',
    '/d',
    '${first}0000000000000000000000',
    '/f',
  ]);

  test('the keys of the system are another\'s', () {
    final real = Win32LoginStart(app: 'a', program: 'a.exe', word: 'b');
    expect(real.run, r'Software\Microsoft\Windows\CurrentVersion\Run');
    expect(real.approved, startsWith(r'Software\Microsoft\Windows\'));
  });

  test('a value is written, read and taken away', () async {
    final login = entry();
    expect(await login.state(), LoginStartState.off);
    await login.set(on: false);
    await login.set(on: true);
    expect(await login.state(), LoginStartState.on);
    expect(
      await _reg(['query', 'HKCU\\$run', '/v', 'dev.example.notes']),
      contains(r'REG_SZ    "C:\Program Files\Notes\notes.exe" --background'),
    );
    await login.set(on: false);
    expect(await login.state(), LoginStartState.off);
  });

  test('what the person said in the Task Manager holds', () async {
    final login = entry();
    await login.set(on: true);
    await person('03');
    expect(await login.state(), LoginStartState.offByPerson);
    await person('02');
    expect(await login.state(), LoginStartState.on);
  });

  test('another copy of the program', () async {
    await entry(r'D:\old\notes.exe').set(on: true);
    expect(await entry().state(), LoginStartState.another);
    await entry().set(on: true);
    expect(await entry().state(), LoginStartState.on);
  });

  test('an entry too long to read is another program\'s', () async {
    for (final kind in ['REG_SZ', 'REG_BINARY']) {
      await _reg([
        'add',
        'HKCU\\$run',
        '/v',
        'dev.example.notes',
        '/t',
        kind,
        '/d',
        '1234' * 700,
        '/f',
      ]);
      expect(await entry().state(), LoginStartState.another, reason: kind);
    }
    await entry().set(on: true);
    expect(await entry().state(), LoginStartState.on);
  });

  test('a command that Windows would not run is not written', () async {
    final login = entry('C:\\${'a' * 250}\\notes.exe');
    await login.set(on: true);
    expect(await login.state(), LoginStartState.off);
  });

  test('a test runs in no package', () => expect(isPackaged(), isFalse));
}
