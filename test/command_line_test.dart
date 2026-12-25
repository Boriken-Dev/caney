// CommandLine: the command whole at any width, copied by its button, and what it says when it was and when it was not.
@TestOn('vm')
library;

import 'dart:async';

import 'package:caney/command_line.dart';
import 'package:caney/shell.dart' show ShellWords;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'shell/frame_support.dart';

const _command =
    'outer-office pools sign-in --pool "first floor" --with a-very-long-name-that-has-no-space-to-break-at-0123456789';

/// The command's text, in as many pieces as it is drawn in.
final _words = find.descendant(
  of: find.byType(SelectionArea),
  matching: find.byType(RichText),
);

/// Each line as it is drawn, and where it ends.
List<({String text, double right})> _lines(WidgetTester tester) {
  final lines = <double, ({String text, double right})>{};
  for (final element in _words.evaluate()) {
    final box = element.renderObject! as RenderParagraph;
    final text = box.text.toPlainText();
    for (var i = 0; i < text.length; i++) {
      final at = box
          .getBoxesForSelection(
            TextSelection(baseOffset: i, extentOffset: i + 1),
          )
          .firstOrNull;
      final corner = at == null
          ? null
          : box.localToGlobal(Offset(at.right, at.top));
      final line = corner?.dy.roundToDouble() ?? lines.keys.last;
      final before = lines[line];
      lines[line] = (
        text: '${before?.text ?? ''}${text[i]}',
        // A space at the end of a line hangs over it.
        right: text[i].trim().isEmpty ? before?.right ?? 0 : corner!.dx,
      );
    }
  }
  return [...lines.values];
}

void main() {
  final copied = <Object?>[];
  Future<Object?> Function()? answer;

  setUp(() {
    copied.clear();
    answer = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method != 'Clipboard.setData') return null;
          final waits = answer;
          if (waits != null) await waits();
          copied.add((call.arguments as Map)['text']);
          return null;
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );

  Widget page(double width, {String command = _command, double scale = 1}) =>
      host(
        textScale: scale,
        Material(
          child: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: width, child: CommandLine(command)),
            ),
          ),
        ),
      );

  testWidgets('it copies the command, says so and stops saying it', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(page(600));
    final button = find.byType(IconButton);
    expect(
      tester.getSemantics(button),
      isSemantics(label: 'Copy the command', isButton: true),
    );
    // The name is the button's, not that of a group around it.
    expect(tester.getSemantics(button).childrenCount, 0);
    await tester.tap(button);
    await tester.pump();
    expect(copied, [_command]);
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(
      tester.getSemantics(button),
      isSemantics(label: 'Copied', isLiveRegion: true),
    );
    await tester.pump(const Duration(seconds: 3));
    expect(find.byIcon(Icons.check), findsNothing);
    handle.dispose();
  });

  testWidgets('a clipboard that refuses is said, until one that does not', (
    tester,
  ) async {
    await tester.pumpWidget(page(600));
    final refused = find.text(const ShellWords().copyRefused);
    answer = () async => throw PlatformException(code: 'held');
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    expect(refused, findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
    expect(refused, findsOneWidget);
    answer = null;
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    expect(refused, findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('an answer for another command, or after it is gone, says '
      'nothing', (tester) async {
    final late = Completer<void>();
    answer = () => late.future;
    await tester.pumpWidget(page(600));
    await tester.tap(find.byType(IconButton));
    await tester.pumpWidget(page(600, command: 'another'));
    late.complete();
    await tester.pump();
    expect(find.byIcon(Icons.check), findsNothing);

    answer = null;
    await tester.tap(find.byType(IconButton));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  const flags =
      r'tool run --very-long-flag=some/path/of-a-file.txt  --another-long-flag --no-web-resources-cdn -x C:\Users\me\a-b';

  testWidgets('a flag that has room on a line of its own is on one line', (
    tester,
  ) async {
    for (final (width, scale) in [
      (420.0, 1.0),
      (500.0, 1.0),
      (640.0, 1.0),
      (760.0, 1.4),
    ]) {
      await tester.pumpWidget(page(width, command: flags, scale: scale));
      final room = tester.getRect(find.byType(CommandLine));
      final lines = _lines(tester);
      expect(lines.map((line) => line.text).join(), flags);
      expect(lines.length, greaterThan(2));
      for (final (:text, :right) in lines) {
        expect(right, lessThanOrEqualTo(room.right - 48), reason: text);
      }
      final drawn = [
        for (final (:text, right: _) in lines)
          ...text.trim().split(RegExp(' +')),
      ];
      final whole = flags
          .split(RegExp(' +'))
          .where((word) => word.length * 14.3 * scale < width - 62);
      expect(whole, hasLength(greaterThan(4)));
      expect(drawn, containsAll(whole), reason: 'at $width');
    }
  });

  testWidgets('one longer than a line is broken and not cut', (tester) async {
    await tester.pumpWidget(page(260, command: flags));
    final lines = _lines(tester);
    expect(lines.map((line) => line.text).join(), flags);
    for (final (:text, :right) in lines) {
      expect(right, lessThanOrEqualTo(260 - 48), reason: text);
    }
  });

  testWidgets('what is selected is copied as it is in the command', (
    tester,
  ) async {
    await tester.pumpWidget(page(420, command: flags));
    final text = tester.getRect(_words.first);
    final mouse = await tester.startGesture(
      text.topLeft + const Offset(1, 5),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await mouse.moveTo(tester.getRect(_words.last).bottomRight);
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pump();
    expect(copied, [flags]);
  });

  testWidgets('a screen reader has the command in one piece', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(page(420, command: flags));
    expect(find.bySemanticsLabel(flags), findsOneWidget);
    handle.dispose();
  });

  testWidgets(
    'it can be in a dialog, and a command of several lines keeps them',
    (tester) async {
      const several = 'one --two \\\n  --three';
      await tester.pumpWidget(
        host(const AlertDialog(content: CommandLine(several))),
      );
      expect(tester.takeException(), isNull);
      expect(_lines(tester).map((line) => line.text), [
        'one --two \\\n',
        '  --three',
      ]);
    },
  );

  testWidgets('the command is whole at a narrow width', (tester) async {
    await tester.pumpWidget(page(600));
    final wide = tester.getSize(find.byType(CommandLine)).height;
    await tester.pumpWidget(page(180));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(CommandLine)).height, greaterThan(wide));
    expect(_lines(tester).map((line) => line.text).join(), _command);
  });
}
