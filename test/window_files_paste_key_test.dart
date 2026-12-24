// The paste key reaches a FilePasteArea before a field inside it that handles the key itself: these run on every platform.
@TestOn('vm')
library;

import 'dart:async';

import 'package:caney/src/files/desktop_hub.dart';
import 'package:caney/src/files/listen_io.dart';
import 'package:caney/testing.dart';
import 'package:caney/window_files.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final class _File implements WindowFile {
  _File(this.name);
  @override
  final String name;
  @override
  String? get mimeType => null;
  @override
  int? get size => 0;
  @override
  String? get path => null;
  @override
  Future<Uint8List> readAsBytes() async => Uint8List(0);
}

final class _Drops implements DropSystem {
  @override
  int windowOf(int viewId) => 100 + viewId;
  @override
  bool onWindowThread(int window) => true;
  @override
  int register(int window, DropSink sink) => 0;
  @override
  String failure(int result) => 'failed $result';
  @override
  void revoke(int window) {}
  @override
  Offset toView(int window, int x, int y) => Offset(x.toDouble(), y.toDouble());
}

// A clipboard that answers later, as Linux's does.
final class _LaterClipboard implements LaterClipboardReader {
  ClipContents? next;
  final _answers = <Completer<ClipContents?>>[];

  void answer() {
    for (final done in _answers) {
      done.complete(next);
    }
    _answers.clear();
  }

  @override
  bool get mayHoldFiles => true;

  @override
  ClipContents? read({required bool withText}) => null;

  @override
  Future<ClipContents?> readLater({required bool withText}) {
    final done = Completer<ClipContents?>();
    _answers.add(done);
    return done.future;
  }
}

void main() {
  late TestDesktopFiles files;

  setUp(() => files = TestDesktopFiles());
  tearDown(() => files.dispose());

  // A field whose own key handler takes Ctrl+V and pastes "own", inside [areas] areas (the outer one first).
  Future<({TextEditingController text, FocusNode focus, List<String> log})>
  pumpField(
    WidgetTester tester, {
    int areas = 1,
    bool alsoWithText = false,
    bool fieldInside = true,
  }) async {
    final text = TextEditingController();
    final focus = FocusNode(
      onKeyEvent: (node, event) {
        final keys = HardwareKeyboard.instance;
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.keyV &&
            keys.isControlPressed) {
          text.text += 'own';
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    );
    addTearDown(text.dispose);
    addTearDown(focus.dispose);
    final log = <String>[];
    Widget field = EditableText(
      controller: text,
      focusNode: focus,
      style: const TextStyle(),
      cursorColor: const Color(0xFF000000),
      backgroundCursorColor: const Color(0xFF000000),
    );
    Widget inside = fieldInside ? field : const SizedBox();
    for (var at = areas; at >= 1; at--) {
      final name = at == areas ? 'inner' : 'outer';
      inside = FilePasteArea(
        alsoWithText: alsoWithText,
        onFiles: (got) => log.add('$name ${got.map((f) => f.name).join(',')}'),
        child: inside,
      );
    }
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        builder: (context, _) =>
            Column(children: [if (areas > 0) inside, if (!fieldInside) field]),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    return (text: text, focus: focus, log: log);
  }

  Future<void> ctrlV(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  testWidgets(
    'files alone go to the area, and the field\'s own handler never sees the key',
    (tester) async {
      final field = await pumpField(tester);
      files.copy(paths: ['a.png']);
      await ctrlV(tester);
      expect(field.log, ['inner a.png']);
      expect(field.text.text, isEmpty);
    },
  );

  testWidgets('text alone goes to the field\'s own handler', (tester) async {
    final field = await pumpField(tester);
    files.copy(text: 'typed');
    await ctrlV(tester);
    expect(field.log, isEmpty);
    expect(field.text.text, 'own');
  });

  testWidgets(
    'text and a picture: the field gets the key, the area the picture with alsoWithText',
    (tester) async {
      final field = await pumpField(tester, alsoWithText: true);
      files.copy(text: 'typed', picture: Uint8List.fromList([1]));
      await ctrlV(tester);
      expect(field.log, ['inner image.png']);
      expect(field.text.text, 'own');
    },
  );

  testWidgets('two areas nested: the inner one alone gets the files', (
    tester,
  ) async {
    final field = await pumpField(tester, areas: 2);
    files.copy(paths: ['a.png']);
    await ctrlV(tester);
    expect(field.log, ['inner a.png']);
    expect(files.clipboardReads, 1);
    expect(field.text.text, isEmpty);
  });

  testWidgets('an area without the focus hears nothing', (tester) async {
    final field = await pumpField(tester, fieldInside: false);
    files.copy(paths: ['a.png']);
    await ctrlV(tester);
    expect(field.log, isEmpty);
    expect(files.clipboardReads, 0);
    expect(field.text.text, 'own');
  });

  testWidgets('an area that is gone leaves no handler behind', (tester) async {
    final field = await pumpField(tester);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        builder: (context, _) => EditableText(
          controller: field.text,
          focusNode: field.focus,
          style: const TextStyle(),
          cursorColor: const Color(0xFF000000),
          backgroundCursorColor: const Color(0xFF000000),
        ),
      ),
    );
    field.focus.requestFocus();
    await tester.pump();
    files.copy(paths: ['a.png']);
    await ctrlV(tester);
    expect(files.clipboardReads, 0);
    expect(field.log, isEmpty);
    expect(field.text.text, 'own');
  });

  testWidgets(
    'a clipboard that answers later: the key is held from the field and its files reach the area',
    (tester) async {
      final later = _LaterClipboard();
      files.dispose();
      addTearDown(() => desktopFilesForTesting = null);
      desktopFilesForTesting = DesktopFiles(
        drops: _Drops(),
        clipboard: later,
        say: (_) {},
      );
      final field = await pumpField(tester);
      later.next = (hasText: false, hasFiles: true, files: [_File('a.png')]);
      await ctrlV(tester);
      expect(field.text.text, isEmpty);
      later.answer();
      await tester.pump();
      expect(field.log, ['inner a.png']);
      expect(field.text.text, isEmpty);
    },
  );

  // Text beside a picture: the area takes neither, so the held key is the field's after all.
  Future<({TextEditingController text, FocusNode focus, List<String> log})>
  heldForTheField(WidgetTester tester, _LaterClipboard later) {
    files.dispose();
    addTearDown(() => desktopFilesForTesting = null);
    desktopFilesForTesting = DesktopFiles(
      drops: _Drops(),
      clipboard: later,
      say: (_) {},
    );
    later.next = (hasText: true, hasFiles: true, files: const []);
    return pumpField(tester);
  }

  testWidgets(
    'a held key that is the field\'s after all goes to its own handler while the modifiers are down',
    (tester) async {
      final later = _LaterClipboard();
      final field = await heldForTheField(tester, later);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyV);
      expect(field.text.text, isEmpty);
      later.answer();
      await tester.pump();
      expect(field.text.text, 'own');
      expect(field.log, isEmpty);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(field.text.text, 'own');
    },
  );

  testWidgets(
    'and with the modifiers let go no handler takes it for the letter alone: the field pastes',
    (tester) async {
      final later = _LaterClipboard();
      final field = await heldForTheField(tester, later);
      final letters = <LogicalKeyboardKey>[];
      final own = field.focus.onKeyEvent!;
      field.focus.onKeyEvent = (node, event) {
        letters.add(event.logicalKey);
        return own(node, event);
      };
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => switch (call.method) {
          'Clipboard.getData' => {'text': 'pasted'},
          'Clipboard.hasStrings' => {'value': true},
          _ => null,
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await ctrlV(tester);
      letters.clear();
      later.answer();
      await tester.pump();
      await tester.pump();
      expect(letters, isEmpty);
      expect(field.text.text, 'pasted');
    },
  );
}
