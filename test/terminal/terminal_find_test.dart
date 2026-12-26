// The search in a terminal, its links and the size of its text.
import 'dart:convert';

import 'package:caney/src/terminal/terminal_find.dart';
import 'package:caney/src/terminal/terminal_find_bar.dart';
import 'package:caney/src/terminal/terminal_links.dart';
import 'package:caney/src/terminal/terminal_model.dart';
import 'package:caney/src/terminal/terminal_screen.dart' show modelOf;
import 'package:caney/terminal.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:xterm2/xterm.dart' show CellOffset;

const _ctrl = LogicalKeyboardKey.controlLeft;
const _shift = LogicalKeyboardKey.shiftLeft;
const _meta = LogicalKeyboardKey.metaLeft;

final class _Opened extends UrlLauncherPlatform
    with MockPlatformInterfaceMixin {
  final addresses = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    addresses.add(url);
    return true;
  }
}

TerminalScreen _screen({String prints = '', List<String>? typed}) {
  final screen = TerminalScreen(
    onInput: (bytes) => typed?.add(utf8.decode(bytes)),
  );
  addTearDown(screen.dispose);
  screen.add(utf8.encode(prints));
  return screen;
}

Future<FocusNode> _show(
  WidgetTester tester,
  TerminalScreen screen, {
  double fontSize = 13,
  ValueChanged<double>? onFontSize,
}) async {
  final node = FocusNode();
  addTearDown(node.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: TerminalScreenView(
          screen,
          focusNode: node,
          autofocus: true,
          fontSize: fontSize,
          onFontSize: onFontSize,
        ),
      ),
    ),
  );
  await tester.pump();
  return node;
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

/// The middle of a cell of the first screen.
Offset _cell(WidgetTester tester, TerminalScreen screen, int x, int y) {
  final view = tester.getRect(find.byType(TerminalScreenView));
  final terminal = modelOf(screen).terminal;
  return view.topLeft +
      Offset(
        6 + (x + .5) * ((view.width - 12) / terminal.viewWidth),
        6 + (y + .5) * 17,
      );
}

void main() {
  setUp(() => TerminalModel.budget = 1000000000);

  group('the search', () {
    testWidgets('opens by its key, starts at the newest and goes up', (
      tester,
    ) async {
      final typed = <String>[];
      final screen = _screen(
        prints: [for (var i = 0; i < 200; i++) 'line $i\r\n'].join(),
        typed: typed,
      );
      final node = await _show(tester, screen);
      await _press(tester, LogicalKeyboardKey.keyF, [_ctrl, _shift]);
      await tester.pump();
      expect(find.byType(TerminalFindBar), findsOneWidget);
      typed.clear();
      await tester.enterText(find.byType(TextField), 'LINE 1');
      await tester.pump();
      // 1, 10 to 19 and 100 to 199.
      expect(find.text('111 of 111'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(find.text('110 of 111'), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.enter, [_shift]);
      expect(find.text('1 of 111'), findsOneWidget, reason: 'around the end');
      final scroll = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(TerminalScreenView),
              matching: find.byWidgetPredicate(
                (each) =>
                    each is Scrollable &&
                    each.axisDirection == AxisDirection.down &&
                    each.controller != null,
              ),
            ),
          )
          .position;
      expect(scroll.pixels, 0, reason: 'the first lines are shown');

      await _press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(TerminalFindBar), findsNothing);
      expect(node.hasPrimaryFocus, isTrue);
      expect(screen.selection, 'line 1');
      expect(modelOf(screen).controller.searchHighlights, isEmpty);
      expect(typed, isEmpty, reason: 'nothing of it reaches the program');
    });

    testWidgets('stays at its match while the program prints', (tester) async {
      final screen = _screen(prints: 'an error\r\nfine\r\n');
      await _show(tester, screen);
      screen.find();
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'error');
      await tester.pump();
      expect(find.text('1 of 1'), findsOneWidget);
      screen.add(utf8.encode('another error\r\n'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('1 of 2'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'nowhere');
      await tester.pump();
      expect(find.text('Not found'), findsOneWidget);
    });

    testWidgets('takes what is selected, as text and not as a pattern', (
      tester,
    ) async {
      final screen = _screen(prints: 'a.c abc a.c');
      await _show(tester, screen);
      final model = modelOf(screen);
      model.controller.setSelection(
        model.terminal.buffer.createAnchor(0, 0),
        model.terminal.buffer.createAnchor(3, 0),
      );
      screen.find();
      await tester.pump();
      expect(find.text('2 of 2'), findsOneWidget);
    });

    testWidgets('goes over a screen that takes no input', (tester) async {
      final screen = _screen(prints: 'a record')..takesInput = false;
      await _show(tester, screen);
      await _press(tester, LogicalKeyboardKey.keyF, [_ctrl, _shift]);
      expect(find.byType(TerminalFindBar), findsOneWidget);
    });

    test('counts no more than it draws, and draws the newest', () {
      final screen = _screen(prints: 'x' * 3000);
      final search = modelOf(screen).find..open();
      search.look('x');
      expect(search.count, TerminalFind.most);
      expect(search.hasMore, isTrue);
      expect(search.at, TerminalFind.most - 1);
      final last = modelOf(screen).controller.searchHighlights.last;
      expect(last.p1.y * 80 + last.p1.x, 2999);
    });
  });

  group('a link', () {
    TerminalLink? at(String prints, int x, [int y = 0]) =>
        linkAt(modelOf(_screen(prints: prints)).terminal, CellOffset(x, y));

    test('is the address the program gave, whatever its text says', () {
      const link =
          '\x1b]8;;https://evil.example/x\x07https://bank.example\x1b]8;;\x07';
      expect(at(link, 3)?.address, 'https://evil.example/x');
      expect(at(link, 3)?.uri, Uri.parse('https://evil.example/x'));
      expect(at(link, 40), isNull);
    });

    test('of another kind, or with a user name, is shown and not opened', () {
      for (final address in [
        'file:///etc/passwd',
        'javascript:alert(1)',
        'https://bank.example@evil.example/',
        'mailto:a@b.example',
        'https://',
      ]) {
        final link = at('\x1b]8;;$address\x07here\x1b]8;;\x07', 1);
        expect(link?.uri, isNull, reason: address);
        expect(link?.address, address);
      }
    });

    test('is an address in the text, without what the sentence adds', () {
      expect(
        at('see https://a.example/b?c=d.', 5)?.address,
        'https://a.example/b?c=d',
      );
      expect(at('see https://a.example/b.', 23), isNull, reason: 'the dot');
      expect(
        at('(https://a.example/b_(c))', 5)?.address,
        'https://a.example/b_(c)',
      );
      expect(at('(https://a.example/b)', 5)?.address, 'https://a.example/b');
      expect(at('no address', 3), isNull);
      expect(at('ftp://a.example', 3), isNull);
    });

    test('goes on over the end of a row', () {
      final long = 'https://a.example/${'b' * 100}';
      expect(at(long, 3)?.address, long);
      expect(at(long, 3, 1)?.address, long);
      expect(at('$long\r\nnext', 2, 2), isNull);
    });

    test('of a line without an end is cut, and not opened', () {
      final long = 'https://a.example/${'b' * 5000}';
      final link = at('\x1b]8;;$long\x07here\x1b]8;;\x07', 1);
      expect(link?.uri, isNull);
      expect(link!.address.length, lessThan(2100));
    });

    for (final (platform, key, other) in [
      (TargetPlatform.windows, _ctrl, _meta),
      (TargetPlatform.macOS, _meta, _shift),
    ]) {
      testWidgets('is shown under the pointer and opened by a press with its '
          'key', (tester) async {
        final opened = _Opened();
        final before = UrlLauncherPlatform.instance;
        UrlLauncherPlatform.instance = opened;
        addTearDown(() => UrlLauncherPlatform.instance = before);
        final screen = _screen(
          prints: '\x1b]8;;https://evil.example/x\x07bank.example\x1b]8;;\x07',
        );
        await _show(tester, screen);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: _cell(tester, screen, 3, 0));
        await mouse.moveTo(_cell(tester, screen, 4, 0));
        await tester.pump();
        expect(find.text('https://evil.example/x'), findsOneWidget);
        Future<void> click() async {
          await mouse.down(_cell(tester, screen, 4, 0));
          await tester.pump(const Duration(milliseconds: 20));
          await mouse.up();
          await tester.pump(const Duration(milliseconds: 400));
        }

        await click();
        await tester.sendKeyDownEvent(other);
        await click();
        await tester.sendKeyUpEvent(other);
        expect(opened.addresses, isEmpty);
        await tester.sendKeyDownEvent(key);
        await click();
        expect(opened.addresses, ['https://evil.example/x']);

        // Another one, put under a pointer that holds still, is shown first.
        screen.add(
          utf8.encode(
            '\r\x1b]8;;https://other.example/\x07bank.example\x1b]8;;\x07',
          ),
        );
        await click();
        expect(opened.addresses, hasLength(1));
        expect(find.text('https://other.example/'), findsOneWidget);
        await click();
        await tester.sendKeyUpEvent(key);
        expect(opened.addresses.last, 'https://other.example/');
        await mouse.moveTo(const Offset(790, 590));
        await tester.pump();
        expect(find.text('https://other.example/'), findsNothing);
        await mouse.removePointer();
      }, variant: TargetPlatformVariant.only(platform));
    }

    testWidgets('is in the menu, by the pointer and, once found, by the key', (
      tester,
    ) async {
      final opened = _Opened();
      final before = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = opened;
      addTearDown(() => UrlLauncherPlatform.instance = before);
      final screen = _screen(prints: 'at https://a.example/b now');
      await _show(tester, screen);
      await tester.tapAt(
        _cell(tester, screen, 6, 0),
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open the link to a.example'));
      await tester.pumpAndSettle();
      expect(opened.addresses, ['https://a.example/b']);

      await _press(tester, LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(find.text('Copy the address of the link'), findsNothing);
      await _press(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      screen.find();
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'https');
      await _press(tester, LogicalKeyboardKey.escape);
      await _press(tester, LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(find.text('Copy the address of the link'), findsOneWidget);
    });
  });

  group('the size of the text', () {
    testWidgets('is the app\'s to set: its keys and entries only ask', (
      tester,
    ) async {
      final asked = <double>[];
      final typed = <String>[];
      final screen = _screen(typed: typed);
      await _show(tester, screen, fontSize: 15, onFontSize: asked.add);
      typed.clear();
      await _press(tester, LogicalKeyboardKey.equal, [_ctrl]);
      await _press(tester, LogicalKeyboardKey.numpadAdd, [_ctrl]);
      await _press(tester, LogicalKeyboardKey.minus, [_ctrl]);
      await _press(tester, LogicalKeyboardKey.digit0, [_ctrl]);
      expect(asked, [16, 16, 14, 13]);
      await _press(tester, LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Smaller text'));
      await tester.pumpAndSettle();
      expect(asked.last, 14);
      expect(typed, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('stops at 6 and 40', (tester) async {
      final asked = <double>[];
      await _show(tester, _screen(), fontSize: 40, onFontSize: asked.add);
      await _press(tester, LogicalKeyboardKey.equal, [_ctrl]);
      expect(asked, [40]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets(
      'has no keys where the app keeps none: they are the program\'s',
      (tester) async {
        final typed = <String>[];
        await _show(tester, _screen(typed: typed));
        typed.clear();
        await _press(tester, LogicalKeyboardKey.minus, [_ctrl]);
        expect(typed, isNotEmpty);
        await _press(tester, LogicalKeyboardKey.contextMenu);
        await tester.pumpAndSettle();
        expect(find.text('Bigger text'), findsNothing);
        expect(find.text('Find'), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  });
}
