// The view of a terminal: what is typed, copied and pasted in it, and the strip that asks.
import 'dart:convert';
import 'dart:ui' show SemanticsAction;

import 'package:caney/caney.dart';
import 'package:caney/src/terminal/plain_text.dart';
import 'package:caney/src/terminal/terminal_model.dart';
import 'package:caney/src/terminal/terminal_screen.dart' show modelOf;
import 'package:caney/src/terminal/terminal_strip.dart';
import 'package:caney/src/windows/seam.dart' show FlutterWindows;
import 'package:caney/terminal.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _ctrl = LogicalKeyboardKey.controlLeft;
const _shift = LogicalKeyboardKey.shiftLeft;
const _meta = LogicalKeyboardKey.metaLeft;
const _alt = LogicalKeyboardKey.altLeft;

/// The platform's clipboard, which gives no test the machine's.
final class _Clipboard {
  _Clipboard(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        switch (call.method) {
          case 'Clipboard.setData':
            if (refuses) throw PlatformException(code: 'held');
            written.add((call.arguments as Map)['text'] as String);
          case 'Clipboard.getData':
            if (refuses) throw PlatformException(code: 'held');
            reads++;
            return {'text': text};
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
  }

  final written = <String>[];
  String text = '';
  int reads = 0;
  bool refuses = false;
}

final class _Terminal {
  _Terminal({bool takesInput = true}) {
    screen = TerminalScreen(
      onInput: (bytes) => typed += utf8.decode(bytes),
      onSize: (columns, rows) => sizes.add((columns, rows)),
      takesInput: takesInput,
    );
    addTearDown(screen.dispose);
  }

  late final TerminalScreen screen;
  final node = FocusNode(debugLabel: 'the terminal');
  String typed = '';
  final sizes = <(int, int)>[];

  TerminalModel get model => modelOf(screen);
  void print(String text) => screen.add(utf8.encode(text));
  void select(int from, int to) {
    final buffer = model.terminal.buffer;
    model.controller.setSelection(
      buffer.createAnchor(from, 0),
      buffer.createAnchor(to, 0),
    );
  }

  /// What was typed since the last time.
  String get took {
    final all = typed;
    typed = '';
    return all;
  }
}

Widget _app(Widget body) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: ThemeData(colorSchemeSeed: Colors.teal),
  home: Scaffold(body: body),
);

Future<_Terminal> _show(
  WidgetTester tester, {
  bool takesInput = true,
  bool Function(KeyEvent event)? leaves,
  bool controlVPastes = true,
  bool asksBeforeLines = true,
  VoidCallback? onAsksNoMore,
  ShellMenuItems? menu,
  Widget Function(Widget terminal)? around,
}) async {
  final it = _Terminal(takesInput: takesInput);
  addTearDown(it.node.dispose);
  final view = TerminalScreenView(
    it.screen,
    focusNode: it.node,
    autofocus: true,
    leaves: leaves,
    controlVPastes: controlVPastes,
    asksBeforeLines: asksBeforeLines,
    onAsksNoMore: onAsksNoMore,
    menu: menu,
  );
  await tester.pumpWidget(_app(around?.call(view) ?? view));
  await tester.pump();
  expect(it.node.hasPrimaryFocus, isTrue);
  return it;
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, [
  List<LogicalKeyboardKey> held = const [],
]) async {
  for (final each in held) {
    await tester.sendKeyDownEvent(each);
  }
  await tester.sendKeyEvent(key);
  for (final each in held.reversed) {
    await tester.sendKeyUpEvent(each);
  }
  await tester.pump();
}

typedef _Chord = (LogicalKeyboardKey, List<LogicalKeyboardKey>);

const _copies = <TargetPlatform, List<_Chord>>{
  TargetPlatform.windows: [
    (LogicalKeyboardKey.keyC, [_ctrl, _shift]),
    (LogicalKeyboardKey.insert, [_ctrl]),
  ],
  TargetPlatform.linux: [
    (LogicalKeyboardKey.keyC, [_ctrl, _shift]),
    (LogicalKeyboardKey.insert, [_ctrl]),
  ],
  TargetPlatform.macOS: [
    (LogicalKeyboardKey.keyC, [_meta]),
  ],
};
const _pastes = <TargetPlatform, List<_Chord>>{
  TargetPlatform.windows: [
    (LogicalKeyboardKey.keyV, [_ctrl]),
    (LogicalKeyboardKey.keyV, [_ctrl, _shift]),
    (LogicalKeyboardKey.insert, [_shift]),
  ],
  TargetPlatform.linux: [
    (LogicalKeyboardKey.keyV, [_ctrl]),
    (LogicalKeyboardKey.keyV, [_ctrl, _shift]),
    (LogicalKeyboardKey.insert, [_shift]),
  ],
  TargetPlatform.macOS: [
    (LogicalKeyboardKey.keyV, [_meta]),
  ],
};

void main() {
  // However slow the machine, what a test prints is read at once.
  setUp(() => TerminalModel.budget = 1000000000);
  tearDownAll(() => TerminalModel.budget = 4000);

  const desktops = TargetPlatformVariant({
    TargetPlatform.windows,
    TargetPlatform.linux,
    TargetPlatform.macOS,
  });
  const windows = TargetPlatformVariant({TargetPlatform.windows});
  const linux = TargetPlatformVariant({TargetPlatform.linux});
  TargetPlatform platform() => defaultTargetPlatform;

  group('typing', () {
    testWidgets('letters come by the text input, Enter and Ctrl+C by keys', (
      tester,
    ) async {
      final it = await _show(tester);
      expect(tester.testTextInput.hasAnyClients, isTrue);
      tester.testTextInput.enterText('ls é');
      await tester.pump();
      expect(it.took, 'ls é');
      await _press(tester, LogicalKeyboardKey.enter);
      expect(it.took, '\r');
      await _press(tester, LogicalKeyboardKey.keyC, [_ctrl]);
      expect(it.took, '\x03');
      await _press(tester, LogicalKeyboardKey.keyA, [_ctrl]);
      expect(it.took, '\x01', reason: 'the start of the line is the shell\'s');
      await _press(tester, LogicalKeyboardKey.tab);
      expect(it.took, '\t');
      expect(it.node.hasPrimaryFocus, isTrue);
    }, variant: desktops);

    testWidgets('what an input method composes comes once it is chosen, and '
        'its Enter is its own', (tester) async {
      final it = await _show(tester);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'ni',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 0, end: 2),
        ),
      );
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.enter);
      expect(it.took, '');
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '\u4f60',
          selection: TextSelection.collapsed(offset: 1),
        ),
      );
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.enter);
      expect(it.took, '\u4f60\r');
    }, variant: desktops);

    testWidgets('each of two windows has its own text input: every connection '
        'names the view it is for', (tester) async {
      final clients = <int?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.textInput,
        (call) async {
          if (call.method == 'TextInput.setClient') {
            final configuration = (call.arguments as List)[1] as Map;
            clients.add(configuration['viewId'] as int?);
          }
          return null;
        },
      );
      addTearDown(tester.testTextInput.register);
      final appWindows = FlutterWindows();
      addTearDown(appWindows.dispose);
      final first = _Terminal();
      final second = _Terminal();
      addTearDown(first.node.dispose);
      addTearDown(second.node.dispose);
      await tester.pumpWidget(
        appWindows.host(
          _app(
            TerminalScreenView(
              first.screen,
              focusNode: first.node,
              key: const Key('first'),
            ),
          ),
        ),
      );
      appWindows.open(
        WindowRequest(
          kind: 'test',
          title: 'second',
          size: const Size(500, 400),
          builder: (_) => _app(
            TerminalScreenView(
              second.screen,
              focusNode: second.node,
              key: const Key('second'),
            ),
          ),
        ),
      );
      await tester.pump();
      final views = [
        for (final key in ['first', 'second'])
          tester.viewOf(find.byKey(Key(key))).viewId,
      ];
      expect(views.toSet(), hasLength(2));
      for (final node in [first.node, second.node, first.node]) {
        node.requestFocus();
        await tester.pump();
      }
      expect(clients, [views[0], views[1], views[0]]);
    }, variant: desktops);

    testWidgets('what one looks on at takes no text, and its keys are the '
        'app\'s', (tester) async {
      final heard = <LogicalKeyboardKey>[];
      final it = await _show(
        tester,
        takesInput: false,
        around: (terminal) => Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent) heard.add(event.logicalKey);
            return KeyEventResult.ignored;
          },
          child: terminal,
        ),
      );
      expect(tester.testTextInput.hasAnyClients, isFalse);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(heard, [LogicalKeyboardKey.enter]);
      expect(it.took, '');
      // The right to type comes while the terminal has the focus.
      it.screen.takesInput = true;
      await tester.pump();
      expect(tester.testTextInput.hasAnyClients, isTrue);
      tester.testTextInput.enterText('a');
      await _press(tester, LogicalKeyboardKey.enter);
      expect(it.took, 'a\r');
    }, variant: linux);
  });

  group('the app\'s keys', () {
    final table = ShortcutTable(const [
      ShortcutSpec(id: 'palette', what: 'Open the palette', keys: 'Ctrl+K'),
    ]);

    testWidgets('run once, in the app and not in the program', (tester) async {
      var ran = 0;
      final bindings = {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            ran++,
      };
      for (final leaves in [true, false]) {
        final it = await _show(
          tester,
          leaves: leaves
              ? (event) =>
                    event.logicalKey == LogicalKeyboardKey.keyK &&
                    HardwareKeyboard.instance.isControlPressed
              : null,
          around: (terminal) =>
              CallbackShortcuts(bindings: bindings, child: terminal),
        );
        ran = 0;
        await _press(tester, LogicalKeyboardKey.keyK, [_ctrl]);
        expect(ran, leaves ? 1 : 0);
        expect(it.took, leaves ? '' : '\x0b');
        await tester.pumpWidget(const SizedBox());
      }
      expect(table.specs, hasLength(1));
    }, variant: linux);

    testWidgets('and what comes up goes where it went down: a program that '
        'hears of keys let go hears of none it did not see', (tester) async {
      final it = await _show(
        tester,
        leaves: (event) => event.logicalKey == LogicalKeyboardKey.f2,
      );
      it.print('\x1b[>11u');
      await _press(tester, LogicalKeyboardKey.f2);
      expect(it.took, '');
      await _press(tester, LogicalKeyboardKey.f3);
      expect(it.took, isNot(''));
    }, variant: linux);

    testWidgets('Ctrl+Alt+Shift+Escape leaves the terminal', (tester) async {
      final after = FocusNode();
      addTearDown(after.dispose);
      final it = await _show(
        tester,
        around: (terminal) => Column(
          children: [
            Expanded(child: terminal),
            TextButton(
              focusNode: after,
              onPressed: () {},
              child: const Text('after'),
            ),
          ],
        ),
      );
      await _press(tester, LogicalKeyboardKey.escape);
      expect(it.took, '\x1b');
      await _press(tester, LogicalKeyboardKey.escape, [_ctrl, _alt, _shift]);
      await tester.pump(Duration.zero);
      expect(it.took, '');
      expect(after.hasPrimaryFocus, isTrue);
    }, variant: desktops);
  });

  group('copying', () {
    testWidgets('its keys copy, keep the selection and send nothing', (
      tester,
    ) async {
      final clipboard = _Clipboard(tester);
      final it = await _show(tester);
      it.print('hello world');
      for (final (key, held) in _copies[platform()]!) {
        it.select(0, 5);
        await _press(tester, key, held);
        expect(clipboard.written, ['hello']);
        clipboard.written.clear();
        expect(it.screen.selection, 'hello');
        it.model.controller.clearSelection();
        await _press(tester, key, held);
        expect(clipboard.written, isEmpty);
      }
      expect(it.took, '');
    }, variant: desktops);

    testWidgets('Ctrl+C copies and clears on Windows; the next interrupts', (
      tester,
    ) async {
      final clipboard = _Clipboard(tester);
      final it = await _show(tester);
      it.print('hello');
      it.select(0, 5);
      await _press(tester, LogicalKeyboardKey.keyC, [_ctrl]);
      expect(clipboard.written, ['hello']);
      expect(it.took, '');
      await _press(tester, LogicalKeyboardKey.keyC, [_ctrl]);
      expect(clipboard.written, ['hello']);
      expect(it.took, '\x03');
    }, variant: windows);

    testWidgets(
      'Ctrl+C interrupts elsewhere, whatever is selected',
      (tester) async {
        final clipboard = _Clipboard(tester);
        final it = await _show(tester);
        it.print('hello');
        it.select(0, 5);
        await _press(tester, LogicalKeyboardKey.keyC, [_ctrl]);
        expect(it.took, '\x03');
        expect(clipboard.written, isEmpty);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.linux,
        TargetPlatform.macOS,
      }),
    );

    testWidgets('select all', (tester) async {
      final it = await _show(tester);
      it.print('one\r\ntwo');
      await _press(
        tester,
        LogicalKeyboardKey.keyA,
        platform() == TargetPlatform.macOS ? [_meta] : [_ctrl, _shift],
      );
      expect(it.screen.selection, 'one\ntwo');
      expect(it.took, '');
    }, variant: desktops);

    testWidgets('a refusal is said', (tester) async {
      final clipboard = _Clipboard(tester)..refuses = true;
      final it = await _show(tester);
      it.print('hello');
      it.select(0, 5);
      await _press(tester, LogicalKeyboardKey.insert, [_ctrl]);
      await tester.pump();
      expect(find.text('The text could not be copied.'), findsOneWidget);
      expect(clipboard.written, isEmpty);
      await tester.pump(const Duration(seconds: 9));
      expect(find.byType(TerminalStrip), findsNothing);
    }, variant: linux);

    testWidgets('the terminal copies its own cells, and an area of selectable '
        'text around it has its own text alone', (tester) async {
      final clipboard = _Clipboard(tester);
      final it = await _show(
        tester,
        around: (terminal) => SelectionArea(
          child: Column(
            children: [
              const Text('beside the terminal'),
              Expanded(child: terminal),
            ],
          ),
        ),
      );
      it.print('shell words here');
      it.select(0, 11);
      await _press(tester, LogicalKeyboardKey.keyC, [_ctrl, _shift]);
      expect(clipboard.written, ['shell words']);
      final text = find.text('beside the terminal');
      final drag = await tester.startGesture(
        tester.getTopLeft(text) + const Offset(1, 4),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await drag.moveTo(tester.getBottomRight(text) - const Offset(1, 4));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.keyA, [_ctrl]);
      await _press(tester, LogicalKeyboardKey.keyC, [_ctrl]);
      expect(clipboard.written.last, contains('beside the terminal'));
      expect(clipboard.written.last, isNot(contains('shell words')));
    }, variant: linux);
  });

  group('pasting', () {
    testWidgets('its keys paste', (tester) async {
      final clipboard = _Clipboard(tester)..text = 'echo hi';
      final it = await _show(tester);
      for (final (key, held) in _pastes[platform()]!) {
        await _press(tester, key, held);
        await tester.pump();
        expect(it.took, 'echo hi', reason: '$key');
      }
      expect(clipboard.reads, _pastes[platform()]!.length);
      expect(clipboard.written, isEmpty);
    }, variant: desktops);

    testWidgets('Ctrl+V is the program\'s when the app says so', (
      tester,
    ) async {
      final clipboard = _Clipboard(tester)..text = 'echo hi';
      final it = await _show(tester, controlVPastes: false);
      await _press(tester, LogicalKeyboardKey.keyV, [_ctrl]);
      expect(it.took, '\x16');
      expect(clipboard.reads, 0);
      await _press(tester, LogicalKeyboardKey.keyV, [_ctrl, _shift]);
      await tester.pump();
      expect(it.took, 'echo hi');
    }, variant: linux);

    testWidgets('of many lines goes in at once where the program knows a '
        'paste', (tester) async {
      final lines = [for (var i = 0; i < 5000; i++) 'line $i'].join('\r\n');
      _Clipboard(tester).text = lines;
      final it = await _show(tester);
      it.print('\x1b[?2004h');
      await _press(tester, LogicalKeyboardKey.keyV, [_ctrl]);
      await tester.pump();
      expect(find.byType(TerminalStrip), findsNothing);
      expect(it.took, '\x1b[200~${lines.replaceAll('\r\n', '\r')}\x1b[201~');
    }, variant: linux);

    testWidgets('of lines that would run is asked about, with the keyboard on '
        '"Don\'t"', (tester) async {
      _Clipboard(tester).text = 'one\ntwo\n';
      final it = await _show(tester);
      Future<void> paste() async {
        final (key, held) = _pastes[platform()]!.first;
        await _press(tester, key, held);
        await tester.pump();
        await tester.pump();
      }

      await paste();
      expect(
        find.text('This text has 2 lines, and each would run as it arrives'),
        findsOneWidget,
      );
      expect(find.text('one'), findsOneWidget);
      expect(find.text('two'), findsOneWidget);
      expect(find.text('Paste, and do not ask again'), findsNothing);
      expect(it.took, '');
      await _press(tester, LogicalKeyboardKey.enter);
      expect(find.byType(TerminalStrip), findsNothing);
      expect(it.took, '');
      await tester.pump();
      expect(it.node.hasPrimaryFocus, isTrue);

      await paste();
      await _press(tester, LogicalKeyboardKey.escape);
      expect(it.took, '');
      await tester.pump();
      expect(it.node.hasPrimaryFocus, isTrue);

      await paste();
      await tester.tap(find.text('Paste'));
      await tester.pump();
      expect(it.took, 'one\rtwo\r', reason: 'at once: they asked for it');
      await tester.pump();
      expect(it.node.hasPrimaryFocus, isTrue);
    }, variant: desktops);

    testWidgets('is asked about no more when the person says so, but a text '
        'from the app is', (tester) async {
      _Clipboard(tester).text = 'one\ntwo';
      final it = _Terminal();
      addTearDown(it.node.dispose);
      var asks = true;
      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, setState) => TerminalScreenView(
              it.screen,
              focusNode: it.node,
              autofocus: true,
              asksBeforeLines: asks,
              onAsksNoMore: () => setState(() => asks = false),
            ),
          ),
        ),
      );
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.keyV, [_ctrl]);
      await tester.pump();
      await tester.tap(find.text('Paste, and do not ask again'));
      await tester.pump();
      expect(it.took, 'one\rtwo');
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.keyV, [_ctrl]);
      await tester.pump();
      expect(it.took, 'one\rtwo');
      it.screen.paste('three\nfour');
      await tester.pump();
      expect(find.byType(TerminalStrip), findsOneWidget);
      expect(find.text('Paste, and do not ask again'), findsNothing);
      expect(it.took, '');
      expect(
        it.node.hasPrimaryFocus,
        isTrue,
        reason: 'the app asked, not the person',
      );
    }, variant: linux);

    testWidgets('that takes the place of a question gets no yes meant for that '
        'one', (tester) async {
      _Clipboard(tester).text = 'mine\nmine too';
      var asksNoMore = 0;
      final it = await _show(tester, onAsksNoMore: () => asksNoMore++);
      it.screen.paste('of the app\nlast');
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.keyV, [_ctrl]);
      await tester.pump();
      expect(find.text('mine too'), findsOneWidget);
      await tester.tap(find.text('Paste, and do not ask again'));
      await tester.tap(find.text('Paste'));
      await tester.pump();
      expect((it.took, asksNoMore), ('', 0));

      it.screen.paste('another\nof the app');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('Paste'));
      await tester.pump();
      expect(it.took, '');
      await tester.pump(const Duration(milliseconds: 700));
      await tester.tap(find.text('Paste'));
      await tester.pump();
      expect(it.took, 'another\rof the app');
    }, variant: linux);

    testWidgets('what went wrong is said', (tester) async {
      final clipboard = _Clipboard(tester);
      final it = await _show(tester);
      Future<void> expectSaid(String words) async {
        await _press(tester, LogicalKeyboardKey.keyV, [_ctrl]);
        await tester.pump();
        expect(find.text(words), findsOneWidget);
      }

      await expectSaid('There is no text to paste.');
      clipboard.refuses = true;
      await expectSaid(
        'The clipboard could not be read. In a browser, paste with the '
        'keyboard.',
      );
      it.screen.takesInput = false;
      await tester.pump();
      await expectSaid('This terminal takes no input now. Nothing was pasted.');
      expect(it.took, '');
    }, variant: linux);

    testWidgets('brings the end into view', (tester) async {
      _Clipboard(tester).text = 'x';
      final it = await _show(tester);
      it.print([for (var i = 0; i < 300; i++) 'line $i'].join('\r\n'));
      await tester.pump();
      final at = tester
          .state<ScrollableState>(find.byType(Scrollable).last)
          .position;
      expect(at.maxScrollExtent, greaterThan(0));
      await _press(tester, LogicalKeyboardKey.home, [_shift]);
      expect(at.pixels, 0);
      await _press(tester, LogicalKeyboardKey.pageDown, [_shift]);
      expect(at.pixels, at.viewportDimension);
      expect(it.took, '');
      await _press(tester, LogicalKeyboardKey.keyV, [_ctrl]);
      await tester.pump();
      await tester.pump();
      expect(at.pixels, at.maxScrollExtent);
      // A full-screen program scrolls for itself.
      it
        ..took
        ..print('\x1b[?1049h');
      await _press(tester, LogicalKeyboardKey.pageUp, [_shift]);
      expect(it.took, isNot(''));
    }, variant: linux);
  });

  group('a program that wants to copy', () {
    String asks(String text) =>
        '\x1b]52;c;${base64.encode(utf8.encode(text))}\x07';

    testWidgets('reaches the clipboard by no way but the person\'s press, '
        'focused or not', (tester) async {
      for (final focused in [true, false]) {
        final clipboard = _Clipboard(tester);
        final it = await _show(tester);
        if (!focused) {
          it.node.unfocus();
          await tester.pump();
        }
        it.print(asks('rm -rf x\u202e'));
        await tester.pump(const Duration(seconds: 5));
        expect(clipboard.written, isEmpty);
        expect(clipboard.reads, 0);
        expect(it.node.hasPrimaryFocus, focused, reason: 'it took no focus');
        expect(find.text('rm -rf x<202e>'), findsOneWidget);
        await tester.tap(find.text('Don’t'));
        await tester.pump();
        expect(clipboard.written, isEmpty);
        it.print(asks('two'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.text('Copy'));
        await tester.pump();
        expect(clipboard.written, ['two']);
        await tester.pumpWidget(const SizedBox());
      }
    }, variant: desktops);

    testWidgets('cannot come under a finger that is on its way down', (
      tester,
    ) async {
      final clipboard = _Clipboard(tester);
      final it = await _show(tester);
      it.print(asks('harmless'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      it.print(asks('other'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Copy'));
      await tester.pump();
      expect(clipboard.written, isEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Copy'));
      await tester.pump();
      expect(clipboard.written, isEmpty);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Copy'));
      await tester.pump();
      expect(clipboard.written, ['other']);
    });

    testWidgets('that puts another in its place gets no yes meant for the one '
        'before, by a press held, a key or a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      final clipboard = _Clipboard(tester);
      final it = await _show(tester);
      it.print(asks('harmless'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      final finger = await tester.startGesture(
        tester.getCenter(find.text('Copy')),
      );
      it.print(asks('second'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await finger.up();
      await tester.pump();
      expect(clipboard.written, isEmpty);

      it.print(asks('third'));
      await tester.pump();
      tester.semantics.tap(find.semantics.byLabel('Copy'));
      await tester.pump();
      expect(clipboard.written, isEmpty);
      await tester.pump(const Duration(seconds: 1));

      Focus.of(tester.element(find.text('Copy'))).requestFocus();
      await tester.pump();
      it.print(asks('fourth'));
      await tester.pump();
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.enter);
      expect(clipboard.written, isEmpty);
      expect(find.byType(TerminalStrip), findsNothing, reason: 'it said no');
      semantics.dispose();
    }, variant: linux);

    testWidgets('has every line of it shown, and how many there are', (
      tester,
    ) async {
      final clipboard = _Clipboard(tester);
      final it = await _show(tester);
      final long = '${'x' * 3000}; rm -rf y';
      final text = [
        'ls',
        long,
        for (var i = 3; i <= 60; i++) 'line $i',
        'end',
      ].join('\n');
      it.print(asks(text));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.text(
          'A program here wants to copy ${text.length} characters in 61 lines',
        ),
        findsOneWidget,
      );
      final list = find.descendant(
        of: find.byType(TerminalStrip),
        matching: find.byType(ListView),
      );
      expect(tester.getSize(list).height, lessThanOrEqualTo(180));
      // The end of the long line and of the text, by the keyboard.
      Focus.of(tester.element(find.text('Don’t'))).requestFocus();
      await tester.pump();
      final seen = <String>{};
      for (var i = 0; i < 40; i++) {
        for (final each in tester.widgetList<Text>(
          find.descendant(of: list, matching: find.byType(Text)),
        )) {
          seen.add(each.data!);
        }
        await _press(tester, LogicalKeyboardKey.pageDown);
      }
      expect(seen, containsAll(['x' * 2000, '${'x' * 1000}; rm -rf y', 'end']));
      expect(seen, containsAll([for (var i = 3; i <= 60; i++) 'line $i']));
      await tester.tap(find.text('Copy'));
      await tester.pump();
      expect(clipboard.written, [text]);
    }, variant: linux);

    testWidgets('may, always, once the person said so; a platform that '
        'refuses brings the question back', (tester) async {
      final clipboard = _Clipboard(tester);
      final it = await _show(tester);
      it.print(asks('one'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Always in this terminal'));
      it.print(asks('two'));
      await tester.pump();
      expect(clipboard.written, ['one', 'two']);
      expect(find.byType(TerminalStrip), findsNothing);
      clipboard.refuses = true;
      it.print(asks('three'));
      await tester.pump();
      await tester.pump();
      expect(find.text('three'), findsOneWidget);
    });
  });

  group('the menu', () {
    testWidgets('of the right button copies, pastes and selects, with the '
        'app\'s own after', (tester) async {
      final clipboard = _Clipboard(tester)..text = 'pasted';
      var ran = 0;
      final it = await _show(
        tester,
        menu: () => [ShellMenuItem(label: 'Attach', onPressed: () => ran++)],
      );
      it.print('hello');
      Future<void> choose(String label) async {
        await tester.tapAt(
          tester.getCenter(find.byType(TerminalScreenView)),
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await choose('Copy');
      expect(clipboard.written, isEmpty, reason: 'nothing is selected');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await choose('Select all');
      expect(it.screen.selection, 'hello');
      await choose('Copy');
      expect(clipboard.written, ['hello']);
      await choose('Paste');
      expect(it.took, 'pasted');
      await choose('Attach');
      expect(ran, 1);
      expect(it.node.hasPrimaryFocus, isTrue);
    }, variant: desktops);

    testWidgets('closes with a press on the terminal', (tester) async {
      await _show(tester);
      await tester.tapAt(
        const Offset(200, 200),
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(find.text('Select all'), findsOneWidget);
      await tester.tapAt(const Offset(600, 500), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(find.text('Select all'), findsNothing);
    });

    testWidgets('opens by its key, and Shift+F10 is the program\'s', (
      tester,
    ) async {
      final it = await _show(tester);
      await _press(tester, LogicalKeyboardKey.f10, [_shift]);
      expect(find.text('Select all'), findsNothing);
      expect(it.took, isNot(''));
      await _press(tester, LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(find.text('Select all'), findsOneWidget);
      expect(it.took, '');
    }, variant: linux);

    testWidgets('is not opened over a program that takes the mouse', (
      tester,
    ) async {
      final it = await _show(tester);
      it.print('\x1b[?1000h\x1b[?1006h');
      await tester.tapAt(
        tester.getCenter(find.byType(TerminalScreenView)),
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(find.text('Select all'), findsNothing);
      expect(it.took, startsWith('\x1b[<2;'));
    }, variant: linux);
  });

  group('the size', () {
    testWidgets('is what there is room for, and somebody else\'s while that '
        'holds', (tester) async {
      final it = await _show(tester);
      await tester.pump(const Duration(milliseconds: 100));
      final own = (it.screen.columns, it.screen.rows);
      expect(it.sizes, [own]);
      it.screen
        ..takesInput = false
        ..fixedSize = (columns: 200, rows: 50);
      await tester.pump(const Duration(milliseconds: 200));
      expect((it.screen.columns, it.screen.rows), (200, 50));
      expect(it.sizes, [own]);
      // The person gets the right to type: the program is told the size at once, though nothing was laid out anew.
      it.screen
        ..takesInput = true
        ..fixedSize = null;
      expect(it.sizes, [own, own]);
      expect((it.screen.columns, it.screen.rows), own);
      await tester.pump(const Duration(milliseconds: 200));
      expect((it.screen.columns, it.screen.rows), own);
      expect(it.sizes, [own, own]);
      it.print('\x1b[8;5;5t\x1b[5\$|');
      await tester.pump();
      expect((it.screen.columns, it.screen.rows), own);
    }, variant: linux);

    testWidgets('may matter to nobody: a serial line has none', (tester) async {
      var typed = '';
      final screen = TerminalScreen(
        onInput: (bytes) => typed += utf8.decode(bytes),
        takesInput: false,
      );
      addTearDown(screen.dispose);
      screen.begin();
      Future<void> draw(double width) async {
        await tester.pumpWidget(
          _app(
            Align(
              child: SizedBox(
                width: width,
                child: TerminalScreenView(screen, autofocus: true),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
      }

      await draw(600);
      screen
        ..takesInput = true
        ..begin();
      final columns = screen.columns;
      await draw(300);
      expect(screen.columns, lessThan(columns));
      screen.fixedSize = (columns: 80, rows: 24);
      await draw(400);
      screen.fixedSize = null;
      screen.begin();
      await draw(600);
      expect(screen.columns, columns);
      typed = '';
      await _press(tester, LogicalKeyboardKey.enter);
      expect(typed, '\r');
    });

    testWidgets('of the window\'s edges is the app\'s to keep free', (
      tester,
    ) async {
      final it = await _show(
        tester,
        around: (terminal) => MediaQuery(
          data: const MediaQueryData(padding: EdgeInsets.all(100)),
          child: terminal,
        ),
      );
      final with_ = (it.screen.columns, it.screen.rows);
      await tester.pumpWidget(const SizedBox());
      final other = await _show(tester);
      expect((other.screen.columns, other.screen.rows), with_);
    });
  });

  testWidgets('what is printed while it is not drawn is there after, at the '
      'end, and no size is told twice', (tester) async {
    final it = await _show(tester);
    it.print('before\r\n');
    await tester.pumpWidget(_app(const SizedBox()));
    final sizes = it.sizes.length;
    it.print([for (var i = 0; i < 100; i++) 'line $i\r\n'].join());
    await tester.pump();
    await tester.pumpWidget(
      _app(TerminalScreenView(it.screen, focusNode: it.node, autofocus: true)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(it.screen.text(), startsWith('before\nline 0'));
    expect(it.sizes, hasLength(sizes));
    final positions = tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .map((each) => each.position)
        .where(
          (each) => each.axis == Axis.vertical && each.maxScrollExtent > 0,
        );
    expect(positions.single.pixels, positions.single.maxScrollExtent);
  });

  testWidgets('a program asks for the colours it is drawn in, in whichever '
      'place the view is', (tester) async {
    final it = _Terminal();
    addTearDown(it.node.dispose);
    Widget view() => TerminalScreenView(it.screen, focusNode: it.node);
    await tester.pumpWidget(_app(view()));
    await tester.pumpWidget(_app(Row(children: [Expanded(child: view())])));
    await tester.pump();
    it.print('\x1b]11;?\x07\x1b]4;1;?\x07\x1b]4;16;?\x07\x1b]4;255;?\x07');
    expect(it.took, contains(']11;rgb:1e1e/1e1e/1e1e'));
    it.print('\x1b]4;1;?\x07');
    expect(it.took, contains(']4;1;rgb:cdcd/3131/3131'));
    it.print('\x1b]4;231;?\x07');
    expect(it.took, contains(']4;231;rgb:ffff/ffff/ffff'));
  });

  testWidgets('to a screen reader it is a text field with a name, which can be '
      'given the keyboard', (tester) async {
    final semantics = tester.ensureSemantics();
    final it = await _show(tester);
    final field = find.semantics.byLabel('Terminal');
    expect(
      field,
      isSemantics(
        isTextField: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
        isFocused: true,
        isReadOnly: false,
      ),
    );
    it.print('\x1b]2;top\x07');
    it.screen.takesInput = false;
    it.node.unfocus();
    await tester.pump();
    final named = find.semantics.byLabel('top');
    expect(named, isSemantics(isFocused: false, isReadOnly: true));
    tester.semantics.performAction(named, SemanticsAction.focus);
    await tester.pump();
    expect(it.node.hasPrimaryFocus, isTrue);
    semantics.dispose();
  });

  test('what is not seen in a text is shown', () {
    expect(
      shownPlainly('a\tb\x1b[0m\u202e\u200b\u0085\x7f'),
      'a\u2409b\u241b[0m<202e><200b><85>\u2421',
    );
    expect(shownPlainly('x' * 300), 'x' * 300);
    expect(shownPlainly('x' * 300, most: 200), '${'x' * 200}…');
    for (final (from, to) in [
      (0x200b, 0x200f),
      (0x202a, 0x202e),
      (0x2060, 0x2069),
      (0xfeff, 0xfeff),
      (0xe0020, 0xe007e),
      (0xad, 0xad),
    ]) {
      for (var rune = from; rune <= to; rune++) {
        expect(
          shownPlainly('a${String.fromCharCode(rune)}b'),
          'a<${rune.toRadixString(16)}>b',
        );
      }
    }
    // A long line is cut between characters, and nothing of it is left out.
    final rows = shownRows('${'x' * 9}\u{1f600}\nb\n', most: 10);
    expect([for (final row in rows) row.text], ['x' * 9, '\u{1f600}', 'b']);
    expect([for (final row in rows) row.number], [1, null, 2]);
  });
}
