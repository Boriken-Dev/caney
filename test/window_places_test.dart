// WindowPlaces: where a window opens again, over stand-ins for the windows, the displays and the store.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppExitResponse, Display;

import 'package:caney/caney.dart';
import 'package:caney/src/windows/place_fit.dart';
import 'package:caney/src/windows/place_system.dart';
import 'package:caney/src/windows/platform_io.dart' show opensBesideStockView;
import 'package:caney/src/windows/seam.dart';
import 'package:caney/src/windows/win32_places.dart';
import 'package:caney/src/windows/window_places.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Store implements SyncLayoutStore {
  _Store([this.kept]);

  String? kept;
  int writes = 0;
  bool failsReads = false, failsWrites = false;

  Map<String, Object?> get json => jsonDecode(kept!) as Map<String, Object?>;
  Map<String, Object?>? get main => json['main'] as Map<String, Object?>?;
  Map<String, Object?>? of(String kind) =>
      (json['windows']! as Map)[kind] as Map<String, Object?>?;

  @override
  String? readNow() =>
      failsReads ? throw const FileSystemException('held') : kept;

  @override
  Future<String?> read() async => readNow();

  @override
  Future<void> write(String text) async {
    if (failsWrites) throw const FileSystemException('full');
    writes++;
    kept = text;
  }
}

/// A store that answers its read when told.
final class _Later implements LayoutStore {
  final answer = Completer<String?>();
  String? kept;

  @override
  Future<String?> read() async => kept ?? await answer.future;

  @override
  Future<void> write(String text) async => kept = text;
}

// The title bar of a stand-in's window, in logical pixels.
const _bar = 30.0;

final class _Desktop implements PlaceSystem {
  _Desktop(this.areas, {this.showsPlain = false, this.tells = true});

  @override
  List<WorkArea> areas;
  @override
  final bool showsPlain;

  /// Whether a frame is told before the window is shown.
  bool tells;

  /// Runs as a window is put somewhere.
  VoidCallback? placed;
  final windows = <int, _Window>{};

  @override
  WorkArea? frameOf(int view) {
    final window = windows[view]!;
    if (window.gone || !tells && !window.shown) return null;
    return (area: window.frame, scale: window.scale);
  }

  // As Windows does: a window that comes to a display of another scale is as large as before in logical pixels.
  @override
  void place(int view, Rect frame) {
    final window = windows[view]!;
    if (window.gone) return;
    final before = window.scale;
    window.frame = frame;
    placed?.call();
    final scale = homeOf(frame, areas).scale;
    if (scale == before) return;
    window
      ..scale = scale
      ..frame = frame.topLeft & (frame.size * (scale / before));
  }

  @override
  bool shown(int view) => windows[view]!.shown;

  @override
  bool isActive(int view) => false;

  @override
  WorkArea? areaOf(Display display) => null;
}

final class _Window extends ChangeNotifier implements PlacedWindow {
  _Window(_Desktop? desktop, {this.view = 0, Size size = const Size(800, 600)})
    : frame = Offset.zero & Size(size.width, size.height + _bar) {
    desktop?.windows[view] = this;
  }

  Rect frame;
  double scale = 1;
  bool shown = false, gone = false;

  @override
  void whenShown(VoidCallback work) => hidden ? waits.add(work) : work();
  bool hidden = false;
  final waits = <VoidCallback>[];
  @override
  final int view;
  @override
  bool get isGone => gone;
  // As Windows does of a window that is gone.
  @override
  Size get size => gone
      ? throw StateError('Window has been destroyed.')
      : Size(frame.width / scale, frame.height / scale - _bar);
  @override
  bool isMaximized = false, isMinimized = false, isFullscreen = false;

  /// Where it goes as it is maximised.
  Rect? fills;

  @override
  void maximize() => change(to: fills, maximized: true);

  void change({Rect? to, bool? maximized, bool? minimized, bool? fullscreen}) {
    frame = to ?? frame;
    isMaximized = maximized ?? isMaximized;
    isMinimized = minimized ?? isMinimized;
    isFullscreen = fullscreen ?? isFullscreen;
    notifyListeners();
  }
}

const WorkArea _left = (area: Rect.fromLTRB(0, 0, 1920, 1040), scale: 1);
const WorkArea _right = (area: Rect.fromLTRB(1920, 0, 5760, 2100), scale: 2);

String _text(Map<String, Object?> main) => jsonEncode({'main': main});

final class _SlowStore implements SyncLayoutStore {
  _SlowStore(this.log);

  final List<String> log;

  @override
  String? readNow() => null;
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String text) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    log.add('written');
  }
}

final class _Screen implements Display {
  _Screen(this.size, this.devicePixelRatio);

  @override
  final Size size;
  @override
  final double devicePixelRatio;
  @override
  int get id => 1;
  @override
  double get refreshRate => 60;
}

void main() {
  group('a frame fits the displays there are', () {
    const both = [_left, _right];
    Rect at(double x, double y, double width, double height) =>
        Rect.fromLTWH(x, y, width, height);

    test('one that can be taken hold of stays', () {
      for (final frame in [
        at(100, 100, 800, 600),
        at(-600, 500, 800, 600),
        at(1000, 1000, 800, 600),
        at(1500, 100, 1000, 900),
        // Maximised or snapped: the borders are outside.
        at(-8, -8, 1936, 1056),
      ]) {
        expect(fitFrame(frame, both), frame, reason: '$frame');
      }
    });

    test('one off every display comes into the nearest whole', () {
      expect(fitFrame(at(2500, 100, 800, 600), [_left]).right, 1920);
      expect(fitFrame(at(-3000, -900, 800, 600), both), at(0, 0, 800, 600));
      expect(fitFrame(at(9000, 300, 800, 600), both), at(4960, 300, 800, 600));
    });

    test('one whose title bar is out of reach comes back', () {
      expect(fitFrame(at(100, -200, 800, 600), both).top, 0);
      expect(fitFrame(at(100, 1035, 800, 600), both).bottom, 1040);
      expect(fitFrame(at(-750, 100, 800, 600), both).left, 0);
    });

    test('one larger than the display is made as large as that', () {
      expect(
        fitFrame(at(3000, 100, 3840, 2000), [_left]),
        at(0, 0, 1920, 1040),
      );
      expect(fitFrame(at(0, 0, 3000, 800), [_left]).width, 1920);
    });

    test('no display known changes nothing', () {
      expect(fitFrame(at(9000, 9000, 10, 10), []), at(9000, 9000, 10, 10));
    });
  });

  group('a window', () {
    late _Desktop desktop;
    late _Store store;
    setUp(() {
      desktop = _Desktop([_left, _right]);
      store = _Store();
    });

    testWidgets('closed in the frame that placing it draws is let be', (
      tester,
    ) async {
      store.kept = '{"windows":{"doc":{"size":[500,400],"at":[100,100]}}}';
      final keeper = PlaceKeeper(store, system: desktop);
      final closed = _Window(desktop, view: 1, size: const Size(500, 400));
      desktop.placed = () => closed.gone = true;
      // As the seam does once it sees that the window is gone.
      keeper.add('doc', closed).end();
      desktop.placed = null;

      final next = _Window(desktop, view: 2, size: const Size(500, 400));
      keeper.add('doc', next).end();
      await tester.pump();

      // The first of its kind still: put where it was kept.
      expect(next.frame.topLeft, const Offset(100, 100));
    });

    // One run of the app: a window of [kind] made as the seam makes it.
    (PlaceKeeper, _Window, KeptWindow) run({
      String? kind,
      Size asked = const Size(800, 600),
      _Desktop? on,
      bool noPlaces = false,
      Offset? opensAt,
      bool hidden = false,
    }) {
      final keeper = PlaceKeeper(
        store,
        system: noPlaces ? null : on ?? desktop,
        largest: () => null,
      );
      final window = _Window(on ?? desktop, size: keeper.sizeFor(kind, asked))
        ..hidden = hidden;
      if (opensAt != null) window.frame = opensAt & window.frame.size;
      return (keeper, window, keeper.add(kind, window));
    }

    testWidgets('opens as it was left', (tester) async {
      final (_, window, kept) = run();
      window.change(to: const Rect.fromLTWH(300, 200, 1000, 730));
      await tester.pump(placesQuiet);
      expect(store.main, {
        'size': [1000, 700],
        'at': [300, 200],
      });
      kept.end();

      final (_, again, more) = run();
      expect(again.frame, const Rect.fromLTWH(300, 200, 1000, 730));
      more.end();
    });

    testWidgets('that nobody changed keeps nothing, so the app may ask for '
        'another size', (tester) async {
      final (keeper, window, kept) = run(opensAt: const Offset(60, 60));
      window.change();
      await tester.pump(placesQuiet);
      await keeper.settle();
      kept.end();
      await tester.pump();
      expect(store.kept, isNull);
    });

    testWidgets('that only moved is kept as it closes', (tester) async {
      final (_, window, kept) = run();
      window.frame = window.frame.shift(const Offset(400, 90));
      kept.end();
      await tester.pump();
      expect(store.main!['at'], [400, 90]);
    });

    testWidgets('moved and sized, and put back as it opened, is kept there', (
      tester,
    ) async {
      final (_, window, kept) = run(opensAt: const Offset(100, 100));
      final first = window.frame;
      window.change(to: const Rect.fromLTWH(500, 300, 900, 730));
      await tester.pump(placesQuiet);
      window.change(to: first);
      await tester.pump(placesQuiet);
      expect(store.main, {
        'size': [800, 600],
        'at': [100, 100],
      });
      kept.end();
    });

    testWidgets('is written once, when it has been left alone', (tester) async {
      final (_, window, kept) = run();
      for (var step = 1; step <= 10; step++) {
        window.change(to: Rect.fromLTWH(0, 0, 800 + step * 10, 630));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(store.writes, 0);
      await tester.pump(placesQuiet);
      expect(store.writes, 1);
      kept.end();
      await tester.pump();
      expect(store.writes, 1, reason: 'nothing changed since');
    });

    testWidgets('comes to the nearest display when its own is gone, and goes '
        'back when it is there again', (tester) async {
      store.kept = _text({
        'size': [900, 700],
        'at': [2400, 300],
      });
      final alone = _Desktop([_left]);
      final (_, here, kept) = run(on: alone);
      expect(here.frame, const Rect.fromLTWH(1020, 300, 900, 730));
      here.change();
      await tester.pump(placesQuiet);
      kept.end();
      await tester.pump();

      final (_, back, more) = run();
      expect(back.frame.topLeft, const Offset(2400, 300));
      expect(back.size, const Size(900, 700));
      more.end();
    });

    testWidgets('keeps its logical size on a display of another scale', (
      tester,
    ) async {
      store.kept = _text({
        'size': [900, 700],
        'at': [2400, 300],
      });
      final (_, window, kept) = run();
      expect(window.scale, 2);
      expect(window.size, const Size(900, 700));
      expect(window.frame, const Rect.fromLTWH(2400, 300, 1800, 1460));
      kept.end();
    });

    testWidgets('is no larger than the display it comes back to, and is again '
        'where there is room', (tester) async {
      store.kept = _text({
        'size': [1700, 990],
        'at': [2000, 10],
      });
      final small = _Desktop([
        (area: const Rect.fromLTWH(0, 0, 1280, 720), scale: 1),
      ]);
      final (_, window, kept) = run(on: small);
      expect(window.frame, const Rect.fromLTWH(0, 0, 1280, 720));
      kept.end();
      await tester.pump();
      final (_, again, more) = run();
      expect(again.size, const Size(1700, 990));
      more.end();
    });

    testWidgets('maximised opens maximised, and goes back to the size it had', (
      tester,
    ) async {
      final (_, window, kept) = run();
      window.change(to: const Rect.fromLTWH(300, 200, 1000, 730));
      await tester.pump(placesQuiet);
      // The size comes first, the state after: nothing in between is kept.
      window.change(to: const Rect.fromLTWH(-8, -8, 1936, 1056));
      await tester.pump(const Duration(milliseconds: 20));
      window.change(maximized: true);
      await tester.pump(placesQuiet);
      expect(store.main, {
        'size': [1000, 700],
        'at': [300, 200],
        'maximized': true,
      });
      kept.end();

      final (_, again, more) = run();
      expect(again.isMaximized, isTrue);
      expect(again.frame, const Rect.fromLTWH(300, 200, 1000, 730));
      more.end();
    });

    testWidgets('maximised on another display opens on that one', (
      tester,
    ) async {
      final (_, window, kept) = run(opensAt: const Offset(100, 100));
      window.change(
        to: const Rect.fromLTRB(1904, -16, 5776, 2116),
        maximized: true,
      );
      await tester.pump(placesQuiet);
      final at = (store.main!['at']! as List).cast<num>();
      expect(_right.area.contains(Offset(at[0] * 1.0, at[1] * 1.0)), isTrue);
      expect(store.main!['size'], [800, 600]);
      kept.end();
    });

    testWidgets('is maximised once shown where showing it undoes that', (
      tester,
    ) async {
      store.kept = _text({
        'size': [900, 700],
        'at': [50, 50],
        'maximized': true,
      });
      final plain = _Desktop([_left], showsPlain: true);
      final (_, window, kept) = run(on: plain);
      window.change();
      await tester.pump(placesQuiet);
      expect(window.isMaximized, isFalse);
      expect(store.main!['maximized'], isTrue, reason: 'not read meanwhile');
      window.shown = true;
      await tester.pump(const Duration(milliseconds: 20));
      expect(window.isMaximized, isTrue);
      kept.end();

      // Closed before it was shown: nothing goes on.
      final (_, hidden, more) = run(on: _Desktop([_left], showsPlain: true));
      more.end();
      hidden.shown = true;
      await tester.pump(const Duration(seconds: 1));
      expect(hidden.isMaximized, isFalse);
      expect(store.main!['maximized'], isTrue);
    });

    testWidgets('minimised or full screen keeps what it was', (tester) async {
      final (_, window, kept) = run();
      window.change(to: const Rect.fromLTWH(300, 200, 1000, 730));
      await tester.pump(placesQuiet);
      final before = store.kept;
      window.change(
        to: const Rect.fromLTWH(-32000, -32000, 160, 30),
        minimized: true,
      );
      await tester.pump(placesQuiet);
      window.change(
        to: const Rect.fromLTWH(0, 0, 1920, 1080),
        minimized: false,
        fullscreen: true,
      );
      await tester.pump(placesQuiet);
      kept.end();
      await tester.pump();
      expect(store.kept, before);
    });

    testWidgets('where no place is told, keeps its size and that it was '
        'maximised', (tester) async {
      final (_, window, kept) = run(noPlaces: true);
      window.change(to: const Rect.fromLTWH(300, 200, 1000, 730));
      await tester.pump(placesQuiet);
      expect(store.main, {
        'size': [1000, 700],
      });
      window.change(maximized: true);
      await tester.pump(placesQuiet);
      kept.end();
      final (_, again, more) = run(noPlaces: true);
      expect(again.size, const Size(1000, 700));
      expect(again.isMaximized, isTrue);
      more.end();
    });

    testWidgets('whose place is told only once it is shown is kept where a '
        'person moves it', (tester) async {
      final late = _Desktop([_left], tells: false);
      final (_, window, kept) = run(on: late);
      window
        ..shown = true
        ..change(to: window.frame.shift(const Offset(40, 40)));
      await tester.pump(placesQuiet);
      expect(store.kept, isNull, reason: "the window manager's choice");
      window.change(to: window.frame.shift(const Offset(100, 0)));
      await tester.pump(placesQuiet);
      expect(store.main!['at'], [140, 40]);
      kept.end();

      final again = _Desktop([_left], tells: false);
      final (_, window2, more) = run(on: again);
      expect(window2.frame.topLeft, const Offset(140, 40));
      more.end();
    });

    testWidgets('a second one of its kind opens in the size, not on top of the '
        'first', (tester) async {
      store.kept = jsonEncode({
        'windows': {
          'run': {
            'size': [900, 700],
            'at': [200, 200],
            'maximized': true,
          },
        },
      });
      final keeper = PlaceKeeper(store, system: desktop, largest: () => null);
      _Window make(int view, String kind) => _Window(
        desktop,
        view: view,
        size: keeper.sizeFor(kind, const Size(400, 300)),
      );
      final first = make(1, 'run'), second = make(2, 'run');
      final other = make(3, 'chat');
      final kept = [
        keeper.add('run', first),
        keeper.add('run', second),
        keeper.add('chat', other),
      ];
      expect(first.frame.topLeft, const Offset(200, 200));
      expect(first.isMaximized, isTrue);
      expect(second.frame, Offset.zero & const Size(900, 730));
      expect(second.isMaximized, isFalse);
      expect(other.size, const Size(400, 300));
      final before = store.kept;
      for (final each in kept.reversed) {
        each.end();
      }
      await tester.pump();
      expect(store.kept, before, reason: 'the second says nothing');
    });

    testWidgets('that starts hidden stays kept as maximised until it was, or '
        'the person changed it', (tester) async {
      Future<void> settle(PlaceKeeper keeper, bool maximized) async {
        await keeper.settle();
        expect(store.main!['maximized'], maximized ? isTrue : isNull);
      }

      final kept = _text({
        'size': [900, 700],
        'at': [50, 50],
        'maximized': true,
      });
      store.kept = kept;
      var (keeper, window, open) = run(hidden: true);
      window.change();
      await tester.pump(placesQuiet);
      await settle(keeper, true);
      open.end();
      await settle(keeper, true);

      // Applied, and undone by the person: that is what is kept.
      (keeper, window, open) = run(hidden: true);
      window.waits.single();
      expect(window.isMaximized, isTrue);
      await settle(keeper, true);
      window.change(maximized: false);
      await settle(keeper, false);
      open.end();

      store.kept = kept;
      (keeper, window, open) = run(hidden: true);
      window.change(to: const Rect.fromLTWH(10, 10, 700, 530));
      await settle(keeper, false);
      expect(store.main!['size'], [700, 500]);
      open.end();
    });

    // An opened window of the kind `run`, its open windows remembered.
    (PlaceKeeper, _Window, KeptWindow, OpenNote) remembered({
      bool hidden = false,
      Rect? fills,
    }) {
      final keeper = PlaceKeeper(
        store,
        rememberOpen: true,
        system: desktop,
        largest: () => null,
      );
      final window = _Window(desktop, size: const Size(500, 400))
        ..hidden = hidden
        ..fills = fills;
      final note = keeper.note(
        WindowRequest(
          kind: 'run',
          title: 'Run 1',
          builder: (_) => const SizedBox(),
        ),
        'Run 1',
        tab: false,
      );
      return (keeper, window, keeper.add('run', window, note: note), note);
    }

    Map<String, Object?> open() =>
        (store.json['open']! as List).single as Map<String, Object?>;

    const maximisedRun =
        '{"windows":{"run":{"size":[500,400],"at":[100,80],'
        '"maximized":true}}}';

    testWidgets('maximised as it is made keeps where it goes back to', (
      tester,
    ) async {
      store.kept = maximisedRun;
      final (_, window, kept, note) = remembered(fills: _left.area);
      await tester.pump(placesQuiet);
      expect(window.isMaximized, isTrue);
      expect(open()['size'], [500, 400]);
      expect(open()['at'], [100, 80]);
      expect(open()['maximized'], isTrue);
      kept.end();
      note.forget();
      await tester.pump();
    });

    // Once with the system telling it later, which is not read before it is quiet.
    for (final hidden in [false, true]) {
      testWidgets('maximised as it opens and made plain by the person is plain '
          'the next time${hidden ? ', at once too' : ''}', (tester) async {
        store.kept = maximisedRun;
        final (keeper, window, kept, note) = remembered(
          hidden: hidden,
          fills: _left.area,
        );
        if (hidden) window.waits.single();
        expect(window.isMaximized, isTrue);
        if (!hidden) await tester.pump(placesQuiet);
        window.change(
          to: const Rect.fromLTWH(100, 80, 500, 430),
          maximized: false,
        );
        await tester.pump(placesQuiet);
        await keeper.settle();
        expect(open()['maximized'], isNull);
        expect(store.of('run')!['maximized'], isNull);
        expect(store.of('run')!['size'], [500, 400]);
        expect(store.of('run')!['at'], [100, 80]);
        kept.end();
        note.forget();
        await tester.pump();
      });
    }

    testWidgets('that was never shown to be maximised is not written so', (
      tester,
    ) async {
      desktop = _Desktop([_left], showsPlain: true);
      store.kept = maximisedRun;
      final (_, window, kept, note) = remembered();
      // Longer than a window is waited for.
      await tester.pump(const Duration(seconds: 11));
      await tester.pump(placesQuiet);
      expect(window.isMaximized, isFalse);
      expect(open()['maximized'], isNull);
      expect(store.of('run')!['maximized'], isTrue);
      // Nor is its kind made plain by looks that follow.
      window.change();
      await tester.pump(placesQuiet);
      expect(store.of('run')!['maximized'], isTrue);
      kept.end();
      note.forget();
      await tester.pump();
    });

    testWidgets('whose first frame comes later is read then, with nothing told '
        'of it', (tester) async {
      desktop.tells = false;
      final (_, window, kept, note) = remembered();
      await tester.pump(placesQuiet);
      expect(open()['at'], isNull);
      window
        ..frame = const Offset(7, 7) & window.frame.size
        ..shown = true;
      await tester.pump(placesQuiet);
      expect(open()['at'], [7, 7]);
      kept.end();
      note.forget();
      await tester.pump();
    });

    testWidgets(
      'a new one of a maximised kind whose display is gone is written '
      'with the place of the kind',
      (tester) async {
        store.kept =
            '{"windows":{"run":{"size":[500,400],"at":[9000,80],'
            '"maximized":true}}}';
        final (_, window, kept, note) = remembered(fills: _left.area);
        await tester.pump(placesQuiet);
        expect(window.isMaximized, isTrue);
        expect(open()['at'], [9000, 80]);
        expect(store.of('run')!['at'], [9000, 80]);
        kept.end();
        note.forget();
        await tester.pump();
      },
    );

    testWidgets('that is hidden at the end, where no frame is told then, keeps '
        'its place', (tester) async {
      desktop.tells = false;
      final (keeper, window, kept, note) = remembered();
      window.shown = true;
      await tester.pump(placesQuiet);
      window.change(to: const Offset(300, 200) & window.frame.size);
      await tester.pump(placesQuiet);
      // As X11 has a window that is not on the screen.
      window.shown = false;
      await keeper.settle();
      expect(open()['at'], [300, 200]);
      expect(store.of('run')!['at'], [300, 200]);
      kept.end();
      note.forget();
      await tester.pump();
    });

    testWidgets('is kept as the system ends the app', (tester) async {
      final (keeper, window, kept) = run();
      window.frame = const Rect.fromLTWH(10, 10, 700, 530);
      expect(await keeper.didRequestAppExit(), AppExitResponse.exit);
      expect(store.main!['size'], [700, 500]);
      kept.end();
    });
  });

  test('the largest display is in logical pixels on each system', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    // As the engine tells a screen of 1600 by 1000 pixels at scale 2.
    for (final (platform, told) in const [
      (TargetPlatform.linux, Size(800, 500)),
      (TargetPlatform.windows, Size(1600, 1000)),
      (TargetPlatform.macOS, Size(1600, 1000)),
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(
        largestDisplay([_Screen(told, 2), _Screen(Size.zero, 1)]),
        const Size(800, 500),
        reason: '$platform',
      );
    }
    expect(largestDisplay(const []), isNull);
  });

  test('a window is made no larger than the largest display', () {
    final keeper = PlaceKeeper(
      _Store(
        _text({
          'size': [3000, 700],
        }),
      ),
      largest: () => const Size(1440, 900),
    );
    expect(keeper.sizeFor(null, _asked), const Size(1440, 700));
    expect(keeper.sizeFor('run', const Size(2000, 700)), const Size(2000, 700));
  });

  group('the store', () {
    late _Desktop desktop;
    setUp(() => desktop = _Desktop([_left]));

    _Window open(PlaceKeeper keeper, String? kind, {int view = 0}) =>
        _Window(desktop, view: view, size: keeper.sizeFor(kind, _asked));

    test('may hold anything', () {
      for (final text in [
        'not json',
        '[]',
        '{"main": 3, "windows": 4}',
        '{"main": {"size": [0, 600]}}',
        '{"main": {"size": [1e300, 600]}}',
        '{"main": {"size": ["a", 1]}, "windows": {"run": null}}',
      ]) {
        final keeper = PlaceKeeper(
          _Store(text),
          system: desktop,
          largest: () => null,
        );
        expect(keeper.sizeFor(null, _asked), _asked, reason: text);
        expect(keeper.sizeFor('run', _asked), _asked, reason: text);
      }
      final small = PlaceKeeper(
        _Store('{"main": {"size": [1, 1], "at": ["x", 2]}}'),
        system: desktop,
        largest: () => null,
      );
      expect(small.sizeFor(null, _asked), const Size(160, 100));
    });

    testWidgets('that failed is told of, and asked again before anything is '
        'written over it', (tester) async {
      final store = _Store('{"windows": {"run": {"size": [500, 400]}}}')
        ..failsReads = true;
      final errors = <Object>[];
      final keeper = PlaceKeeper(
        store,
        system: desktop,
        largest: () => null,
        onError: (error, _) => errors.add(error),
      );
      expect(errors, hasLength(1));
      final window = open(keeper, null);
      final kept = keeper.add(null, window);
      window.change(to: const Rect.fromLTWH(0, 0, 900, 730));
      await tester.pump(placesQuiet);
      expect(store.writes, 0);
      expect(errors, hasLength(2));
      store.failsReads = false;
      window.change(to: const Rect.fromLTWH(0, 0, 910, 730));
      await tester.pump(placesQuiet);
      expect(store.main!['size'], [910, 700]);
      expect(store.of('run')!['size'], [500, 400]);
      store.failsWrites = true;
      window.change(to: const Rect.fromLTWH(0, 0, 920, 730));
      await tester.pump(placesQuiet);
      expect(errors, hasLength(3));
      kept.end();
    });

    testWidgets('that answers later is waited for with load, and what changed '
        'meanwhile stays', (tester) async {
      final store = _Later();
      final keeper = PlaceKeeper(store, system: desktop, largest: () => null);
      final window = open(keeper, null);
      expect(window.size, _asked);
      final kept = keeper.add(null, window);
      window.change(to: const Rect.fromLTWH(0, 0, 900, 730));
      await tester.pump(placesQuiet);
      expect(store.kept, isNull);
      store.answer.complete(
        '{"main": {"size": [300, 300]}, "windows": {"run": {"size": [500, 400]}}}',
      );
      await keeper.load();
      await tester.pump();
      expect(keeper.sizeFor(null, _asked), const Size(900, 700));
      expect(keeper.sizeFor('run', _asked), const Size(500, 400));
      expect(store.kept, allOf(contains('900'), contains('run')));
      kept.end();
    });

    testWidgets('makes no more kinds of a long text than are kept', (
      tester,
    ) async {
      final store = _Store();
      store.kept = jsonEncode({
        'windows': {
          for (var i = 0; i < 1024; i++)
            'k$i': {
              'size': [400, 300],
            },
        },
        // Forgotten, so the text is written again.
        'open': [
          {'kind': 'k0'},
        ],
      });
      PlaceKeeper(store, system: _Desktop([_left]));
      await tester.pump();
      final kinds = (store.json['windows']! as Map).keys.toList();
      expect(kinds, [for (var i = 960; i < 1024; i++) 'k$i']);
    });

    testWidgets('holds the kinds used last', (tester) async {
      final store = _Store();
      final keeper = PlaceKeeper(store, system: desktop, largest: () => null);
      for (var at = 0; at <= mostKinds; at++) {
        final window = open(keeper, 'kind $at', view: at);
        final kept = keeper.add('kind $at', window);
        window.frame = const Rect.fromLTWH(0, 0, 900, 730);
        kept.end();
      }
      await tester.pump();
      expect(store.json['windows'], hasLength(mostKinds));
      expect(store.of('kind 0'), isNull);
      expect(store.of('kind $mostKinds'), isNotNull);
    });
  });

  group("over the test binding's windows", () {
    WindowRequest request(String kind, {WindowPlacement? placement}) =>
        WindowRequest(
          kind: kind,
          title: 'T',
          size: const Size(400, 300),
          placement: placement ?? WindowPlacement.auto,
          builder: (_) => const SizedBox(),
        );

    testWidgets(
      'a window opened again has the size it was left in, each kind '
      'its own',
      (tester) async {
        final store = _Store();
        Future<AppWindows> start() async {
          late AppWindows windows;
          await tester.pumpWidget(
            KeyedSubtree(
              key: UniqueKey(),
              child: WindowsHost.wrap(
                Builder(
                  builder: (context) {
                    windows = AppWindows.of(context);
                    return const SizedBox();
                  },
                ),
                places: WindowPlaces(store),
              ),
            ),
          );
          return windows;
        }

        final windows = FlutterWindows(WindowPlaces(store));
        await tester.pumpWidget(windows.host(const SizedBox()));
        final window = windows.open(request('run'))!;
        window.setSize(const Size(640, 480));
        windows.open(request('chat'))!.close();
        window.close();
        await tester.pump();
        expect(store.of('run')!['size'], [640, 480]);
        expect(store.of('chat'), isNull);
        windows.dispose();

        final again = await start();
        expect(again.open(request('run'))!.size, const Size(640, 480));
        expect(again.open(request('chat'))!.size, const Size(400, 300));
      },
      // No window opens beside a stock view there.
      skip: !opensBesideStockView(Platform.operatingSystem),
    );

    testWidgets('a main window made in Dart is kept before its closing ends '
        'the app', (tester) async {
      final store = _Store();
      late BuildContext inside;
      String? atEnd;
      Widget root() => managedWindowsRoot(
        size: const Size(800, 600),
        title: 'Main',
        places: WindowPlaces(store),
        onMainClosed: () => atEnd = store.kept,
        builder: (context, _) => Builder(
          builder: (context) {
            inside = context;
            return const SizedBox();
          },
        ),
      );
      await tester.pumpWidget(root(), wrapWithView: false);
      resizeAsPerson(inside, const Size(1000, 700));
      closeAsPerson(inside);
      await tester.pump();
      expect(atEnd, isNotNull);
      expect((jsonDecode(atEnd!) as Map)['main'], {
        'size': [1000, 700],
      });
    });

    testWidgets(
      'a main window alone is written before the app ends, by a store '
      'that takes its time',
      (tester) async {
        final log = <String>[];
        late BuildContext inside;
        await tester.pumpWidget(
          managedWindowsRoot(
            size: const Size(800, 600),
            title: 'Main',
            places: WindowPlaces(_SlowStore(log)),
            builder: (context, _) => Builder(
              builder: (context) {
                inside = context;
                return const SizedBox();
              },
            ),
          ),
          wrapWithView: false,
        );
        resizeAsPerson(inside, const Size(1000, 700));
        // The test binding does not let an app end, and throws.
        runZonedGuarded(
          () => closeAsPerson(inside),
          (error, _) => log.add('$error'.contains('exit') ? 'exit' : '$error'),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        expect(log, ['written', 'exit']);
      },
    );

    testWidgets('without places nothing is remembered', (tester) async {
      final windows = FlutterWindows();
      addTearDown(windows.dispose);
      await tester.pumpWidget(windows.host(const SizedBox()));
      windows.open(request('run'))!
        ..setSize(const Size(640, 480))
        ..close();
      await tester.pump(placesQuiet);
      expect(windows.open(request('run'))!.size, const Size(400, 300));
    });
  });

  test('places are for the windows of the platform', () {
    expect(
      () => WindowsHost.wrap(
        const SizedBox(),
        windows: InlineWindows(),
        places: WindowPlaces(_Store()),
      ),
      throwsAssertionError,
    );
  });

  test('Windows tells its displays', () {
    final areas = Win32Places().areas;
    expect(areas, isNotEmpty);
    for (final (:area, :scale) in areas) {
      expect(area.isEmpty, isFalse);
      expect(scale, inInclusiveRange(1, 5));
    }
  }, skip: Platform.isWindows ? false : "user32's calls");
}

const _asked = Size(800, 600);
