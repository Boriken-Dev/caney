// The pointer's lock and picture over stand-ins: the machine's pointer is not moved, hidden or locked, and its cursor not set.
@TestOn('vm')
library;

import 'package:caney/input.dart';
import 'package:caney/src/input/macos_pointer.dart';
import 'package:caney/src/input/pointer_lock.dart';
import 'package:caney/src/input/pointer_picture.dart';
import 'package:caney/src/input/recentred_pointer.dart';
import 'package:caney/src/input/unavailable.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A screen of two units to a logical pixel, whose window begins at 100, 50.
final class _Screen implements PointerCalls {
  var at = (321, 87);
  bool front = true;
  bool moves = true;

  @override
  bool get available => true;

  @override
  bool inFront(int viewId) => front;

  @override
  (int, int)? position() => at;

  @override
  void place(int x, int y) {
    if (moves) at = (x, y);
  }

  @override
  ({int x, int y, double scale})? placeOf(int viewId, Offset point) => (
    x: 100 + (point.dx * 2).round(),
    y: 50 + (point.dy * 2).round(),
    scale: 2,
  );
}

final class _Mac implements MacPointerCalls {
  final log = <String>[];
  var delta = (0, 0);

  @override
  void associate(bool on) => log.add('associate $on');

  @override
  (int, int) lastDelta() {
    final now = delta;
    delta = (0, 0);
    return now;
  }
}

final class _Pictures implements PictureCalls {
  final log = <String>[];
  double? scale = 1;
  int made = 0;

  @override
  double? scaleOf(int viewId) => scale;

  @override
  Object? make(PointerPicture picture, double scale) {
    if (picture.width > 100) return null;
    log.add('make ${++made}');
    return made;
  }

  @override
  void show(Object pointer, int viewId) => log.add('show $pointer');

  @override
  void free(Object pointer) => log.add('free $pointer');
}

PointerPicture _plain(int side, {double scale = 1, Offset hot = Offset.zero}) =>
    PointerPicture(
      Uint8List(side * side * 4)..fillRange(0, side * side * 4, 255),
      width: side,
      height: side,
      scale: scale,
      hotSpot: hot,
    );

void main() {
  group('the lock', () {
    late _Screen screen;
    late FocusNode inside;
    late FocusNode outside;
    late PointerLock lock;
    final motions = <Offset>[];

    setUp(() {
      motions.clear();
      inside = FocusNode();
      outside = FocusNode();
      final before = pointerHold;
      pointerHold = RecentredPointer(screen = _Screen());
      addTearDown(() {
        pointerHold = before;
        inside.dispose();
        outside.dispose();
      });
    });

    Widget app({bool there = true}) => Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          if (there)
            SizedBox(
              width: 800,
              height: 400,
              child: PointerLockArea(
                onMotion: motions.add,
                child: Builder(
                  builder: (context) {
                    lock = PointerLock.of(context);
                    return Focus(
                      focusNode: inside,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: lock.request,
                          behavior: HitTestBehavior.opaque,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          Focus(focusNode: outside, child: const SizedBox.square(dimension: 9)),
        ],
      ),
    );

    Future<TestGesture> locked(WidgetTester tester) async {
      await tester.pumpWidget(app());
      inside.requestFocus();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(10, 10));
      await mouse.down(const Offset(10, 10));
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 100));
      return mouse;
    }

    testWidgets('is asked for in the click and put in the middle', (
      tester,
    ) async {
      await locked(tester);
      expect(lock.value, isTrue);
      expect(screen.at, (900, 450));
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.none,
      );
    });

    testWidgets('tells each motion once, in logical pixels', (tester) async {
      final mouse = await locked(tester);
      screen.at = (905, 446);
      await mouse.moveTo(const Offset(401, 198));
      expect(motions, [const Offset(2.5, -2)]);
      expect(screen.at, (900, 450));
      // The event of the pointer put back.
      await mouse.moveTo(const Offset(400, 200));
      expect(motions, hasLength(1));
    });

    testWidgets('brings back a pointer that left the window between events', (
      tester,
    ) async {
      final mouse = await locked(tester);
      screen.at = (5000, 450);
      await mouse.removePointer();
      expect(motions, [const Offset(2050, 0)]);
      expect(screen.at, (900, 450));
      expect(lock.value, isTrue);
    });

    testWidgets('gives the pointer back where it was', (tester) async {
      final mouse = await locked(tester);
      lock.release();
      expect(lock.value, isFalse);
      expect(screen.at, (321, 87));
      screen.at = (330, 90);
      await mouse.moveTo(const Offset(20, 20));
      expect(motions, isEmpty);
      expect(screen.at, (330, 90));
      await tester.pump();
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.click,
      );
    });

    testWidgets('ends with the focus, the window, the widget and the way out', (
      tester,
    ) async {
      await locked(tester);
      outside.requestFocus();
      await tester.pump();
      expect(lock.value, isFalse);

      lock.request();
      expect(lock.value, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(lock.value, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

      lock.request();
      for (final key in [
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.altLeft,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.escape,
      ]) {
        await tester.sendKeyDownEvent(key);
      }
      await tester.pump(Duration.zero);
      expect(lock.value, isFalse);
      for (final key in [...HardwareKeyboard.instance.logicalKeysPressed]) {
        await tester.sendKeyUpEvent(key);
      }

      lock.request();
      expect(screen.at, (900, 450));
      await tester.pumpWidget(app(there: false));
      expect(screen.at, (321, 87));
    });

    testWidgets('ends at the next motion when another window is in front', (
      tester,
    ) async {
      final mouse = await locked(tester);
      screen
        ..front = false
        ..at = (700, 700);
      await mouse.moveTo(const Offset(30, 30));
      expect(lock.value, isFalse);
      expect(screen.at, (700, 700));
      expect(motions, isEmpty);
    });

    testWidgets(
      'is refused behind another window, and where the pointer stays',
      (tester) async {
        screen.front = false;
        await locked(tester);
        expect(lock.value, isFalse);
        screen
          ..front = true
          ..moves = false;
        lock.request();
        expect(lock.value, isFalse);
        expect(motions, isEmpty);
      },
    );

    testWidgets('a system with none says so, and the request does nothing', (
      tester,
    ) async {
      pointerHold = NoPointer();
      await locked(tester);
      expect(lock.available, isFalse);
      expect(lock.value, isFalse);
    });

    testWidgets('on macOS the mouse is parted from the pointer and joined', (
      tester,
    ) async {
      final mac = _Mac()..delta = (40, 40);
      pointerHold = MacPointer(mac);
      final mouse = await locked(tester);
      expect(lock.value, isTrue);
      mac.delta = (3, -4);
      await mouse.moveTo(const Offset(10, 10));
      await mouse.down(const Offset(10, 10));
      await mouse.up();
      expect(motions, [const Offset(3, -4)]);
      lock.release();
      expect(mac.log, ['associate false', 'associate true']);
    });
  });

  group('a picture', () {
    test('of another length or an impossible scale is refused', () {
      expect(
        () => PointerPicture(Uint8List(15), width: 2, height: 2),
        throwsArgumentError,
      );
      for (final scale in [0.0, -1.0, double.nan, double.infinity]) {
        expect(() => _plain(2, scale: scale), throwsArgumentError);
      }
    });

    test('is resized by the part of each pixel, colours by their alpha', () {
      final picture = PointerPicture(
        Uint8List.fromList([
          ...[200, 0, 0, 255],
          ...[0, 0, 0, 0],
          ...[200, 0, 0, 255],
          ...[0, 0, 0, 0],
        ]),
        width: 2,
        height: 2,
      );
      expect(picture.at(1), (2, 2, picture.rgba));
      final (width, height, half) = picture.at(0.5);
      expect((width, height), (1, 1));
      expect(half, [200, 0, 0, 128]);
      final (_, _, double) = picture.at(2);
      expect(double.sublist(0, 16), [
        ...[200, 0, 0, 255], ...[200, 0, 0, 255], //
        ...[0, 0, 0, 0], ...[0, 0, 0, 0],
      ]);
      expect(premultiplied(half), [100, 0, 0, 128]);
    });

    late _Pictures pictures;
    setUp(() {
      final before = pictureCursors;
      pictureCursors = PictureCursors(pictures = _Pictures(), kept: 2);
      addTearDown(() => pictureCursors = before);
    });

    Widget app(PointerPicture? picture) => Align(
      alignment: Alignment.topLeft,
      child: PointerPictureArea(
        picture: picture,
        child: const SizedBox(width: 100, height: 100),
      ),
    );

    Future<TestGesture> over(WidgetTester tester) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(40, 40));
      await tester.pump();
      return mouse;
    }

    testWidgets('is made once, shown over the area and kept', (tester) async {
      final (a, b) = (_plain(4), _plain(4));
      await tester.pumpWidget(app(a));
      final mouse = await over(tester);
      await tester.pumpWidget(app(b));
      await tester.pump();
      await tester.pumpWidget(app(a));
      await tester.pump();
      expect(pictures.log, ['make 1', 'show 1', 'make 2', 'show 2', 'show 1']);
      await mouse.moveTo(const Offset(400, 400));
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.basic,
      );
      await mouse.moveTo(const Offset(40, 40));
      expect(pictures.log.last, 'show 1');
      await tester.pumpWidget(app(null));
      await tester.pump();
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.basic,
      );
    });

    testWidgets('frees what is over the number kept, never the one shown', (
      tester,
    ) async {
      final all = [for (var each = 0; each < 200; each++) _plain(4)];
      await over(tester);
      for (final picture in all) {
        await tester.pumpWidget(app(picture));
        await tester.pump();
        final shown = pictures.log.lastWhere((each) => each.startsWith('show'));
        expect(pictures.log, isNot(contains('free ${shown.substring(5)}')));
      }
      expect(
        pictures.log.where((each) => each.startsWith('free')),
        hasLength(198),
      );
    });

    testWidgets('is made again for a screen of another scale', (tester) async {
      final picture = _plain(4);
      await tester.pumpWidget(app(picture));
      await over(tester);
      pictures.scale = 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pump();
      await tester.pump();
      expect(pictures.log, ['make 1', 'show 1', 'make 2', 'show 2']);
    });

    for (final (why, side, native) in [
      ('a system with no pointers of its own', 20, false),
      ('a picture the system does not take', 200, true),
    ]) {
      testWidgets('$why has it drawn, with the pointer hidden', (tester) async {
        if (!native) pictureCursors = null;
        final picture = _plain(side, scale: 2, hot: const Offset(4, 6));
        await tester.pumpWidget(app(picture));
        final mouse = await over(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump();
        expect(
          RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
          SystemMouseCursors.none,
        );
        final area = find.descendant(
          of: find.byType(PointerPictureArea),
          matching: find.byType(CustomPaint),
        );
        expect(
          area,
          paints..drawImageRect(
            destination: Rect.fromLTWH(38, 37, side / 2, side / 2),
          ),
        );
        await mouse.down(const Offset(50, 50));
        await mouse.moveTo(const Offset(60, 60));
        await tester.pump();
        expect(
          area,
          paints..drawImageRect(
            destination: Rect.fromLTWH(58, 57, side / 2, side / 2),
          ),
        );
        await mouse.up();
        await mouse.moveTo(const Offset(400, 400));
        await tester.pump();
        expect(area, isNot(paints..drawImageRect()));
      });
    }
  });
}
