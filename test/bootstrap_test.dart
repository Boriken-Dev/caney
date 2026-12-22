// The web bootstrap is one file, shipped for apps to copy, and the browser test's page uses the same text.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'the browser test page starts the engine as the shipped bootstrap does',
    () {
      final shipped = File('tool/web/flutter_bootstrap.js').readAsStringSync();
      final page = File('tool/browser_test/app/web/flutter_bootstrap.js')
          .readAsStringSync();
      expect(page, shipped);
    },
  );

  test('the bootstrap leaves what WindowsHost reads', () {
    final shipped = File('tool/web/flutter_bootstrap.js').readAsStringSync();
    for (final name in ['caneyMultiView', 'caneyMainView', 'caneyApp']) {
      expect(shipped, contains('window.$name'));
    }
    final reader = File('lib/src/windows/web_views.dart').readAsStringSync();
    for (final name in ['caneyMultiView', 'caneyMainView', 'caneyApp']) {
      expect(reader, contains("'$name'"));
    }
  });

  group('the views check', () {
    final shipped = File('tool/web/flutter_bootstrap.js').readAsStringSync();

    test(
      'goes by a list of engines, not by the bare userAgentData or userAgent',
      () {
        expect(shipped, contains('caneyViewEngines'));
        expect(shipped, contains('"Chromium"'));
        expect(shipped, contains('"Gecko"'));
        expect(shipped, contains('brands'));
        expect(shipped, contains('mozInnerScreenX'));
        expect(shipped, contains('-moz-orient'));
        expect(
          shipped,
          isNot(contains('navigator.userAgentData !== undefined')),
        );
        expect(shipped, isNot(matches(RegExp(r'navigator\.userAgent\b'))));
      },
    );

    test('leaves its reason where the app reads it', () {
      expect(shipped, contains('window.caneyViewsReason'));
      final reader = File('lib/src/windows/web_views.dart').readAsStringSync();
      expect(reader, contains("'caneyViewsReason'"));
      for (final reason in ['engine', 'frame', 'views']) {
        expect(shipped, contains('"$reason"'), reason: reason);
      }
    });

    test('still lets the address ask for views', () {
      expect(shipped, contains('caney_windows'));
      expect(shipped, contains('"views"'));
    });
  });

  test('the browser test page has the files the splash is made of', () {
    for (final name in ['caney_splash.css', 'caney_splash.js']) {
      final shipped = File('tool/web/$name').readAsStringSync();
      final page = File('tool/browser_test/app/web/$name').readAsStringSync();
      expect(page, shipped, reason: name);
    }
    expect(
      _block('tool/browser_test/app/web/index.html'),
      _block('tool/web/index.html'),
    );
  });

  group('the engine files', () {
    final shipped = File('tool/web/flutter_bootstrap.js').readAsStringSync();

    test('are the build\'s own, resolved against the page\'s base', () {
      expect(shipped, contains('canvasKitBaseUrl'));
      expect(shipped, contains('"canvaskit/"'));
      expect(shipped, contains('fontFallbackBaseUrl'));
      expect(shipped, contains('"assets/fonts/fallback/"'));
      expect(shipped, contains('document.baseURI'));
    });

    test('go to the loader and to initializeEngine', () {
      expect(shipped, matches(RegExp(r'load\(\{\s*config')));
      expect(shipped, matches(RegExp(r'initializeEngine\(\{\s*\.\.\.')));
    });

    test('come from a CDN only where the page says so', () {
      expect(shipped, isNot(contains('gstatic')));
      expect(shipped, isNot(contains('http')));
      expect(shipped, contains('caney-engine-source'));
      expect(shipped, contains('"cdn"'));
    });
  });

  group('the splash', () {
    final script = File('tool/web/caney_splash.js').readAsStringSync();
    final style = File('tool/web/caney_splash.css').readAsStringSync();
    final page = File('tool/web/index.html').readAsStringSync();

    test('goes at the first frame, captured on the window', () {
      expect(script, contains('flutter-first-frame'));
      expect(script, contains('capture: true'));
    });

    test('takes the stages the bootstrap reports', () {
      final shipped = File('tool/web/flutter_bootstrap.js').readAsStringSync();
      expect(shipped, contains('caney-load'));
      expect(script, contains('caney-load'));
    });

    test('is a page a strict content security policy allows', () {
      expect(page, isNot(contains('style=')));
      expect(page, isNot(matches(RegExp(r'<style|<script(?![^>]*\bsrc=)'))));
      expect(page, isNot(contains('onload')));
      expect(page, contains('aria-live'));
      expect(page, contains('caney_splash.css'));
      expect(page, contains('caney_splash.js'));
    });

    test('follows the colour scheme and the reduced-motion setting', () {
      expect(style, contains('prefers-color-scheme: dark'));
      expect(style, contains('prefers-reduced-motion: reduce'));
      expect(style, contains('--caney-splash-mark'));
    });
  });
}

/// The splash markup of a page, between its marker comments.
String _block(String path) {
  final text = File(path).readAsStringSync();
  final start = text.indexOf('<!-- caney splash -->');
  final end = text.indexOf('<!-- /caney splash -->');
  expect(start, greaterThanOrEqualTo(0), reason: path);
  expect(end, greaterThan(start), reason: path);
  return text.substring(start, end);
}
