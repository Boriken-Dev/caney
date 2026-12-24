// clipboardFiles off the web: what a paste would give, read from a click with the focus anywhere. These run on every platform.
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

final class _Throwing implements ClipboardReader {
  @override
  ClipContents? read({required bool withText}) => throw StateError('clipboard');
}

final class _Later implements LaterClipboardReader {
  ClipContents? next;
  bool? askedWithText;
  final answers = <Completer<ClipContents?>>[];

  @override
  bool get mayHoldFiles => false;

  @override
  ClipContents? read({required bool withText}) => null;

  @override
  Future<ClipContents?> readLater({required bool withText}) {
    askedWithText = withText;
    final done = Completer<ClipContents?>();
    answers.add(done);
    return done.future;
  }
}

void main() {
  // A button that reads the clipboard as it is pressed, with no FilePasteArea anywhere.
  Future<Future<List<WindowFile>> Function({bool alsoWithText})> pumpButton(
    WidgetTester tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (inside) {
          context = inside;
          return const SizedBox();
        },
      ),
    );
    return ({bool alsoWithText = false}) =>
        clipboardFiles(context, alsoWithText: alsoWithText);
  }

  group('over the stand-ins', () {
    late TestDesktopFiles files;
    setUp(() => files = TestDesktopFiles());
    tearDown(() => files.dispose());

    testWidgets('files on the clipboard are given', (tester) async {
      final read = await pumpButton(tester);
      files.copy(paths: ['/a/x.txt', '/a/y.txt']);
      expect([for (final file in await read()) file.name], ['x.txt', 'y.txt']);
      expect(files.clipboardReads, 1);
    });

    testWidgets('a picture is image.png', (tester) async {
      final read = await pumpButton(tester);
      files.copy(picture: Uint8List.fromList([7]));
      final got = await read();
      expect(got.single.name, 'image.png');
      expect(await got.single.readAsBytes(), [7]);
    });

    testWidgets('text alone, or nothing, gives none', (tester) async {
      final read = await pumpButton(tester);
      files.copy(text: 'words');
      expect(await read(), isEmpty);
      files.copy();
      expect(await read(), isEmpty);
    });

    testWidgets('text beside a picture gives it only with alsoWithText', (
      tester,
    ) async {
      final read = await pumpButton(tester);
      files.copy(text: 'cells', picture: Uint8List.fromList([7]));
      expect(await read(), isEmpty);
      expect((await read(alsoWithText: true)).single.name, 'image.png');
    });

    testWidgets('a clipboard another program holds gives none', (tester) async {
      final read = await pumpButton(tester);
      files
        ..copy(paths: ['/a/x.txt'])
        ..clipboardHeld = true;
      expect(await read(), isEmpty);
    });
  });

  testWidgets(
    'a clipboard that cannot be read is reported and gives none, never thrown',
    (tester) async {
      desktopFilesForTesting = DesktopFiles(
        drops: _Drops(),
        clipboard: _Throwing(),
        say: (_) {},
      );
      addTearDown(() => desktopFilesForTesting = null);
      final read = await pumpButton(tester);
      expect(await read(), isEmpty);
      expect(tester.takeException(), isStateError);
    },
  );

  testWidgets('a clipboard that answers later is waited for', (tester) async {
    final later = _Later();
    desktopFilesForTesting = DesktopFiles(
      drops: _Drops(),
      clipboard: later,
      say: (_) {},
    );
    addTearDown(() => desktopFilesForTesting = null);
    final read = await pumpButton(tester);
    final answer = read(alsoWithText: true);
    expect(later.askedWithText, isTrue);
    later.answers.single.complete((
      hasText: false,
      hasFiles: true,
      files: [_File('a.png')],
    ));
    expect([for (final file in await answer) file.name], ['a.png']);
    final none = read();
    later.answers.last.complete(null);
    expect(await none, isEmpty);
  });
}
