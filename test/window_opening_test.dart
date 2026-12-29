// A native window that draws a frame before its constructor returns, as Windows' engine does: what is listed meanwhile,
// opening from inside a frame, closing while opening, the quick window and the shell's panels.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:caney/src/quick_window/quick_show.dart';
import 'package:caney/src/quick_window/quick_window.dart'
    show quickShowForTesting;
import 'package:caney/src/windows/seam.dart'
    show FlutterWindows, QuickView, managedWindowsRoot;
import 'package:caney/testing.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as material;

Widget _words(String text) =>
    Directionality(textDirection: TextDirection.ltr, child: Text(text));

WindowRequest _request(
  String text, {
  String kind = 'doc',
  String title = 'T',
  Size size = const Size(400, 500),
  VoidCallback? onClosed,
}) => WindowRequest(
  kind: kind,
  title: title,
  size: size,
  builder: (_) => _words(text),
  onClosed: onClosed,
);

final class _Counted extends StatefulWidget {
  const _Counted(this.onMade);

  final VoidCallback onMade;

  @override
  State<_Counted> createState() => _CountedState();
}

final class _CountedState extends State<_Counted> {
  @override
  void initState() {
    super.initState();
    widget.onMade();
  }

  @override
  Widget build(BuildContext context) => const Text('counted');
}

final class _QuickShow implements QuickShow {
  final log = <String>[];
  @override
  bool locked = false;
  @override
  bool hiddenCounts = false;
  QuickView? view;

  @override
  void prepare(QuickView view) {
    this.view = view;
    log.add('prepare');
  }

  @override
  Future<bool> open(QuickView view, Size size, String? token) async {
    log.add('open');
    view.activate();
    return true;
  }

  @override
  void resize(QuickView view, Size size) => log.add('resize');

  @override
  Future<void> close(QuickView view, {required bool giveBack}) async =>
      log.add('close');
}

final class _FakeBackend implements ViewWindowBackend {
  _FakeBackend(this.viewId, this.onClosed);

  @override
  final int viewId;
  final VoidCallback onClosed;
  @override
  Size contentSize = const Size(400, 300);
  @override
  bool isActivated = true;
  @override
  bool isFullscreen = false;
  bool closed = false;

  @override
  void setTitle(String title) {}

  @override
  void setSize(Size size) => contentSize = size;

  @override
  void activate() {}

  @override
  void setFullscreen(bool fullscreen) => isFullscreen = fullscreen;

  @override
  void close() {
    if (closed) return;
    closed = true;
    onClosed();
  }
}

final class _FakeFactory implements ViewWindowFactory {
  int opens = 0;

  @override
  ViewWindowBackend? open(ViewWindowSpec spec) {
    opens++;
    return _FakeBackend(100 + opens, spec.onClosed);
  }
}

void main() {
  group('AppWindows.open when creation draws a frame', () {
    late FlutterWindows windows;
    late TestWindowOpening opening;

    setUp(() {
      windows = FlutterWindows();
      opening = TestWindowOpening();
    });

    tearDown(() {
      opening.dispose();
      windows.dispose();
    });

    Widget app(Widget content) => windows.host(
      Directionality(textDirection: TextDirection.ltr, child: content),
    );

    testWidgets(
      'the opening window is already in windows during the inner frame',
      (tester) async {
        await tester.pumpWidget(app(const Text('main')));
        // A prior refusal is cleared as soon as opening starts.
        expect(
          windows.open(
            WindowRequest(
              kind: 'none',
              title: 'N',
              placement: WindowPlacement.inline,
              builder: (_) => const SizedBox(),
            ),
          ),
          isNull,
        );
        expect(windows.lastRefusal, WindowRefusal.inline);

        late List<AppWindowHandle> seenInFrame;
        WindowRefusal? refusalInFrame;
        String? titleInFrame;
        Size? sizeInFrame;
        bool? closedInFrame;
        var reopenAttempted = false;

        WidgetsBinding.instance.addPostFrameCallback((_) {
          seenInFrame = windows.windows;
          refusalInFrame = windows.lastRefusal;
          if (seenInFrame.isNotEmpty) {
            titleInFrame = seenInFrame.single.title;
            sizeInFrame = seenInFrame.single.size;
            closedInFrame = seenInFrame.single.isClosed;
          }
          if (!seenInFrame.any((w) => w.request.kind == 'doc')) {
            reopenAttempted = true;
            windows.open(_request('duplicate', kind: 'doc'));
          }
        });

        final handle = windows.open(
          _request(
            'first',
            kind: 'doc',
            title: 'Doc 1',
            size: const Size(500, 400),
          ),
        )!;
        await tester.pump();

        expect(seenInFrame, [handle]);
        expect(refusalInFrame, isNull);
        expect(titleInFrame, 'Doc 1');
        expect(sizeInFrame, const Size(500, 400));
        expect(closedInFrame, isFalse);
        expect(reopenAttempted, isFalse);
        expect(opening.count, 1);
        expect(windows.windows, [handle]);
        expect(find.text('first'), findsOneWidget);
        expect(find.text('duplicate'), findsNothing);
      },
    );

    testWidgets(
      'open inside a post-frame callback does not break the outer frame',
      (tester) async {
        await tester.pumpWidget(app(const Text('main')));
        AppWindowHandle? handle;
        var secondCallbackRan = false;
        List<AppWindowHandle>? immediatelyListed;

        WidgetsBinding.instance.addPostFrameCallback((_) {
          handle = windows.open(_request('from post-frame', title: 'Later'));
          immediatelyListed = windows.windows;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          secondCallbackRan = true;
        });

        tester.binding.scheduleFrame();
        await tester.pump();
        await tester.pump();

        expect(secondCallbackRan, isTrue);
        expect(handle, isNotNull);
        expect(immediatelyListed, [handle]);
        expect(windows.windows, [handle]);
        expect(opening.count, 1);
        expect(handle!.title, 'Later');
        expect(find.text('from post-frame'), findsOneWidget);
      },
    );

    testWidgets(
      'open inside a transient frame callback does not break the frame',
      (tester) async {
        await tester.pumpWidget(app(const Text('main')));
        AppWindowHandle? handle;
        var postFrameRan = false;

        SchedulerBinding.instance.scheduleFrameCallback((_) {
          handle = windows.open(_request('from ticker'));
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          postFrameRan = true;
        });

        tester.binding.scheduleFrame();
        await tester.pump();
        await tester.pump();

        expect(postFrameRan, isTrue);
        expect(handle, isNotNull);
        expect(windows.windows, [handle]);
        expect(opening.count, 1);
        expect(find.text('from ticker'), findsOneWidget);
      },
    );

    testWidgets(
      'a second open during the inner frame gets its own id and opens cleanly',
      (tester) async {
        await tester.pumpWidget(app(const Text('main')));
        AppWindowHandle? second;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          second = windows.open(_request('second', kind: 'other'));
        });

        final first = windows.open(_request('first', kind: 'doc'))!;
        await tester.pump();
        await tester.pump();

        expect(second, isNotNull);
        expect(second!.id, isNot(first.id));
        expect(windows.windows, [first, second]);
        expect(opening.count, 2);
        expect(find.text('first'), findsOneWidget);
        expect(find.text('second'), findsOneWidget);
      },
    );

    testWidgets(
      'close called during the inner frame is not lost and destroys the window',
      (tester) async {
        await tester.pumpWidget(app(const Text('main')));
        var closedCount = 0;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          windows.windows.single.close();
        });

        final handle = windows.open(
          _request('short-lived', onClosed: () => closedCount++),
        )!;
        await tester.pump();

        expect(handle.isClosed, isTrue);
        await handle.closed;
        expect(closedCount, 1);
        expect(windows.windows, isEmpty);
        expect(handle.size, Size.zero);
        expect(find.text('short-lived'), findsNothing);
      },
    );

    testWidgets(
      'close called in the same frame as an in-frame open skips native creation',
      (tester) async {
        await tester.pumpWidget(app(const Text('main')));
        var closedCount = 0;
        AppWindowHandle? handle;

        WidgetsBinding.instance.addPostFrameCallback((_) {
          handle = windows.open(
            _request('cancelled', onClosed: () => closedCount++),
          );
          handle!.close();
        });

        tester.binding.scheduleFrame();
        await tester.pump();
        await tester.pump();

        expect(handle, isNotNull);
        expect(handle!.isClosed, isTrue);
        await handle!.closed;
        expect(closedCount, 1);
        expect(windows.windows, isEmpty);
        expect(opening.count, 0);
        expect(find.text('cancelled'), findsNothing);
      },
    );

    testWidgets(
      'setTitle, setSize and activate during opening apply once created',
      (tester) async {
        await tester.pumpWidget(app(const Text('main')));
        AppWindowHandle? handle;

        WidgetsBinding.instance.addPostFrameCallback((_) {
          handle = windows.open(_request('styled', title: 'Old'))!
            ..setTitle('New')
            ..setSize(const Size(320, 240))
            ..activate();
          expect(handle!.title, 'New');
          expect(handle!.size, const Size(320, 240));
        });

        tester.binding.scheduleFrame();
        await tester.pump();
        await tester.pump();

        expect(handle!.title, 'New');
        expect(handle!.size, const Size(320, 240));
      },
    );

    testWidgets('dispose during opening closes the window cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(app(const Text('main')));
      var closedCount = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        windows.dispose();
      });

      final handle = windows.open(
        _request('disposed', onClosed: () => closedCount++),
      )!;
      await tester.pump();
      // The one the test's own end disposes.
      windows = FlutterWindows();

      expect(handle.isClosed, isTrue);
      await handle.closed;
      expect(closedCount, 1);
      expect(find.text('disposed'), findsNothing);
    });

    testWidgets('a window that cannot be made is not left in the list', (
      tester,
    ) async {
      await tester.pumpWidget(app(const Text('main')));
      var closedCount = 0;
      var seen = <AppWindowHandle>[];
      opening.onOpening = () {
        seen = windows.windows;
        throw UnsupportedError('no windows');
      };

      expect(
        windows.open(_request('never', onClosed: () => closedCount++)),
        isNull,
      );
      expect(seen, hasLength(1));
      expect(windows.windows, isEmpty);
      expect(windows.lastRefusal, WindowRefusal.unavailable);
      await seen.single.closed;
      expect(closedCount, 0);
    });

    testWidgets(
      'a window asked for in a frame that cannot be made is reported and closed',
      (tester) async {
        await tester.pumpWidget(app(const Text('main')));
        var closedCount = 0;
        AppWindowHandle? handle;
        opening.onOpening = () => throw StateError('no window');
        WidgetsBinding.instance.addPostFrameCallback((_) {
          handle = windows.open(
            _request('never', onClosed: () => closedCount++),
          );
        });

        tester.binding.scheduleFrame();
        await tester.pump();
        await tester.pump();

        expect(tester.takeException(), isStateError);
        expect(handle!.isClosed, isTrue);
        expect(closedCount, 1);
        expect(windows.windows, isEmpty);
      },
    );
  });

  group('QuickWindow when creation draws a frame', () {
    late _QuickShow show;
    late BuildContext inside;
    late TestWindowOpening opening;

    setUp(() {
      quickShowForTesting = show = _QuickShow();
    });

    tearDown(() {
      opening.dispose();
      quickShowForTesting = null;
      QuickWindow.forgetForTesting();
    });

    Future<void> start(WidgetTester tester) async {
      await tester.pumpWidget(
        managedWindowsRoot(
          size: const Size(400, 300),
          title: 'Main',
          builder: (_, _) => Builder(
            builder: (context) {
              inside = context;
              return const SizedBox();
            },
          ),
        ),
        wrapWithView: false,
      );
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      opening = TestWindowOpening();
    }

    Future<T> done<T>(WidgetTester tester, Future<T> work) async {
      late T answer;
      var there = false;
      unawaited(
        work.then((it) {
          answer = it;
          there = true;
        }),
      );
      for (var i = 0; i < 15 && !there; i++) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(there, isTrue);
      return answer;
    }

    testWidgets('open inside a post-frame callback does not break the frame', (
      tester,
    ) async {
      await start(tester);
      final quick = QuickWindow(
        windows: AppWindows.of(inside),
        title: 'Find',
        size: const Size(640, 60),
        builder: (_) => _words('quick'),
      );
      Future<QuickOpening>? opened;
      var secondRan = false;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        opened = quick.open();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        secondRan = true;
      });

      tester.binding.scheduleFrame();
      await tester.pump();

      expect(secondRan, isTrue);
      expect(await done(tester, opened!), QuickOpening.open);
      expect(opening.count, 1);
      expect(quick.isOpen.value, isTrue);
      await done(tester, quick.dispose());
    });

    testWidgets('open from a ticker does not break the frame', (tester) async {
      await start(tester);
      final quick = QuickWindow(
        windows: AppWindows.of(inside),
        title: 'Find',
        size: const Size(640, 60),
        builder: (_) => _words('quick'),
      );
      Future<QuickOpening>? opened;
      SchedulerBinding.instance.scheduleFrameCallback((_) {
        opened = quick.open();
      });

      tester.binding.scheduleFrame();
      await tester.pump();

      expect(await done(tester, opened!), QuickOpening.open);
      expect(opening.count, 1);
      await done(tester, quick.dispose());
    });

    testWidgets('a second open during the inner frame makes only one window', (
      tester,
    ) async {
      await start(tester);
      final quick = QuickWindow(
        windows: AppWindows.of(inside),
        title: 'Find',
        size: const Size(640, 60),
        builder: (_) => _words('quick'),
      );
      Future<QuickOpening>? second;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        second = quick.open();
      });

      final first = quick.open();
      expect(await done(tester, first), QuickOpening.open);
      expect(await done(tester, second!), QuickOpening.open);
      expect(opening.count, 1);
      await done(tester, quick.dispose());
    });

    testWidgets('close during the inner frame is not lost', (tester) async {
      await start(tester);
      final quick = QuickWindow(
        windows: AppWindows.of(inside),
        title: 'Find',
        size: const Size(640, 60),
        builder: (_) => _words('quick'),
      );
      Future<void>? closed;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        closed = quick.close();
      });

      final opened = quick.open();
      await done(tester, opened);
      await done(tester, closed!);
      expect(quick.isOpen.value, isFalse);
      expect(show.log, ['prepare', 'open', 'close']);
      await done(tester, quick.dispose());
    });
  });

  testWidgets('ShellFrame.openWindow does not reopen or keep a closed panel', (
    tester,
  ) async {
    final windows = FlutterWindows();
    final opening = TestWindowOpening();
    addTearDown(() {
      opening.dispose();
      windows.dispose();
    });
    final layout = ShellLayout(store: MemoryLayoutStore());
    late ShellFrameControl control;
    await tester.pumpWidget(
      WindowsHost.wrap(
        windows: windows,
        material.MaterialApp(
          home: ShellFrame(
            layout: layout,
            sections: [
              AppSection(
                id: 'a',
                label: 'A',
                icon: material.Icons.home,
                main: (context) {
                  control = ShellFrame.of(context);
                  return const Text('main');
                },
              ),
            ],
            right: ShellPanel(
              title: 'Inspector',
              windowed: true,
              body: (_) => const Text('panel'),
            ),
          ),
        ),
      ),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      control.openWindow(PanelSlot.right);
    });
    control.openWindow(PanelSlot.right);
    await tester.pump();
    expect(opening.count, 1);
    expect(windows.windows, hasLength(1));

    // Close the first window, then test closing while opening.
    windows.windows.single.close();
    await tester.pump();
    expect(windows.windows, isEmpty);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      windows.windows.single.close();
    });
    control.openWindow(PanelSlot.right);
    await tester.pump();
    expect(windows.windows, isEmpty);
    expect(control.placement(PanelSlot.right), isNot(PanelPlacement.window));
  });

  testWidgets('the shell may go in the frame that openWindow draws', (
    tester,
  ) async {
    final windows = FlutterWindows();
    final opening = TestWindowOpening();
    addTearDown(() {
      opening.dispose();
      windows.dispose();
    });
    late ShellFrameControl control;
    final layout = ShellLayout(store: MemoryLayoutStore());
    final signedIn = ValueNotifier(true);
    addTearDown(signedIn.dispose);
    await tester.pumpWidget(
      WindowsHost.wrap(
        windows: windows,
        material.MaterialApp(
          home: ValueListenableBuilder(
            valueListenable: signedIn,
            builder: (_, on, _) => on
                ? ShellFrame(
                    layout: layout,
                    sections: [
                      AppSection(
                        id: 'a',
                        label: 'A',
                        icon: material.Icons.home,
                        main: (context) {
                          control = ShellFrame.of(context);
                          return const Text('main');
                        },
                      ),
                    ],
                    right: ShellPanel(
                      title: 'Inspector',
                      body: (_) => const Text('panel'),
                    ),
                  )
                : const Text('signed out'),
          ),
        ),
      ),
    );
    await tester.pump();

    // Drawn by the frame inside openWindow.
    signedIn.value = false;
    control.openWindow(PanelSlot.right);
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(windows.windows, isEmpty);
    expect(layout.panelPlacement(PanelSlot.right), isNull);
    expect(find.text('signed out'), findsOneWidget);
  });

  testWidgets('a panel sent out from inside a frame keeps its state', (
    tester,
  ) async {
    final windows = FlutterWindows();
    final opening = TestWindowOpening();
    addTearDown(() {
      opening.dispose();
      windows.dispose();
    });
    late ShellFrameControl control;
    var made = 0;
    await tester.pumpWidget(
      WindowsHost.wrap(
        windows: windows,
        material.MaterialApp(
          home: ShellFrame(
            layout: ShellLayout(store: MemoryLayoutStore())
              ..setPanelOpen(PanelSlot.right, true),
            sections: [
              AppSection(
                id: 'a',
                label: 'A',
                icon: material.Icons.home,
                main: (context) {
                  control = ShellFrame.of(context);
                  return const Text('main');
                },
              ),
            ],
            right: ShellPanel(
              title: 'Inspector',
              body: (_) => _Counted(() => made++),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(made, 1);

    // As an animation of the app's own that sends the panel out when it ends.
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      control.openWindow(PanelSlot.right);
    });
    tester.binding.scheduleFrame();
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }

    expect(opening.count, 1);
    expect(control.placement(PanelSlot.right), PanelPlacement.window);
    expect(find.text('counted'), findsOneWidget);
    expect(made, 1);
  });

  testWidgets('web windowing still opens synchronously even inside a frame', (
    tester,
  ) async {
    final binding = tester.binding;
    // ignore: invalid_use_of_internal_member
    final previous = binding.windowingOwner;
    final factory = _FakeFactory();
    // ignore: invalid_use_of_internal_member
    binding.windowingOwner = WebWindowingOwner(factory);
    final windows = FlutterWindows();
    addTearDown(() {
      windows.dispose();
      // ignore: invalid_use_of_internal_member
      binding.windowingOwner = previous;
    });

    await tester.pumpWidget(
      windows.host(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Text('page'),
        ),
      ),
    );

    var opensDuringCallback = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      windows.open(_request('popup'));
      opensDuringCallback = factory.opens;
    });

    binding.scheduleFrame();
    await tester.pump();

    expect(opensDuringCallback, 1);
    expect(windows.windows, hasLength(1));
  });
}
