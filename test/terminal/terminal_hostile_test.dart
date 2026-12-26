// What output may not do, however it is written: type for the person, stop the keys, hold the app, throw.
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:caney/src/terminal/bounded_terminal.dart';
import 'package:caney/src/terminal/terminal_model.dart';
import 'package:caney/src/terminal/terminal_screen.dart' show modelOf;
import 'package:caney/terminal.dart';
import 'package:flutter_test/flutter_test.dart';

(TerminalScreen, List<String>) _screen({int columns = 80, int rows = 24}) {
  final sent = <String>[];
  final screen = TerminalScreen(
    onInput: (bytes) => sent.add(utf8.decode(bytes, allowMalformed: true)),
  );
  addTearDown(screen.dispose);
  modelOf(screen).terminal.resize(columns, rows, 8, 16);
  return (screen, sent);
}

/// A frame, and in it nothing but what prints: no line end, no other control character, no letter outside ASCII.
final _frame = RegExp(r'^\x1b(?:\[[ -~]{1,60}|[P\]][ -~]{1,500}\x1b\\)$');

/// Counts what it is made to do by single characters.
class _Counting extends BoundedTerminal {
  _Counting() : super(maxLines: 1000, onCopy: _nothing) {
    resize(80, 24, 8, 16);
  }

  static void _nothing(String _) {}

  int ends = 0, bells = 0;

  @override
  void lineFeed() {
    ends++;
    super.lineFeed();
  }

  @override
  void bell() {
    bells++;
    super.bell();
  }
}

void main() {
  setUp(() => TerminalModel.budget = 1000000000);
  tearDownAll(() => TerminalModel.budget = 4000);

  Uint8List bytes(String text) => utf8.encode(text);

  group('an answer', () {
    test('goes to a program that asks what programs ask', () {
      final (screen, sent) = _screen();
      for (final (asked, answer) in [
        ('\x1b[c', r'^\x1b\[\?6c$'),
        ('\x1b[>c', r'^\x1b\[>0;\d+;1c$'),
        ('\x1b[=c', r'^\x1bP!\|0{8}\x1b\\$'),
        ('\x1b[5n', r'^\x1b\[0n$'),
        ('\x1b[3;7H\x1b[6n', r'^\x1b\[3;7R$'),
        ('\x1b[?6n', r'^\x1b\[\?3;7;1R$'),
        ('\x1b[>q', r'^\x1bP>\|xterm2 [\d.]+\x1b\\$'),
        ('\x1b[?2026\$p', r'^\x1b\[\?2026;2\$y$'),
        ('\x1b[4\$p', r'^\x1b\[4;2\$y$'),
        ('\x1b[?u', r'^\x1b\[\?0u$'),
        ('\x1b[18t', r'^\x1b\[8;24;80t$'),
        ('\x1b[14t', r'^\x1b\[4;384;640t$'),
        ('\x1b[16t', r'^\x1b\[6;16;8t$'),
        ('\x1b[?2048h', r'^\x1b\[48;24;80;384;640t$'),
        ('\x1b[?1004h', r'^\x1b\[O$'),
        ('\x1bP\$qm\x1b\\', r'^\x1bP1\$r0m\x1b\\$'),
        ('\x1bP\$q q\x1b\\', r'^\x1bP1\$r\d q\x1b\\$'),
        ('\x1bP\$qr\x1b\\', r'^\x1bP1\$r1;24r\x1b\\$'),
        ('\x1bP+q544e\x1b\\', r'^\x1bP1\+r544E=[0-9A-F]+\x1b\\$'),
        (
          '\x1b]4;1;#102030\x07\x1b]4;1;?\x07',
          r'^\x1b\]4;1;rgb:1010/2020/3030\x1b\\$',
        ),
        (
          '\x1b]11;#102030\x07\x1b]11;?\x07',
          r'^\x1b\]11;rgb:1010/2020/3030\x1b\\$',
        ),
      ]) {
        sent.clear();
        screen.add(bytes(asked));
        expect(sent.join(), matches(answer), reason: jsonEncode(asked));
      }
    });

    test('is one of a list, whatever is asked', () {
      const word = 'zqxj';
      final hidden = [
        word,
        [
          for (final unit in word.codeUnits)
            unit.toRadixString(16).toUpperCase(),
        ].join(),
        base64.encode(utf8.encode(word)),
      ];
      final random = Random(7);
      String pick(List<String> of) => of[random.nextInt(of.length)];
      const digits = ['', '0', '1', '2', '6', '25', '63', '1004', '99999'];
      const kinds = ['', '?', '>', '=', '<', '!'];
      const marks = ['', '', ' ', '\$', '*', '"', "'", '&', '+', '-', ',', ')'];
      final payloads = [
        word,
        hidden[1],
        hidden[2],
        '$word\r',
        '?',
        'm',
        '0;$word',
        '1;?',
        'c;?',
        '$word\nrm -rf x\n',
        '\r',
        '~\n',
      ];
      final (screen, sent) = _screen();
      for (var round = 0; round < 60000; round++) {
        final asked = switch (random.nextInt(4)) {
          0 || 1 =>
            '\x1b[${pick(kinds)}${pick(digits)};${pick(digits)};${pick(digits)}${pick(marks)}${String.fromCharCode(0x40 + random.nextInt(0x3f))}',
          2 =>
            '\x1b]${pick(['0', '1', '2', '4', '5', '7', '8', '9', '10', '11', '19', '21', '52', '133', '633', '777', '1337', '5522'])};${pick(['', 'c;', '1;', 'ReportVariable=', 'SetUserVar=$word=', 'RequestUpload='])}${pick(payloads)}${pick(['\x07', '\x1b\\'])}',
          _ =>
            '\x1bP${pick(digits)}${pick(['\$q', '+q', '!|', '!z', '+p', '\$t', '|', 'q', '{', '>|'])}${pick(payloads)}\x1b\\',
        };
        screen.add(bytes(asked));
        for (final each in sent) {
          expect(each, matches(_frame), reason: jsonEncode(asked));
          for (final form in hidden) {
            expect(each, isNot(contains(form)), reason: jsonEncode(asked));
          }
        }
        sent.clear();
      }
    });

    test('has no more digits of the program\'s than a number needs', () {
      final (screen, sent) = _screen();
      screen.add(bytes('\x1b[?31337133713371337\$p\x1b[31337133713371337\$p'));
      screen.add(bytes('\x1b[?63;31337133713371337n'));
      screen.add(bytes('\x1b[31337;1;1;1;9;9*y'));
      expect(sent, isEmpty);
    });
  });

  test('output does not lock the keyboard', () {
    final (screen, sent) = _screen();
    screen.add(bytes('\x1b[2h'));
    modelOf(screen).terminal.textInput('a');
    screen.paste('b');
    expect(sent, ['a', 'b']);
  });

  test('no count throws or changes what is above the screen', () {
    for (final count in [
      '199999999999999999999',
      '9223372036854775807',
      '9223372036854775808',
      '18446744073709551615',
      '99999999999999999999999999999999999999',
    ]) {
      for (final kind in ['', '?', '>', '=', '!']) {
        for (final mark in ['', ' ', '\$', '*', '"', "'"]) {
          final (screen, _) = _screen(columns: 20, rows: 5);
          for (var last = 0x40; last < 0x7f; last++) {
            for (final asked in [
              count,
              '$count;$count;$count;$count',
              '2;$count',
            ]) {
              final text = '\x1b[$kind$asked$mark${String.fromCharCode(last)}';
              expect(
                () => screen.add(bytes('\x1b[3;5Hab$text.\x1b[!p\x1b[?1049l')),
                returnsNormally,
                reason: jsonEncode(text),
              );
            }
          }
          expect((screen.columns, screen.rows), (20, 5));
        }
      }
    }
  });

  test('a title has nothing in it that is not seen', () {
    final (screen, _) = _screen();
    const unseen = [0x200b, 0x2060, 0xfeff, 0xad, 0x3164, 0xe0041, 0x202e];
    screen.add(bytes('\x1b]2;a${String.fromCharCodes(unseen)}b\x07'));
    expect(screen.title, 'ab');
  });

  testWidgets('a program that says again and again that it is not done yet '
      'does not freeze the screen', (tester) async {
    final (screen, _) = _screen();
    var drawn = 0;
    modelOf(screen).terminal.addListener(() => drawn++);
    for (var i = 0; i < 40; i++) {
      screen.add(bytes('\x1b[?2026h line $i\r\n'));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(drawn, greaterThanOrEqualTo(10));
    screen.add(bytes('\x1b[?2026l'));
    drawn = 0;
    screen.add(bytes('\x1b[?2026hhalf'));
    expect(drawn, 0);
    screen.add(bytes('whole\x1b[?2026l'));
    expect(drawn, 1);
  });

  group('a paste', () {
    test('says what became of it', () {
      final (screen, sent) = _screen();
      expect(screen.paste('ls'), TerminalPaste.sent);
      expect(screen.paste('ls\nls'), TerminalPaste.asked);
      for (final none in ['', '\n', '\r\n', '\x1b[31m\n']) {
        expect(screen.paste(none), TerminalPaste.nothing);
      }
      screen.takesInput = false;
      expect(screen.paste('ls'), TerminalPaste.refused);
      expect(sent, ['ls']);
    });

    test('is what was shown, whatever is in it', () {
      const text =
          'one\ntwo \x1b]0;\nthree \x1bP \x1b[201~\x9d \x00 é\n\x1b[31mfour\u200b\n';
      final (screen, sent) = _screen();
      screen.paste(text);
      final model = modelOf(screen);
      final asked = model.strip.value! as PasteAsked;
      expect(asked.lines, 4);
      expect(asked.text, 'one\rtwo  ]0;\rthree  P     é\rfour\u200b\r');
      model.answer(asked, yes: true);
      expect(sent, [asked.text]);
      screen.add(bytes('\x1b[?2004h'));
      sent.clear();
      screen.paste(text);
      expect(sent, ['\x1b[200~${asked.text}\x1b[201~']);
    });

    test('into a program that has only begun is not marked for the one '
        'before', () async {
      final (screen, sent) = _screen();
      screen.add(bytes('\x1b[?2004h'));
      TerminalModel.budget = 1;
      screen
        ..add(bytes('x' * 20000))
        ..begin();
      expect(screen.unread, greaterThan(0));
      expect(screen.paste('one\ntwo'), TerminalPaste.asked);
      expect(screen.paste('ls'), TerminalPaste.sent);
      expect(sent, ['ls']);
      TerminalModel.budget = 1000000000;
    });
  });

  test('a program that is started again keeps its input, and one that fails '
      'or a screen that goes loses it', () async {
    final (screen, sent) = _screen();
    // As lib/src/terminal/AGENTS.md has it.
    Future<void> run(Stream<List<int>> output) async {
      screen
        ..begin()
        ..takesInput = true;
      try {
        if (await screen.addStream(output)) screen.takesInput = false;
      } on Object {
        screen.takesInput = false;
      }
    }

    final first = StreamController<List<int>>();
    final second = StreamController<List<int>>();
    unawaited(run(first.stream));
    unawaited(run(second.stream));
    await pumpEventQueue();
    expect(screen.takesInput, isTrue);
    expect(screen.paste('a'), TerminalPaste.sent);
    expect(sent, ['a']);
    second.addError(StateError('the line is down'));
    await pumpEventQueue();
    expect(screen.takesInput, isFalse);
    final third = StreamController<List<int>>();
    unawaited(run(third.stream));
    await third.close();
    await pumpEventQueue();
    expect(screen.takesInput, isFalse);
    final last = TerminalScreen(onInput: (_) {});
    final over = last.addStream(StreamController<List<int>>().stream);
    last.dispose();
    expect(await over, isFalse);
  });

  group('a sequence that is not ended yet', () {
    test('has the line ends and bells in it carried out once, however often '
        'something is written after it', () {
      for (final start in [
        for (final open in ['\x1b[', '\x9b']) ...[
          for (final kind in ['', '?', '>', '<', '='])
            for (final rest in ['', '3', '3;', '3:4;5', '!', ' ', r'1;2$'])
              '$open$kind$rest',
          '$open${'1;' * 126}',
        ],
        for (final open in ['(', ')', '*', '+', '#', ' ', '%', '-'])
          '\x1b$open',
      ]) {
        for (final next in ['0', ';', '?', ' ', '!', '\x7f', '\u{1F600}']) {
          final terminal = _Counting();
          final reason = jsonEncode([start, next]);
          terminal.write('$start\n');
          terminal.write('\x07');
          for (var i = 0; i < 400; i++) {
            terminal.write(next);
          }
          terminal.write('\n');
          terminal.write(next);
          expect((terminal.ends, terminal.bells), (2, 1), reason: reason);
          terminal.dispose();
        }
      }
    });

    test('does the same wherever it is cut', () {
      for (final text in [
        'ab\x1b[3\n1;4\x07mcd\r\n\x1b[mok',
        'ab\x9b?2\n5\x07lcd\x9b\n2Gok',
        'ab\x1b[\n>1\n\x07uok\x1b[?u\n',
        'ab\x1b[1\n\$\npok',
        'ab\x1b[2\n\x18Jok',
        'ab\x1b[2\n\x1b[3\n1mok',
        'ab\x1b[2\n\x9b3\n1mok',
        'ab\x1b[2\n\u0085Jok',
        'ab\x1b]4;1;#102030\x07ok\x9d0;t\x7f\x9cok\x9d0;t\x18ok',
        'ab\x1b]8;;http://a.b\x1b\\ok\x1b]8;;\x07ok',
        'ab\x1b]0;${'t' * 8200}\x07ok',
        'ab\x1b]0;t\u0085ok\x1b]52;c;\nQUJD\x07ok',
        'ab\x1b(\n0qq\x1b(\x07\nBok',
        'ab\x1b\n#\n8ok\x1b%\nGok',
        'ab\x1b[${'1;' * 200}\n${'2' * 90}\x07mok',
        'a\x1b]0;x\n\x1b[3\n1mok\x1b]0;y\x9b3\n\x071mok',
        'a\x1b]0;x\n\x1b(\n\x070q\x1b(Bok\x1b]0;t\nu\x1b\\ok',
        'a\x1bPq\n\x07#0\x1b[3\n1mok\x1bX\n\x07\x1b\\ok',
        'a\x1b_\n\x07x\x9b3\n1mok\x1b^\n\x07\x1b(\n0q\x1b(Bok',
        'a\x1b[3\n\u4f60\u{1F600}1mok\u{1F600}',
      ]) {
        String become(List<String> parts) {
          final terminal = _Counting();
          parts.forEach(terminal.write);
          final buffer = terminal.buffer;
          final cell = buffer.lines[buffer.absoluteCursorY];
          final said =
              '${terminal.ends} ${terminal.bells} ${buffer.cursorX},${buffer.cursorY} '
              '${terminal.cursorVisibleMode} ${cell.getForeground(max(0, buffer.cursorX - 1))}\n$buffer';
          terminal.dispose();
          return said;
        }

        final whole = become([text]);
        expect(whole, contains('ok'), reason: jsonEncode(text));
        expect(become(text.split('')), whole, reason: jsonEncode(text));
        for (var cut = 0; cut <= text.length; cut++) {
          expect(
            become([text.substring(0, cut), text.substring(cut)]),
            whole,
            reason: '$cut ${jsonEncode(text)}',
          );
        }
      }
    });

    test('takes a bound time for each thing written after it', () {
      for (final open in [
        '[', '(', ']', ']0;', ']8;;', ']52;c;', 'P', 'Pq', 'P+q', 'X', '^', //
        '_', '_G',
      ]) {
        final terminal = _Counting()..write('\x1b$open\n\x07');
        final before = terminal.ends;
        if (open.startsWith(']52')) terminal.write('A' * 100000);
        final watch = Stopwatch()..start();
        for (var i = 0; i < 1000; i++) {
          terminal.write(';\n');
        }
        // A thousand of them come in eight seconds at the soonest.
        expect(watch.elapsedMilliseconds, lessThan(1000), reason: open);
        expect(terminal.ends - before, lessThanOrEqualTo(1000), reason: open);
        terminal.dispose();
      }
    });

    test('is forgotten with the program, and hides nothing after it', () {
      for (final start in [
        '\x1b[3\n',
        '\x9b?2\n',
        '\x1b(\n',
        '\x1b]0;x',
        '\x9d8;;',
      ]) {
        final (screen, _) = _screen();
        screen.add(bytes('one $start'));
        expect(screen.unread, 0);
        screen.begin();
        screen.add(bytes('hello'));
        expect(screen.text(), contains('hello'), reason: jsonEncode(start));
        screen.add(bytes(' $start'));
        modelOf(screen).reset();
        screen.add(bytes('mello'));
        expect(screen.text(), contains('mello'), reason: jsonEncode(start));
      }
    });
  });

  test('giving back more keyboard modes than were taken costs nothing', () {
    final terminal = _Counting()..write('\x1b[>1u' * 5000);
    final watch = Stopwatch()..start();
    for (final count in ['99999', '9223372036854775807', '9' * 30, '0']) {
      terminal.write('\x1b[<${count}u' * 1000);
    }
    expect(watch.elapsedMilliseconds, lessThan(1000));
    terminal.dispose();
  });

  test('a few letters that cost much are not all read in one turn', () async {
    for (final each in ['a\x1b[99999b', '\x1b#8', '\x1b[2J', '\x1b[1;1*y']) {
      final (screen, _) = _screen(columns: 200, rows: 50);
      TerminalModel.budget = 1;
      final many = each * (4096 ~/ each.length);
      screen.add(bytes(many));
      expect(
        screen.unread,
        greaterThan(many.length * 3 ~/ 4),
        reason: jsonEncode(each),
      );
      TerminalModel.budget = 1000000000;
    }
  });
}
