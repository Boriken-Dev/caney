// pickFiles, pickFolder, openLink, openLinkWhen and saveFile off the web, against stand-ins for the platform interfaces of file_selector and
// url_launcher: no dialog opens and nothing is launched.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:caney/src/files/calls_io.dart' show acceptGroups;
import 'package:caney/src/files/desktop_file.dart' show fileNameOf;
import 'package:caney/window_files.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart' show LinkDelegate;
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

final class _Selector extends FileSelectorPlatform
    with MockPlatformInterfaceMixin {
  XFile? one;
  List<XFile> many = [];
  FileSaveLocation? location;
  bool unimplementedSave = false;
  final asked = <String>[];
  List<XTypeGroup>? groups;
  String? suggested;
  String? directory;
  String? startedAt;
  bool unimplementedDirectory = false;

  @override
  Future<String?> getDirectoryPath({
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    asked.add('getDirectoryPath');
    startedAt = initialDirectory;
    if (unimplementedDirectory) throw UnimplementedError();
    return directory;
  }

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    asked.add('openFile');
    groups = acceptedTypeGroups;
    return one;
  }

  @override
  Future<List<XFile>> openFiles({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    asked.add('openFiles');
    groups = acceptedTypeGroups;
    return many;
  }

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async {
    asked.add('getSaveLocation');
    suggested = options.suggestedName;
    startedAt = options.initialDirectory;
    if (unimplementedSave) throw UnimplementedError();
    return location;
  }
}

final class _Launcher extends UrlLauncherPlatform
    with MockPlatformInterfaceMixin {
  final launched = <String>[];
  final modes = <PreferredLaunchMode>[];
  bool result = true;
  Object? error;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    if (error != null) throw error!;
    launched.add(url);
    modes.add(options.mode);
    return result;
  }
}

void main() {
  late Directory work;
  late _Selector selector;
  late _Launcher launcher;
  late BuildContext context;

  setUp(() {
    work = Directory.systemTemp.createTempSync('caney-window-files-');
    selector = _Selector();
    launcher = _Launcher();
    FileSelectorPlatform.instance = selector;
    UrlLauncherPlatform.instance = launcher;
  });
  tearDown(() => work.deleteSync(recursive: true));

  Future<void> pumpContext(WidgetTester tester) => tester.pumpWidget(
    Builder(
      builder: (built) {
        context = built;
        return const SizedBox();
      },
    ),
  );

  Uint8List bytes(String text) => Uint8List.fromList(text.codeUnits);
  String readIn(String name) => File('${work.path}/$name').readAsStringSync();

  test('a file or folder is named by the last part of its path', () {
    expect(fileNameOf('/home/u/dir/', windows: false), 'dir');
    expect(fileNameOf('/home/u/a.txt', windows: false), 'a.txt');
    expect(fileNameOf(r'/home/u/a\b.txt', windows: false), r'a\b.txt');
    expect(fileNameOf('/', windows: false), '/');
    expect(fileNameOf(r'C:\x\y.txt', windows: true), 'y.txt');
    expect(fileNameOf(r'C:\x\dir\', windows: true), 'dir');
    expect(fileNameOf('C:/x/dir/', windows: true), 'dir');
    expect(fileNameOf(r'C:\', windows: true), 'C:');
  });

  group('pickFiles', () {
    testWidgets('one file: its name, size, path and bytes', (tester) async {
      await pumpContext(tester);
      final file = File('${work.path}/note.txt')..writeAsStringSync('a note');
      selector.one = XFile(file.path);
      await tester.runAsync(() async {
        final answer = await pickFiles(context, multiple: false);
        expect(selector.asked, ['openFile']);
        final files = (answer as PickedFiles).files;
        expect(files, hasLength(1));
        expect(files.single.name, 'note.txt');
        expect(files.single.size, 6);
        expect(files.single.path, file.path);
        expect(await files.single.readAsBytes(), bytes('a note'));
      });
    });

    testWidgets('several files, in the order chosen', (tester) async {
      await pumpContext(tester);
      final first = File('${work.path}/a.txt')..writeAsStringSync('1');
      final second = File('${work.path}/b.txt')..writeAsStringSync('22');
      selector.many = [XFile(second.path), XFile(first.path)];
      await tester.runAsync(() async {
        final answer = await pickFiles(context);
        expect(selector.asked, ['openFiles']);
        final files = (answer as PickedFiles).files;
        expect(files.map((file) => file.name), ['b.txt', 'a.txt']);
        expect(files.map((file) => file.size), [2, 1]);
      });
    });

    testWidgets('a dialog closed with nothing chosen is cancelled', (
      tester,
    ) async {
      await pumpContext(tester);
      await tester.runAsync(() async {
        expect(await pickFiles(context), isA<PickCancelled>());
        expect(await pickFiles(context, multiple: false), isA<PickCancelled>());
      });
    });

    testWidgets('accept becomes one type group', (tester) async {
      await pumpContext(tester);
      await tester.runAsync(() async {
        await pickFiles(context, accept: ['image/*', '.PDF', 'text/csv']);
        final group = selector.groups!.single;
        expect(group.extensions, containsAll(['pdf', 'png', 'jpg']));
        expect(group.mimeTypes, ['image/*', 'text/csv']);
        expect(group.uniformTypeIdentifiers, ['public.image']);
        await pickFiles(context);
        expect(selector.groups, isEmpty);
      });
    });

    test('a media type has its extensions, and one that is not known hides no '
        'file where a dialog knows extensions alone', () {
      List<String>? asked(List<String> accept, {bool byExtension = true}) =>
          acceptGroups(
            accept,
            byExtension: byExtension,
          ).singleOrNull?.extensions;
      expect(asked(['text/csv']), ['csv']);
      expect(asked(['application/pdf', 'image/png']), ['pdf', 'png']);
      expect(
        asked(['image/*', 'application/pdf']),
        containsAll(['png', 'jpg', 'webp', 'svg', 'pdf']),
      );
      expect(asked(['text/*']), containsAll(['txt', 'csv', 'md']));
      expect(asked(['.pdf', 'application/x-unheard-of']), isNull);
      expect(asked(['*/*']), isNull);
      expect(asked(['pdf', '.', '']), isNull);
      final elsewhere = acceptGroups([
        '.pdf',
        'application/x-unheard-of',
      ], byExtension: false).single;
      expect(elsewhere.extensions, ['pdf']);
      expect(elsewhere.mimeTypes, ['application/x-unheard-of']);
    });
  });

  group('openLink', () {
    testWidgets('asks the platform to open it outside the app', (tester) async {
      await pumpContext(tester);
      expect(
        await openLink(context, Uri.parse('https://example.test/a')),
        isTrue,
      );
      expect(launcher.launched, ['https://example.test/a']);
      expect(launcher.modes, [PreferredLaunchMode.externalApplication]);
    });

    testWidgets('is false when the platform would not, or fails', (
      tester,
    ) async {
      await pumpContext(tester);
      launcher.result = false;
      expect(
        await openLink(context, Uri.parse('mailto:a@example.test')),
        isFalse,
      );
      launcher.error = PlatformException(code: 'ACTIVITY_NOT_FOUND');
      expect(
        await openLink(context, Uri.parse('http://example.test/')),
        isFalse,
      );
    });

    testWidgets('refuses another scheme with an ArgumentError', (tester) async {
      await pumpContext(tester);
      expect(
        () => openLink(context, Uri.parse('file:///c:/secret.txt')),
        throwsArgumentError,
      );
      expect(launcher.launched, isEmpty);
    });
  });

  testWidgets('an address with a user name in it is not opened', (
    tester,
  ) async {
    await pumpContext(tester);
    final address = Uri.parse('https://bank.example@elsewhere.test/');
    expect(await openLink(context, address), isFalse);
    expect(await openLinkWhen(context, Future.value(address)), isFalse);
    expect(launcher.launched, isEmpty);
  });

  group('openLinkWhen', () {
    testWidgets('opens the address once it comes', (tester) async {
      await pumpContext(tester);
      final address = Completer<Uri>();
      final result = openLinkWhen(context, address.future);
      await tester.pump();
      expect(launcher.launched, isEmpty);
      address.complete(Uri.parse('https://example.test/made'));
      expect(await result, isTrue);
      expect(launcher.launched, ['https://example.test/made']);
    });

    testWidgets('throws what the future threw, and opens nothing', (
      tester,
    ) async {
      await pumpContext(tester);
      final address = Completer<Uri>();
      final result = openLinkWhen(context, address.future);
      address.completeError(StateError('no address'));
      await expectLater(result, throwsStateError);
      expect(launcher.launched, isEmpty);
    });

    testWidgets('an address that is not allowed is an ArgumentError', (
      tester,
    ) async {
      await pumpContext(tester);
      final result = openLinkWhen(
        context,
        Future.value(Uri.parse('javascript:alert(1)')),
      );
      await expectLater(result, throwsArgumentError);
      expect(launcher.launched, isEmpty);
    });
  });

  group('pickFolder', () {
    testWidgets('the path the person chose, from the folder asked for', (
      tester,
    ) async {
      await pumpContext(tester);
      selector.directory = work.path;
      await tester.runAsync(() async {
        final answer = await pickFolder(context, start: '/tmp/a');
        expect(selector.asked, ['getDirectoryPath']);
        expect(selector.startedAt, '/tmp/a');
        expect((answer as PickedFolder).path, work.path);
      });
    });

    testWidgets('cancelled, and refused where there is no such chooser', (
      tester,
    ) async {
      await pumpContext(tester);
      await tester.runAsync(() async {
        expect(await pickFolder(context), isA<FolderCancelled>());
        selector.unimplementedDirectory = true;
        expect(await pickFolder(context), isA<FolderRefused>());
      });
    });
  });

  group('pickNewFile', () {
    testWidgets('the path the person chose, with nothing made there', (
      tester,
    ) async {
      await pumpContext(tester);
      selector.location = FileSaveLocation('${work.path}/new.db');
      await tester.runAsync(() async {
        final answer = await pickNewFile(
          context,
          name: 'notes.db',
          start: '/tmp/a',
        );
        expect(selector.asked, ['getSaveLocation']);
        expect(selector.suggested, 'notes.db');
        expect(selector.startedAt, '/tmp/a');
        expect((answer as PickedNewFile).path, '${work.path}/new.db');
        expect(work.listSync(), isEmpty);
      });
    });

    testWidgets('a file that is there is left as it is', (tester) async {
      await pumpContext(tester);
      final there = File('${work.path}/there.db')..writeAsStringSync('mine');
      selector.location = FileSaveLocation(there.path);
      await tester.runAsync(() async {
        expect((await pickNewFile(context) as PickedNewFile).path, there.path);
        expect(selector.suggested, isNull);
        expect(there.readAsStringSync(), 'mine');
        expect(work.listSync(), hasLength(1));
      });
    });

    testWidgets('cancelled, and refused where there is no such dialog', (
      tester,
    ) async {
      await pumpContext(tester);
      await tester.runAsync(() async {
        expect(await pickNewFile(context), isA<NewFileCancelled>());
        selector.unimplementedSave = true;
        expect(await pickNewFile(context), isA<NewFileRefused>());
      });
    });

    testWidgets('a name with a place in it is an error, and nothing is asked', (
      tester,
    ) async {
      await pumpContext(tester);
      for (final name in ['', '..', 'a/b.db', r'a\b.db', 'C:b.db']) {
        expect(
          () => pickNewFile(context, name: name),
          throwsArgumentError,
          reason: name,
        );
      }
      expect(selector.asked, isEmpty);
    });
  });

  group('saveFile', () {
    testWidgets('writes where the person chose', (tester) async {
      await pumpContext(tester);
      final target = '${work.path}/chosen.txt';
      selector.location = FileSaveLocation(target);
      await tester.runAsync(() async {
        final answer = await saveFile(
          context,
          name: 'report.txt',
          bytes: bytes('the report'),
        );
        expect((answer as Saved).path, target);
        expect(selector.suggested, 'report.txt');
        expect(readIn('chosen.txt'), 'the report');
      });
    });

    testWidgets('the file there is replaced whole, not written into', (
      tester,
    ) async {
      await pumpContext(tester);
      final target = '${work.path}/chosen.txt';
      File(target).writeAsStringSync('the old report');
      selector.location = FileSaveLocation(target);
      // Which file is at the path, as the system numbers it.
      String number() => Platform.isWindows
          ? Process.runSync('fsutil', ['file', 'queryfileid', target]).stdout
                as String
          : Process.runSync('ls', ['-i', target]).stdout as String;
      await tester.runAsync(() async {
        final before = number();
        await saveFile(context, name: 'report.txt', bytes: bytes('new'));
        expect(readIn('chosen.txt'), 'new');
        expect(number(), isNot(before));
        expect(work.listSync(), hasLength(1));
      });
    });

    testWidgets('a write that fails throws', (tester) async {
      await pumpContext(tester);
      selector.location = FileSaveLocation('${work.path}/gone/chosen.txt');
      await tester.runAsync(() async {
        await expectLater(
          saveFile(context, name: 'report.txt', bytes: bytes('new')),
          throwsA(isA<FileSystemException>()),
        );
        expect(work.listSync(), isEmpty);
      });
    });

    testWidgets('a dialog closed with no place is cancelled', (tester) async {
      await pumpContext(tester);
      await tester.runAsync(() async {
        expect(
          await saveFile(context, name: 'a.txt', bytes: bytes('x')),
          isA<SaveCancelled>(),
        );
      });
    });

    testWidgets('a platform with no save dialog refuses', (tester) async {
      await pumpContext(tester);
      selector.unimplementedSave = true;
      await tester.runAsync(() async {
        expect(
          await saveFile(context, name: 'a.txt', bytes: bytes('x')),
          isA<SaveRefused>(),
        );
      });
    });

    testWidgets('a name with a place in it is refused, in every form', (
      tester,
    ) async {
      await pumpContext(tester);
      for (final name in ['../x.txt', 'a/b.txt', r'a\b.txt', 'C:x.txt', '']) {
        expect(
          () => saveFile(
            context,
            name: name,
            bytes: bytes('x'),
            folder: work.path,
          ),
          throwsArgumentError,
          reason: name,
        );
      }
      expect(work.listSync(), isEmpty);
      expect(selector.asked, isEmpty);
    });

    group('with a folder', () {
      testWidgets('saves there without asking', (tester) async {
        await pumpContext(tester);
        await tester.runAsync(() async {
          final answer = await saveFile(
            context,
            name: 'a.txt',
            bytes: bytes('one'),
            folder: work.path,
          );
          expect(
            (answer as Saved).path,
            '${work.path}${Platform.pathSeparator}a.txt',
          );
          expect(readIn('a.txt'), 'one');
          expect(selector.asked, isEmpty);
        });
      });

      testWidgets(
        'never writes over a file that is there: the new one is numbered',
        (tester) async {
          await pumpContext(tester);
          await tester.runAsync(() async {
            Future<String?> save(String text) async => ((await saveFile(
              context,
              name: 'a.txt',
              bytes: bytes(text),
              folder: work.path,
            )) as Saved).path;
            await save('one');
            final second = await save('two');
            final third = await save('three');
            expect(second, endsWith('a (2).txt'));
            expect(third, endsWith('a (3).txt'));
            expect(readIn('a.txt'), 'one');
            expect(readIn('a (2).txt'), 'two');
            expect(readIn('a (3).txt'), 'three');
          });
        },
      );

      testWidgets('numbers a name with no extension and a dotfile', (
        tester,
      ) async {
        await pumpContext(tester);
        await tester.runAsync(() async {
          for (final name in ['README', '.env', 'a.tar.gz']) {
            for (var round = 0; round < 2; round++) {
              await saveFile(
                context,
                name: name,
                bytes: bytes('$round'),
                folder: work.path,
              );
            }
          }
          final names = work
              .listSync()
              .map((e) => e.uri.pathSegments.last)
              .toSet();
          expect(names, {
            'README',
            'README (2)',
            '.env',
            '.env (2)',
            'a.tar.gz',
            'a.tar (2).gz',
          });
        });
      });

      testWidgets('saves that run at once land in different files', (
        tester,
      ) async {
        await pumpContext(tester);
        await tester.runAsync(() async {
          final answers = await Future.wait([
            for (var i = 0; i < 8; i++)
              saveFile(
                context,
                name: 'x.txt',
                bytes: bytes('$i'),
                folder: work.path,
              ),
          ]);
          final paths = {for (final answer in answers) (answer as Saved).path};
          expect(paths, hasLength(8));
          expect(work.listSync(), hasLength(8));
        });
      });

      testWidgets('makes the folder when it is not there', (tester) async {
        await pumpContext(tester);
        await tester.runAsync(() async {
          final answer = await saveFile(
            context,
            name: 'a.txt',
            bytes: bytes('x'),
            folder: '${work.path}/new/inner/',
          );
          expect(File((answer as Saved).path!).readAsStringSync(), 'x');
        });
      });
    });
  });
}
