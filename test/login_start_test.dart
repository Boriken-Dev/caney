// LoginStart over the stand-in, and the entry of Linux in a folder of the test's own.
@TestOn('vm')
library;

import 'dart:io';

import 'package:caney/login_start.dart';
import 'package:caney/src/login_start/linux_login_start.dart';
import 'package:caney/src/login_start/macos_login_start.dart';
import 'package:caney/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final login = LoginStart(app: 'dev.example.notes', name: 'Notes');

  test('off until it is turned on, and off again', () async {
    final system = TestLoginStart();
    addTearDown(system.dispose);
    expect(await login.state(), LoginStartState.off);
    expect(await login.set(true), LoginStartState.on);
    expect(await login.set(false), LoginStartState.off);
  });

  test('what the person turned off stays off', () async {
    final system = TestLoginStart(state: LoginStartState.offByPerson);
    addTearDown(system.dispose);
    expect(await login.set(true), LoginStartState.offByPerson);
    expect(await login.set(false), LoginStartState.offByPerson);
  });

  test('a system that takes nothing says so by its state', () async {
    final system = TestLoginStart(refuses: true);
    addTearDown(system.dispose);
    expect(await login.set(true), LoginStartState.off);
  });

  test('an entry of another copy is made this one', () async {
    final system = TestLoginStart(state: LoginStartState.another);
    addTearDown(system.dispose);
    expect(await login.set(true), LoginStartState.on);
  });

  test('without a stand-in there is none', () async {
    expect(await login.set(true), LoginStartState.notHere);
    expect(await login.begun(const []), isFalse);
  });

  test('the start at sign-in has its word, or the system says it', () async {
    expect(await login.begun(['--background']), isTrue);
    final system = TestLoginStart(begun: true);
    addTearDown(system.dispose);
    expect(await login.begun(const []), isTrue);
  });

  test('names that would not do are refused', () {
    for (final app in ['', 'a/b', '.hidden', 'two words']) {
      expect(() => LoginStart(app: app, name: 'A'), throwsArgumentError);
    }
    expect(
      () => LoginStart(app: 'a', name: 'A', word: '--in "quotes"'),
      throwsArgumentError,
    );
  });

  group('Linux', () {
    late Directory folder;
    late LinuxLoginStart entry;
    setUp(() {
      folder = Directory.systemTemp.createTempSync('caney_login_');
      entry = LinuxLoginStart(
        folder: '${folder.path}/config/autostart',
        app: 'dev.example.notes',
        name: 'Notes\n& more',
        program: r'/opt/100% my "notes"/a$b\c',
        word: '--background',
      );
    });
    tearDown(() => folder.deleteSync(recursive: true));
    File file() =>
        File('${folder.path}/config/autostart/dev.example.notes.desktop');

    test('the entry is written whole, and taken away', () async {
      expect(await entry.state(), LoginStartState.off);
      await entry.set(on: false);
      await entry.set(on: true);
      expect(await entry.state(), LoginStartState.on);
      expect(file().readAsLinesSync(), [
        '[Desktop Entry]',
        'Type=Application',
        'Name=Notes & more',
        r'Exec="/opt/100%% my \\"notes\\"/a\\$b\\\\c" --background',
        'Terminal=false',
      ]);
      expect(file().parent.listSync(), hasLength(1));
      await entry.set(on: true);
      await entry.set(on: false);
      expect(await entry.state(), LoginStartState.off);
      expect(file().parent.listSync(), isEmpty);
    });

    test('what a desktop wrote into it is the person\'s word', () async {
      await entry.set(on: true);
      final written = file().readAsStringSync();
      for (final line in ['Hidden=true', 'X-GNOME-Autostart-enabled=false']) {
        file().writeAsStringSync('$written$line\n');
        expect(await entry.state(), LoginStartState.offByPerson);
      }
      file().writeAsStringSync('$written\n[Other]\nHidden=true\n');
      expect(await entry.state(), LoginStartState.on);
    });

    test('an entry of another copy', () async {
      await entry.set(on: true);
      final moved = LinuxLoginStart(
        folder: entry.folder,
        app: entry.app,
        name: entry.name,
        program: '/opt/notes',
        word: entry.word,
      );
      expect(await moved.state(), LoginStartState.another);
      await moved.set(on: true);
      expect(await moved.state(), LoginStartState.on);
    });

    group('what it starts', () {
      const own = '/opt/notes/notes';
      ({String folder, String program})? place(
        Map<String, String> environment, [
        String program = own,
        String sandbox = '/no/.flatpak-info',
      ]) => entryPlace(
        {'HOME': '/home/ana', ...environment},
        program,
        sandbox: sandbox,
      );

      test('an AppImage, and no program started from another', () {
        const image = {
          'APPIMAGE': '/home/ana/Terminal.AppImage',
          'APPDIR': '/tmp/.mount_Term',
        };
        expect(
          place(image, '/tmp/.mount_Term/usr/bin/term')!.program,
          '/home/ana/Terminal.AppImage',
        );
        expect(place(image)!.program, own);
        expect(
          place(image, '/tmp/.mount_Terminal/term')!.program,
          '/tmp/.mount_Terminal/term',
        );
        expect(place({'APPIMAGE': '/home/ana/A.AppImage'})!.program, own);
      });

      test('nothing in a Snap, but a program started from one', () {
        const snap = {'SNAP': '/snap/terminal/12'};
        expect(place(snap, '/snap/terminal/12/bin/term'), isNull);
        expect(place(snap)!.program, own);
      });

      test('nothing in a Flatpak, but a program started from one', () {
        const flatpak = {'FLATPAK_ID': 'org.example.Terminal'};
        expect(place(flatpak)!.program, own);
        final info = File('${folder.path}/.flatpak-info')..createSync();
        expect(place(flatpak, own, info.path), isNull);
      });

      test('in the person\'s own folder', () {
        expect(place(const {})!.folder, '/home/ana/.config/autostart');
        expect(
          place({'XDG_CONFIG_HOME': '/home/ana/c'})!.folder,
          '/home/ana/c/autostart',
        );
        expect(
          place({'XDG_CONFIG_HOME': 'c'})!.folder,
          '/home/ana/.config/autostart',
        );
        expect(place({'HOME': ''}), isNull);
      });
    });

    test('a folder of an AppImage named by a link', () {
      final real = folder.resolveSymbolicLinksSync();
      Directory('$real/mount').createSync();
      Link('$real/link').createSync('$real/mount');
      final image = {
        'HOME': '/home/ana',
        'APPIMAGE': '/a.AppImage',
        'APPDIR': '$real/link',
      };
      expect(entryPlace(image, '$real/mount/notes')!.program, '/a.AppImage');
    }, skip: Platform.isWindows ? 'a link needs a right there' : false);

    test('a folder that cannot be written keeps it off', () async {
      File('${folder.path}/config').writeAsStringSync('a file');
      await entry.set(on: true);
      expect(await entry.state(), LoginStartState.off);
    });
  });

  testWidgets('macOS, over a stand-in for the plug-in', (tester) async {
    const channel = MethodChannel('caney/login');
    var state = 'off';
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'state') return state;
        if (call.method == 'begun') return true;
        state = call.arguments == true ? 'on' : 'off';
        return null;
      });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const mac = MacLoginStart();
    expect(await mac.state(), LoginStartState.off);
    await mac.set(on: true);
    expect(await mac.state(), LoginStartState.on);
    state = 'offByPerson';
    expect(await mac.state(), LoginStartState.offByPerson);
    state = 'notHere';
    expect(await mac.state(), LoginStartState.notHere);
    expect(await mac.begun(), isTrue);
  });
}
