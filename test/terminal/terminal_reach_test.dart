// A terminal for a screen reader, and for a finger and the keyboard of a phone.
import 'dart:convert';

import 'package:caney/src/terminal/held_keys.dart';
import 'package:caney/src/terminal/terminal_key_row.dart';
import 'package:caney/src/terminal/terminal_model.dart';
import 'package:caney/src/terminal/terminal_screen.dart' show modelOf;
import 'package:caney/terminal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final class _Shell {
  _Shell({bool takesInput = true}) {
    screen = TerminalScreen(
      onInput: (bytes) => typed += utf8.decode(bytes),
      takesInput: takesInput,
    );
    addTearDown(screen.dispose);
    addTearDown(node.dispose);
  }

  late final TerminalScreen screen;
  final node = FocusNode();
  String typed = '';

  void print(String text) => screen.add(utf8.encode(text));

  Future<void> show(WidgetTester tester, {bool? keyRow}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalScreenView(
            screen,
            focusNode: node,
            autofocus: true,
            keyRow: keyRow,
          ),
        ),
      ),
    );
    await tester.pump();
    typed = '';
  }
}

const _phones = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

void main() {
  setUp(() => TerminalModel.budget = 1000000000);

  group('a screen reader', () {
    /// What was said, once printing has stopped.
    Future<List<String>> said(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      return [for (final each in tester.takeAnnouncements()) each.message];
    }

    testWidgets(
      'is told what was printed, once it has stopped, and not what is '
      'typed',
      (tester) async {
        final handle = tester.ensureSemantics();
        final it = _Shell()..print('\$ ');
        await it.show(tester);
        await said(tester);
        it.print('ls');
        expect(await said(tester), isEmpty, reason: 'the echo');
        it.print('\r\none\r\n');
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeAnnouncements(), isEmpty, reason: 'it may go on');
        it.print('two\r\n\$ ');
        expect(await said(tester), ['one\ntwo\n\$']);
        it.print('\r\n${[for (var i = 0; i < 100; i++) 'l$i'].join('\r\n')}');
        final long = (await said(tester)).single.split('\n');
        expect(long, hasLength(21));
        expect(long.first, '80 lines before this');
        expect(long.last, 'l99');
        handle.dispose();
      },
    );

    testWidgets('is told nothing of a terminal without the keyboard, nor what '
        'a full-screen program draws', (tester) async {
      final handle = tester.ensureSemantics();
      final it = _Shell();
      await it.show(tester);
      await said(tester);
      it.print('\x1b[?1049h\x1b[Hone\r\ntwo\r\nthree');
      expect(await said(tester), isEmpty);
      it.print('\x1b[?1049l');
      expect(await said(tester), isEmpty);
      it.node.unfocus();
      await tester.pump();
      it.print('one\r\ntwo');
      expect(await said(tester), isEmpty);
      it.node.requestFocus();
      await tester.pump();
      expect(await said(tester), isEmpty, reason: 'printed before');
      handle.dispose();
    });

    testWidgets('reads the line of the cursor and each line in view', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final it = _Shell()..print('first\r\n\r\nthird\r\n\$ typed');
      await it.show(tester);
      await said(tester);
      expect(
        find.semantics.byPredicate((node) => node.value == '\$ typed'),
        findsOne,
      );
      final first = find.semantics.byLabel('first').evaluate().single;
      final third = find.semantics.byLabel('third').evaluate().single;
      expect(first.rect.height, greaterThan(8));
      expect(third.rect.top, closeTo(2 * first.rect.height + 6, 1.5));
      it.print('\r\n' * 200);
      // Drawn at the end, which moves the lines.
      await tester.pump();
      await said(tester);
      expect(find.semantics.byLabel('first'), findsNothing);
      handle.dispose();
    });

    testWidgets('that is not there costs nothing', (tester) async {
      final it = _Shell()..print('first');
      await it.show(tester);
      it.print('second');
      expect(tester.takeAnnouncements(), isEmpty);
      await tester.pump();
      // A timer of it would fail the test as it ends.
    }, semanticsEnabled: false);
  });

  group('the row of keys', () {
    testWidgets('is there while a phone\'s keyboard is up', (tester) async {
      addTearDown(tester.view.reset);
      final it = _Shell();
      await it.show(tester);
      expect(find.byType(TerminalKeyRow), findsNothing);
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      await tester.pump();
      expect(find.byType(TerminalKeyRow), findsOneWidget);
      it.screen.takesInput = false;
      await tester.pump();
      expect(find.byType(TerminalKeyRow), findsNothing);
      it.screen.takesInput = true;
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pump();
      expect(find.byType(TerminalKeyRow), findsNothing);
    }, variant: _phones);

    testWidgets('gives its keys to the program, and keeps the focus where it '
        'is', (tester) async {
      final it = _Shell();
      await it.show(tester, keyRow: true);
      await tester.tap(find.text('Esc'));
      await tester.tap(find.text('Tab'));
      await tester.tap(find.byIcon(Icons.arrow_upward));
      await tester.pump();
      expect(it.typed, '\x1b\t\x1b[A');
      expect(it.node.hasPrimaryFocus, isTrue);
      it.typed = '';
      final finger = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.arrow_back)),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 200));
      await finger.up();
      await tester.pump(const Duration(seconds: 1));
      final times = '\x1b[D'.allMatches(it.typed).length;
      expect(times, inInclusiveRange(2, 6), reason: 'it repeats, and stops');
    }, variant: _phones);

    testWidgets('holds Ctrl and Alt for the next key, or until pressed again', (
      tester,
    ) async {
      final it = _Shell();
      await it.show(tester, keyRow: true);
      Future<String> type(String text) async {
        it.typed = '';
        // The field holds two spaces, by which a deletion alone is seen.
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: '  $text',
            selection: TextSelection.collapsed(offset: 2 + text.length),
          ),
        );
        await tester.pump();
        return it.typed;
      }

      final held = (modelOf(it.screen).terminal as dynamic).held as HeldKeys;
      await tester.tap(find.text('Ctrl'));
      expect(await type('c'), '\x03');
      expect(await type('c'), 'c');
      await tester.tap(find.text('Alt'));
      expect(await type('b'), '\x1bb');
      expect(await type('b'), 'b');
      await tester.tap(find.text('Ctrl'));
      await tester.tap(find.text('Ctrl'));
      expect(held.ctrl, Hold.kept);
      expect(await type('a'), '\x01');
      expect(await type('e'), '\x05');
      await tester.tap(find.text('Ctrl'));
      expect(await type('e'), 'e');
      await tester.tap(find.text('Alt'));
      expect(await type('é'), '\x1bé');
      await tester.tap(find.text('Ctrl'));
      expect(await type('word'), 'word', reason: 'a word is no chord');
      expect(held.any, isFalse);
      await tester.tap(find.text('Ctrl'));
      it.screen.begin();
      expect(held.any, isFalse);
    }, variant: _phones);
  });

  testWidgets('a finger held selects a word, and the menu opens as it lifts', (
    tester,
  ) async {
    final it = _Shell()..print('some words');
    await it.show(tester);
    final at = tester.getTopLeft(find.byType(TerminalScreenView));
    final finger = await tester.startGesture(at + const Offset(20, 14));
    await tester.pump(const Duration(milliseconds: 700));
    expect(it.screen.selection, 'some');
    expect(find.text('Copy'), findsNothing);
    await finger.up();
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOneWidget);
    await tester.tapAt(const Offset(700, 500));
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsNothing);
    await tester.tapAt(at + const Offset(20, 14));
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsNothing, reason: 'a tap is no hold');
    // xterm2 waits for a second tap.
    await tester.pump(const Duration(milliseconds: 500));
  }, variant: _phones);
}
