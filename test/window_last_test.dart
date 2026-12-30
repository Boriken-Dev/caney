// The windows open as the app last ran are told of, and open again: over stand-ins for the system's displays, the test binding's
// windows and a store a test reads.
// ignore_for_file: invalid_use_of_internal_member
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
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

    // The app's end.
    Future<void> settleAll() async {
      for (final settle in [...appLife.placesKept]) {
        await settle();
      }
    }

    // [app] under a host that keeps its windows in [places]; [shown] gets them.
    Future<void> host(
      WidgetTester tester,
      WindowPlaces places,
      ValueSetter<AppWindows> shown,
    ) => tester.pumpWidget(
      WindowsHost.wrap(
        Builder(
          builder: (context) {
            shown(AppWindows.of(context));
            return const SizedBox();
          },
        ),
        places: places,
      ),
    );

    // Places for a host alone to own: no other list of windows keeps any in them.
    WindowPlaces alone() {
      store = _Store();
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

    testWidgets('are the next places\' once a host is given others', (
      tester,
    ) async {
      late AppWindows app;
      final first = alone();
      await host(tester, first, (it) => app = it);
      final run = app.open(request('run', 'Run 1', args: {'id': 'one'}))!;
      await tester.pump(placesQuiet);
      await host(tester, WindowPlaces(store), (it) => app = it);
      await tester.pump(placesQuiet);
      expect(store.open, isEmpty);
      run.setTitle('Renamed');
      await tester.pump(placesQuiet);
      expect(store.open, isEmpty);
      expect(app.windows.single, same(run));
    });

    testWidgets('that are open are taken over by the places a host is given', (
      tester,
    ) async {
      late AppWindows app;
      await host(tester, alone(), (it) => app = it);
      final run = app.open(request('run', 'Run 1'))!;
      await tester.pump(placesQuiet);
      final view = View.of(contexts['Run 1']!).viewId;
      desktop.frames[view] = const Rect.fromLTWH(300, 200, 400, 300);
      final other = _Store('{"windows":{"run":{"size":[900,700],"at":[1,2]}}}');
      await host(
        tester,
        WindowPlaces(other, rememberOpen: true),
        (it) => app = it,
      );
      await tester.pump(placesQuiet);
      expect(other.titles, ['Run 1']);
      // It stays where and as it is, and nothing of it is kept for its kind until it is changed.
      expect(desktop.frames[view], const Rect.fromLTWH(300, 200, 400, 300));
      expect(run.size, const Size(400, 300));
      expect(other.of('run'), {
        'size': [900.0, 700.0],
        'at': [1.0, 2.0],
      });
      run.setPlace(const WindowPlace(Offset(50, 60)));
      await tester.pump(placesQuiet);
      expect(other.open.single['at'], [50.0, 60.0]);
      expect(other.of('run')!['at'], [50.0, 60.0]);
      run.close();
      await tester.pump(placesQuiet);
      expect(other.titles, isEmpty);
    });

    testWidgets('that went over to other places are not offered by those '
        'before, given back', (tester) async {
      late AppWindows app;
      final first = alone();
      await host(tester, first, (it) => app = it);
      final run = app.open(request('run', 'Run 1'))!;
      await tester.pump(placesQuiet);
      await host(
        tester,
        WindowPlaces(_Store(), rememberOpen: true),
        (it) => app = it,
      );
      run.close();
      await tester.pump(placesQuiet);
      await host(tester, first, (it) => app = it);
      await tester.pump(placesQuiet);
      expect(first.lastOpen, isEmpty);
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
