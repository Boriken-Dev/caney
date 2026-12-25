// What an app's own tests have of the system's keys and the pointer's lock.
@TestOn('vm')
library;

import 'package:caney/input.dart';
import 'package:caney/src/input/platform_io.dart';
import 'package:caney/src/input/unavailable.dart';
import 'package:caney/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FocusNode view;
  late BuildContext inside;
  final motions = <Offset>[];

  setUp(() {
    motions.clear();
    view = FocusNode();
    addTearDown(view.dispose);
  });

  Future<void> show(WidgetTester tester) => tester.pumpWidget(
    SystemKeysArea(
      child: PointerLockArea(
        onMotion: motions.add,
        child: Focus(
          focusNode: view,
          child: Builder(
            builder: (context) {
              inside = context;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    ),
  );

  Future<void> chord(WidgetTester tester) async {
    const held = [
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.shiftLeft,
    ];
    for (final key in held) {
      await tester.sendKeyDownEvent(key);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    for (final key in held) {
      await tester.sendKeyUpEvent(key);
    }
    await tester.pump(Duration.zero);
  }

  test('nothing of the machine is taken under flutter test', () {
    expect(createKeyHold(), isA<NoKeys>());
    expect(createPointerHold(), isA<NoPointer>());
    expect(createPictureCursors(), isNull);
  });

  testWidgets(
    'the keys are held with the focus and given back by the way out',
    (tester) async {
      final input = TestInput();
      addTearDown(input.dispose);
      await show(tester);
      expect(systemKeys.value, SystemKeys.free);
      view.requestFocus();
      await tester.pump();
      expect(systemKeys.value, SystemKeys.held);
      await chord(tester);
      expect(systemKeys.value, SystemKeys.free);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('asked again after the way out, with the focus still there', (
    tester,
  ) async {
    final input = TestInput();
    addTearDown(input.dispose);
    await show(tester);
    SystemKeysArea.askAgain();
    expect(systemKeys.value, SystemKeys.free, reason: 'no focus inside');
    view.requestFocus();
    await tester.pump();
    input.wayOut();
    expect(systemKeys.value, SystemKeys.free);
    SystemKeysArea.askAgain();
    expect(systemKeys.value, SystemKeys.held);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(systemKeys.value, SystemKeys.free);
    SystemKeysArea.askAgain();
    expect(systemKeys.value, SystemKeys.free, reason: 'the area is gone');
  });

  testWidgets('a system that gives the keys in full screen alone', (
    tester,
  ) async {
    final input = TestInput(keys: SystemKeys.needsFullScreen);
    addTearDown(input.dispose);
    await show(tester);
    view.requestFocus();
    await tester.pump();
    expect(systemKeys.value, SystemKeys.needsFullScreen);
    input.keys = SystemKeys.held;
    expect(systemKeys.value, SystemKeys.held);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the lock tells its motion until it ends', (tester) async {
    final input = TestInput();
    addTearDown(input.dispose);
    await show(tester);
    view.requestFocus();
    await tester.pump();
    final lock = PointerLock.of(inside)..request();
    expect((lock.value, input.locked), (true, true));
    input.move(const Offset(3, -4));
    expect(motions, [const Offset(3, -4)]);
    input.endLock();
    expect((lock.value, input.locked), (false, false));
    expect(() => input.move(Offset.zero), throwsStateError);
    lock.request();
    input.wayOut();
    expect((lock.value, input.locked), (false, false));
    lock.request();
    lock.release();
    expect(input.locked, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  test('one at a time, and a system without a lock', () {
    final input = TestInput(locks: false);
    expect(TestInput.new, throwsStateError);
    input.dispose();
    TestInput().dispose();
  });
}
