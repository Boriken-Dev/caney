// Why a browser page's windows are not views of the running app: what the app reads from AppWindows, and how the page's reason
// and the build become it. The browser's own part is `tool/browser_test/views_reason.mjs`.
import 'package:caney/caney.dart';
import 'package:caney/src/windows/web_fallback.dart';
import 'package:flutter_test/flutter_test.dart';

WebWindowFallback? _reason({
  WebWindowMode mode = WebWindowMode.auto,
  bool multiView = true,
  String? page = 'views',
  bool windowing = true,
}) => webFallbackFor(
  mode: mode,
  multiView: multiView,
  pageReason: page,
  windowing: windowing,
);

void main() {
  group('webFallbackFor', () {
    test('is null where the windows are views', () {
      expect(_reason(), isNull);
      expect(_reason(mode: WebWindowMode.views), isNull);
    });

    test('is asked when the app asks for copies', () {
      expect(_reason(mode: WebWindowMode.copies), WebWindowFallback.asked);
    });

    test('is what the page says when it started no views', () {
      for (final reason in ['asked', 'engine', 'frame']) {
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

    test('puts the app\'s ask before the rest', () {
      expect(
        _reason(
          mode: WebWindowMode.copies,
          multiView: false,
          page: 'engine',
          windowing: false,
        ),
        WebWindowFallback.asked,
      );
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
  });
}
