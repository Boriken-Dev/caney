// The page's own keys and pointer. The browser's own input, and that of a window, are in `tool/browser_test/person_here.mjs`.
@TestOn('browser')
library;

import 'package:caney/person_here.dart';
import 'package:caney/src/presence/browser_touches.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  web.KeyboardEvent key() => web.KeyboardEvent(
    'keydown',
    web.KeyboardEventInit(key: 'a', code: 'KeyA'),
  );
  web.PointerEvent motion(int x, {int by = 0}) => web.PointerEvent(
    'pointermove',
    web.PointerEventInit(
      pointerType: 'mouse',
      pointerId: 1,
      screenX: x,
      screenY: 5,
      movementX: by,
    ),
  );

  test(
    'a page tells its own idle time, and neither a lock nor a sleep',
    () async {
      expect(
        await personHere.reach(),
        const PersonHereReach(idle: IdleReach.app, lock: false, sleep: false),
      );
      expect(
        await personHere.untouchedFor(),
        lessThan(const Duration(seconds: 5)),
      );
      await personHere.events.listen((_) {}).cancel();
    },
  );

  test('motions, presses, keys and the wheel count, a script\'s and a resting pointer\'s do not', () {
    addTearDown(() => BrowserTouches.scriptsCount = false);
    final touches = BrowserTouches();
    var count = 0;
    final stop = touches.listen(() => count++);
    expect(touches.heard, 1);
    web.window.dispatchEvent(key());
    expect(count, 0);
    BrowserTouches.scriptsCount = true;
    // Kept by a part of the page: heard all the same.
    web.document.body!.dispatchEvent(key());
    web.window
      ..dispatchEvent(web.PointerEvent('pointerdown'))
      ..dispatchEvent(web.WheelEvent('wheel'))
      ..dispatchEvent(web.InputEvent('input'));
    expect(count, 4);
    web.window
      ..dispatchEvent(motion(5))
      ..dispatchEvent(motion(5))
      ..dispatchEvent(motion(6));
    expect(count, 6);
    // A pointer that is locked stays where it is.
    web.window.dispatchEvent(motion(6, by: 3));
    expect(count, 7);
    stop();
    expect(touches.heard, 0);
    web.window.dispatchEvent(key());
    expect(count, 7);
  });
}
