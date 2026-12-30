// The windows open as the app last ran are told of, and open again: over stand-ins for the system's displays, the test binding's
// windows and a store a test reads.
// ignore_for_file: invalid_use_of_internal_member
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:ui' show Display;

import 'package:caney/caney.dart';
import 'package:caney/src/windows/app_life.dart';
import 'package:caney/src/windows/place_fit.dart';
import 'package:caney/src/windows/place_system.dart';
import 'package:caney/src/windows/platform_io.dart' show opensBesideStockView;
import 'package:caney/src/windows/seam.dart';
import 'package:caney/src/windows/window_places.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _area = (area: Rect.fromLTRB(0, 0, 1920, 1040), scale: 1.0);

/// One display; a window's frame is its drawable area, with no title bar.
final class _Desktop implements PlaceSystem {
  final frames = <int, Rect>{};

  /// Runs as a window is put somewhere.
  VoidCallback? placed;

  @override
  List<WorkArea> get areas => [_area];

  @override
  WorkArea? frameOf(int view) =>
      (area: frames[view] ??= const Rect.fromLTWH(7, 7, 400, 300), scale: 1);

  @override
  void place(int view, Rect frame) {
    frames[view] = frame;
    placed?.call();
  }

  @override
  WorkArea? areaOf(Display display) => _area;

  @override
  bool isActive(int view) => false;

  @override
  bool get showsPlain => false;

  @override
  bool shown(int view) => true;
}

final class _Store implements SyncLayoutStore {
  _Store([this.kept]);

  String? kept;
  bool fails = false;

  /// How many of the next writes fail.
  int failures = 0;

  /// The next write is taken at once, and told of as this ends.
  Completer<void>? held;

  /// What is written of the windows open, by title.
  List<String> get titles => [for (final it in open) it['title']! as String];

  List<Map<String, Object?>> get open => [
    for (final it
        in (((jsonDecode(kept ?? '{}') as Map)['open'] as List?) ?? const []))
      it as Map<String, Object?>,
  ];

  Map<String, Object?>? of(String kind) =>
      ((jsonDecode(kept!) as Map)['windows'] as Map)[kind]
          as Map<String, Object?>?;

  @override
  String? readNow() => kept;
  @override
  Future<String?> read() async => kept;
  @override
  Future<void> write(String text) async {
    if (fails || failures-- > 0) throw const FileSystemException('full');
    kept = text;
    if (held case final it?) {
      held = null;
      await it.future;
    }
  }
}

/// A store that answers its read when told.
final class _Later implements LayoutStore {
  final answer = Completer<String?>();
  String? kept;

  @override
  Future<String?> read() => answer.future;

  @override
  Future<void> write(String text) async => kept = text;
}

final class _Popup implements ViewWindowBackend {
  _Popup(this.spec);

  final ViewWindowSpec spec;

  @override
  int get viewId => 7;
  @override
  Size get contentSize => spec.size;
  @override
  bool get isActivated => false;
  @override
  bool isFullscreen = false;
  final moves = <Offset>[];
  @override
  void setTitle(String title) {}
  @override
  void setSize(Size size) {}
  @override
  bool setPlace(Offset at) {
    moves.add(at);
    return true;
  }

  @override
  void activate() {}
  @override
  void setFullscreen(bool fullscreen) {}
  @override
  void close() {}
}

/// A browser that lets as many pop-ups open as [left] says.
final class _Browser implements ViewWindowFactory {
  int left = 100;
  final windows = <_Popup>[];

  @override
  ViewWindowBackend? open(ViewWindowSpec spec) {
    if (left == 0) return null;
    left--;
    final window = _Popup(spec);
    windows.add(window);
    return window;
  }
}

const _two = '''
{"open":[
 {"kind":"run","title":"Run 1","args":{"id":"1"},"size":[500,400],"at":[100,80]},
 {"kind":"log","title":"Log","args":{},"size":[600,300],"at":[300,200],"maximized":true}
]}''';

/// How many random walks are taken: more with `--dart-define=WALKS=500`.
const _walks = int.fromEnvironment('WALKS', defaultValue: 8);

typedef _Entry = ({String kind, String id, String title});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the windows of last time', () {
    late _Desktop desktop;
    late _Store store;
    late WindowPlaces places;
    late FlutterWindows windows;
    final errors = <Object>[];
    final contexts = <String, BuildContext>{};

    void start([String? kept, bool rememberOpen = true]) {
      store = _Store(kept);
      places = WindowPlaces(
        store,
        rememberOpen: rememberOpen,
        onError: (error, _) => errors.add(error),
      );
      windows = FlutterWindows(places);
    }

    // The app ends, or is killed, and starts again on the same store.
    void again() {
      places = WindowPlaces(store, rememberOpen: true);
      windows = FlutterWindows(places);
    }

    setUp(() {
      placeSystemForTesting = desktop = _Desktop();
      errors.clear();
      contexts.clear();
    });

    tearDown(() {
      windows.dispose();
      placeSystemForTesting = null;
      appLife.stage.value = LifeStage.on;
    });

    WindowRequest request(
      String kind,
      String title, {
      Map<String, String> args = const {},
      WindowPlacement placement = WindowPlacement.auto,
      WindowPlace? place,
    }) => WindowRequest(
      kind: kind,
      title: title,
      args: args,
      placement: placement,
      place: place,
      size: const Size(400, 300),
      builder: (_) => Builder(
        builder: (context) {
          contexts[title] = context;
          return const SizedBox();
        },
      ),
    );

    WindowRequest? byKind(LastWindow window) => switch (window.kind) {
      'run' || 'log' => request(window.kind, window.title, args: window.args),
      _ => null,
    };

    Future<void> draw(WidgetTester tester) =>
        tester.pumpWidget(windows.host(const SizedBox()));

    // The app's end.
    Future<void> settleAll() async {
      for (final settle in [...appLife.placesKept]) {
        await settle();
      }
    }

    testWidgets('are written as they open, and as their titles change', (
      tester,
    ) async {
      start();
      await draw(tester);
      final run = windows.open(request('run', 'Run 1', args: {'id': '1'}))!;
      windows.open(request('log', 'Log'));
      await tester.pump();
      expect(store.titles, ['Run 1', 'Log']);
      expect(store.open.first, {
        'kind': 'run',
        'title': 'Run 1',
        'args': {'id': '1'},
        'size': [400.0, 300.0],
        'at': [7.0, 7.0],
      });
      run.setTitle('Run 1, done');
      await tester.pump(placesQuiet);
      expect(store.titles, ['Run 1, done', 'Log']);
      expect(places.lastOpen, isEmpty);
    });

    testWidgets('are not written by places that do not remember them', (
      tester,
    ) async {
      start(_two, false);
      expect(places.lastOpen, isEmpty);
      store.kept = null;
      await draw(tester);
      final run = windows.open(request('run', 'Run 2'))!;
      await tester.pump(placesQuiet);
      run.close();
      await tester.pump(placesQuiet);
      expect(store.open, isEmpty);
    });

    testWidgets('do not hold one that was closed', (tester) async {
      start();
      await draw(tester);
      final run = windows.open(request('run', 'Run 1'))!;
      windows.open(request('log', 'Log'));
      await tester.pump();
      run.close();
      await tester.pump();
      expect(store.titles, ['Log']);
    });

    testWidgets('hold those that went with the app', (tester) async {
      start();
      await draw(tester);
      windows.open(request('run', 'Run 1'));
      windows.open(request('log', 'Log'));
      await tester.pump();
      windows.dispose();
      await tester.pump(placesQuiet);
      again();
      expect([for (final it in places.lastOpen) it.title], ['Run 1', 'Log']);
    });

    testWidgets('hold one closed by the app once it is ending', (tester) async {
      start();
      await draw(tester);
      final run = windows.open(request('run', 'Run 1'))!;
      await tester.pump();
      appLife.stage.value = LifeStage.ending;
      run.close();
      await tester.pump(placesQuiet);
      expect(store.titles, ['Run 1']);
    });

    testWidgets(
      'are told of after an app that was killed, and open again where '
      'and as they were',
      (tester) async {
        start(_two);
        expect(places.lastOpen, hasLength(2));
        final first = places.lastOpen.first;
        expect((first.kind, first.title), ('run', 'Run 1'));
        expect(first.args, {'id': '1'});
        expect(first.placement, WindowPlacement.window);
        await draw(tester);
        expect(places.openAgain(windows, byKind), isEmpty);
        await tester.pump();
        await tester.pump(placesQuiet);
        expect(places.lastOpen, isEmpty);
        expect([for (final it in windows.windows) it.title], ['Run 1', 'Log']);
        expect(windows.windows.first.size, const Size(500, 400));
        expect([
          for (final frame in desktop.frames.values) frame.topLeft,
        ], contains(const Offset(100, 80)));
        expect(isMaximizedOf(contexts['Log']!), isTrue);
        expect(isMaximizedOf(contexts['Run 1']!), isFalse);
        // They are the open ones now.
        expect(store.titles, ['Run 1', 'Log']);
      },
    );

    testWidgets('leave what is kept for their kind as it was', (tester) async {
      start(
        '{"windows":{"run":{"size":[450,350],"at":[20,30]}},'
        '"open":[{"kind":"run","title":"Run 1","size":[500,400],"at":[100,80]}]}',
      );
      await draw(tester);
      places.openAgain(windows, byKind);
      await tester.pump();
      windows.windows.single.close();
      await tester.pump(placesQuiet);
      expect(store.of('run'), {
        'size': [450.0, 350.0],
        'at': [20.0, 30.0],
      });
    });

    testWidgets('one opened plain at a place is not written as maximised', (
      tester,
    ) async {
      start('{"windows":{"run":{"size":[500,400],"maximized":true}}}');
      await draw(tester);
      final run = windows.open(
        request('run', 'Run 1', place: const WindowPlace(Offset(40, 50))),
      )!;
      await tester.pump(placesQuiet);
      expect(store.open.single['maximized'], isNull);
      expect(store.open.single['at'], [40, 50]);
      run.setPlace(const WindowPlace(Offset(600, 100)));
      await tester.pump(placesQuiet);
      expect(store.open.single['maximized'], isNull);
      expect(store.open.single['at'], [600, 100]);
    });

    testWidgets('a maximised one is written with where it goes back to', (
      tester,
    ) async {
      start();
      await draw(tester);
      final run = windows.open(request('run', 'Run 1'))!;
      await tester.pump();
      final view = View.of(contexts['Run 1']!).viewId;
      desktop.frames[view] = const Rect.fromLTWH(100, 80, 500, 300);
      run.setSize(const Size(500, 300));
      await tester.pump(placesQuiet);
      desktop.frames[view] = _area.area;
      changeAsPerson(contexts['Run 1']!, maximized: true);
      await tester.pump(placesQuiet);
      expect(store.open.single['at'], [100, 80]);
      expect(store.open.single['size'], [500, 300]);
      expect(store.open.single['maximized'], isTrue);
    });

    testWidgets('one closed while a write failed does not come back', (
      tester,
    ) async {
      start();
      await draw(tester);
      final run = windows.open(request('run', 'Run 1'))!;
      await tester.pump(placesQuiet);
      store.fails = true;
      run.close();
      await tester.pump(placesQuiet);
      store.fails = false;
      // The app ends.
      for (final settle in [...appLife.placesKept]) {
        await settle();
      }
      expect(store.titles, isEmpty);
    });

    testWidgets('are not opened twice when asked for again as one is made', (
      tester,
    ) async {
      start(_two);
      await draw(tester);
      var asked = false;
      final opening = TestWindowOpening(
        onOpening: () {
          if (asked) return;
          asked = true;
          places.openAgain(windows, byKind);
        },
      );
      addTearDown(opening.dispose);
      places.openAgain(windows, byKind);
      await tester.pump();
      expect(asked, isTrue);
      expect([for (final it in windows.windows) it.title]..sort(), [
        'Log',
        'Run 1',
      ]);
      expect(places.lastOpen, isEmpty);
    });

    testWidgets('one that fails while it is made after a frame is offered '
        'still', (tester) async {
      start(_two);
      await draw(tester);
      final opening = TestWindowOpening(
        onOpening: () => throw StateError('no window'),
      );
      addTearDown(opening.dispose);
      tester.binding
        ..addPostFrameCallback((_) {
          places.openAgain(
            windows,
            (it) => it.kind == 'run' ? byKind(it) : null,
          );
        })
        ..scheduleFrame();
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isA<StateError>());
      expect(windows.windows, isEmpty);
      expect([for (final it in places.lastOpen) it.title], ['Run 1']);
      await tester.pump(placesQuiet);
      expect(store.titles, ['Run 1']);
    });

    testWidgets('one closed before it was made does not come back', (
      tester,
    ) async {
      start(_two);
      await draw(tester);
      tester.binding
        ..addPostFrameCallback((_) {
          places.openAgain(windows, byKind);
          expect(places.lastOpen, isEmpty);
          windows.windows.first.close();
        })
        ..scheduleFrame();
      await tester.pump();
      await tester.pump(placesQuiet);
      expect(places.lastOpen, isEmpty);
      expect(store.titles, ['Log']);
    });

    testWidgets('that a store holds too many of are the newest thirty-two', (
      tester,
    ) async {
      start(
        jsonEncode({
          'open': [
            for (var i = 0; i < 40; i++) {'kind': 'run', 'title': 'Run $i'},
          ],
        }),
      );
      expect(places.lastOpen, hasLength(32));
      expect(places.lastOpen.first.title, 'Run 8');
    });

    testWidgets('opened again and closed untouched leave a maximised kind '
        'maximised', (tester) async {
      start(
        '{"windows":{"run":{"size":[450,350],"at":[20,30],"maximized":true}},'
        '"open":[{"kind":"run","title":"Run 1","size":[500,400],"at":[100,80]}]}',
      );
      await draw(tester);
      places.openAgain(windows, byKind);
      await tester.pump();
      windows.windows.single.close();
      await tester.pump(placesQuiet);
      expect(store.of('run'), {
        'size': [450.0, 350.0],
        'at': [20.0, 30.0],
        'maximized': true,
      });
    });

    testWidgets(
      'opened again maximised and closed untouched leave a plain kind '
      'plain',
      (tester) async {
        start(
          '{"windows":{"log":{"size":[450,350],"at":[20,30]}},'
          '"open":[{"kind":"log","title":"Log","size":[600,300],"at":[300,200],'
          '"maximized":true}]}',
        );
        await draw(tester);
        places.openAgain(windows, byKind);
        await tester.pump(placesQuiet);
        expect(isMaximizedOf(contexts['Log']!), isTrue);
        windows.windows.single.close();
        await tester.pump(placesQuiet);
        expect(store.of('log'), {
          'size': [450.0, 350.0],
          'at': [20.0, 30.0],
        });
      },
    );

    testWidgets('open in the place the app asks for rather than the last one', (
      tester,
    ) async {
      start(_two);
      await draw(tester);
      places.openAgain(
        windows,
        (it) => it.kind == 'run'
            ? request(
                it.kind,
                it.title,
                place: const WindowPlace(Offset(40, 50)),
              )
            : null,
      );
      await tester.pump();
      final view = View.of(contexts['Run 1']!).viewId;
      expect(desktop.frames[view]!.topLeft, const Offset(40, 50));
    });

    testWidgets('turned off, are forgotten at once, and the sizes and places '
        'stay', (tester) async {
      start(_two);
      await draw(tester);
      final run = windows.open(request('run', 'Run 9'))!;
      await tester.pump(placesQuiet);
      run.setPlace(const WindowPlace(Offset(40, 50)));
      await tester.pump(placesQuiet);
      places.rememberOpen = false;
      await tester.pump();
      expect(places.rememberOpen, isFalse);
      expect(places.lastOpen, isEmpty);
      expect(store.open, isEmpty);
      expect(store.of('run')!['at'], [40.0, 50.0]);
      run.setTitle('Run 9, done');
      windows.open(request('log', 'Log 2'));
      await tester.pump(placesQuiet);
      expect(store.open, isEmpty);
    });

    testWidgets('turned on, hold the windows open now and none that went', (
      tester,
    ) async {
      start(null, false);
      await draw(tester);
      final run = windows.open(request('run', 'Run 1'))!;
      windows.open(request('run', 'Run 2'))!.close();
      windows.open(request('log', 'Log'));
      await tester.pump(placesQuiet);
      run.setTitle('Run 1, done');
      await tester.pump(placesQuiet);
      expect(store.open, isEmpty);
      places.rememberOpen = true;
      await tester.pump();
      expect(store.titles, ['Run 1, done', 'Log']);
      expect(store.open.first['size'], [400.0, 300.0]);
      places.rememberOpen = false;
      windows.dispose();
      windows = FlutterWindows(places);
      places.rememberOpen = true;
      await tester.pump();
      expect(store.open, isEmpty);
      expect(places.lastOpen, isEmpty);
    });

    testWidgets('turned off while the store fails, are forgotten in it later', (
      tester,
    ) async {
      appLife.placesKept.clear();
      start(_two);
      store.failures = 1;
      places.rememberOpen = false;
      await tester.pump();
      expect(store.open, isNotEmpty);
      await settleAll();
      expect(store.open, isEmpty);
    });

    testWidgets(
      'turned off and on while a window of last time is made, hold it '
      'once',
      (tester) async {
        start(_two);
        await draw(tester);
        tester.binding
          ..addPostFrameCallback((_) {
            places.openAgain(windows, byKind);
            places
              ..rememberOpen = false
              ..rememberOpen = true;
          })
          ..scheduleFrame();
        await tester.pump();
        await tester.pump(placesQuiet);
        expect(windows.windows, hasLength(2));
        expect(places.lastOpen, isEmpty);
        expect(store.titles, ['Run 1', 'Log']);
      },
    );

    testWidgets(
      'turned off before a slow store has answered, are not offered',
      (tester) async {
        final later = _Later();
        store = _Store();
        places = WindowPlaces(later, rememberOpen: true);
        windows = FlutterWindows(places);
        places
          ..rememberOpen = false
          ..rememberOpen = true;
        final loaded = places.load();
        later.answer.complete(_two);
        await loaded;
        await tester.pump(placesQuiet);
        expect(places.lastOpen, isEmpty);
        store.kept = later.kept;
        expect(store.open, isEmpty);
      },
    );

    testWidgets('are not said aloud by what is offered of them', (
      tester,
    ) async {
      start(_two);
      expect('${places.lastOpen.first}', 'LastWindow(run, window)');
    });

    testWidgets('are forgotten as the store is read once they are not '
        'remembered any more', (tester) async {
      start(_two, false);
      await tester.pump();
      expect(store.open, isEmpty);
    });

    testWidgets('drop one the app has no window for any more', (tester) async {
      start('{"open":[{"kind":"gone","title":"Old"}]}');
      await draw(tester);
      expect(places.openAgain(windows, byKind), isEmpty);
      await tester.pump();
      expect(windows.windows, isEmpty);
      expect(places.lastOpen, isEmpty);
      expect(store.open, isEmpty);
    });

    testWidgets('keep and give back one that could not be opened', (
      tester,
    ) async {
      start(_two);
      await draw(tester);
      final refused = places.openAgain(
        windows,
        (window) => window.kind == 'log'
            ? byKind(window)
            : request('run', 'Run 1', placement: WindowPlacement.inline),
      );
      await tester.pump();
      expect([for (final it in refused) it.title], ['Run 1']);
      expect([for (final it in places.lastOpen) it.title], ['Run 1']);
      expect(store.titles, ['Run 1', 'Log']);
    });

    testWidgets('are forgotten when the app says so', (tester) async {
      start(_two);
      places.forgetLastOpen();
      await tester.pump();
      expect(places.lastOpen, isEmpty);
      expect(store.open, isEmpty);
    });

    testWidgets('no longer offer one the app has opened itself', (
      tester,
    ) async {
      start(_two);
      await draw(tester);
      windows.open(request('run', 'Run 1', args: {'id': '2'}));
      expect(places.lastOpen, hasLength(2));
      windows.open(request('run', 'Run 1', args: {'id': '1'}));
      await tester.pump();
      expect([for (final it in places.lastOpen) it.kind], ['log']);
      expect(store.titles, ['Log', 'Run 1', 'Run 1']);
    });

    testWidgets('are the newest thirty-two at most', (tester) async {
      start();
      await draw(tester);
      for (var i = 0; i < 34; i++) {
        windows.open(request('run', 'Run $i'));
      }
      await tester.pump(placesQuiet);
      expect(store.titles, hasLength(32));
      expect(store.titles.first, 'Run 2');
    });

    testWidgets('skip what a store holds that is no window', (tester) async {
      start(
        '{"open":[5,{"title":"no kind"},{"kind":"run","args":{"id":1}},'
        '{"kind":"log","size":"large","at":[1]}]}',
      );
      expect([for (final it in places.lastOpen) it.kind], ['log']);
      await draw(tester);
      expect(places.openAgain(windows, byKind), isEmpty);
      await tester.pump();
      expect(windows.windows.single.size, const Size(400, 300));
    });

    testWidgets('a store that fails is told of, and nothing is thrown', (
      tester,
    ) async {
      start();
      store.fails = true;
      await draw(tester);
      final run = windows.open(request('run', 'Run 1'))!;
      await tester.pump(placesQuiet);
      run.close();
      await tester.pump(placesQuiet);
      expect(errors, isNotEmpty);
      expect(errors, everyElement(isA<FileSystemException>()));
    });

    testWidgets('are told of once a slow store has answered, beside those '
        'opened meanwhile', (tester) async {
      final later = _Later();
      store = _Store();
      places = WindowPlaces(later, rememberOpen: true);
      windows = FlutterWindows(places);
      await draw(tester);
      windows.open(request('run', 'Run 9'));
      expect(places.lastOpen, isEmpty);
      final loaded = places.load();
      later.answer.complete(_two);
      await loaded;
      await tester.pump(placesQuiet);
      expect([for (final it in places.lastOpen) it.title], ['Run 1', 'Log']);
      store.kept = later.kept;
      expect(store.titles, ['Run 1', 'Log', 'Run 9']);
    });

    // [app] under a host that keeps its windows in [places]; [shown] gets them. [asking] runs as the tree is built, so that
    // what it asks of the host there was is still being made as that one goes.
    Future<void> host(
      WidgetTester tester,
      WindowPlaces places,
      ValueSetter<AppWindows> shown, {
      Key? key,
      VoidCallback? asking,
    }) => tester.pumpWidget(
      Builder(
        builder: (context) {
          asking?.call();
          return KeyedSubtree(
            key: key,
            child: WindowsHost.wrap(
              Builder(
                builder: (context) {
                  shown(AppWindows.of(context));
                  return const SizedBox();
                },
              ),
              places: places,
            ),
          );
        },
      ),
    );

    // Places for a host alone to own: no other list of windows keeps any in them.
    WindowPlaces alone([String? kept]) {
      store = _Store(kept);
      windows = FlutterWindows();
      return places = WindowPlaces(store, rememberOpen: true);
    }

    testWidgets('are not written over by places whose windows are gone', (
      tester,
    ) async {
      appLife.placesKept.clear();
      start();
      await draw(tester);
      final old = windows.open(request('run', 'Old'))!;
      await tester.pump(placesQuiet);
      store.fails = true;
      old.close();
      await tester.pump(placesQuiet);
      windows.dispose();
      windows = FlutterWindows();
      await tester.pump(placesQuiet);
      expect(appLife.placesKept, isEmpty);
      store
        ..fails = false
        ..kept = '{"open":[{"kind":"log","title":"New"}]}';
      await settleAll();
      await tester.pump(placesQuiet);
      expect(store.titles, ['New']);
    });

    testWidgets('are written once more as their owner goes, if that failed', (
      tester,
    ) async {
      appLife.placesKept.clear();
      start();
      await draw(tester);
      final run = windows.open(request('run', 'Run 1'))!;
      await tester.pump(placesQuiet);
      run.setTitle('Run 1, done');
      store.failures = 1;
      windows.dispose();
      windows = FlutterWindows();
      await tester.pump();
      expect(store.titles, ['Run 1, done']);
      expect(appLife.placesKept, isEmpty);
    });

    testWidgets('of an owner that went are offered to the next one', (
      tester,
    ) async {
      start();
      await draw(tester);
      windows.open(request('run', 'Run 1', args: {'id': '1'}));
      await tester.pump();
      windows.dispose();
      await tester.pump();
      windows = FlutterWindows(places);
      await draw(tester);
      expect([for (final it in places.lastOpen) it.title], ['Run 1']);
      windows.open(request('run', 'Run 1', args: {'id': '1'}))!.close();
      await tester.pump(placesQuiet);
      expect(places.lastOpen, isEmpty);
      expect(store.open, isEmpty);
    });

    testWidgets('are given back where their owner goes before they are made', (
      tester,
    ) async {
      start(_two);
      await draw(tester);
      tester.binding
        ..addPostFrameCallback((_) {
          places.openAgain(windows, byKind);
          windows.dispose();
          windows = FlutterWindows();
        })
        ..scheduleFrame();
      await tester.pump();
      await tester.pump(placesQuiet);
      expect([for (final it in places.lastOpen) it.title], ['Run 1', 'Log']);
      expect(store.titles, ['Run 1', 'Log']);
    });

    testWidgets('are offered once by a host mounted again, the next one there '
        'first', (tester) async {
      late AppWindows app;
      final kept = alone();
      for (var turn = 1; turn <= 3; turn++) {
        await host(tester, kept, (it) => app = it, key: ValueKey(turn));
        await tester.pump(placesQuiet);
        expect(
          [for (final it in kept.lastOpen) it.title],
          [if (turn > 1) 'Run 1'],
        );
        app.open(request('run', 'Run 1', args: {'id': '1'}));
        await tester.pump(placesQuiet);
        expect(kept.lastOpen, isEmpty);
        expect(store.titles, ['Run 1']);
      }
    });

    testWidgets('being made as a host is mounted again are offered by the '
        'next', (tester) async {
      late AppWindows app;
      final kept = alone(_two);
      await host(tester, kept, (it) => app = it, key: const ValueKey(1));
      final old = app;
      await host(
        tester,
        kept,
        (it) => app = it,
        key: const ValueKey(2),
        asking: () => kept.openAgain(old, byKind),
      );
      await tester.pump(placesQuiet);
      expect(app.windows, isEmpty);
      expect([for (final it in kept.lastOpen) it.title], ['Run 1', 'Log']);
      expect(store.titles, ['Run 1', 'Log']);
    });

    testWidgets('asked for and not yet made as their host goes are offered', (
      tester,
    ) async {
      late AppWindows app;
      final kept = alone();
      await host(tester, kept, (it) => app = it, key: const ValueKey(1));
      final old = app;
      await host(
        tester,
        kept,
        (it) => app = it,
        key: const ValueKey(2),
        asking: () => old.open(request('run', 'Run 1'))!.setTitle('Run 1, new'),
      );
      await tester.pump(placesQuiet);
      expect([for (final it in kept.lastOpen) it.title], ['Run 1, new']);
      expect(store.titles, ['Run 1, new']);
    });

    testWidgets('of a host given other places are kept in those it was made '
        'with, which is said aloud', (tester) async {
      late AppWindows app;
      await host(tester, alone(), (it) => app = it);
      final other = _Store();
      await host(
        tester,
        WindowPlaces(other, rememberOpen: true),
        (it) => app = it,
      );
      expect(
        tester.takeException(),
        isA<AssertionError>().having(
          (it) => '${it.message}',
          'message',
          contains('new key'),
        ),
      );
      app.open(request('run', 'Run 1'));
      await tester.pump(placesQuiet);
      expect(store.titles, ['Run 1']);
      expect(other.kept, isNull);
    });

    for (final how in [
      'whose write failed',
      'with a title waiting',
      'whose last write had not begun',
    ]) {
      testWidgets('of an owner that went are not written over a newer one\'s, '
          '$how', (tester) async {
        appLife.placesKept.clear();
        start();
        await draw(tester);
        final run = windows.open(request('run', 'Old'))!;
        await tester.pump(placesQuiet);
        final held = store.held = Completer<void>();
        final begun = how != 'whose last write had not begun';
        if (begun) {
          run.setTitle('Old, renamed');
          await tester.pump(placesQuiet);
          if (how == 'with a title waiting') run.setTitle('Old, again');
          windows.dispose();
          windows = FlutterWindows();
        } else {
          store.held = null;
          run.setTitle('Old, renamed');
        }
        // As newer places on the same store write it.
        store.kept = '{"open":[{"kind":"log","title":"New"}]}';
        if (!begun) {
          windows.dispose();
          windows = FlutterWindows();
        }
        how == 'whose write failed'
            ? held.completeError(const FileSystemException('full'))
            : held.complete();
        await tester.pump(placesQuiet);
        expect(store.titles, ['New']);
        expect(appLife.placesKept, isEmpty);
      });
    }

    testWidgets('of an owner whose last write never ends hold the app\'s end '
        'up once', (tester) async {
      appLife.placesKept.clear();
      start();
      await draw(tester);
      final run = windows.open(request('run', 'Run 1'))!;
      await tester.pump(placesQuiet);
      store.held = Completer<void>();
      run.setTitle('Run 1, done');
      windows.dispose();
      windows = FlutterWindows();
      expect(appLife.placesKept, hasLength(1));
      // The end waits for it, and gives up.
      for (final settle in [...appLife.placesKept]) {
        unawaited(settle());
      }
      await tester.pump(const Duration(seconds: 3));
      expect(appLife.placesKept, isEmpty);
      var ended = false;
      unawaited(
        tester.binding.handleRequestAppExit().then((_) => ended = true),
      );
      await tester.pump();
      expect(ended, isTrue);
    });

    testWidgets('one opened and closed while the store is read is not offered '
        'again', (tester) async {
      final later = _Later();
      store = _Store();
      places = WindowPlaces(later, rememberOpen: true);
      windows = FlutterWindows(places);
      await draw(tester);
      windows.open(request('run', 'Run 1', args: {'id': '1'}))!.close();
      await tester.pump();
      final loaded = places.load();
      later.answer.complete(_two);
      await loaded;
      await tester.pump(placesQuiet);
      expect([for (final it in places.lastOpen) it.title], ['Log']);
      store.kept = later.kept;
      expect(store.titles, ['Log']);
    });

    testWidgets('that could not be forgotten are at the app\'s end', (
      tester,
    ) async {
      appLife.placesKept.clear();
      store = _Store(_two)..fails = true;
      places = WindowPlaces(store);
      windows = FlutterWindows(places);
      await tester.pump(placesQuiet);
      store.fails = false;
      await settleAll();
      expect(store.open, isEmpty);
    });

    testWidgets('leave nothing for the app\'s end where there is nothing to '
        'write', (tester) async {
      appLife.placesKept.clear();
      start(null, false);
      expect(places.openAgain(windows, byKind), isEmpty);
      expect(appLife.placesKept, isEmpty);
      start(_two, false);
      await tester.pump(placesQuiet);
      expect(appLife.placesKept, isEmpty);
    });

    for (final maximized in [false, true]) {
      testWidgets('keep a place on a display that is not there while nobody '
          'changes it${maximized ? ', maximised' : ''}', (tester) async {
        start(
          '{"open":[{"kind":"run","title":"Run 1","size":[400,300],'
          '"at":[3000,300]${maximized ? ',"maximized":true' : ''}}]}',
        );
        await draw(tester);
        places.openAgain(windows, byKind);
        await tester.pump(placesQuiet);
        final view = View.of(contexts['Run 1']!).viewId;
        expect(desktop.frames[view]!.topLeft, const Offset(1520, 300));
        windows.windows.single.setTitle('Run 1, done');
        await tester.pump(placesQuiet);
        await settleAll();
        expect(store.open.single['at'], [3000.0, 300.0]);
        if (maximized) return;
        windows.windows.single.setPlace(const WindowPlace(Offset(40, 50)));
        await tester.pump(placesQuiet);
        expect(store.open.single['at'], [40.0, 50.0]);
      });
    }

    testWidgets('leave no timer once their host is gone, retitled or just '
        'moved', (tester) async {
      late AppWindows app;
      start();
      await host(tester, places, (it) => app = it);
      final run = app.open(request('run', 'Run 1'))!;
      await tester.pump(placesQuiet);
      run.setTitle('Run 1, done');
      run.setPlace(const WindowPlace(Offset(40, 50)));
    });

    testWidgets('leave no timer of one retitled and closed at once', (
      tester,
    ) async {
      start();
      await draw(tester);
      final run = windows.open(request('run', 'Run 1'))!;
      await tester.pump(placesQuiet);
      run
        ..setTitle('Run 1, done')
        ..close();
      await tester.pump();
    });

    testWidgets('leave no timer of one closed as it is moved', (tester) async {
      start();
      await draw(tester);
      final run = windows.open(request('run', 'Run 1'))!;
      await tester.pump(placesQuiet);
      desktop.placed = run.close;
      run.setPlace(const WindowPlace(Offset(40, 50)));
      await tester.pump();
      expect(run.isClosed, isTrue);
    });

    // Hosts mounted again, gone and back, and newer places on the same store while the older still write, against a plain
    // list of what is offered and what is open.
    testWidgets('are neither lost nor doubled on random walks', (tester) async {
      for (var walk = 0; walk < _walks; walk++) {
        await tester.pumpWidget(const SizedBox());
        appLife.placesKept.clear();
        store = _Store();
        windows = FlutterWindows();
        var current = WindowPlaces(store, rememberOpen: true);
        AppWindows? app;
        var keys = 0, made = 0, remembered = true;
        final random = Random(walk);
        final offered = <_Entry>[];
        final open = <AppWindowHandle, _Entry>{};
        final walked = <String>[];

        // Every window goes with its host, and is offered from then on where the list is kept.
        void went() {
          if (remembered) offered.addAll(open.values);
          open.clear();
        }

        Future<void> mount([VoidCallback? asking]) => host(
          tester,
          current,
          (it) => app = it,
          key: ValueKey(++keys),
          asking: asking,
        );

        AppWindowHandle start(String kind, String id) {
          final title = '$kind ${++made}';
          final window = app!.open(request(kind, title, args: {'id': id}))!;
          open[window] = (kind: kind, id: id, title: title);
          return window;
        }

        void retitle() {
          final window = open.keys.elementAt(random.nextInt(open.length));
          final (:kind, :id, title: _) = open[window]!;
          final title = '$kind ${++made}';
          window.setTitle(title);
          open[window] = (kind: kind, id: id, title: title);
        }

        // The app's end as far as the places go, not waited for: one of them may have a write under way.
        Future<void> settle() async {
          await tester.pump(placesQuiet);
          for (final each in [...appLife.placesKept]) {
            unawaited(each());
          }
          await tester.pump();
        }

        // Newer places take the store while a write of the older ones is under way, and maybe a title waits.
        Future<void> takeOver() async {
          Completer<void>? held;
          if (app != null && remembered && open.isNotEmpty) {
            // This write reaches the store, so that the newer places read it.
            store.failures = 0;
            held = store.held = Completer<void>();
            retitle();
            await tester.pump(placesQuiet);
          }
          final stored = {...open};
          if (held != null && random.nextBool()) retitle();
          // The newer ones read what the store holds.
          open
            ..clear()
            ..addAll(stored);
          went();
          current = WindowPlaces(store, rememberOpen: remembered);
          final late = random.nextBool();
          if (held != null && !late) held.complete();
          await mount();
          start('run', 'new $made');
          if (held != null && late) {
            random.nextBool()
                ? held.complete()
                : held.completeError(const FileSystemException('full'));
          }
        }

        await mount();
        for (var step = 0; step < 40; step++) {
          final kind = random.nextBool() ? 'run' : 'log';
          final act = random.nextInt(14);
          walked.add('$act');
          switch (act) {
            case 0 || 1 when app != null:
              start(kind, '${made + 1}');
            case 2 when app != null && offered.isNotEmpty:
              // The app opens one of them itself.
              final entry = offered.removeAt(random.nextInt(offered.length));
              start(entry.kind, entry.id);
            case 3 when open.isNotEmpty:
              final window = open.keys.elementAt(random.nextInt(open.length));
              window.close();
              open.remove(window);
            case 4 when open.isNotEmpty:
              retitle();
            case 5 when app != null:
              final fates = {
                for (final it in offered) it.title: random.nextInt(4),
              };
              current.openAgain(
                app!,
                (last) => switch (fates[last.title]) {
                  0 => null,
                  1 => request(
                    last.kind,
                    last.title,
                    placement: WindowPlacement.inline,
                  ),
                  _ => request(last.kind, last.title, args: last.args),
                },
              );
              for (final entry in [...offered]) {
                if (fates[entry.title] == 1) continue;
                offered.remove(entry);
                if (fates[entry.title] == 0) continue;
                open[app!.windows.singleWhere(
                      (it) => it.title == entry.title,
                    )] =
                    entry;
              }
            case 6 when app != null:
              current.forgetLastOpen();
              offered.clear();
            case 7 when app != null:
              current.rememberOpen = remembered = !remembered;
              if (!remembered) offered.clear();
            case 8:
              went();
              await mount();
            case 9 when app != null:
              went();
              app = null;
              await tester.pumpWidget(const SizedBox());
            case 10:
              await takeOver();
            case 11:
              store.failures = 1;
            case 12 when app != null:
              // Asked for, of last time and new, as the host that is asked is mounted again.
              final asked = app!;
              final title = '$kind ${++made}';
              final entry = (kind: kind, id: '$made', title: title);
              went();
              await mount(() {
                current.openAgain(
                  asked,
                  (last) => request(last.kind, last.title, args: last.args),
                );
                asked.open(request(kind, title, args: {'id': entry.id}));
              });
              if (remembered) offered.add(entry);
            default:
              walked.removeLast();
          }
          await settle();
          final reason = 'walk $walk: ${walked.join(' ')}';
          expect(tester.takeException(), isNull, reason: reason);
          expect(
            [for (final it in current.lastOpen) it.title]..sort(),
            [for (final it in offered) it.title]..sort(),
            reason: reason,
          );
          // A write that failed with no host left may have nothing to try it again.
          if (app == null && walked.contains('11')) continue;
          expect(
            store.titles..sort(),
            [
              if (remembered)
                for (final it in [...offered, ...open.values]) it.title,
            ]..sort(),
            reason: reason,
          );
        }
      }
    });
  }, skip: !opensBesideStockView('linux'));

  group('in a browser', () {
    late _Browser browser;
    late _Store store;
    late WindowPlaces places;
    late FlutterWindows windows;
    late Object original;

    setUp(() {
      browser = _Browser();
      final binding = WidgetsBinding.instance;
      original = binding.windowingOwner;
      binding.windowingOwner = WebWindowingOwner(browser);
      store = _Store();
      places = WindowPlaces(store, rememberOpen: true);
      windows = FlutterWindows(places);
    });

    tearDown(() {
      windows.dispose();
      WidgetsBinding.instance.windowingOwner = original as dynamic;
    });

    WindowRequest request(
      String title, {
      WindowPlacement placement = WindowPlacement.auto,
    }) => WindowRequest(
      kind: 'run',
      title: title,
      placement: placement,
      builder: (_) => const SizedBox(),
    );

    testWidgets('a tab is told of as a tab', (tester) async {
      windows.open(request('Tab', placement: WindowPlacement.tab));
      await tester.pump();
      expect(store.open.single['tab'], isTrue);
      final next = WindowPlaces(store, rememberOpen: true);
      expect(next.lastOpen.single.placement, WindowPlacement.tab);
    });

    testWidgets('one closed is written a while later, so that a page that goes '
        'keeps it', (tester) async {
      final window = windows.open(request('Run 1'))!;
      await tester.pump(placesQuiet);
      window.close();
      await tester.pump();
      expect(store.titles, ['Run 1']);
      await tester.pump(placesQuiet);
      expect(store.titles, isEmpty);
    });

    testWidgets('one closed is not left in the store by an owner that goes '
        'at once', (tester) async {
      final window = windows.open(request('Run 1'))!;
      await tester.pump(placesQuiet);
      window.close();
      windows.dispose();
      windows = FlutterWindows();
      await tester.pump();
      expect(store.titles, isEmpty);
    });

    testWidgets('a tab open as they are remembered again is in the list', (
      tester,
    ) async {
      places.rememberOpen = false;
      windows.open(request('Tab', placement: WindowPlacement.tab));
      await tester.pump();
      expect(store.open, isEmpty);
      places.rememberOpen = true;
      await tester.pump();
      expect(store.open.single['tab'], isTrue);
    });

    testWidgets('a pop-up in full screen is not put anywhere', (tester) async {
      final window = windows.open(request('Run 1'))!;
      await tester.pump(placesQuiet);
      browser.windows.single.isFullscreen = true;
      expect(window.setPlace(const WindowPlace(Offset(40, 50))), isFalse);
      expect(browser.windows.single.moves, isEmpty);
    });

    testWidgets('those a browser would not open are given back, to be offered '
        'again', (tester) async {
      store.kept = '{"open":[{"kind":"run","title":"One"},{"kind":"run","title":"Two"}]}';
      places = WindowPlaces(store, rememberOpen: true);
      windows = FlutterWindows(places);
      browser.left = 1;
      List<LastWindow> offer() =>
          places.openAgain(windows, (window) => request(window.title));
      final refused = offer();
      expect([for (final it in refused) it.title], ['Two']);
      expect(windows.lastRefusal, WindowRefusal.blocked);
      browser.left = 1;
      expect(offer(), isEmpty);
      expect([for (final it in windows.windows) it.title], ['One', 'Two']);
    });
  });
}
