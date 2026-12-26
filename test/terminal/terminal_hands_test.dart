// What the person does at a terminal reaches the program once, as they meant it: held keys, a phone's keyboard, a slow clipboard,
// questions in a small pane.
import 'dart:async';
import 'dart:convert';

import 'package:caney/src/terminal/terminal_find_bar.dart';
import 'package:caney/src/terminal/terminal_model.dart';
import 'package:caney/src/terminal/terminal_screen.dart' show modelOf;
import 'package:caney/src/terminal/terminal_strip.dart';
import 'package:caney/terminal.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _ctrl = LogicalKeyboardKey.controlLeft;

final class _Shell {
  _Shell() {
    screen = TerminalScreen(onInput: (bytes) => sent.add(utf8.decode(bytes)));
    addTearDown(screen.dispose);
    addTearDown(node.dispose);
    addTearDown(other.dispose);
  }

  late final TerminalScreen screen;
  final node = FocusNode();
  final other = FocusNode();
  final sent = <String>[];

  /// What was typed since the last time.
  String get took {
    final all = sent.join();
    sent.clear();
    return all;
  }

  TerminalModel get model => modelOf(screen);
  void print(String text) => screen.add(utf8.encode(text));
  void asksToCopy(String text) =>
      print('\x1b]52;c;${base64.encode(utf8.encode(text))}\x07');

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(780, 500),
    double scale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(800, 600),
            textScaler: TextScaler.linear(scale),
          ),
          child: Scaffold(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox.fromSize(
                  size: size,
                  child: TerminalScreenView(
                    screen,
                    focusNode: node,
                    autofocus: true,
                  ),
                ),
                Focus(focusNode: other, child: const SizedBox(height: 10)),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    sent.clear();
  }
}

/// The platform's clipboard: [text], once [ready] is done.
void _clipboard(
  WidgetTester tester, {
  String text = '',
  Future<void>? ready,
  List<String>? written,
}) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      written?.add((call.arguments as Map)['text'] as String);
    }
    if (call.method != 'Clipboard.getData') return null;
    await ready;
    return {'text': text};
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
}

Future<void> _holdOn(WidgetTester tester, LogicalKeyboardKey key) async {
  for (var i = 0; i < 3; i++) {
    await tester.sendKeyRepeatEvent(key);
    await tester.pump();
  }
}

const _phones = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});
final _windows = TargetPlatformVariant.only(TargetPlatform.windows);
final _linux = TargetPlatformVariant.only(TargetPlatform.linux);

void main() {
  setUp(() => TerminalModel.budget = 1000000000);

  group('a key held', () {
    testWidgets('goes to the program as often as it repeats, each in a call '
        'of its own', (tester) async {
      final it = _Shell();
      await it.show(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.backspace);
      await _holdOn(tester, LogicalKeyboardKey.backspace);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.backspace);
      expect(it.sent, ['\x7f', '\x7f', '\x7f', '\x7f']);
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('on "Paste" does not run the last line', (tester) async {
      final it = _Shell();
      await it.show(tester);
      it.model.paste('one\ntwo', byPerson: true);
      await tester.pump();
      await tester.pump();
      Focus.of(tester.element(find.text('Paste'))).requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
      expect(it.node.hasPrimaryFocus, isTrue);
      await _holdOn(tester, LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      expect(it.took, 'one\rtwo');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(it.took, '\r');
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('that copied does not interrupt', (tester) async {
      final written = <String>[];
      _clipboard(tester, written: written);
      final it = _Shell()..print('hello');
      await it.show(tester);
      it.screen.selectAll();
      await tester.sendKeyDownEvent(_ctrl);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyC);
      await _holdOn(tester, LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyC);
      expect(it.took, '');
      expect(written, ['hello']);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(_ctrl);
      expect(it.took, '\x03');
    }, variant: _windows);

    testWidgets('that closed the search does not go on into the program', (
      tester,
    ) async {
      final it = _Shell();
      await it.show(tester);
      it.screen.find();
      await tester.pump();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump();
      expect(find.byType(TerminalFindBar), findsNothing);
      await _holdOn(tester, LogicalKeyboardKey.escape);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      expect(it.took, '');
    }, variant: TargetPlatformVariant.desktop());
  });

  testWidgets('a phone\'s delete is a call of its own', (tester) async {
    final it = _Shell();
    await it.show(tester);
    final had = tester.testTextInput.editingState!['text'] as String;
    for (var i = 0; i < 2; i++) {
      final text = had.substring(0, had.length - 1);
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ),
      );
      await tester.pump();
    }
    expect(it.sent, ['\x7f', '\x7f']);
  }, variant: _phones);

  testWidgets('lines from a phone\'s keyboard are asked about as a paste is', (
    tester,
  ) async {
    final it = _Shell();
    await it.show(tester);
    void commits(String text) {
      final had = tester.testTextInput.editingState!['text'] as String;
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: '$had$text',
          selection: TextSelection.collapsed(offset: had.length + text.length),
        ),
      );
    }

    commits('word ');
    await tester.pump();
    expect(it.took, 'word ');
    commits('echo one\necho two\n');
    await tester.pump();
    expect(it.took, '');
    expect(find.byType(TerminalStrip), findsOneWidget);
    await tester.tap(find.text('Don’t'));
    await tester.pump();
    commits('a\x1b[201~\x03b');
    await tester.pump();
    expect(it.took, matches(r'^a[ -~]*b$'));
    commits('\n');
    await tester.pump();
    expect(it.took, '\r', reason: 'the Enter key of some keyboards');
  }, variant: _phones);

  testWidgets('Ctrl+C interrupts when what is selected is blank', (
    tester,
  ) async {
    final written = <String>[];
    _clipboard(tester, written: written);
    final it = _Shell()..print('hello');
    await it.show(tester);
    final buffer = it.model.terminal.buffer;
    it.model.controller.setSelection(
      buffer.createAnchor(10, 0),
      buffer.createAnchor(20, 2),
    );
    await tester.sendKeyDownEvent(_ctrl);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(_ctrl);
    expect(it.took, '\x03');
    expect(it.model.controller.selection, isNull);
    expect(written, isEmpty);
  }, variant: _windows);

  testWidgets('a key whose release the window never heard works again', (
    tester,
  ) async {
    final it = _Shell();
    await it.show(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    expect(it.took, '\r');
    // Released in another program's window.
    it.other.requestFocus();
    await tester.pump(const Duration(seconds: 5));
    it.node.requestFocus();
    await tester.pump(const Duration(seconds: 2));
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    expect(it.took, '\r');
  }, variant: _linux);

  testWidgets('a key still held as the terminal gets the keyboard is not '
      'heard, however long it is', (tester) async {
    final it = _Shell();
    await it.show(tester);
    it.other.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    it.node.requestFocus();
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 500));
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    expect(it.took, '');
  }, variant: _linux);

  group('a slow clipboard:', () {
    late List<Completer<String>> reads;
    Future<_Shell> shell(WidgetTester tester) async {
      reads = [];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method != 'Clipboard.getData') return null;
        reads.add(Completer());
        return {'text': await reads.last.future};
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final it = _Shell();
      await it.show(tester);
      return it;
    }

    Future<void> ctrlV(WidgetTester tester) async {
      await tester.sendKeyDownEvent(_ctrl);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(_ctrl);
      await tester.pump();
    }

    Future<void> answers(WidgetTester tester, int which, String text) async {
      reads[which].complete(text);
      await tester.pump();
      await tester.pump();
    }

    TerminalNotice? said(_Shell it) => switch (it.model.strip.value) {
      Said(:final why) => why,
      _ => null,
    };

    testWidgets('what is typed meanwhile comes after the paste', (
      tester,
    ) async {
      final it = await shell(tester);
      await ctrlV(tester);
      it.model.terminal.textInput('b');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 500));
      expect(it.sent, isEmpty);
      await answers(tester, 0, 'ls');
      expect(it.sent, ['ls', 'b', '\r']);
    }, variant: _linux);

    testWidgets('two pastes and a letter keep their order, whichever is read '
        'first', (tester) async {
      final it = await shell(tester);
      await ctrlV(tester);
      it.model.terminal.textInput('a');
      await ctrlV(tester);
      it.model.terminal.textInput('b');
      await answers(tester, 1, 'P2');
      expect(it.sent, isEmpty);
      await answers(tester, 0, 'P1');
      expect(it.sent, ['P1', 'a', 'P2', 'b']);
    }, variant: _linux);

    testWidgets('a paste that would come into the middle of what is typed is '
        'given up, and that is said', (tester) async {
      final it = await shell(tester);
      await ctrlV(tester);
      it.model.terminal.textInput('b');
      await tester.pump(const Duration(milliseconds: 1100));
      expect(it.sent, ['b']);
      expect(said(it), TerminalNotice.pasteLate);
      await answers(tester, 0, 'ls');
      expect(it.sent, ['b']);
      it.model.strip.value = null;
      await ctrlV(tester);
      await tester.pump(const Duration(seconds: 2));
      expect(it.sent, ['b']);
      it.model.terminal.textInput('c');
      expect(it.sent, ['b', 'c']);
      expect(said(it), TerminalNotice.pasteLate);
      await answers(tester, 1, 'ls');
      expect(it.sent, ['b', 'c']);
    }, variant: _linux);

    testWidgets('where nothing is typed it may take its time, and the pointer '
        'types nothing', (tester) async {
      final it = await shell(tester);
      it.print('\x1b[?1003h\x1b[?1006h\x1b[?1004h');
      it.sent.clear();
      await ctrlV(tester);
      await tester.pump(const Duration(seconds: 3));
      it.model.terminal.onOutput!('\x1b[<35;4;5M');
      it.model.terminal.onOutput!('\x1b[O');
      expect(it.sent, ['\x1b[<35;4;5M', '\x1b[O']);
      await answers(tester, 0, 'ls');
      expect(it.sent.last, 'ls');
    }, variant: _linux);

    testWidgets('a paste for the program before is not given to the next', (
      tester,
    ) async {
      final it = await shell(tester);
      await ctrlV(tester);
      it.screen.begin();
      await answers(tester, 0, 'old');
      expect(it.sent, isEmpty);
      await ctrlV(tester);
      it.screen
        ..takesInput = false
        ..takesInput = true;
      await answers(tester, 1, 'old');
      expect(it.sent, isEmpty);
      expect(it.model.strip.value, isNull);
      await ctrlV(tester);
      await answers(tester, 2, 'new');
      expect(it.sent, ['new']);
    }, variant: _linux);

    testWidgets('the Enter after a paste that is asked about is not typed '
        'before the question', (tester) async {
      final it = await shell(tester);
      await ctrlV(tester);
      await ctrlV(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await answers(tester, 0, 'one\ntwo');
      await answers(tester, 1, 'three\nfour');
      expect(it.sent, isEmpty);
      expect(
        it.model.strip.value,
        isA<PasteAsked>().having((asked) => asked.text, 'text', 'one\rtwo'),
      );
      await tester.tap(find.text('Paste'));
      await tester.pump();
      expect(it.sent, ['one\rtwo']);
    }, variant: _linux);
  });

  group('a question', () {
    for (final (size, scale) in [
      (const Size(400, 120), 1.0),
      (const Size(300, 200), 2.0),
      (const Size(300, 90), 1.0),
      (const Size(780, 500), 1.0),
    ]) {
      testWidgets(
        'in ${size.width} by ${size.height} at text $scale: its text is seen and each answer reached',
        (tester) async {
          for (final (answer, sent) in [
            ('Paste', 'a one\ra two'),
            ('Don’t', ''),
          ]) {
            final it = _Shell();
            await it.show(tester, size: size, scale: scale);
            it.model.paste('a one\na two', byPerson: true);
            await tester.pump();
            await tester.pump();
            expect(tester.takeException(), isNull);
            final pane = tester.getRect(find.byType(TerminalScreenView));
            await tester.ensureVisible(find.text('a one'));
            await tester.pump();
            final line = tester.getRect(find.text('a one'));
            final clip = tester.getRect(
              find
                  .ancestor(
                    of: find.text('a one'),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            );
            expect(
              line.intersect(clip).intersect(pane).height,
              greaterThan(line.height * .9),
            );
            await tester.ensureVisible(find.text(answer));
            await tester.pump();
            await tester.tap(find.text(answer));
            await tester.pump();
            expect(it.took, sent);
            await tester.pumpWidget(const SizedBox());
          }
        },
        variant: _linux,
      );
    }

    /// How much of [line] can be seen, of 1.
    double seen(WidgetTester tester, String line) {
      final text = find.text(line);
      if (text.evaluate().isEmpty) return 0;
      final box = tester.getRect(text);
      var clip = tester.getRect(find.byType(TerminalScreenView));
      for (final each
          in find
              .ancestor(of: text, matching: find.byType(Scrollable))
              .evaluate()) {
        final object = each.renderObject! as RenderBox;
        clip = clip.intersect(object.localToGlobal(Offset.zero) & object.size);
      }
      final shown = box.intersect(clip);
      return shown.width <= 0 || shown.height <= 0
          ? 0
          : shown.height / box.height;
    }

    for (final (size, scale) in [
      (const Size(300, 200), 2.0),
      (const Size(400, 40), 1.0),
      (const Size(300, 90), 1.0),
    ]) {
      testWidgets('in ${size.width} by ${size.height} at text $scale has a '
          'line in view from the start, and every one by the keyboard', (
        tester,
      ) async {
        final it = _Shell();
        await it.show(tester, size: size, scale: scale);
        final lines = [for (var i = 1; i <= 30; i++) 'line $i.'];
        it.model.paste(lines.join('\n'), byPerson: true);
        await tester.pump();
        await tester.pump();
        await tester.pump();
        expect(seen(tester, 'line 1.'), greaterThan(.9));
        if (size.height > 100) expect(seen(tester, 'Don’t'), greaterThan(.9));
        final all = <String>{};
        for (final key in [
          LogicalKeyboardKey.arrowDown,
          LogicalKeyboardKey.arrowUp,
        ]) {
          all.clear();
          for (var i = 0; i < 90; i++) {
            all.addAll(lines.where((line) => seen(tester, line) > .9));
            await tester.sendKeyEvent(key);
            await tester.pump();
          }
          expect(all, containsAll(lines), reason: key.debugName);
        }
      }, variant: _linux);
    }

    testWidgets('leaves the numbers of the lines out where the text has no '
        'room beside them, and takes no yes without room for it', (
      tester,
    ) async {
      Future<(bool numbers, bool yes)> at(double width) async {
        final it = _Shell();
        await it.show(tester, size: Size(width, 500), scale: 2);
        it.model.paste(
          [for (var i = 1; i <= 1200; i++) 'command'].join('\n'),
          byPerson: true,
        );
        await tester.pump();
        await tester.pump();
        final button = find.ancestor(
          of: find.text('Paste', skipOffstage: false),
          matching: find.byType(TextButton, skipOffstage: false),
        );
        final result = (
          find.textContaining(RegExp(r'^ +1 +$')).evaluate().isNotEmpty,
          tester.widget<TextButton>(button).onPressed != null,
        );
        if (result.$2) {
          final line = find.text('command').first;
          expect(tester.getSize(line).height, lessThan(60), reason: 'one row');
        }
        tester.takeException();
        await tester.pumpWidget(const SizedBox());
        return result;
      }

      expect(await at(600), (true, true));
      expect(await at(260), (false, true));
      expect(await at(200), (false, false));
    }, variant: _linux);

    testWidgets('takes no yes in a pane too small for a line of it', (
      tester,
    ) async {
      final it = _Shell();
      await it.show(tester, size: const Size(400, 24));
      it.model.paste('one\ntwo', byPerson: true);
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      final button = find.ancestor(
        of: find.text('Paste', skipOffstage: false),
        matching: find.byType(TextButton, skipOffstage: false),
      );
      expect(tester.widget<TextButton>(button).onPressed, isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(it.took, '');
      expect(find.byType(TerminalStrip), findsNothing);
    }, variant: _linux);

    testWidgets('to copy comes twice to one who says no, and not again until '
        'another program begins', (tester) async {
      final it = _Shell();
      await it.show(tester);
      Future<void> no() async {
        await tester.pump();
        await tester.tap(find.text('Don’t'));
        await tester.pump();
      }

      it.asksToCopy('one');
      await no();
      expect(find.byType(TerminalStrip), findsNothing);
      it.asksToCopy('two');
      await no();
      expect(find.byType(TerminalStrip), findsOneWidget, reason: 'it is said');
      expect(it.model.strip.value, isA<Said>());
      await tester.pump(const Duration(seconds: 9));
      expect(find.byType(TerminalStrip), findsNothing);
      it.asksToCopy('three');
      await tester.pump();
      expect(find.byType(TerminalStrip), findsNothing, reason: 'said once');
      it.screen.begin();
      it.asksToCopy('four');
      await tester.pump();
      expect(find.text('four'), findsOneWidget);
    }, variant: _linux);

    testWidgets('to copy stays away though the person pasted something, until '
        'the app asks for it again', (tester) async {
      final it = _Shell();
      await it.show(tester);
      for (final text in ['one', 'two']) {
        it.asksToCopy(text);
        await tester.pump();
        await tester.tap(find.text('Don’t'));
        await tester.pump();
      }
      it.model.paste('a\nb', byPerson: true);
      await tester.pump();
      // It takes the place of what was said.
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Paste'));
      await tester.pump();
      it.asksToCopy('three');
      await tester.pump();
      expect(it.model.strip.value, isNull);
      it.screen.programCopies = ProgramCopies.asked;
      it.asksToCopy('four');
      await tester.pump();
      expect(find.text('four'), findsOneWidget);
    }, variant: _linux);

    testWidgets('that goes as another program begins gives the keyboard back, '
        'and takes it from nobody later', (tester) async {
      final it = _Shell();
      await it.show(tester);
      it.model.paste('one\ntwo', byPerson: true);
      await tester.pump();
      await tester.pump();
      expect(it.node.hasPrimaryFocus, isFalse);
      it.screen.begin();
      await tester.pump();
      await tester.pump();
      expect(it.node.hasPrimaryFocus, isTrue);
      it.other.requestFocus();
      await tester.pump();
      it.model.say(TerminalNotice.copyRefused);
      await tester.pump();
      await tester.pump(const Duration(seconds: 9));
      await tester.pump();
      expect(it.other.hasPrimaryFocus, isTrue);
    }, variant: _linux);

    testWidgets('shows letters written from the right in the order they are '
        'typed', (tester) async {
      final it = _Shell();
      await it.show(tester);
      const line = 'rm א 1 / 2';
      it.model.paste('$line\nls', byPerson: true);
      await tester.pump();
      final text = find.textContaining('א');
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: text, matching: find.byType(RichText)),
      );
      final drawn = paragraph.text.toPlainText();
      double at(String letter) => paragraph
          .getBoxesForSelection(
            TextSelection(
              baseOffset: drawn.indexOf(letter),
              extentOffset: drawn.indexOf(letter) + 1,
            ),
          )
          .single
          .left;
      expect([at('א'), at('1'), at('/'), at('2')], isSorted);
      expect(
        tester.getSemantics(text).label,
        contains(line),
        skip: !tester.binding.semanticsEnabled,
      );
    }, variant: _linux);
  });

  testWidgets('"Reset the terminal" puts back what a program that ended left, '
      'and the text stays', (tester) async {
    final it = _Shell()
      ..print(
        'kept\r\n\x1b[?1049h\x1b[?1000h\x1b[?1006h\x1b[?2004h\x1b[?25l\x1b[>5u\x1b[4h\x1b(0\x1b[31mx',
      );
    await it.show(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset the terminal'));
    await tester.pumpAndSettle();
    final terminal = it.model.terminal;
    expect(terminal.isUsingAltBuffer, isFalse);
    expect(terminal.bracketedPasteMode, isFalse);
    expect(terminal.cursorVisibleMode, isTrue);
    expect(terminal.kittyKeyboardMode, 0);
    it.print('qqq');
    expect(it.screen.text(), 'kept\nqqq');
    expect(it.sent.join(), '');
  }, variant: _linux);

  testWidgets('what is printed after the screen is cleared is told to a screen '
      'reader', (tester) async {
    final handle = tester.ensureSemantics();
    final it = _Shell()..print('one\r\ntwo\r\nthree\r\n\$ ');
    await it.show(tester);
    await tester.pump(const Duration(milliseconds: 600));
    tester.takeAnnouncements();
    it.print('\x1b[H\x1b[2J\x1b[3J\$ ls\r\nnew');
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      [for (final each in tester.takeAnnouncements()) each.message],
      ['\$ ls\nnew'],
    );
    handle.dispose();
  });
}

final isSorted = predicate<List<double>>((all) {
  for (var i = 1; i < all.length; i++) {
    if (all[i] <= all[i - 1]) return false;
  }
  return true;
}, 'from left to right');
