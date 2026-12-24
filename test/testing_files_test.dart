// TestDesktopFiles, as an app's widget test uses it: drops and pastes through the app's areas, nothing of the system.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:caney/testing.dart';
import 'package:caney/window_files.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late TestDesktopFiles files;

  setUp(() => files = TestDesktopFiles());
  tearDown(() => files.dispose());

  group('a drop', () {
    // An outer area 300 square with an inner one 100 square at its top left, which may be hidden.
    Widget areas(List<String> log, {bool hideInner = false}) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: FileDropArea(
          onFiles: (got) =>
              log.add('outer ${got.map((f) => f.name).join(',')}'),
          builder: (context, over, child) {
            if (over) log.add('outer over');
            return child;
          },
          child: SizedBox(
            width: 300,
            height: 300,
            child: Align(
              alignment: Alignment.topLeft,
              child: Offstage(
                offstage: hideInner,
                child: FileDropArea(
                  onFiles: (got) =>
                      log.add('inner ${got.map((f) => f.name).join(',')}'),
                  builder: (context, over, child) {
                    if (over) log.add('inner over');
                    return child;
                  },
                  child: const SizedBox(width: 100, height: 100),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    testWidgets('goes to the innermost area at the point', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(areas(log));
      expect(files.listening(), isTrue);
      expect(files.drop(['/a/x.txt'], const Offset(50, 50)), isTrue);
      expect(files.drop(['/a/y.txt'], const Offset(200.5, 200.5)), isTrue);
      expect(files.drop(['/a/z.txt'], const Offset(400, 400)), isFalse);
      expect(log, ['inner x.txt', 'outer y.txt']);
    });

    testWidgets('over and leave tell the area under the point', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(areas(log));
      expect(files.over(['/a/x.txt'], const Offset(50, 50)), isTrue);
      await tester.pump();
      expect(log, ['inner over']);
      expect(files.over(['/a/x.txt'], const Offset(200, 200)), isTrue);
      await tester.pump();
      expect(log, ['inner over', 'outer over']);
      files.leave();
      await tester.pump();
      expect(log, ['inner over', 'outer over']);
    });

    testWidgets(
      'a hidden area takes nothing, and a move-only source is refused',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log, hideInner: true));
        expect(
          files.drop(['/a/x.txt'], const Offset(50, 50), copyAllowed: false),
          isFalse,
        );
        expect(files.drop(['/a/x.txt'], const Offset(50, 50)), isTrue);
        expect(log, ['outer x.txt']);
      },
    );

    testWidgets('no area, no listening', (tester) async {
      await tester.pumpWidget(const SizedBox());
      expect(files.listening(), isFalse);
      expect(files.drop(['/a/x.txt'], Offset.zero), isFalse);
    });

    testWidgets('a file dropped is the file at its path', (tester) async {
      final folder = Directory.systemTemp.createTempSync('caney_test_files');
      addTearDown(() => folder.deleteSync(recursive: true));
      final file = File('${folder.path}${Platform.pathSeparator}note.txt')
        ..writeAsStringSync('hello');
      final got = <WindowFile>[];
      await tester.pumpWidget(
        FileDropArea(onFiles: got.addAll, child: const SizedBox.expand()),
      );
      expect(files.drop([file.path], const Offset(10, 10)), isTrue);
      expect(got.single.name, 'note.txt');
      expect(got.single.path, file.path);
      expect(got.single.size, 5);
    });
  });

  group('a paste', () {
    Future<
      ({TextEditingController text, List<String> log, List<WindowFile> got})
    >
    pumpField(WidgetTester tester, {bool alsoWithText = false}) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData'
            ? {'text': 'typed'}
            : call.method == 'Clipboard.hasStrings'
            ? {'value': true}
            : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final text = TextEditingController();
      final focus = FocusNode();
      addTearDown(text.dispose);
      addTearDown(focus.dispose);
      final log = <String>[];
      final got = <WindowFile>[];
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xFF000000),
          builder: (context, _) => FilePasteArea(
            alsoWithText: alsoWithText,
            onFiles: (given) {
              got.addAll(given);
              log.addAll(given.map((f) => f.name));
            },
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
      return (text: text, log: log, got: got);
    }

    Future<void> ctrlV(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    testWidgets('of paths gives the files, and the field nothing', (
      tester,
    ) async {
      final field = await pumpField(tester);
      files.copy(paths: ['/a/x.txt', '/a/y.txt']);
      await ctrlV(tester);
      expect(field.log, ['x.txt', 'y.txt']);
      expect(field.text.text, isEmpty);
      expect(files.clipboardReads, 1);
    });

    testWidgets('of a picture gives image.png with its bytes', (tester) async {
      final field = await pumpField(tester);
      files.copy(picture: Uint8List.fromList([1, 2, 3]));
      await ctrlV(tester);
      final picture = field.got.single;
      expect(picture.name, 'image.png');
      expect(picture.mimeType, 'image/png');
      expect(picture.path, isNull);
      expect(await picture.readAsBytes(), [1, 2, 3]);
    });

    testWidgets('of text alone is the field\'s', (tester) async {
      final field = await pumpField(tester);
      files.copy(text: 'typed');
      await ctrlV(tester);
      expect(field.log, isEmpty);
      expect(field.text.text, 'typed');
    });

    testWidgets('of text and a picture gives the picture with alsoWithText', (
      tester,
    ) async {
      final field = await pumpField(tester, alsoWithText: true);
      files.copy(text: 'typed', picture: Uint8List.fromList([1]));
      await ctrlV(tester);
      expect(field.log, ['image.png']);
      expect(field.text.text, 'typed');
    });

    testWidgets('while another program holds the clipboard is the field\'s', (
      tester,
    ) async {
      final field = await pumpField(tester);
      files
        ..copy(paths: ['/a/x.txt'])
        ..clipboardHeld = true;
      await ctrlV(tester);
      expect(field.log, isEmpty);
      expect(field.text.text, 'typed');
    });

    testWidgets('is Cmd+V on a Mac', (tester) async {
      files.dispose();
      files = TestDesktopFiles();
      final field = await pumpField(tester);
      files.copy(paths: ['/a/x.txt']);
      await ctrlV(tester);
      expect(field.log, isEmpty);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(field.log, ['x.txt']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  });

  test('one at a time', () {
    expect(TestDesktopFiles.new, throwsStateError);
  });

  group('a clipboard that answers late', () {
    setUp(() {
      files.dispose();
      files = TestDesktopFiles(answersLate: true);
    });

    // A field that writes 'key' when its own handler gets Ctrl+V, and whether V was down as the files came.
    Future<List<String>> pumpArea(
      WidgetTester tester, {
      bool alsoWithText = false,
    }) async {
      final log = <String>[];
      final focus = FocusNode(
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.keyV) {
            log.add('key');
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
      );
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        FilePasteArea(
          alsoWithText: alsoWithText,
          onFiles: (got) {
            final down = HardwareKeyboard.instance.isLogicalKeyPressed(
              LogicalKeyboardKey.keyV,
            );
            log.add(
              '${got.map((f) => f.name).join(',')} with V ${down ? 'down' : 'up'}',
            );
            scheduleMicrotask(() => log.add('next turn'));
          },
          child: Focus(focusNode: focus, child: const SizedBox()),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      return log;
    }

    testWidgets(
      'gives the files, then the key to the field in the same turn, the key let go by then',
      (tester) async {
        final log = await pumpArea(tester, alsoWithText: true);
        files.copy(paths: ['a.png'], text: 'words');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.pump();
        expect(log, isEmpty);
        files.answer();
        await tester.pump();
        expect(log, ['a.png with V up', 'key', 'next turn']);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      },
    );

    testWidgets('keeps the key from the field for files alone', (tester) async {
      final log = await pumpArea(tester);
      files.copy(paths: ['a.png']);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyV);
      // What is copied after the key is not this paste's.
      files.copy(paths: ['b.png']);
      files.answer();
      await tester.pump();
      expect(log, ['a.png with V down', 'next turn']);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });

    testWidgets('lets the key of a paste of text go on at once', (
      tester,
    ) async {
      final log = await pumpArea(tester);
      files.copy(text: 'words');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(log, ['key']);
      expect(files.clipboardReads, 0);
      expect(files.answer, throwsStateError);
    });

    testWidgets('keeps clipboardFiles waiting', (tester) async {
      await pumpArea(tester);
      files.copy(paths: ['a.png']);
      List<WindowFile>? got;
      unawaited(
        clipboardFiles(tester.element(find.byType(FilePasteArea)))
            .then((files) => got = files),
      );
      await tester.pump();
      expect(got, isNull);
      files.answer();
      await tester.pump();
      expect(got!.map((f) => f.name), ['a.png']);
    });
  });
}
