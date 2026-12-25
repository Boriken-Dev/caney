// What a Linux app does with files dropped and pasted, through stand-ins for GTK: these run on every platform.
@TestOn('vm')
library;

import 'dart:convert';

import 'package:caney/src/files/desktop_hub.dart';
import 'package:caney/src/files/linux_files.dart';
import 'package:caney/src/files/listen_io.dart';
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

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

Uint8List? _fakePng(Uint8List picture) =>
    Uint8List.fromList([0x89, ...'PNG'.codeUnits, ...picture]);

const _context = 900, _other = 901;

final class _Gtk implements LinuxGtk {
  final log = <String>[];
  bool mainThread = true;
  int listenAnswer = linuxListening;
  final views = <int, LinuxDragEvents>{};
  List<String> dragTargets = const ['text/uri-list'];
  int dragActions = gdkActionCopy | gdkActionMove;
  void Function()? clipboardChanged;

  /// What the clipboard offers, and holds by target; a target missing from [clipboard] answers null.
  List<String> clipboardTargets = const [];
  final clipboard = <String, Uint8List>{};

  /// Whether reads wait for [answerReads].
  bool holdReads = false;
  final _held = <void Function()>[];
  final reads = <String>[];

  void answerReads() {
    final held = _held.toList();
    _held.clear();
    for (final answer in held) {
      answer();
    }
  }

  @override
  bool get onMainThread => mainThread;

  @override
  int viewOf(int viewId) => 5000 + viewId;

  @override
  int listen(int view, LinuxDragEvents events) {
    log.add('listen $view');
    if (listenAnswer == linuxListening) views[view] = events;
    return listenAnswer;
  }

  @override
  void stop(int view) {
    log.add('stop $view');
    views.remove(view);
  }

  @override
  List<String> targets(int context) => dragTargets;

  @override
  int actions(int context) => dragActions;

  @override
  void askDragData(int view, int context, int time) =>
      log.add('ask $context $time');

  @override
  void status(int context, int action, int time) =>
      log.add('status $context $action $time');

  @override
  void finish(int context, bool success, int time) =>
      log.add('finish $context $success $time');

  @override
  void watchClipboard(void Function() changed) => clipboardChanged = changed;

  @override
  void readClipboardTargets(void Function(List<String>? targets) answer) {
    reads.add('TARGETS');
    void give() => answer(clipboardTargets);
    holdReads ? _held.add(give) : give();
  }

  @override
  void readClipboard(String target, void Function(Uint8List? data) answer) {
    reads.add(target);
    void give() => answer(clipboard[target]);
    holdReads ? _held.add(give) : give();
  }

  @override
  Uint8List? Function(Uint8List picture) get pngOf => _fakePng;
}

void main() {
  group('text/uri-list', () {
    List<String> paths(String text, {String host = 'here'}) =>
        linuxPathsOfUriList(_bytes(text), hostName: host);

    test('file addresses, percent-encoded, one a line, comments left out', () {
      expect(
        paths(
          '# a comment\r\nfile:///home/a/x%20y.txt\r\nfile:///home/a/%C3%91and%C3%BA%20%E6%97%A5.txt\r\n',
        ),
        ['/home/a/x y.txt', '/home/a/Ñandú 日.txt'],
      );
      expect(paths('file:///a\nfile:///b'), ['/a', '/b']);
      expect(paths('file:/single/slash'), ['/single/slash']);
    });

    test('of this machine only: no host, localhost or its own name', () {
      expect(paths('file://localhost/a\nfile://here/b\nfile://there/c'), [
        '/a',
        '/b',
      ]);
    });

    test('what is no local file is left out', () {
      expect(
        paths(
          'https://example.com/a\nmailto:x@y\nfile:///a%2Fb\nfile:///a%00b\nfile:///a#b\nfile://\nsmb://s/x',
        ),
        isEmpty,
      );
      expect(paths(''), isEmpty);
    });

    test('a name that is not UTF-8 has U+FFFD in place of each bad byte', () {
      expect(paths('file:///tmp/caf%E9.txt'), ['/tmp/caf\uFFFD.txt']);
    });

    test('x-special/gnome-copied-files: an action, then the addresses', () {
      expect(
        linuxPathsOfCopiedFiles(
          _bytes('copy\nfile:///a/b.txt\nfile:///a/c%20d'),
          hostName: 'here',
        ),
        ['/a/b.txt', '/a/c d'],
      );
      expect(
        linuxPathsOfCopiedFiles(_bytes('cut\nfile:///x'), hostName: 'here'),
        ['/x'],
      );
      expect(
        linuxPathsOfCopiedFiles(_bytes('copy'), hostName: 'here'),
        isEmpty,
      );
    });
  });

  group('drops', () {
    late _Gtk gtk;
    late LinuxDropSystem system;
    final said = <String>[];

    setUp(() {
      said.clear();
      gtk = _Gtk();
      system = LinuxDropSystem(gtk, hostName: 'here', say: said.add);
      desktopFilesForTesting = DesktopFiles(
        drops: system,
        clipboard: LinuxClipboard(gtk, filesOf: _filesOf, hostName: 'here'),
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

    int viewOf(WidgetTester tester) => 5000 + tester.view.viewId;
    LinuxDragEvents events(WidgetTester tester) => gtk.views[viewOf(tester)]!;
    List<String> gtkSaid() =>
        gtk.log.where((line) => !line.startsWith('listen')).toList();

    testWidgets('listens on the view once, and stops with the last area', (
      tester,
    ) async {
      final log = <String>[];
      await tester.pumpWidget(areas(log));
      expect(gtk.log, ['listen ${viewOf(tester)}']);
      await tester.pumpWidget(areas(log, shown: false));
      expect(gtk.log, ['listen ${viewOf(tester)}', 'stop ${viewOf(tester)}']);
    });

    testWidgets(
      'the addresses are read at the first motion; the answer waits for them, and the innermost area takes the drop once',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log));
        final drag = events(tester);
        gtk.log.clear();
        log.clear();
        drag.motion(_context, 40, 40, 10);
        expect(gtk.log, ['ask $_context 10']);
        drag.motion(_context, 50, 50, 11);
        expect(gtk.log, ['ask $_context 10']);
        drag.received(
          _context,
          _bytes('file:///a.txt\r\nfile:///b%20c.txt'),
          12,
        );
        expect(gtk.log.last, 'status $_context $gdkActionCopy 11');
        await tester.pump();
        expect(log, ['inner over true']);
        log.clear();
        drag.motion(_context, 200, 50, 13);
        expect(gtk.log.last, 'status $_context $gdkActionCopy 13');
        await tester.pump();
        expect(log, unorderedEquals(['inner over false', 'outer over true']));
        drag.motion(_context, 500, 500, 14);
        expect(gtk.log.last, 'status $_context 0 14');
        drag.motion(_context, 50, 50, 15);
        log.clear();
        // GTK tells a leave before the drop.
        drag.leave(_context, 16);
        drag.drop(_context, 50, 50, 17);
        expect(gtk.log.last, 'finish $_context true 17');
        await tester.pump();
        expect(log.where((line) => !line.contains('over')), [
          'inner /a.txt,/b c.txt',
        ]);
        expect(log.last, isNot(contains('true')));
        expect(gtk.log.where((line) => line.startsWith('ask')), hasLength(1));
      },
    );

    testWidgets(
      'leaving tells the area; coming back asks for the addresses again and enters when they come',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log));
        final drag = events(tester);
        drag.motion(_context, 50, 50, 1);
        drag.received(_context, _bytes('file:///a'), 2);
        await tester.pump();
        log.clear();
        drag.leave(_context, 3);
        await tester.pump();
        expect(log, ['inner over false']);
        log.clear();
        gtk.log.clear();
        drag.motion(_context, 50, 50, 4);
        expect(gtk.log, ['ask $_context 4']);
        drag.received(_context, _bytes('file:///a'), 5);
        expect(gtk.log.last, 'status $_context $gdkActionCopy 4');
        await tester.pump();
        expect(log, ['inner over true']);
      },
    );

    // GTK 3 on Wayland keeps one drop context for every drag of a device.
    testWidgets(
      'a drag that passed over the view and left, then another through the same context, gives the second one\'s files',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log));
        final drag = events(tester);
        drag.motion(_context, 250, 250, 1);
        drag.received(_context, _bytes('file:///first'), 2);
        drag.leave(_context, 3);
        drag.motion(_context, 50, 50, 10);
        drag.received(_context, _bytes('file:///second'), 11);
        drag.leave(_context, 12);
        drag.drop(_context, 50, 50, 13);
        expect(gtk.log.last, 'finish $_context true 13');
        await tester.pump();
        expect(log.where((line) => !line.contains('over')), ['inner /second']);
      },
    );

    testWidgets('addresses that come after the drag left highlight nothing', (
      tester,
    ) async {
      final log = <String>[];
      await tester.pumpWidget(areas(log));
      final drag = events(tester);
      log.clear();
      drag.motion(_context, 50, 50, 1);
      drag.leave(_context, 2);
      gtk.log.clear();
      drag.received(_context, _bytes('file:///a'), 3);
      expect(gtk.log, isEmpty);
      await tester.pump();
      expect(log, isEmpty);
    });

    testWidgets(
      'a late answer to a drag that left is not the next one\'s through the same context',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log));
        final drag = events(tester);
        drag.motion(_context, 50, 50, 1);
        drag.leave(_context, 2);
        drag.motion(_context, 50, 50, 10);
        drag.received(_context, _bytes('file:///first'), 11);
        drag.received(_context, _bytes('file:///second'), 12);
        drag.leave(_context, 13);
        drag.drop(_context, 50, 50, 14);
        expect(gtk.log.last, 'finish $_context true 14');
        await tester.pump();
        expect(log.where((line) => !line.contains('over')), ['inner /second']);
      },
    );

    for (final late in [false, true]) {
      testWidgets(
        'an onFiles that throws is reported and the drop is finished (addresses late: $late)',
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
          final drag = events(tester);
          gtk.log.clear();
          drag.motion(_context, 5, 5, 1);
          if (!late) drag.received(_context, _bytes('file:///a'), 2);
          drag.leave(_context, 3);
          drag.drop(_context, 5, 5, 4);
          if (late) drag.received(_context, _bytes('file:///a'), 5);
          expect(gtk.log.last, startsWith('finish $_context true'));
          expect(tester.takeException(), isStateError);
        },
      );
    }

    testWidgets('a drop before the addresses arrive is taken when they do', (
      tester,
    ) async {
      final log = <String>[];
      await tester.pumpWidget(areas(log));
      final drag = events(tester);
      gtk.log.clear();
      drag.motion(_context, 50, 50, 1);
      drag.leave(_context, 2);
      drag.drop(_context, 50, 50, 3);
      expect(gtk.log, ['ask $_context 1']);
      drag.received(_context, _bytes('file:///a'), 4);
      expect(gtk.log.last, 'finish $_context true 3');
      await tester.pump();
      expect(log.where((line) => !line.contains('over')), ['inner /a']);
    });

    testWidgets(
      'addresses of no local file, a drag with no addresses and a source that does not copy get none',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log));
        final drag = events(tester);
        log.clear();
        gtk.log.clear();
        drag.motion(_context, 50, 50, 1);
        drag.received(_context, _bytes('https://example.com/a'), 2);
        expect(gtk.log.last, 'status $_context 0 1');
        drag.drop(_context, 50, 50, 3);
        expect(gtk.log.last, 'finish $_context false 3');

        gtk.dragTargets = const ['UTF8_STRING'];
        drag.motion(_other, 50, 50, 4);
        expect(gtk.log.last, 'status $_other 0 4');
        drag.drop(_other, 50, 50, 5);
        expect(gtk.log.last, 'finish $_other false 5');

        gtk.dragTargets = const ['text/uri-list'];
        gtk.dragActions = gdkActionMove;
        drag.motion(_context + 2, 50, 50, 6);
        drag.received(_context + 2, _bytes('file:///a'), 7);
        expect(gtk.log.last, 'status ${_context + 2} 0 6');
        drag.drop(_context + 2, 50, 50, 8);
        expect(gtk.log.last, 'finish ${_context + 2} false 8');
        await tester.pump();
        expect(log.where((line) => !line.contains('over')), isEmpty);
        expect(said, isEmpty);
      },
    );

    testWidgets(
      'files offered only through the desktop portal are refused, and said once',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log));
        final drag = events(tester);
        gtk.dragTargets = const ['application/vnd.portal.filetransfer'];
        for (final context in [_context, _other]) {
          drag.motion(context, 50, 50, 1);
          expect(gtk.log.last, 'status $context 0 1');
          drag.drop(context, 50, 50, 2);
          expect(gtk.log.last, 'finish $context false 2');
        }
        expect(said, hasLength(1));
        expect(said.single, contains('portal'));
      },
    );

    testWidgets('an answer for a drag that is over is left alone', (
      tester,
    ) async {
      final log = <String>[];
      await tester.pumpWidget(areas(log));
      final drag = events(tester);
      drag.motion(_context, 50, 50, 1);
      drag.motion(_other, 50, 50, 2);
      gtk.log.clear();
      drag.received(_context, _bytes('file:///a'), 3);
      expect(gtk.log, isEmpty);
      drag.received(_other, _bytes('file:///b'), 4);
      expect(gtk.log, ['status $_other $gdkActionCopy 2']);
    });

    testWidgets(
      'a view another plug-in made a drag destination is left alone and said once',
      (tester) async {
        gtk.listenAnswer = linuxTaken;
        final log = <String>[];
        await tester.pumpWidget(areas(log));
        await tester.pumpWidget(areas(log, shown: false));
        await tester.pumpWidget(areas(log));
        expect(gtk.log.where((call) => call.startsWith('stop')), isEmpty);
        expect(said, hasLength(1));
        expect(said.single, contains('another'));
      },
    );

    testWidgets('Dart on another thread than GTK listens nowhere, said once', (
      tester,
    ) async {
      gtk.mainThread = false;
      final log = <String>[];
      await tester.pumpWidget(areas(log));
      await tester.pumpWidget(areas(log, shown: false));
      await tester.pumpWidget(areas(log));
      expect(gtk.log, isEmpty);
      expect(said, hasLength(1));
      expect(said.single, contains('thread'));
    });

    testWidgets(
      'the view destroyed tells the area, and nothing is stopped after',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(areas(log));
        final drag = events(tester);
        drag.motion(_context, 50, 50, 1);
        drag.received(_context, _bytes('file:///a'), 2);
        await tester.pump();
        log.clear();
        drag.destroyed();
        await tester.pump();
        expect(log, ['inner over false']);
        gtk.log.clear();
        drag.motion(_context, 50, 50, 3);
        drag.drop(_context, 50, 50, 4);
        expect(gtkSaid(), isEmpty);
        await tester.pumpWidget(areas(log, shown: false));
        expect(gtk.log.where((call) => call.startsWith('stop')), isEmpty);
      },
    );

    testWidgets(
      'an onFiles that destroys its view inside the drop: finished, told once, nothing after',
      (tester) async {
        final log = <String>[];
        late LinuxDragEvents drag;
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: FileDropArea(
              onFiles: (files) {
                log.add('dropped ${files.length}');
                drag.destroyed();
              },
              builder: (context, over, child) {
                log.add('over $over');
                return child;
              },
              child: const SizedBox.expand(),
            ),
          ),
        );
        drag = events(tester);
        drag.motion(_context, 5, 5, 1);
        drag.received(_context, _bytes('file:///a'), 2);
        await tester.pump();
        drag.drop(_context, 5, 5, 3);
        expect(gtk.log.last, 'finish $_context true 3');
        await tester.pump();
        expect(log.where((line) => line.startsWith('dropped')), ['dropped 1']);
        expect(log.last, 'over false');
        await tester.pumpWidget(const SizedBox());
        expect(gtk.log.where((call) => call.startsWith('stop')), isEmpty);
      },
    );
  });

  group('pastes', () {
    late _Gtk gtk;
    final channel = <MethodCall>[];

    setUp(() {
      gtk = _Gtk();
      channel.clear();
      desktopFilesForTesting = DesktopFiles(
        drops: LinuxDropSystem(gtk, hostName: 'here', say: (_) {}),
        clipboard: LinuxClipboard(gtk, filesOf: _filesOf, hostName: 'here'),
        say: (_) {},
      );
    });
    tearDown(() => desktopFilesForTesting = null);

    // The clipboard changes: GTK says so, and the targets are read again.
    void offer(Map<String, String> contents, {Map<String, Uint8List>? bytes}) {
      gtk.clipboard
        ..clear()
        ..addAll({
          for (final MapEntry(:key, :value) in contents.entries)
            key: _bytes(value),
        })
        ..addAll(bytes ?? const {});
      gtk.clipboardTargets = gtk.clipboard.keys.toList();
      gtk.clipboardChanged!();
      gtk.reads.clear();
    }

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

    Future<void> ctrlV(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump();
    }

    final linux = TargetPlatformVariant.only(TargetPlatform.linux);

    testWidgets(
      'Ctrl+V of files copied in a file manager gives them with their paths, the field nothing',
      (tester) async {
        final field = await pumpField(tester);
        offer({
          'x-special/gnome-copied-files':
              'copy\nfile:///u/a.txt\nfile:///u/b%20c.pdf',
          'text/uri-list': 'file:///u/other',
        });
        await ctrlV(tester);
        expect(field.got.map((file) => file.path), ['/u/a.txt', '/u/b c.pdf']);
        expect(field.text.text, isEmpty);
        expect(gtk.reads, isNot(contains('text/uri-list')));
      },
      variant: linux,
    );

    testWidgets('Shift+Insert of text/uri-list gives the files', (
      tester,
    ) async {
      final field = await pumpField(tester);
      offer({'text/uri-list': 'file:///u/a.txt'});
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.insert);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      await tester.pump();
      expect(field.got.map((file) => file.path), ['/u/a.txt']);
      expect(field.text.text, isEmpty);
    }, variant: linux);

    testWidgets(
      'the files\' own names or paths beside them are not text: the files are given',
      (tester) async {
        final field = await pumpField(tester);
        offer({
          'x-special/gnome-copied-files':
              'copy\nfile:///u/a.txt\nfile:///u/b%20c.pdf',
          'UTF8_STRING': '/u/a.txt\n/u/b c.pdf',
        });
        await ctrlV(tester);
        expect(field.got, hasLength(2));
        expect(field.text.text, isEmpty);
      },
      variant: linux,
    );

    testWidgets(
      'other text beside files is the field\'s, pasted by the field; the files only with alsoWithText',
      (tester) async {
        final without = await pumpField(tester);
        offer({'text/uri-list': 'file:///u/a.txt', 'UTF8_STRING': 'a note'});
        await ctrlV(tester);
        expect(without.got, isEmpty);
        expect(without.text.text, 'typed');

        final withText = await pumpField(tester, alsoWithText: true);
        await ctrlV(tester);
        expect(withText.got.map((file) => file.path), ['/u/a.txt']);
        expect(withText.text.text, 'typed');
      },
      variant: linux,
    );

    testWidgets('a PNG is given as it is, as image.png', (tester) async {
      final field = await pumpField(tester);
      final png = Uint8List.fromList([0x89, 1, 2, 3]);
      offer(
        const {},
        bytes: {
          'image/png': png,
          'image/bmp': Uint8List.fromList([9]),
        },
      );
      await ctrlV(tester);
      final picture = field.got.single;
      expect(picture.name, 'image.png');
      expect(picture.mimeType, 'image/png');
      expect(picture.path, isNull);
      expect(picture.size, 4);
      expect(await picture.readAsBytes(), png);
      expect(field.text.text, isEmpty);
      expect(gtk.reads, isNot(contains('image/bmp')));
    }, variant: linux);

    testWidgets('another picture is made into a PNG when it is read', (
      tester,
    ) async {
      final field = await pumpField(tester);
      offer(
        const {},
        bytes: {
          'image/bmp': Uint8List.fromList([7, 8]),
        },
      );
      await ctrlV(tester);
      final picture = field.got.single;
      expect(picture.name, 'image.png');
      expect(picture.size, isNull);
      final bytes = await tester.runAsync(picture.readAsBytes);
      expect(bytes, [0x89, ...'PNG'.codeUnits, 7, 8]);
    }, variant: linux);

    testWidgets(
      'text beside a picture is the field\'s, and the picture is not read',
      (tester) async {
        final field = await pumpField(tester);
        offer(
          {'UTF8_STRING': 'cells'},
          bytes: {
            'image/png': Uint8List.fromList([1]),
          },
        );
        await ctrlV(tester);
        expect(field.got, isEmpty);
        expect(field.text.text, 'typed');
        expect(gtk.reads, isNot(contains('image/png')));
      },
      variant: linux,
    );

    testWidgets('text alone goes on to the field at once, nothing read', (
      tester,
    ) async {
      final field = await pumpField(tester);
      offer({'UTF8_STRING': 'words', 'text/plain': 'words'});
      await ctrlV(tester);
      expect(gtk.reads, isEmpty);
      expect(field.got, isEmpty);
      expect(field.text.text, 'typed');
    }, variant: linux);

    testWidgets(
      'while the clipboard\'s targets are not known, the key is held and the field pastes when nothing is found',
      (tester) async {
        gtk.holdReads = true;
        final field = await pumpField(tester);
        gtk.clipboardTargets = const ['UTF8_STRING'];
        gtk.clipboard['UTF8_STRING'] = _bytes('words');
        gtk.clipboardChanged!();
        await ctrlV(tester);
        expect(field.text.text, isEmpty);
        gtk.answerReads();
        await tester.pump();
        gtk.answerReads();
        await tester.pump();
        await tester.pump();
        expect(field.got, isEmpty);
        expect(field.text.text, 'typed');
      },
      variant: linux,
    );

    testWidgets(
      'a clipboard that never answers: the field pastes after the wait, and the late answer is dropped',
      (tester) async {
        final field = await pumpField(tester);
        offer({'text/uri-list': 'file:///u/a.txt'});
        gtk.holdReads = true;
        await ctrlV(tester);
        expect(field.text.text, isEmpty);
        await tester.pump(LinuxClipboard.patience);
        await tester.pump();
        expect(field.text.text, 'typed');
        gtk.answerReads();
        gtk.answerReads();
        await tester.pump();
        expect(field.got, isEmpty);
      },
      variant: linux,
    );

    testWidgets('a paste key while a read is out goes on to the field', (
      tester,
    ) async {
      final field = await pumpField(tester);
      offer({'text/uri-list': 'file:///u/a.txt'});
      gtk.holdReads = true;
      await ctrlV(tester);
      expect(gtk.reads, hasLength(1));
      await ctrlV(tester);
      expect(gtk.reads, hasLength(1));
      expect(field.text.text, 'typed');
      gtk.answerReads();
      await tester.pump();
      gtk.answerReads();
      await tester.pump();
      expect(field.got.map((file) => file.path), ['/u/a.txt']);
    }, variant: linux);

    testWidgets('Cmd+V is no paste on Linux', (tester) async {
      final field = await pumpField(tester);
      offer({'text/uri-list': 'file:///u/a.txt'});
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(gtk.reads, isEmpty);
      expect(field.got, isEmpty);
    }, variant: linux);
  });

  test('the wait for a clipboard is a few seconds', () {
    expect(LinuxClipboard.patience, greaterThan(const Duration(seconds: 1)));
    expect(LinuxClipboard.patience, lessThan(const Duration(seconds: 10)));
  });
}
