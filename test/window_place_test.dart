// A window opens and moves where the app says: over stand-ins for the system's displays and the test binding's windows.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:ui' show Display;

import 'package:caney/caney.dart';
import 'package:caney/src/windows/place_fit.dart';
import 'package:caney/src/windows/place_system.dart';
import 'package:caney/src/windows/platform_io.dart' show opensBesideStockView;
import 'package:caney/src/windows/seam.dart';
import 'package:caney/src/windows/window_places.dart';
import 'package:caney/src/windows/x11_places.dart' show monitorOf;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

// The title bar of a stand-in's window, in logical pixels.
const _bar = 30.0;

const _left = (area: Rect.fromLTRB(0, 0, 1920, 1040), scale: 1.0);
const _right = (area: Rect.fromLTRB(1920, 40, 5760, 2100), scale: 2.0);

/// Two displays of two scales. A window moved to the other one is resized by the system as it arrives, as Windows does.
final class _Desktop implements PlaceSystem {
  @override
  List<WorkArea> areas = [_left, _right];

  final frames = <int, Rect>{};
  final scales = <int, double>{};

  /// The window with the keyboard.
  int? active;

  /// Where windows are put, one line each.
  final moves = <Rect>[];

  Rect frameAt(int view) =>
      frames[view] ??= const Rect.fromLTWH(7, 7, 400, 300 + _bar);

  /// Whether the windows are on the screen.
  bool onScreen = true;

  /// Whether it tells no frame of a window that is not on the screen, as X11.
  bool toldOnceShown = false;

  @override
  WorkArea? frameOf(int view) => toldOnceShown && !onScreen
      ? null
      : (area: frameAt(view), scale: scales[view] ?? 1);

  @override
  void place(int view, Rect frame) {
    final before = scales[view] ?? 1;
    frameAt(view);
    frames[view] = frame;
    moves.add(frame);
    final scale = homeOf(frame, areas).scale;
    if (scale == before) return;
    scales[view] = scale;
    frames[view] = frame.topLeft & (frame.size * (scale / before));
  }

  /// The frame of the one window that was moved.
  Rect get moved => frames.entries.singleWhere((it) => it.key != 0).value;

  @override
  bool isActive(int view) => view == active;

  @override
  WorkArea? areaOf(Display display) => switch (display.id) {
    1 => _left,
    2 => _right,
    _ => null,
  };

  /// Whether showing a window undoes a maximise, as on Windows.
  @override
  bool showsPlain = false;

  @override
  bool shown(int view) => onScreen;
}

final class _Screen implements Display {
  const _Screen(this.id);

  @override
  final int id;
  @override
  double get devicePixelRatio => 1;
  @override
  Size get size => const Size(1920, 1080);
  @override
  double get refreshRate => 60;
}

final class _Store implements SyncLayoutStore {
  _Store([this.kept]);

  String? kept;

  Map<String, Object?>? of(String kind) =>
      ((jsonDecode(kept!) as Map)['windows'] as Map)[kind]
          as Map<String, Object?>?;

  @override
  String? readNow() => kept;
  @override
  Future<String?> read() async => kept;
  @override
  Future<void> write(String text) async => kept = text;
}

void main() {
  test('a place is a point of a display', () {
    const place = WindowPlace(Offset(1, 2), display: _Screen(1));
    expect(place, const WindowPlace(Offset(1, 2), display: _Screen(1)));
    expect(
      place.hashCode,
      const WindowPlace(Offset(1, 2), display: _Screen(1)).hashCode,
    );
    expect(place, isNot(const WindowPlace(Offset(1, 2))));
    expect(place, isNot(const WindowPlace(Offset(1, 2), display: _Screen(2))));
    expect('$place', contains('display: 1'));
  });

  test(
    'on X11 two displays alike are told apart by the order they are told in',
    () {
      // Numbered 2 and 3: the first of the two has been plugged in again.
      const displays = [_Screen(2), _Screen(3)];
      expect(monitorOf(2, displays, 2), 0);
      expect(monitorOf(3, displays, 2), 1);
      // One that is gone is none, however much another is like it.
      expect(monitorOf(1, displays, 2), isNull);
      // Lists that do not agree name nothing.
      expect(monitorOf(2, displays, 1), isNull);
    },
  );

  group('a window', () {
    late _Desktop desktop;
    late FlutterWindows windows;
    BuildContext? inside;

    setUp(() {
      placeSystemForTesting = desktop = _Desktop();
      windows = FlutterWindows();
      inside = null;
    });

    tearDown(() {
      windows.dispose();
      placeSystemForTesting = null;
    });

    WindowRequest request({WindowPlace? place, String kind = 'doc'}) =>
        WindowRequest(
          kind: kind,
          title: 'T',
          size: const Size(400, 300),
          place: place,
          builder: (_) => Builder(
            builder: (context) {
              inside = context;
              return const SizedBox();
            },
          ),
        );

    Future<void> start(WidgetTester tester) =>
        tester.pumpWidget(windows.host(const SizedBox()));

    Future<AppWindowHandle> open(
      WidgetTester tester, [
      WindowPlace? place,
    ]) async {
      await start(tester);
      final window = windows.open(request(place: place))!;
      await tester.pump();
      return window;
    }

    testWidgets('opens in the place asked for, on the display of the window in '
        'use', (tester) async {
      desktop
        ..frames[0] = const Rect.fromLTWH(2000, 100, 800, 600)
        ..active = 0;
      await open(tester, const WindowPlace(Offset(40, 50)));
      // Twice the scale: the offset and the size are the same logical pixels.
      expect(desktop.moved, const Rect.fromLTWH(2000, 140, 800, 660));
    });

    testWidgets('opens on the display of the window with the keyboard, when '
        'that is not the main one', (tester) async {
      await open(tester);
      final first = View.of(inside!).viewId;
      desktop
        ..frames[0] = const Rect.fromLTWH(100, 100, 800, 600)
        ..frames[first] = const Rect.fromLTWH(2000, 100, 800, 600)
        ..scales[first] = 2
        ..active = first;
      windows.open(
        request(kind: 'other', place: const WindowPlace(Offset.zero)),
      );
      await tester.pump();
      expect(View.of(inside!).viewId, isNot(first));
      expect(
        desktop.frames[View.of(inside!).viewId]!.topLeft,
        const Offset(1920, 40),
      );
    });

    testWidgets('opens on the main display while the window in use is '
        'nowhere, as a minimised one is', (tester) async {
      desktop
        ..areas = [_right, _left]
        ..frames[0] = const Rect.fromLTWH(-32000, -32000, 160, 28);
      await open(tester, const WindowPlace(Offset.zero));
      expect(desktop.moved.topLeft, const Offset(1920, 40));
    });

    testWidgets('opens on the display of the first window with none in use', (
      tester,
    ) async {
      desktop.frames[0] = const Rect.fromLTWH(2000, 100, 800, 600);
      await open(tester, const WindowPlace(Offset.zero));
      expect(desktop.moved.topLeft, const Offset(1920, 40));
    });

    testWidgets('opens on the display named', (tester) async {
      desktop
        ..frames[0] = const Rect.fromLTWH(2000, 100, 800, 600)
        ..active = 0;
      await open(
        tester,
        const WindowPlace(Offset(40, 50), display: _Screen(1)),
      );
      expect(desktop.moved, const Rect.fromLTWH(40, 50, 400, 330));
    });

    testWidgets('asked for out of reach comes whole into the area', (
      tester,
    ) async {
      await open(tester, const WindowPlace(Offset(5000, 5000)));
      // Nearest the right one, where it is twice as large.
      expect(desktop.moved, const Rect.fromLTRB(4960, 1440, 5760, 2100));
    });

    testWidgets('without a place is left where the system put it', (
      tester,
    ) async {
      await open(tester);
      expect(desktop.moves, isEmpty);
    });

    testWidgets('moves where it is told, in the size it has, on its own '
        'display', (tester) async {
      final window = await open(tester, const WindowPlace(Offset(10, 10)));
      expect(
        window.setPlace(
          const WindowPlace(Offset(100, 200), display: _Screen(2)),
        ),
        isTrue,
      );
      expect(desktop.moved, const Rect.fromLTWH(2120, 440, 800, 660));
      expect(window.setPlace(const WindowPlace(Offset(30, 40))), isTrue);
      expect(desktop.moved, const Rect.fromLTWH(1980, 120, 800, 660));
    });

    testWidgets('maximised is restored before it moves', (tester) async {
      final window = await open(tester);
      changeAsPerson(inside!, maximized: true);
      expect(window.setPlace(const WindowPlace(Offset(100, 100))), isTrue);
      expect(isMaximizedOf(inside!), isFalse);
      expect(desktop.moved.topLeft, const Offset(100, 100));
    });

    testWidgets('minimised, full screen or closed is left', (tester) async {
      final window = await open(tester);
      changeAsPerson(inside!, minimized: true);
      expect(window.setPlace(const WindowPlace(Offset(100, 100))), isFalse);
      changeAsPerson(inside!, minimized: false, fullscreen: true);
      expect(window.setPlace(const WindowPlace(Offset(100, 100))), isFalse);
      window.close();
      expect(window.setPlace(const WindowPlace(Offset(100, 100))), isFalse);
      expect(desktop.moves, isEmpty);
    });

    testWidgets('opens, and answers false, where the system takes no place', (
      tester,
    ) async {
      placeSystemForTesting = null;
      final window = await open(tester, const WindowPlace(Offset(10, 10)));
      expect(window.isClosed, isFalse);
      expect(window.setPlace(const WindowPlace(Offset(100, 100))), isFalse);
      expect(desktop.moves, isEmpty);
    });

    testWidgets('told to move in a frame does so after it', (tester) async {
      final opening = TestWindowOpening();
      addTearDown(opening.dispose);
      final window = await open(tester);
      bool? answered;
      var movedInFrame = 0;
      tester.binding
        ..addPostFrameCallback((_) {
          answered = window.setPlace(const WindowPlace(Offset(100, 100)));
          movedInFrame = desktop.moves.length;
        })
        ..scheduleFrame();
      await tester.pump();
      await tester.pump();
      expect(answered, isTrue);
      expect(movedInFrame, 0);
      expect(desktop.moved.topLeft, const Offset(100, 100));
      expect(tester.takeException(), isNull);
    });

    testWidgets('told to move before it is made is made there, the newest '
        'place winning', (tester) async {
      final opening = TestWindowOpening();
      addTearDown(opening.dispose);
      await start(tester);
      AppWindowHandle? window;
      bool? answered;
      tester.binding
        ..addPostFrameCallback((_) {
          window = windows.open(
            request(place: const WindowPlace(Offset(10, 10))),
          );
          answered = window!.setPlace(const WindowPlace(Offset(200, 300)));
        })
        ..scheduleFrame();
      await tester.pump();
      await tester.pump();
      expect(answered, isTrue);
      expect(window!.isClosed, isFalse);
      expect(desktop.moved.topLeft, const Offset(200, 300));
    });
  });

  group('a window whose place is kept', () {
    late _Desktop desktop;
    late _Store store;
    late FlutterWindows windows;
    BuildContext? inside;

    setUp(() {
      placeSystemForTesting = desktop = _Desktop();
      store = _Store(
        jsonEncode({
          'windows': {
            'doc': {
              'size': [500, 400],
              'at': [300, 200],
              'maximized': true,
            },
          },
        }),
      );
      windows = FlutterWindows(WindowPlaces(store));
      inside = null;
    });

    tearDown(() {
      windows.dispose();
      placeSystemForTesting = null;
    });

    Future<AppWindowHandle> open(
      WidgetTester tester, [
      WindowPlace? place,
    ]) async {
      await tester.pumpWidget(windows.host(const SizedBox()));
      final window = windows.open(
        WindowRequest(
          kind: 'doc',
          title: 'T',
          size: const Size(400, 300),
          place: place,
          builder: (_) => Builder(
            builder: (context) {
              inside = context;
              return const SizedBox();
            },
          ),
        ),
      )!;
      await tester.pump();
      return window;
    }

    testWidgets(
      'opens in the place asked for and the size kept, not maximised; '
      'what was kept stays',
      (tester) async {
        final window = await open(tester, const WindowPlace(Offset(40, 50)));
        expect(desktop.moved.topLeft, const Offset(40, 50));
        expect(window.size, const Size(500, 400));
        expect(isMaximizedOf(inside!), isFalse);
        window.close();
        await tester.pump(placesQuiet);
        expect(store.of('doc'), {
          'size': [500, 400],
          'at': [300, 200],
          'maximized': true,
        });
      },
    );

    testWidgets('asked into a place before the system tells its frame is as '
        'large there as the display makes it', (tester) async {
      desktop
        ..toldOnceShown = true
        ..onScreen = false;
      final window = await open(
        tester,
        const WindowPlace(Offset(40, 50), display: _Screen(2)),
      );
      // The kept 500 by 400 logical pixels, at twice the scale.
      expect(desktop.moves.first, const Rect.fromLTWH(2000, 140, 1000, 800));
      // Never on the screen, it is waited for while it is open.
      window.close();
    });

    testWidgets('moved before it is on the screen is not maximised after all', (
      tester,
    ) async {
      desktop
        ..showsPlain = true
        ..onScreen = false;
      final window = await open(tester);
      expect(window.setPlace(const WindowPlace(Offset(600, 100))), isTrue);
      desktop.onScreen = true;
      await tester.pump(const Duration(milliseconds: 100));
      expect(isMaximizedOf(inside!), isFalse);
      await tester.pump(placesQuiet);
      expect(store.of('doc')!['at'], [600, 100]);
      expect(store.of('doc')!['maximized'], isNull);
    });

    testWidgets('that the system puts elsewhere as it shows it, and nobody '
        'touched, keeps nothing', (tester) async {
      store.kept = null;
      windows = FlutterWindows(WindowPlaces(store));
      desktop.onScreen = false;
      final window = await open(tester);
      final view = View.of(inside!).viewId;
      desktop
        ..frames[view] = desktop.frames[view]!.shift(const Offset(30, 40))
        ..onScreen = true;
      await tester.pump(const Duration(milliseconds: 100));
      window.close();
      await tester.pump(placesQuiet);
      expect(store.kept, isNull);
    });

    testWidgets('kept hanging over the bottom and brought in as it is shown '
        'keeps the place it had', (tester) async {
      const hanging = {
        'windows': {
          'doc': {
            'size': [500.0, 400.0],
            'at': [300.0, 900.0],
          },
        },
      };
      store.kept = jsonEncode(hanging);
      windows = FlutterWindows(WindowPlaces(store));
      desktop.onScreen = false;
      final window = await open(tester);
      final view = View.of(inside!).viewId;
      expect(desktop.frames[view]!.top, 900);
      desktop
        ..frames[view] = desktop.frames[view]!.shift(const Offset(0, -260))
        ..onScreen = true;
      await tester.pump(const Duration(milliseconds: 100));
      window.close();
      await tester.pump(placesQuiet);
      expect(store.of('doc'), hanging['windows']!['doc']);
    });

    testWidgets('keeps where the app moves it', (tester) async {
      final window = await open(tester, const WindowPlace(Offset(40, 50)));
      window.setPlace(const WindowPlace(Offset(600, 100)));
      await tester.pump(placesQuiet);
      expect(store.of('doc')!['at'], [600, 100]);
      expect(store.of('doc')!['maximized'], isNull);
    });
  }, skip: !opensBesideStockView('linux'));
}
