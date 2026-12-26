// What a TerminalScreen takes, gives and refuses, without a view.
import 'dart:async';
import 'dart:convert';

import 'package:caney/src/terminal/terminal_model.dart';
import 'package:caney/src/terminal/terminal_screen.dart' show modelOf;
import 'package:caney/terminal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm2/xterm.dart'
    show CellOffset, MouseMode, TerminalMouseButton, TerminalMouseButtonState;

final class _Screen {
  _Screen({
    bool takesInput = true,
    ProgramCopies? programCopies,
    int scrollback = 10000,
  }) {
    void onSize(int columns, int rows) => sizes.add('$columns x $rows');
    screen = programCopies == null
        ? TerminalScreen(
            onInput: input.add,
            onSize: onSize,
            takesInput: takesInput,
            scrollback: scrollback,
          )
        : TerminalScreen(
            onInput: input.add,
            onSize: onSize,
            takesInput: takesInput,
            programCopies: programCopies,
          );
    screen.addListener(() => told++);
    addTearDown(screen.dispose);
  }

  final input = <Uint8List>[];
  final sizes = <String>[];
  int told = 0;
  late final TerminalScreen screen;

  TerminalModel get model => modelOf(screen);
  String get typed => [for (final each in input) utf8.decode(each)].join();
  void print(String text) => screen.add(utf8.encode(text));

  /// The view has room for this, as xterm2 tells it in a layout.
  void room(int columns, int rows) =>
      model.terminal.resize(columns, rows, 8, 16);
}

Future<bool> Function(String text) _into(List<String> copied) => (text) async {
  copied.add(text);
  return true;
};

/// A turn of the event loop, in which a key could have come.
Future<void> _turn() => Future<void>.delayed(Duration.zero);

String _copy(String text, {String selector = 'c'}) =>
    '\x1b]52;$selector;${base64.encode(utf8.encode(text))}\x07';

void main() {
  // However slow the machine, what a test prints is read at once.
  setUp(() => TerminalModel.budget = 1000000000);
  tearDownAll(() => TerminalModel.budget = 4000);

  group('output is not trusted:', () {
    test('it cannot change the size', () {
      final it = _Screen();
      it.room(90, 30);
      for (final asked in [
        '\x1b[8;300;500t', // rows and columns
        '\x1b[48t', // rows alone
        '\x1b[132\$|', // columns alone
        '\x1b[?40h\x1b[?3h', // 132 columns
        '\x1b[8;99999999999999999999;99999999999999999999t',
      ]) {
        it.print('$asked.');
        expect((it.screen.columns, it.screen.rows), (90, 30), reason: asked);
      }
      expect(it.input, isEmpty);
    });

    test('its title is never typed back', () {
      final it = _Screen();
      it.print('\x1b]2;rm -rf x\x07\x1b]1;rm -rf y\x07');
      expect(it.screen.title, 'rm -rf x');
      for (final name in ['terminalWindowName', 'terminalIconName', 'name']) {
        it.print(
          '\x1b]1337;ReportVariable=${base64.encode(utf8.encode(name))}\x07',
        );
      }
      it.print('\x1b[21t\x1b[20t');
      expect(it.typed, isEmpty);
    });

    test('a title is one line of what is seen, at most 200 characters', () {
      final it = _Screen();
      it.print('\x1b]2;a\u202eb\u2066c\u200fd\x07');
      expect(it.screen.title, 'abcd');
      it.print('\x1b]2;${'\u{1F600}' * 300}\x07');
      expect(it.screen.title.runes.length, 200);
      it.print('\x1b]2;\x07');
      expect(it.screen.title, '');
      // And one kept aside and brought back.
      it.print('\x1b]2;x\u202ey\x07\x1b[22t\x1b]2;z\x07\x1b[23t');
      expect(it.screen.title, 'xy');
    });

    test('it cannot read the clipboard, whatever is allowed', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      for (final copies in ProgramCopies.values) {
        final it = _Screen(programCopies: copies);
        for (final selector in ['c', 'p', 's', '', 'pc']) {
          it.print('\x1b]52;$selector;?\x07');
        }
        it.print('\x1b]5522;type=read;${base64.encode([46])}\x07');
        await pumpEventQueue();
        expect(it.typed, isNot(contains('52;')), reason: '$copies');
      }
    });

    test('it repeats no character for minutes', () {
      final it = _Screen();
      final watch = Stopwatch()..start();
      it.print('a\x1b[2000000000b');
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('no sequence with a great number holds the app, throws or changes '
        'the size', () {
      final bad = <String>[];
      for (final prefix in ['', '?', '>', '<', '=']) {
        for (final middle in ['', ' ', '"', r'$', "'", '*', '!', '+', '#']) {
          for (var last = 0x40; last < 0x7f; last++) {
            for (final numbers in [
              '1999999999',
              '1;1;1999999999;1999999999;1;1;1;1',
              '65;1;1;1999999999;1999999999',
              '3',
            ]) {
              final sequence =
                  '$prefix$numbers$middle${String.fromCharCode(last)}';
              final it = TerminalScreen(onInput: (_) {}, scrollback: 100);
              final watch = Stopwatch()..start();
              try {
                it.add(utf8.encode('abc\x1b[$sequence.'));
              } on Object catch (error) {
                bad.add('$sequence throws $error');
              }
              if (watch.elapsedMilliseconds > 500) {
                bad.add('$sequence took ${watch.elapsedMilliseconds} ms');
              }
              if ((it.columns, it.rows) != (80, 24)) bad.add('$sequence sizes');
              it.dispose();
            }
          }
        }
      }
      expect(bad, isEmpty);
    });
  });

  group('a program that wants to copy', () {
    test('is asked about, and the press alone copies', () {
      final it = _Screen();
      final copied = <String>[];
      it.model.copyNow = _into(copied);
      it.print(_copy('echo hi'));
      final asked = it.model.strip.value;
      expect(asked, isA<CopyAsked>().having((e) => e.text, 'text', 'echo hi'));
      expect(copied, isEmpty);
      it.model.answer(asked!, yes: true);
      expect(copied, ['echo hi']);
      expect(it.model.strip.value, isNull);
      it.print(_copy('two'));
      it.model.answer(it.model.strip.value!, yes: false);
      expect(copied, ['echo hi']);
      expect(it.screen.programCopies, ProgramCopies.asked);
    });

    test('"always" holds for this screen', () {
      final it = _Screen();
      final copied = <String>[];
      it.model.copyNow = _into(copied);
      it.print(_copy('one'));
      it.model.answer(it.model.strip.value!, yes: true, always: true);
      it.print(_copy('two'));
      expect(copied, ['one', 'two']);
      expect(it.screen.programCopies, ProgramCopies.allowed);
      expect(_Screen().screen.programCopies, ProgramCopies.asked);
    });

    test('is not asked about, nor obeyed, where nothing is taken or it is '
        'refused', () {
      for (final it in [
        for (final copies in ProgramCopies.values)
          _Screen(takesInput: false, programCopies: copies),
        _Screen(programCopies: ProgramCopies.refused),
      ]) {
        final copied = <String>[];
        it.model.copyNow = _into(copied);
        it.print(_copy('x'));
        expect(it.model.strip.value, isNull);
        expect(copied, isEmpty);
      }
    });

    test('is asked about however it asks, but for the parts of another '
        'protocol, the selection of X11 and nothing at all', () {
      final it = _Screen();
      it.print('\x1b]1337;CopyToClipboard=\x07secret\x1b]1337;EndCopy\x07');
      it.print('\x1b]5522;type=write\x07');
      it.print(
        '\x1b]5522;type=wdata:mime=${base64.encode(utf8.encode('text/plain'))};${base64.encode(utf8.encode('x'))}\x07',
      );
      it.print('\x1b]5522;type=wdata\x07');
      it.print('${_copy('x', selector: 'p')}${_copy('x', selector: 's')}');
      it.print('${_copy('')}\x1b]52;c;no base64!\x07');
      expect(it.model.strip.value, isNull);
      it.print('\x1b]1337;Copy=:${base64.encode(utf8.encode('x'))}\x07');
      expect((it.model.strip.value! as CopyAsked).text, 'x');
    });

    test('cannot take the place of the question about a paste', () {
      final it = _Screen();
      it.screen.paste('a\nb');
      final paste = it.model.strip.value;
      it.print(_copy('evil'));
      expect(it.model.strip.value, same(paste));
      it.model.answer(paste!, yes: false);
      expect(it.model.strip.value, isA<CopyAsked>());
      expect(it.typed, isEmpty);
    });

    test('an answer to what is no longer shown does nothing', () {
      final it = _Screen();
      final copied = <String>[];
      it.model.copyNow = _into(copied);
      it.print(_copy('one'));
      final old = it.model.strip.value!;
      it.print(_copy('two'));
      it.model.answer(old, yes: true);
      expect(copied, isEmpty);
    });
  });

  group('a paste', () {
    void paste(_Screen it, String text, {bool byPerson = true}) =>
        it.model.paste(text, byPerson: byPerson);

    test('of one line goes in, its Enter left out', () {
      for (final byPerson in [true, false]) {
        for (final end in ['', '\n', '\r\n', '\r']) {
          final it = _Screen();
          paste(it, 'ls$end', byPerson: byPerson);
          expect(it.typed, 'ls', reason: jsonEncode(end));
          expect(it.model.strip.value, isNull);
        }
      }
    });

    test('of lines a program would run is asked about', () {
      final it = _Screen();
      paste(it, 'one\r\ntwo\nthree\r\n');
      final asked = it.model.strip.value! as PasteAsked;
      expect(asked.lines, 3);
      expect(asked.byPerson, isTrue);
      expect(it.typed, isEmpty);
      it.model.answer(asked, yes: true);
      expect(it.typed, 'one\rtwo\rthree\r', reason: 'one Enter for each line');
      paste(it, 'x\n\n');
      expect(it.model.strip.value, isA<PasteAsked>());
    });

    test('is not asked about when the person said so, but from code it is', () {
      final it = _Screen();
      it.model.paste('a\nb\n', byPerson: true, asks: false);
      expect(it.typed, 'a\rb\r');
      it.screen.paste('a\nb');
      expect(it.model.strip.value, isA<PasteAsked>());
      expect(it.typed, 'a\rb\r');
    });

    test('goes in whole and at once where the program knows a paste, and '
        'cannot end it early', () {
      final it = _Screen();
      it.print('\x1b[?2004h');
      paste(it, 'one\r\ntwo\x1b[201~\nthree\x9b201~\n');
      expect(it.model.strip.value, isNull);
      expect(it.typed, startsWith('\x1b[200~one\rtwo\rthree'));
      expect(it.typed, endsWith('\r\x1b[201~'));
      expect('\x1b[201~'.allMatches(it.typed), hasLength(1));
      expect(it.typed, isNot(contains('\u009b')));
    });

    test('has no control character but the tab in it', () {
      final it = _Screen();
      final all = String.fromCharCodes([
        for (var each = 0; each < 0xa0; each++)
          if (each != 0x0a && each != 0x0d && each != 0x1b) each,
      ]);
      paste(it, all);
      expect(it.typed.runes.where((each) => each < 0x20 || each >= 0x7f), [
        0x09,
      ]);
    });

    test('is refused in words while nothing is taken', () {
      final it = _Screen(takesInput: false);
      paste(it, 'ls');
      it.screen.paste('ls');
      expect(it.typed, isEmpty);
      expect(
        it.model.strip.value,
        isA<Said>().having((e) => e.why, 'why', TerminalNotice.takesNothing),
      );
      it.screen.takesInput = true;
      expect(it.model.strip.value, isNull);
    });

    test('a question is gone when nothing is taken any more, and when another '
        'program begins', () {
      final it = _Screen();
      paste(it, 'a\nb');
      it.screen.takesInput = false;
      expect(it.model.strip.value, isNull);
      it.screen.takesInput = true;
      paste(it, 'a\nb');
      it.screen.begin();
      expect(it.model.strip.value, isNull);
    });
  });

  group('input', () {
    test('is not given while nothing is taken, the answers neither', () {
      final it = _Screen(takesInput: false);
      it.model.terminal.textInput('ls');
      it.print('\x1b[c\x1b[6n');
      expect(it.input, isEmpty);
      it.screen.takesInput = true;
      it.model.terminal.textInput('é');
      expect(it.input.single, [0xc3, 0xa9]);
      it.print('\x1b[6n');
      expect(it.typed, endsWith('\x1b[1;1R'));
    });

    test('an old mouse report has a byte for each number', () {
      final it = _Screen();
      it.room(200, 50);
      it.print('\x1b[?1000h');
      expect(it.model.terminal.mouseMode, isNot(MouseMode.none));
      it.model.terminal.mouseInput(
        TerminalMouseButton.left,
        TerminalMouseButtonState.down,
        const CellOffset(150, 10),
      );
      expect(it.input.single, [0x1b, 0x5b, 0x4d, 32, 32 + 151, 32 + 11]);
    });
  });

  group('output', () {
    test('may be cut anywhere, inside a letter or a sequence', () {
      final it = _Screen();
      for (final byte in utf8.encode('\x1b[31mñ 漢 \u{1F600}\x1b]2;té\x07!')) {
        it.screen.add([byte]);
      }
      expect(it.screen.text(), 'ñ 漢 \u{1F600}!');
      expect(it.screen.title, 'té');
    });

    test('text() has the scrollback, and the last lines alone', () {
      final it = _Screen();
      it.print(
        [for (var each = 1; each <= 100; each++) 'line $each  '].join('\r\n'),
      );
      it.print('\r\n\r\n');
      expect(it.screen.text().split('\n'), hasLength(100));
      expect(it.screen.text(), startsWith('line 1\nline 2\n'));
      expect(it.screen.text(lastLines: 2), 'line 99\nline 100');
      it.print('\x1b[?1049h\x1b[Hfull');
      expect(it.screen.text(), 'full');
    });

    test('selectAll and selection, told once each', () {
      final it = _Screen();
      it.print('one   \r\ntwo');
      expect(it.screen.selection, isNull);
      it.screen.selectAll();
      expect(it.screen.selection, 'one\ntwo');
      expect(it.told, 1);
      it.model.controller.clearSelection();
      expect(it.told, 2);
      expect(it.screen.selection, isNull);
    });

    test('under a Windows console, lines filled with blanks are copied as '
        'lines', () {
      for (final windowsHost in [false, true]) {
        final it = _Screen()..screen.windowsHost = windowsHost;
        it.print('${'one'.padRight(80)}two');
        it.screen.selectAll();
        expect(
          it.screen.selection,
          windowsHost ? 'one\ntwo' : '${'one'.padRight(80)}two',
        );
      }
    });

    test('a flood is read in parts, in order, and keys are heard '
        'between', () async {
      TerminalModel.budget = 4000;
      final it = _Screen(scrollback: 100);
      final lines = [for (var each = 0; each < 200000; each++) 'line $each'];
      it.print(lines.join('\r\n'));
      expect(it.screen.text(), isNot(contains('line 199999')));
      final watch = Stopwatch()..start();
      var turns = 0;
      while (!it.screen.text(lastLines: 1).contains('line 199999')) {
        await _turn();
        turns++;
        expect(watch.elapsed, lessThan(const Duration(minutes: 1)));
      }
      expect(turns, greaterThan(3));
      expect(it.screen.text(lastLines: 2), 'line 199998\nline 199999');
    });
  });

  group('addStream', () {
    test('ends when the last of it was read', () async {
      TerminalModel.budget = 4000;
      final it = _Screen(scrollback: 100);
      final bytes = StreamController<List<int>>();
      bool? ended;
      unawaited(it.screen.addStream(bytes.stream).then((end) => ended = end));
      bytes.add(utf8.encode('${'x\r\n' * 300000}last'));
      unawaited(bytes.close());
      await _turn();
      expect(ended, isNull);
      while (ended == null) {
        await _turn();
      }
      expect(ended, isTrue);
      expect(it.screen.text(lastLines: 1), 'last');
    });

    test('is paused while much waits, and goes on', () async {
      TerminalModel.budget = 4000;
      final it = _Screen(scrollback: 100);
      final bytes = StreamController<List<int>>();
      unawaited(it.screen.addStream(bytes.stream));
      for (var each = 0; each < 40; each++) {
        bytes.add(Uint8List(100 * 1024)..fillRange(0, 100 * 1024, 0x61));
      }
      await _turn();
      expect(bytes.isPaused, isTrue);
      while (bytes.isPaused) {
        await _turn();
      }
      it.screen.begin();
      expect(bytes.hasListener, isFalse);
    });

    test('fails as the stream does, after its text', () async {
      final it = _Screen();
      await expectLater(
        it.screen.addStream(
          Stream.fromFutures([
            Future.value(utf8.encode('so far')),
            Future.error(StateError('cut')),
          ]),
        ),
        throwsStateError,
      );
      expect(it.screen.text(), 'so far');
    });

    test('says when another took its place', () async {
      final it = _Screen();
      final first = StreamController<List<int>>();
      final second = StreamController<List<int>>();
      final firstEnded = it.screen.addStream(first.stream);
      final secondEnded = it.screen.addStream(second.stream);
      expect(await firstEnded, isFalse);
      it.screen.begin();
      expect(await secondEnded, isFalse);
      expect(first.hasListener || second.hasListener, isFalse);
    });
  });

  group('begin', () {
    test('puts the modes back and keeps what was printed', () {
      final it = _Screen();
      it.print('old\r\n\x1b]2;vim\x07\x1b[?1049h\x1b[?1000h\x1b[?1006h');
      it.print('\x1b[?2004h\x1b[?1h\x1b[>1u\x1b[?25l\x1b[?1004h\x1b[31;1m');
      it.print('\x1b]11;#ff0000\x07\x1b]4;1;#00ff00\x07full screen');
      final terminal = it.model.terminal;
      expect(terminal.isUsingAltBuffer, isTrue);
      expect(terminal.backgroundColorOverride, isNotNull);
      it.screen.begin();
      expect(terminal.isUsingAltBuffer, isFalse);
      expect(terminal.mouseMode, MouseMode.none);
      expect(terminal.bracketedPasteMode, isFalse);
      expect(terminal.cursorKeysMode, isFalse);
      expect(terminal.cursorVisibleMode, isTrue);
      expect(terminal.reportFocusMode, isFalse);
      expect(terminal.kittyKeyboardMode, 0);
      expect(terminal.backgroundColorOverride, isNull);
      expect(terminal.indexedColorOverrides, isEmpty);
      expect(it.screen.title, '');
      it.print('new');
      expect(it.screen.text(), 'old\nnew');
      expect(it.typed, '\x1b[O', reason: 'no view has the keyboard');
    });

    test('for a line that comes back while its device goes on printing', () {
      final it = _Screen();
      it.print('\x1b[?2004h\x1b[31mtemp 20\r\ntemp 21\x1b[3');
      it.screen.begin();
      it.print('22\r\n\x1b[32mtemp 23\r\n');
      expect(it.screen.text(), 'temp 20\ntemp 21\n22\ntemp 23');
      expect(it.model.terminal.bracketedPasteMode, isFalse);
      final lines = it.model.terminal.buffer.lines;
      expect(
        lines[2].getForeground(0),
        lines[5].getForeground(0),
        reason: 'the colour of before is gone',
      );
    });

    test('drops what was left of a sequence or a letter', () {
      for (final half in [
        '\x1b',
        '\x1b[12;',
        '\x1b]2;half a title',
        '\x1b]52;c;aGF',
        '\x1bPabc',
        '\x1b_abc',
        '\x1bXabc',
      ]) {
        final it = _Screen();
        it.print('old$half');
        it.screen.begin();
        it.print('new');
        expect(it.screen.text(), 'old\nnew', reason: jsonEncode(half));
        expect(it.screen.title, '');
        expect(it.model.strip.value, isNull);
      }
      final it = _Screen();
      it.screen.add([0xf0, 0x9f]);
      it.screen.begin();
      it.print('new');
      expect(it.screen.text(), 'new');
    });

    test(
      'the answers to the program before are not typed to the next',
      () async {
        TerminalModel.budget = 4000;
        final it = _Screen(scrollback: 100);
        it.print('${'x\r\n' * 200000}\x1b[c\x1b[6n${_copy('old')}');
        it.screen.begin();
        it.print('new');
        expect(it.screen.text(), isNot(endsWith('new')));
        while (!it.screen.text(lastLines: 1).endsWith('new')) {
          await _turn();
        }
        expect(it.input, isEmpty);
        expect(it.model.strip.value, isNull);
      },
    );
  });

  test('gap drops half a sequence or a letter and keeps the modes and the '
      'screen', () {
    final it = _Screen();
    it.print('shell\x1b[?1049h\x1b[?2004h\x1b[?1000h\x1b]2;vim\x07full \x1b[3');
    it.screen.gap();
    it.print('screen ');
    it.screen
      ..add([0xe6, 0xbc])
      ..gap();
    it.print('again');
    expect(it.screen.text(), 'full screen again');
    expect(it.model.terminal.isUsingAltBuffer, isTrue);
    expect(it.model.terminal.bracketedPasteMode, isTrue);
    expect(it.model.terminal.mouseMode, isNot(MouseMode.none));
    expect(it.screen.title, 'vim');
  });

  group('the size', () {
    testWidgets('is told once it has settled, the first at once', (
      tester,
    ) async {
      final it = _Screen();
      it.room(100, 30);
      expect(it.sizes, isEmpty, reason: 'not in the middle of a layout');
      await tester.idle();
      expect(it.sizes, ['100 x 30']);
      for (var columns = 99; columns >= 90; columns--) {
        it.room(columns, 30);
        expect(it.screen.columns, columns, reason: 'the text flows at once');
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(it.sizes, ['100 x 30']);
      await tester.pump(const Duration(milliseconds: 80));
      expect(it.sizes, ['100 x 30', '90 x 30']);
      it.room(91, 30);
      it.room(90, 30);
      await tester.pump(const Duration(milliseconds: 100));
      expect(it.sizes, hasLength(2), reason: 'back where it was');
    });

    testWidgets('is told at begin and when input is taken, never without', (
      tester,
    ) async {
      final it = _Screen(takesInput: false);
      it.room(100, 30);
      await tester.idle();
      it.screen.begin();
      it.room(101, 30);
      await tester.pump(const Duration(seconds: 1));
      expect(it.sizes, isEmpty);
      it.screen.takesInput = true;
      expect(it.sizes, ['101 x 30']);
      it.screen.begin();
      expect(it.sizes, ['101 x 30', '101 x 30']);
    });

    testWidgets('that is fixed is not the view\'s, and is not told', (
      tester,
    ) async {
      final it = _Screen();
      it.screen.fixedSize = (columns: 120, rows: 40);
      expect((it.screen.columns, it.screen.rows), (120, 40));
      it.room(100, 30);
      expect((it.screen.columns, it.screen.rows), (120, 40));
      it.screen.begin();
      await tester.idle();
      expect(it.sizes, isEmpty);
      it.screen.fixedSize = null;
      expect((it.screen.columns, it.screen.rows), (100, 30));
      expect(it.sizes, ['100 x 30']);
      it.screen.fixedSize = (columns: 1 << 40, rows: 0);
      expect((it.screen.columns, it.screen.rows), (1000, 1));
    });
  });

  test('after dispose nothing is told, thrown or left running', () async {
    final input = <Object>[];
    final bytes = StreamController<List<int>>();
    final screen = TerminalScreen(onInput: input.add, onSize: (_, _) => input);
    modelOf(screen).terminal.resize(100, 30, 8, 16);
    final ended = screen.addStream(bytes.stream);
    screen.add(utf8.encode('x' * 5000000));
    screen.dispose();
    expect(await ended, isFalse);
    expect(bytes.hasListener, isFalse);
    screen
      ..add([65])
      ..paste('x');
    await pumpEventQueue();
    expect(input, isEmpty);
  });
}
