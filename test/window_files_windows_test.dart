// What a Windows app does with files dropped, through stand-ins for the Win32 calls: these run on every platform.
@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:caney/src/files/hdrop.dart';
import 'package:caney/src/files/listen_io.dart';
import 'package:caney/src/files/windows_hub.dart';
import 'package:caney/window_files.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

// A DROPFILES block: its 20-byte header, then the names, each ended by a zero, and one more zero.
Uint8List _block(List<String> names, {bool wide = true}) {
  final out = BytesBuilder();
  final header = ByteData(20)
    ..setUint32(0, 20, Endian.little)
    ..setUint32(16, wide ? 1 : 0, Endian.little);
  out.add(header.buffer.asUint8List());
  for (final name in [...names, '']) {
    if (wide) {
      final units = ByteData((name.length + 1) * 2);
      for (var at = 0; at < name.length; at++) {
        units.setUint16(at * 2, name.codeUnitAt(at), Endian.little);
      }
      out.add(units.buffer.asUint8List());
    } else {
      out
        ..add(name.codeUnits)
        ..addByte(0);
    }
  }
  return out.toBytes();
}

final class _Data implements DropData {
  _Data(this.paths);
  @override
  final List<String> paths;
  @override
  bool get hasFiles => paths.isNotEmpty;
}

final class _System implements DropSystem {
  final registered = <int, DropSink>{};
  final calls = <String>[];
  final taken = <int>{};
  bool sameThread = true;

  @override
  int windowOf(int viewId) => 100 + viewId;

  @override
  bool onWindowThread(int window) => sameThread;

  @override
  int register(int window, DropSink sink) {
    calls.add('register $window');
    if (taken.contains(window)) return dragDropAlreadyRegistered;
    registered[window] = sink;
    return 0;
  }

  @override
  void revoke(int window) {
    calls.add('revoke $window');
    registered.remove(window);
  }

  // The stand-in's screen is the view at a scale of 1.
  @override
  Offset toView(int window, int x, int y) => Offset(x.toDouble(), y.toDouble());

  // What the window procedure does as the window is destroyed: the system lets go first, then the sink is told.
  void destroy(int window) {
    final sink = registered.remove(window);
    calls.add('destroyed $window');
    sink?.closing();
  }
}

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

void main() {
  group('a CF_HDROP block', () {
    test('gives its paths, long ones and names outside ASCII included', () {
      final long =
          'C:\\${List.filled(40, 'folder name').join('\\')}\\a file.txt';
      expect(long.length, greaterThan(260));
      final names = [
        r'C:\a.txt',
        r'D:\Ñandú\日本語 ✓.pdf',
        long,
        r'\\server\share\x 😀.png',
      ];
      expect(dropFilesOf(_block(names)), names);
    });

    test('of narrow names is read with the decoder given', () {
      expect(
        dropFilesOf(
          _block([r'C:\a.txt', r'C:\b c.txt'], wide: false),
          narrow: (bytes) => String.fromCharCodes(bytes),
        ),
        [r'C:\a.txt', r'C:\b c.txt'],
      );
    });

    test(
      'that is cut short or empty gives what it holds, never past its end',
      () {
        final whole = _block([r'C:\one.txt', r'C:\two.txt']);
        expect(dropFilesOf(whole.sublist(0, whole.length - 4)), [
          r'C:\one.txt',
          r'C:\two.txt',
        ]);
        expect(dropFilesOf(whole.sublist(0, 20 + 8)), [r'C:\o']);
        expect(dropFilesOf(_block([])), isEmpty);
        expect(dropFilesOf(Uint8List(8)), isEmpty);
        final pastEnd = Uint8List.fromList(whole)
          ..buffer.asByteData().setUint32(0, 9999, Endian.little);
        expect(dropFilesOf(pastEnd), isEmpty);
      },
    );
  });

  group('a point of the screen', () {
    test('is the view\'s logical point at the window\'s scale', () {
      expect(
        viewPointOf(x: 500, y: 300, clientX: 100, clientY: 50, dpi: 96),
        const Offset(400, 250),
      );
      expect(
        viewPointOf(x: 500, y: 300, clientX: 100, clientY: 50, dpi: 144),
        Offset(400 / 1.5, 250 / 1.5),
      );
      expect(
        viewPointOf(x: 500, y: 300, clientX: 100, clientY: 50, dpi: 192),
        const Offset(200, 125),
      );
    });

    test(
      'follows a window moved to a screen of another scale, left of the first',
      () {
        expect(
          viewPointOf(x: -1800, y: 120, clientX: -1920, clientY: 0, dpi: 120),
          const Offset(96, 96),
        );
      },
    );

    test('with no scale is read at 96', () {
      expect(
        viewPointOf(x: 10, y: 10, clientX: 0, clientY: 0, dpi: 0),
        const Offset(10, 10),
      );
    });
  });

  group('drops', () {
    late _System system;
    late WindowsFiles files;
    final said = <String>[];

    setUp(() {
      said.clear();
      system = _System();
      files = WindowsFiles(
        drops: system,
        say: said.add,
        filesOf: (paths) => [for (final path in paths) _File(path)],
      );
      windowsFilesForTesting = files;
    });
    tearDown(() => windowsFilesForTesting = null);

    Widget areas({
      required List<String> log,
      bool inner = true,
      bool outer = true,
      bool hideInner = false,
    }) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: outer
            ? FileDropArea(
                onFiles: (got) =>
                    log.add('outer ${got.map((f) => f.name).join(',')}'),
                builder: (context, over, child) {
                  log.add('outer over $over');
                  return child;
                },
                child: SizedBox(
                  width: 300,
                  height: 300,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: inner
                        ? Offstage(
                            offstage: hideInner,
                            child: FileDropArea(
                              onFiles: (got) => log.add(
                                'inner ${got.map((f) => f.name).join(',')}',
                              ),
                              builder: (context, over, child) {
                                log.add('inner over $over');
                                return child;
                              },
                              child: const SizedBox(width: 100, height: 100),
                            ),
                          )
                        : const SizedBox(),
                  ),
                ),
              )
            : const SizedBox(),
      ),
    );

    int window(WidgetTester tester) => 100 + tester.view.viewId;

    testWidgets(
      'registers once for the window, and lets go with the last area',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        expect(system.calls, ['register ${window(tester)}']);
        await tester.pumpWidget(areas(log: log, inner: false));
        expect(system.calls, ['register ${window(tester)}']);
        await tester.pumpWidget(areas(log: log, inner: false, outer: false));
        expect(system.calls, [
          'register ${window(tester)}',
          'revoke ${window(tester)}',
        ]);
        await tester.pumpWidget(areas(log: log));
        expect(system.calls.last, 'register ${window(tester)}');
      },
    );

    testWidgets(
      'the point decides: the innermost area there takes the drop, once',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        final sink = system.registered[window(tester)]!;
        log.clear();
        expect(
          sink.enter(_Data([r'C:\a.txt']), 50, 50, dropEffectCopy | 2),
          dropEffectCopy,
        );
        await tester.pump();
        expect(log, ['inner over true']);
        log.clear();
        expect(sink.over(200, 200, dropEffectCopy), dropEffectCopy);
        await tester.pump();
        expect(log, unorderedEquals(['inner over false', 'outer over true']));
        log.clear();
        expect(sink.over(50, 50, dropEffectCopy), dropEffectCopy);
        expect(
          sink.drop(_Data([r'C:\a.txt', r'C:\b.txt']), 50, 50, dropEffectCopy),
          dropEffectCopy,
        );
        await tester.pump();
        expect(log.where((line) => !line.contains('over')), [
          r'inner C:\a.txt,C:\b.txt',
        ]);
        expect(log.last, isNot(contains('true')));
      },
    );

    testWidgets(
      'outside every area, or with no files, the effect is none and nothing is told',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        final sink = system.registered[window(tester)]!;
        log.clear();
        expect(
          sink.enter(_Data([r'C:\a.txt']), 500, 500, dropEffectCopy),
          dropEffectNone,
        );
        expect(
          sink.drop(_Data([r'C:\a.txt']), 500, 500, dropEffectCopy),
          dropEffectNone,
        );
        expect(sink.enter(_Data([]), 50, 50, dropEffectCopy), dropEffectNone);
        expect(sink.over(50, 50, dropEffectCopy), dropEffectNone);
        expect(sink.drop(_Data([]), 50, 50, dropEffectCopy), dropEffectNone);
        await tester.pump();
        expect(log, isEmpty);
      },
    );

    testWidgets(
      'only what the source allows: a source that does not copy gets none',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        final sink = system.registered[window(tester)]!;
        log.clear();
        expect(sink.enter(_Data([r'C:\a.txt']), 50, 50, 2), dropEffectNone);
        expect(sink.drop(_Data([r'C:\a.txt']), 50, 50, 2 | 4), dropEffectNone);
        await tester.pump();
        expect(log, isEmpty);
      },
    );

    testWidgets('leaving tells the area it is no longer over', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(areas(log: log));
      final sink = system.registered[window(tester)]!;
      sink.enter(_Data([r'C:\a.txt']), 50, 50, dropEffectCopy);
      await tester.pump();
      log.clear();
      sink.leave();
      await tester.pump();
      expect(log, ['inner over false']);
    });

    testWidgets('a hidden area takes nothing: the one under it does', (
      tester,
    ) async {
      final log = <String>[];
      await tester.pumpWidget(areas(log: log, hideInner: true));
      final sink = system.registered[window(tester)]!;
      log.clear();
      expect(
        sink.drop(_Data([r'C:\a.txt']), 50, 50, dropEffectCopy),
        dropEffectCopy,
      );
      expect(log.where((line) => !line.contains('over')), [r'outer C:\a.txt']);
    });

    testWidgets(
      'a window that has a target already is left alone and said once',
      (tester) async {
        system.taken.add(window(tester));
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        await tester.pumpWidget(areas(log: log, inner: false, outer: false));
        await tester.pumpWidget(areas(log: log));
        expect(
          system.calls.where((call) => call.startsWith('revoke')),
          isEmpty,
        );
        expect(said, hasLength(1));
        expect(said.single, contains('another'));
      },
    );

    testWidgets(
      'a window whose thread is not Dart\'s is refused once, in a sentence',
      (tester) async {
        system.sameThread = false;
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        await tester.pumpWidget(areas(log: log, inner: false, outer: false));
        await tester.pumpWidget(areas(log: log));
        expect(system.calls, isEmpty);
        expect(said, hasLength(1));
        expect(said.single, contains('thread'));
      },
    );

    testWidgets(
      'the window closing during a drag tells the area, and nothing is revoked twice',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        final sink = system.registered[window(tester)]!;
        sink.enter(_Data([r'C:\a.txt']), 50, 50, dropEffectCopy);
        await tester.pump();
        log.clear();
        system.destroy(window(tester));
        await tester.pump();
        expect(log, ['inner over false']);
        await tester.pumpWidget(areas(log: log, inner: false, outer: false));
        expect(system.calls, [
          'register ${window(tester)}',
          'destroyed ${window(tester)}',
        ]);
      },
    );

    testWidgets(
      'an area that goes during a drag is not told, and the next drag is fine',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log: log));
        final sink = system.registered[window(tester)]!;
        sink.enter(_Data([r'C:\a.txt']), 50, 50, dropEffectCopy);
        await tester.pumpWidget(areas(log: log, inner: false));
        log.clear();
        expect(
          sink.drop(_Data([r'C:\a.txt']), 50, 50, dropEffectCopy),
          dropEffectCopy,
        );
        expect(log.where((line) => !line.contains('over')), [
          r'outer C:\a.txt',
        ]);
      },
    );

    testWidgets('an area set to take nothing lets go, and its over is false', (
      tester,
    ) async {
      final log = <String>[];
      Widget one(bool enabled) => Directionality(
        textDirection: TextDirection.ltr,
        child: FileDropArea(
          enabled: enabled,
          onFiles: (got) => log.add('got'),
          builder: (context, over, child) {
            log.add('over $over');
            return child;
          },
          child: const SizedBox.expand(),
        ),
      );
      await tester.pumpWidget(one(true));
      system.registered[window(tester)]!.enter(
        _Data([r'C:\a.txt']),
        5,
        5,
        dropEffectCopy,
      );
      await tester.pump();
      log.clear();
      await tester.pumpWidget(one(false));
      expect(log, ['over false']);
      expect(system.calls.last, 'revoke ${window(tester)}');
    });

    testWidgets(
      'an app\'s error in onFiles reaches the caller, not the area\'s state',
      (tester) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: FileDropArea(
              onFiles: (_) => throw StateError('the app'),
              child: const SizedBox.expand(),
            ),
          ),
        );
        final sink = system.registered[window(tester)]!;
        expect(
          () => sink.drop(_Data([r'C:\a.txt']), 5, 5, dropEffectCopy),
          throwsStateError,
        );
        expect(
          sink.enter(_Data([r'C:\a.txt']), 5, 5, dropEffectCopy),
          dropEffectCopy,
        );
      },
    );
  });
}
