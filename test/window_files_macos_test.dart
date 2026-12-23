// What a macOS app does with files dropped and pasted, through stand-ins for caney's macOS plug-in: these run on every platform.
@TestOn('vm')
library;

import 'dart:convert';

import 'package:caney/src/files/desktop_hub.dart';
import 'package:caney/src/files/listen_io.dart';
import 'package:caney/src/files/macos_files.dart';
import 'package:caney/src/files/macos_plugin.dart';
import 'package:caney/src/files/rules.dart';
import 'package:caney/window_files.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final class _File implements WindowFile {
  _File(this.path);
  @override
  final String path;
  @override
  String get name => path.split('/').last;
  @override
  String? get mimeType => null;
  @override
  int? get size => 0;
  @override
  Future<Uint8List> readAsBytes() async => Uint8List(0);
}

List<WindowFile> _filesOf(List<String> paths) => [
  for (final path in paths) _File(path),
];

// The paths as the plug-in gives them: UTF-8, each ended by a zero byte.
Uint8List _paths(List<String> paths) => Uint8List.fromList([
  for (final path in paths) ...[...utf8.encode(path), 0],
]);

Uint8List? _fakePng(Uint8List tiff) =>
    Uint8List.fromList([0x89, ...'PNG'.codeUnits, ...tiff]);

final class _Calls implements MacFilesCalls {
  final log = <String>[];
  bool isReady = true;
  bool mainThread = true;
  int attachAnswer = macAttached;
  MacPasteboardContents next = (
    kind: macPasteNothing,
    hasText: false,
    text: '',
    payload: Uint8List(0),
  );
  int reads = 0;

  @override
  bool get ready => isReady;

  @override
  bool get onMainThread => mainThread;

  @override
  int windowOf(int viewId) => 7000 + viewId;

  @override
  int attach(int window, int viewId, int key) {
    log.add('attach $window $viewId');
    return attachAnswer;
  }

  @override
  void detach(int window, int viewId) => log.add('detach $window $viewId');

  @override
  MacPasteboardContents read({required bool withText}) {
    reads++;
    return next;
  }

  @override
  Uint8List? Function(Uint8List tiff) get pngOfTiff => _fakePng;
}

void main() {
  group('text beside files', () {
    test('their names, paths or addresses, one a line, are theirs', () {
      const paths = ['/Users/a/x.txt', '/Users/a/y z.pdf'];
      expect(textNamesFiles('x.txt', paths), isTrue);
      expect(textNamesFiles('x.txt\ry z.pdf', paths), isTrue);
      expect(textNamesFiles('x.txt\ny z.pdf\n', paths), isTrue);
      expect(
        textNamesFiles('/Users/a/x.txt\r\n/Users/a/y z.pdf', paths),
        isTrue,
      );
      expect(textNamesFiles('file:///Users/a/y%20z.pdf', paths), isTrue);
    });

    test('anything else is the person\'s text', () {
      const paths = ['/Users/a/x.txt'];
      expect(textNamesFiles('', paths), isFalse);
      expect(textNamesFiles('x.txt and more', paths), isFalse);
      expect(textNamesFiles('x.txt\nother', paths), isFalse);
      expect(textNamesFiles('x', paths), isFalse);
    });
  });

  test('paths are read from zero-ended UTF-8', () {
    expect(macPathsOf(_paths(['/a/Ñandú 日本.txt', '/b c/d'])), [
      '/a/Ñandú 日本.txt',
      '/b c/d',
    ]);
    expect(macPathsOf(Uint8List(0)), isEmpty);
  });

  test('the plug-in\'s answer to a read: kind, text flag, text length, text, payload', () {
    final text = utf8.encode('a ñ');
    final bytes = Uint8List.fromList([
      macPastePaths,
      1,
      text.length,
      0,
      0,
      0,
      ...text,
      ..._paths(['/x']),
    ]);
    final read = macContentsOf(bytes);
    expect(read.kind, macPastePaths);
    expect(read.hasText, isTrue);
    expect(read.text, 'a ñ');
    expect(macPathsOf(read.payload), ['/x']);
    final empty = macContentsOf(Uint8List.fromList([0, 0, 0, 0, 0, 0]));
    expect(
      (empty.kind, empty.hasText, empty.text),
      (macPasteNothing, false, ''),
    );
    expect(empty.payload, isEmpty);
  });

  group('drops', () {
    late _Calls calls;
    late MacDropSystem system;
    final said = <String>[];

    setUp(() {
      said.clear();
      calls = _Calls();
      system = MacDropSystem(calls, ratioOf: (_) => 2, say: said.add);
      desktopFilesForTesting = DesktopFiles(
        drops: system,
        clipboard: MacPasteboard(calls, filesOf: _filesOf),
        pasteKeys: macPasteKeys,
        say: said.add,
        filesOf: _filesOf,
      );
    });
    tearDown(() => desktopFilesForTesting = null);

    Widget areas(List<String> log, {bool shown = true}) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: shown
            ? FileDropArea(
                onFiles: (got) =>
                    log.add('outer ${got.map((f) => f.path).join(',')}'),
                builder: (context, over, child) {
                  log.add('outer over $over');
                  return child;
                },
                child: SizedBox(
                  width: 300,
                  height: 300,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: FileDropArea(
                      onFiles: (got) =>
                          log.add('inner ${got.map((f) => f.path).join(',')}'),
                      builder: (context, over, child) {
                        log.add('inner over $over');
                        return child;
                      },
                      child: const SizedBox(width: 100, height: 100),
                    ),
                  ),
                ),
              )
            : const SizedBox(),
      ),
    );

    int window(WidgetTester tester) => 7000 + tester.view.viewId;

    // A call as the plug-in's drop view makes it: the point in physical pixels, at the stand-in's ratio of 2.
    int drag(
      int key,
      MacDragCall kind, {
      double x = 0,
      double y = 0,
      int allowed = dropEffectCopy,
      int carries = macCarriesFiles,
      List<String> paths = const [],
    }) => system.call(
      key,
      kind.index,
      (x * 2).round(),
      (y * 2).round(),
      allowed,
      carries,
      () => paths,
    );

    testWidgets(
      'attaches to the view\'s window once, and lets go with the last area',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log));
        final id = tester.view.viewId;
        expect(calls.log, ['attach ${window(tester)} $id']);
        await tester.pumpWidget(areas(log, shown: false));
        expect(calls.log, [
          'attach ${window(tester)} $id',
          'detach ${window(tester)} $id',
        ]);
      },
    );

    testWidgets(
      'the point, in the view\'s own logical pixels, decides: the innermost area takes the drop once',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log));
        final key = system.keyOf(window(tester))!;
        log.clear();
        expect(drag(key, MacDragCall.enter, x: 50, y: 50), dropEffectCopy);
        await tester.pump();
        expect(log, ['inner over true']);
        log.clear();
        expect(drag(key, MacDragCall.over, x: 200, y: 50), dropEffectCopy);
        await tester.pump();
        expect(log, unorderedEquals(['inner over false', 'outer over true']));
        expect(drag(key, MacDragCall.over, x: 500, y: 500), dropEffectNone);
        expect(drag(key, MacDragCall.over, x: 50, y: 150), dropEffectCopy);
        log.clear();
        expect(
          drag(
            key,
            MacDragCall.drop,
            x: 50,
            y: 50,
            paths: ['/a.txt', '/b c.txt'],
          ),
          dropEffectCopy,
        );
        await tester.pump();
        expect(log.where((line) => !line.contains('over')), [
          'inner /a.txt,/b c.txt',
        ]);
        expect(log.last, isNot(contains('true')));
      },
    );

    testWidgets('leaving tells the area it is no longer over', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(areas(log));
      final key = system.keyOf(window(tester))!;
      drag(key, MacDragCall.enter, x: 50, y: 50);
      await tester.pump();
      log.clear();
      drag(key, MacDragCall.leave);
      await tester.pump();
      expect(log, ['inner over false']);
    });

    testWidgets('a source that does not allow a copy gets none', (
      tester,
    ) async {
      final log = <String>[];
      await tester.pumpWidget(areas(log));
      final key = system.keyOf(window(tester))!;
      log.clear();
      expect(drag(key, MacDragCall.enter, x: 50, y: 50, allowed: 2), 0);
      expect(
        drag(key, MacDragCall.drop, x: 50, y: 50, allowed: 2, paths: ['/a']),
        0,
      );
      await tester.pump();
      expect(log, isEmpty);
    });

    testWidgets(
      'files only promised by their source are refused, and said once',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log));
        final key = system.keyOf(window(tester))!;
        log.clear();
        for (var i = 0; i < 2; i++) {
          expect(
            drag(
              key,
              MacDragCall.enter,
              x: 50,
              y: 50,
              carries: macCarriesPromises,
            ),
            dropEffectNone,
          );
          expect(
            drag(
              key,
              MacDragCall.drop,
              x: 50,
              y: 50,
              carries: macCarriesPromises,
            ),
            dropEffectNone,
          );
        }
        await tester.pump();
        expect(log, isEmpty);
        expect(said, hasLength(1));
        expect(said.single, contains('promised'));
      },
    );

    testWidgets(
      'a drag of no files, or of no paths at the drop, takes nothing',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log));
        final key = system.keyOf(window(tester))!;
        log.clear();
        expect(
          drag(
            key,
            MacDragCall.enter,
            x: 50,
            y: 50,
            carries: macCarriesNothing,
          ),
          dropEffectNone,
        );
        expect(drag(key, MacDragCall.drop, x: 50, y: 50), dropEffectNone);
        await tester.pump();
        expect(log.where((line) => !line.contains('over')), isEmpty);
      },
    );

    testWidgets(
      'a view another plug-in registered for drags is left alone and said once',
      (tester) async {
        calls.attachAnswer = macTaken;
        final log = <String>[];
        await tester.pumpWidget(areas(log));
        await tester.pumpWidget(areas(log, shown: false));
        await tester.pumpWidget(areas(log));
        expect(calls.log.where((call) => call.startsWith('detach')), isEmpty);
        expect(system.keyOf(window(tester)), isNull);
        expect(said, hasLength(1));
        expect(said.single, contains('another'));
      },
    );

    testWidgets('Dart off the main thread attaches nothing, said once', (
      tester,
    ) async {
      calls.mainThread = false;
      final log = <String>[];
      await tester.pumpWidget(areas(log));
      await tester.pumpWidget(areas(log, shown: false));
      await tester.pumpWidget(areas(log));
      expect(calls.log, isEmpty);
      expect(said, hasLength(1));
      expect(said.single, contains('thread'));
    });

    testWidgets('areas built before the plug-in answers attach once it has', (
      tester,
    ) async {
      calls.isReady = false;
      final log = <String>[];
      await tester.pumpWidget(areas(log));
      expect(calls.log, isEmpty);
      calls.isReady = true;
      desktopFilesForTesting!.retry();
      expect(calls.log, ['attach ${window(tester)} ${tester.view.viewId}']);
      desktopFilesForTesting!.retry();
      expect(calls.log, hasLength(1));
    });

    testWidgets(
      'the window closing tells the area, and nothing is detached after',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log));
        final key = system.keyOf(window(tester))!;
        drag(key, MacDragCall.enter, x: 50, y: 50);
        await tester.pump();
        log.clear();
        drag(key, MacDragCall.closing);
        await tester.pump();
        expect(log, ['inner over false']);
        expect(drag(key, MacDragCall.enter, x: 50, y: 50), dropEffectNone);
        await tester.pumpWidget(areas(log, shown: false));
        expect(calls.log.where((call) => call.startsWith('detach')), isEmpty);
      },
    );

    testWidgets(
      'an onFiles that closes its window inside the drop: answered, told once, nothing after',
      (tester) async {
        final log = <String>[];
        late int key;
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: FileDropArea(
              onFiles: (files) {
                log.add('dropped ${files.length}');
                drag(key, MacDragCall.closing);
              },
              builder: (context, over, child) {
                log.add('over $over');
                return child;
              },
              child: const SizedBox.expand(),
            ),
          ),
        );
        key = system.keyOf(window(tester))!;
        expect(drag(key, MacDragCall.enter, x: 5, y: 5), dropEffectCopy);
        await tester.pump();
        expect(
          drag(key, MacDragCall.drop, x: 5, y: 5, paths: ['/a']),
          dropEffectCopy,
        );
        await tester.pump();
        expect(log.where((line) => line.startsWith('dropped')), ['dropped 1']);
        expect(log.last, 'over false');
        await tester.pumpWidget(const SizedBox());
        expect(calls.log.where((call) => call.startsWith('detach')), isEmpty);
      },
    );

    test('a call for a key nobody holds answers none', () {
      expect(drag(12345, MacDragCall.enter), dropEffectNone);
      expect(drag(12345, MacDragCall.drop, paths: ['/a']), dropEffectNone);
      drag(12345, MacDragCall.leave);
      drag(12345, MacDragCall.closing);
    });
  });

  group('pastes', () {
    late _Calls calls;
    final channel = <MethodCall>[];

    setUp(() {
      calls = _Calls();
      channel.clear();
      desktopFilesForTesting = DesktopFiles(
        drops: MacDropSystem(calls, say: (_) {}),
        clipboard: MacPasteboard(calls, filesOf: _filesOf),
        pasteKeys: macPasteKeys,
        say: (_) {},
      );
    });
    tearDown(() => desktopFilesForTesting = null);

    Future<({TextEditingController text, List<WindowFile> got})> pumpField(
      WidgetTester tester, {
      bool alsoWithText = false,
    }) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          channel.add(call);
          if (call.method == 'Clipboard.getData') return {'text': 'typed'};
          if (call.method == 'Clipboard.hasStrings') return {'value': true};
          return null;
        },
      );
      final text = TextEditingController();
      final focus = FocusNode();
      final got = <WindowFile>[];
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xFF000000),
          builder: (context, _) => FilePasteArea(
            alsoWithText: alsoWithText,
            onFiles: got.addAll,
            child: EditableText(
              controller: text,
              focusNode: focus,
              style: const TextStyle(),
              cursorColor: const Color(0xFF000000),
              backgroundCursorColor: const Color(0xFF000000),
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      addTearDown(() {
        text.dispose();
        focus.dispose();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });
      return (text: text, got: got);
    }

    Future<void> cmdV(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
    }

    final mac = TargetPlatformVariant.only(TargetPlatform.macOS);

    testWidgets(
      'Cmd+V of files gives them with their paths, the field nothing',
      (tester) async {
        final field = await pumpField(tester);
        calls.next = (
          kind: macPastePaths,
          hasText: false,
          text: '',
          payload: _paths(['/u/a.txt', '/u/b c.pdf']),
        );
        await cmdV(tester);
        expect(field.got.map((file) => file.path), ['/u/a.txt', '/u/b c.pdf']);
        expect(field.text.text, isEmpty);
      },
      variant: mac,
    );

    testWidgets(
      'the files\' own names beside them are not text: the files are given',
      (tester) async {
        final field = await pumpField(tester);
        calls.next = (
          kind: macPastePaths,
          hasText: true,
          text: 'a.txt\rb c.pdf',
          payload: _paths(['/u/a.txt', '/u/b c.pdf']),
        );
        await cmdV(tester);
        expect(field.got, hasLength(2));
        expect(field.text.text, isEmpty);
      },
      variant: mac,
    );

    testWidgets(
      'other text beside files is the field\'s; the files only with alsoWithText',
      (tester) async {
        final without = await pumpField(tester);
        calls.next = (
          kind: macPastePaths,
          hasText: true,
          text: 'a note',
          payload: _paths(['/u/a.txt']),
        );
        await cmdV(tester);
        expect(without.got, isEmpty);
        expect(without.text.text, 'typed');

        final withText = await pumpField(tester, alsoWithText: true);
        await cmdV(tester);
        expect(withText.got.map((file) => file.path), ['/u/a.txt']);
        expect(withText.text.text, 'typed');
      },
      variant: mac,
    );

    testWidgets('a PNG is given as it is, as image.png', (tester) async {
      final field = await pumpField(tester);
      final png = Uint8List.fromList([0x89, 1, 2, 3]);
      calls.next = (kind: macPastePng, hasText: false, text: '', payload: png);
      await cmdV(tester);
      final picture = field.got.single;
      expect(picture.name, 'image.png');
      expect(picture.mimeType, 'image/png');
      expect(picture.path, isNull);
      expect(picture.size, 4);
      expect(await picture.readAsBytes(), png);
      expect(field.text.text, isEmpty);
    }, variant: mac);

    testWidgets('a TIFF is made into a PNG when it is read', (tester) async {
      final field = await pumpField(tester);
      calls.next = (
        kind: macPastePng + 1,
        hasText: false,
        text: '',
        payload: Uint8List.fromList([7, 8]),
      );
      expect(macPasteTiff, macPastePng + 1);
      await cmdV(tester);
      final picture = field.got.single;
      expect(picture.name, 'image.png');
      expect(picture.mimeType, 'image/png');
      expect(picture.size, isNull);
      final bytes = await tester.runAsync(picture.readAsBytes);
      expect(bytes, [0x89, ...'PNG'.codeUnits, 7, 8]);
    }, variant: mac);

    testWidgets(
      'text beside a picture is the field\'s; the picture only with alsoWithText',
      (tester) async {
        final field = await pumpField(tester);
        calls.next = (
          kind: macPastePng,
          hasText: true,
          text: '',
          payload: Uint8List(0),
        );
        await cmdV(tester);
        expect(field.got, isEmpty);
        expect(field.text.text, 'typed');
      },
      variant: mac,
    );

    testWidgets('text alone goes to the field', (tester) async {
      final field = await pumpField(tester);
      calls.next = (
        kind: macPasteNothing,
        hasText: true,
        text: '',
        payload: Uint8List(0),
      );
      await cmdV(tester);
      expect(field.got, isEmpty);
      expect(field.text.text, 'typed');
    }, variant: mac);

    testWidgets(
      'before the plug-in answers nothing is read, the field pastes',
      (tester) async {
        calls.isReady = false;
        final field = await pumpField(tester);
        calls.next = (
          kind: macPastePaths,
          hasText: false,
          text: '',
          payload: _paths(['/u/a.txt']),
        );
        await cmdV(tester);
        expect(calls.reads, 0);
        expect(field.got, isEmpty);
        expect(field.text.text, 'typed');
      },
      variant: mac,
    );

    testWidgets('Ctrl+V and Shift+Insert are no paste on a Mac', (
      tester,
    ) async {
      final field = await pumpField(tester);
      calls.next = (
        kind: macPastePaths,
        hasText: false,
        text: '',
        payload: _paths(['/u/a.txt']),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.insert);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(calls.reads, 0);
      expect(field.got, isEmpty);
    }, variant: mac);
  });
}
