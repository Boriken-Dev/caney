// What the tests of text that can be selected share: a clipboard that is the test's own, and the hands of a person.
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'text_clipboard_io.dart'
    if (dart.library.js_interop) 'text_clipboard_web.dart';

/// What was copied, kept by a stand-in for the platform's clipboard: the computer's own is never touched.
class Copies {
  Copies(WidgetTester tester) {
    standForTheBrowsers(all.add);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        all.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  }

  final List<String> all = [];

  String? get last => all.lastOrNull;
}

/// A mouse's drag from the start of [from] to the end of [to], or of [from].
Future<void> dragOver(WidgetTester tester, Finder from, [Finder? to]) async {
  // A part is taken in a frame or two after it is first drawn, as no person can act before.
  await tester.pumpAndSettle();
  final start = tester.getRect(from);
  final end = tester.getRect(to ?? from);
  final held = await tester.startGesture(
    Offset(start.left + 1, start.center.dy),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await held.moveBy(const Offset(24, 0));
  await tester.pump();
  await held.moveTo(Offset(end.right - 1, end.center.dy));
  await tester.pump();
  await held.up();
  await tester.pumpAndSettle();
  // A press that follows at once is not the second of a double one.
  await tester.pump(kDoubleTapTimeout);
}

Future<void> click(WidgetTester tester, Offset at) async {
  await tester.pumpAndSettle();
  await tester.tapAt(at, kind: PointerDeviceKind.mouse);
  await tester.pumpAndSettle();
  await tester.pump(kDoubleTapTimeout);
}

/// [key] with Ctrl, or with Cmd where that is the platform's.
Future<void> chord(WidgetTester tester, LogicalKeyboardKey key) async {
  final hold = defaultTargetPlatform == TargetPlatform.macOS
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(hold);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(hold);
  await tester.pumpAndSettle();
}

Future<void> copyKeys(WidgetTester tester) =>
    chord(tester, LogicalKeyboardKey.keyC);

Future<void> selectAllKeys(WidgetTester tester) =>
    chord(tester, LogicalKeyboardKey.keyA);

/// What a drag over [from] to [to] and Ctrl+C copy, or null for nothing.
Future<String?> dragCopy(
  WidgetTester tester,
  Copies copies,
  Finder from, [
  Finder? to,
]) async {
  final before = copies.all.length;
  await dragOver(tester, from, to);
  await copyKeys(tester);
  return copies.all.length == before ? null : copies.last;
}
