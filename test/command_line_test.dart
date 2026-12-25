// CommandLine: the command whole at any width, copied by its button, and what it says when it was and when it was not.
@TestOn('vm')
library;

import 'dart:async';

import 'package:caney/command_line.dart';
import 'package:caney/shell.dart' show ShellWords;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'shell/frame_support.dart';

const _command =
    'outer-office pools sign-in --pool "first floor" --with a-very-long-name-that-has-no-space-to-break-at-0123456789';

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

  Widget page(double width, {String command = _command}) => host(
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

  testWidgets('the command is whole at a narrow width', (tester) async {
    await tester.pumpWidget(page(600));
    final wide = tester.getSize(find.byType(CommandLine)).height;
    await tester.pumpWidget(page(180));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(CommandLine)).height, greaterThan(wide));
    expect(find.text(_command), findsOneWidget);
  });
}
