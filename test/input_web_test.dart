// What the browser's side of `package:caney/input.dart` answers with no person there: what is available, a request with no click
// behind it, and the CSS a picture becomes. `tool/browser_test/input.mjs` has the clicks and the windows.
@TestOn('browser')
library;

import 'package:caney/input.dart';
import 'package:caney/src/input/pointer_lock.dart' show pointerHold;
import 'package:caney/src/input/web_input.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PointerPicture square(int side, double scale) => PointerPicture(
    Uint8List(side * side * 4)..fillRange(0, side * side * 4, 255),
    width: side,
    height: side,
    scale: scale,
    hotSpot: Offset(side / 2, side / 2),
  );

  test('the keys are not the app\'s before anything is asked', () {
    expect(
      systemKeys.value,
      anyOf(SystemKeys.needsFullScreen, SystemKeys.unavailable),
    );
  });

  test('the pointer can be locked on a desktop\'s browser', () {
    expect(pointerHold.available, isTrue);
  });

  testWidgets('a lock with no click behind it stays false and throws nothing', (
    tester,
  ) async {
    late PointerLock lock;
    await tester.pumpWidget(
      PointerLockArea(
        onMotion: (_) => fail('a motion'),
        child: Builder(
          builder: (context) {
            lock = PointerLock.of(context);
            return const SizedBox.expand();
          },
        ),
      ),
    );
    lock.request();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    expect(lock.value, isFalse);
    lock.release();
  });

  test('a picture is a cursor of its own density, hot at its spot', () {
    final cursor = BrowserPictures().make(square(32, 2), 1)! as String;
    expect(cursor, contains('data:image/png;base64,'));
    expect(cursor, contains('2x)'));
    expect(cursor, endsWith(' 8 8, default'));
  });

  test('one larger than browsers take is left to be drawn', () {
    expect(BrowserPictures().make(square(129, 1), 1), isNull);
    expect(BrowserPictures().make(square(256, 2), 1), isNotNull);
  });
}
