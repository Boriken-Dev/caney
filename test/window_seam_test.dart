// The windowing seam: one file reaches Flutter's multi-window API, and what it does with that API is checked against the test
// binding's own windowing owner, which makes real controllers and views without a native window.
import 'dart:io';

import 'package:caney/caney.dart';
import 'package:caney/src/windows/platform_io.dart' show opensBesideStockView;
import 'package:caney/src/windows/seam.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a window draws: a window has no app above it to give it a reading direction.
Widget _words(String text) =>
    Directionality(textDirection: TextDirection.ltr, child: Text(text));

WindowRequest _request(
  String text, {
  String title = 'T',
  Size size = const Size(400, 500),
  VoidCallback? onClosed,
  WindowPlacement placement = WindowPlacement.auto,
}) => WindowRequest(
  kind: 'test',
  title: title,
  size: size,
  builder: (_) => _words(text),
  onClosed: onClosed,
  placement: placement,
);

void main() {
  test('only the seam imports Flutter\'s windowing API', () {
    final importers = <String>[];
    for (final root in ['lib', 'test', 'example/lib', 'tool']) {
      if (!Directory(root).existsSync()) continue;
      for (final entity in Directory(root).listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final path = entity.path.replaceAll(r'\', '/');
        // A build's copy of a file is not one of its own.
        if (path.contains('/build/')) continue;
        // This file names what it looks for.
        if (path == 'test/window_seam_test.dart') continue;
        if (RegExp(
          r'''import\s+['"]package:flutter/src/(widgets/_window|foundation/_features)''',
        ).hasMatch(entity.readAsStringSync())) {
          importers.add(path);
        }
      }
    }
    expect(importers, ['lib/src/windows/seam.dart']);
  });

  test('the seam says why its import is an exception to the lint', () {
    final source = File('lib/src/windows/seam.dart').readAsStringSync();
    expect(source, contains('// ignore: implementation_imports'));
    expect(source, contains('invalid_use_of_internal_member'));
  });

  group('over the test binding\'s windows', () {
    late AppWindows windows;

    setUp(() => windows = FlutterWindows());
    tearDown(() => windows.dispose());

    Widget app(Widget content) => windows.host(
      Directionality(textDirection: TextDirection.ltr, child: content),
    );

    testWidgets('is available where the build has windowing on', (
      tester,
    ) async {
      expect(
        windows.available,
        isTrue,
        reason: 'flutter test runs with the windowing feature on',
      );
    });

    testWidgets(
      'a window is listed with its title and size, and what its builder gives is drawn beside the app',
      (tester) async {
        await tester.pumpWidget(app(const Text('main')));
        final seen = <int>[];
        windows.addListener(() => seen.add(windows.windows.length));

        final window = windows.open(
          _request('in the window', title: 'Fix calc'),
        )!;
        await tester.pump();

        expect(windows.windows, [window]);
        expect(seen, [1]);
        expect(window.title, 'Fix calc');
        expect(window.size, const Size(400, 500));
        expect(window.placement, WindowPlacement.window);
        expect(windows.lastRefusal, isNull);
        expect(find.text('main'), findsOneWidget);
        expect(find.text('in the window'), findsOneWidget);
        expect(
          tester.viewOf(find.text('in the window')).viewId,
          isNot(tester.viewOf(find.text('main')).viewId),
          reason: 'its own view',
        );
      },
    );

    testWidgets(
      'several windows are listed in the order they opened, each with its own id',
      (tester) async {
        await tester.pumpWidget(app(const Text('main')));
        final a = windows.open(_request('a'))!;
        final b = windows.open(_request('b'))!;
        await tester.pump();
        expect(windows.windows, [a, b]);
        expect(a.id, isNot(b.id));
        expect(find.text('a'), findsOneWidget);
        expect(find.text('b'), findsOneWidget);
      },
    );

    testWidgets(
      'title and size are set, and focus and close go to the window',
      (tester) async {
        await tester.pumpWidget(app(const Text('main')));
        var closed = 0;
        final window = windows.open(_request('a', onClosed: () => closed++))!;
        await tester.pump();

        window.setTitle('B');
        expect(window.title, 'B');
        window.setSize(const Size(300, 300));
        expect(window.size, const Size(300, 300));
        window.activate();

        window.close();
        await tester.pump();
        await window.closed;
        expect(window.isClosed, isTrue);
        expect(windows.windows, isEmpty);
        expect(find.text('a'), findsNothing);
        expect(window.size, Size.zero);
        expect(closed, 1);
        // Asking a window that is gone is not an error, and says nothing twice.
        window.setTitle('C');
        window.setSize(const Size(10, 10));
        window.activate();
        window.close();
        await tester.pump();
        expect(closed, 1);
      },
    );

    testWidgets(
      'closing one window leaves the app and the other windows as they were',
      (tester) async {
        await tester.pumpWidget(app(const Text('main')));
        final a = windows.open(_request('a'))!;
        final b = windows.open(_request('b'))!;
        await tester.pump();

        a.close();
        await tester.pump();
        expect(windows.windows, [b]);
        expect(find.text('main'), findsOneWidget);
        expect(find.text('b'), findsOneWidget);
        expect(find.text('a'), findsNothing);
      },
    );

    testWidgets('inline placement opens nothing and says why', (tester) async {
      await tester.pumpWidget(app(const Text('main')));
      expect(
        windows.open(_request('a', placement: WindowPlacement.inline)),
        isNull,
      );
      expect(windows.lastRefusal, WindowRefusal.inline);
      expect(windows.windows, isEmpty);
    });
  });

  group('the windows of a WindowsHost', () {
    testWidgets(
      'are the ones the widgets below ask for, and the host disposes them',
      (tester) async {
        late AppWindows seen;
        await tester.pumpWidget(
          WindowsHost.wrap(
            Directionality(
              textDirection: TextDirection.ltr,
              child: Builder(
                builder: (context) {
                  seen = AppWindows.of(context);
                  return const Text('main');
                },
              ),
            ),
          ),
        );
        expect(seen.available, isTrue);
        final window = seen.open(_request('inside'))!;
        await tester.pump();
        expect(find.text('inside'), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        await window.closed;
        expect(
          window.isClosed,
          isTrue,
          reason: 'the host closed the windows it made',
        );
      },
      // No window opens beside a stock view there.
      skip: !opensBesideStockView(Platform.operatingSystem),
    );

    testWidgets('a windows object the app gives is left to the app', (
      tester,
    ) async {
      final given = InlineWindows();
      addTearDown(given.dispose);
      late AppWindows seen;
      await tester.pumpWidget(
        WindowsHost.wrap(
          Builder(
            builder: (context) {
              seen = AppWindows.of(context);
              return const SizedBox();
            },
          ),
          windows: given,
        ),
      );
      expect(seen, same(given));
      expect(seen.open(_request('x')), isNull);
      expect(seen.lastRefusal, WindowRefusal.unavailable);
      await tester.pumpWidget(const SizedBox());
      // Disposing twice would throw: the host did not dispose it.
    });

    testWidgets(
      'a main window the app makes draws the app and the windows it opens',
      (tester) async {
        late AppWindows windows;
        await tester.pumpWidget(
          managedWindowsRoot(
            size: const Size(800, 600),
            title: 'Main',
            onMainClosed: () {},
            builder: (context, given) {
              windows = given;
              expect(AppWindows.of(context), same(given));
              return _words('the app');
            },
          ),
          wrapWithView: false,
        );
        await tester.pump();
        expect(find.text('the app'), findsOneWidget);
        final window = windows.open(_request('another'))!;
        await tester.pump();
        expect(find.text('another'), findsOneWidget);
        window.close();
        await tester.pump();
        expect(find.text('another'), findsNothing);
        expect(find.text('the app'), findsOneWidget);
      },
    );
  });

  test(
    'a platform with no windows offers none, and its host is the app itself',
    () {
      final none = InlineWindows();
      expect(none.available, isFalse);
      expect(none.windows, isEmpty);
      const app = SizedBox();
      expect(none.host(app), same(app));
      expect(none.open(_request('x')), isNull);
      expect(none.lastRefusal, WindowRefusal.unavailable);
    },
  );
}
