// Why a browser page's windows are not views of the running app: what the app reads from AppWindows, and how the page's reason
// and the build become it. The browser's own part is `tool/browser_test/views_reason.mjs`.
import 'package:caney/caney.dart';
import 'package:caney/src/windows/web_fallback.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

WebWindowFallback? _reason({
  bool multiView = true,
  String? page = 'views',
  bool windowing = true,
}) => webFallbackFor(
  multiView: multiView,
  pageReason: page,
  windowing: windowing,
);

void main() {
  group('webFallbackFor', () {
    test('is null where the windows are views', () {
      expect(_reason(), isNull);
    });

    test('is what the page says when it started no views', () {
      for (final reason in ['engine', 'frame']) {
        expect(
          _reason(multiView: false, page: reason),
          WebWindowFallback.values.byName(reason),
          reason: reason,
        );
      }
    });

    test('is start when the page started no views and says nothing', () {
      expect(_reason(multiView: false, page: null), WebWindowFallback.start);
      expect(_reason(multiView: false, page: 'views'), WebWindowFallback.start);
      expect(_reason(multiView: false, page: 'other'), WebWindowFallback.start);
    });

    test('is windowing when the build has no windowing', () {
      expect(_reason(windowing: false), WebWindowFallback.windowing);
    });

    test('puts what the page says before the build', () {
      expect(
        _reason(multiView: false, page: 'frame', windowing: false),
        WebWindowFallback.frame,
      );
    });
  });

  group('AppWindows.webFallback', () {
    test('is null for windows that say nothing', () {
      expect(InlineWindows().webFallback, isNull);
    });

    test('is what a list was told', () {
      final windows = InlineWindows()..webFallback = WebWindowFallback.engine;
      expect(windows.webFallback, WebWindowFallback.engine);
      windows.dispose();
    });

    test('is the reason an InlineWindows was made with', () {
      final windows = InlineWindows(webFallback: WebWindowFallback.frame);
      expect(windows.webFallback, WebWindowFallback.frame);
      windows.dispose();
    });

    test('WebWindowFallback has only the non-view reasons (no asked)', () {
      expect(WebWindowFallback.values.map((each) => each.name).toList(), [
        'engine',
        'frame',
        'start',
        'windowing',
      ]);
    });

    for (final reason in ['engine', 'frame', 'start', 'windowing']) {
      testWidgets(
        '$reason: open from a click returns null, sets lastRefusal unavailable, and exposes the reason',
        (tester) async {
          final fallback = WebWindowFallback.values.byName(reason);
          final windows = InlineWindows(webFallback: fallback);
          addTearDown(windows.dispose);
          AppWindowHandle? opened;
          await tester.pumpWidget(
            WindowsHost.wrap(
              Directionality(
                textDirection: TextDirection.ltr,
                child: Builder(
                  builder: (context) => GestureDetector(
                    onTap: () {
                      opened = AppWindows.of(context).open(
                        WindowRequest(
                          kind: 'run',
                          title: 'Run',
                          builder: (_) => const SizedBox(),
                        ),
                      );
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
              windows: windows,
            ),
          );
          await tester.tap(find.text('open'));
          await tester.pump();
          expect(opened, isNull);
          expect(windows.available, isFalse);
          expect(windows.lastRefusal, WindowRefusal.unavailable);
          expect(windows.webFallback, fallback);
          expect(windows.windows, isEmpty);
        },
      );
    }
  });
}
