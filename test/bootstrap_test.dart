import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the browser test page and the gallery use the shared bootstrap and splash files', () {
    for (final name in [
      'caney_bootstrap.js',
      'caney_mode.js',
      'caney_splash.css',
      'caney_splash.js',
      'flutter_bootstrap.js',
    ]) {
      final shipped = File('tool/web/$name').readAsStringSync();
      final page = File('tool/browser_test/app/web/$name').readAsStringSync();
      expect(page, shipped, reason: name);
      // The gallery starts the engine in its own words, as an app does.
      if (name == 'flutter_bootstrap.js') continue;
      final gallery = File('tool/gallery/web/$name').readAsStringSync();
      expect(gallery, shipped, reason: 'the gallery: $name');
    }
    expect(
      _block('tool/browser_test/app/web/index.html'),
      _block('tool/web/index.html'),
    );
  });

  test(
    'the example flutter_bootstrap.js calls caneyStart with template lines',
    () {
      final example = File('tool/web/flutter_bootstrap.js').readAsStringSync();
      expect(example, contains('{{flutter_js}}'));
      expect(example, contains('{{flutter_build_config}}'));
      expect(example, contains('caneyStart('));
      expect(example, contains('viewsReason'));
      expect(example, contains('config'));
      expect(example, contains('engines'));
      expect(example, contains('engineFiles'));

      final shared = File('tool/web/caney_bootstrap.js').readAsStringSync();
      expect(shared, isNot(contains('{{flutter_js}}')));
      expect(shared, isNot(contains('{{flutter_build_config}}')));
      expect(shared, contains('window.caneyStart'));
    },
  );

  test('caney_bootstrap.js leaves what WindowsHost reads', () {
    final shared = File('tool/web/caney_bootstrap.js').readAsStringSync();
    for (final name in ['caneyMultiView', 'caneyMainView', 'caneyApp']) {
      expect(shared, contains('window.$name'));
    }
    final reader = File('lib/src/windows/web_views.dart').readAsStringSync();
    for (final name in ['caneyMultiView', 'caneyMainView', 'caneyApp']) {
      expect(reader, contains("'$name'"));
    }
  });

  group('caneyStart options and views check', () {
    final shared = File('tool/web/caney_bootstrap.js').readAsStringSync();

    test('accepts options and rejects unknown option names', () {
      expect(shared, contains('"viewsReason"'));
      expect(shared, contains('"config"'));
      expect(shared, contains('"engines"'));
      expect(shared, isNot(contains('caneyViewEngines')));
      expect(shared, contains('throw new Error'));
    });

    test(
      'goes by a list of engines, not by the bare userAgentData or userAgent',
      () {
        expect(shared, contains('"Chromium"'));
        expect(shared, contains('"Gecko"'));
        expect(shared, contains('brands'));
        expect(shared, contains('mozInnerScreenX'));
        expect(shared, contains('-moz-orient'));
        expect(
          shared,
          isNot(contains('navigator.userAgentData !== undefined')),
        );
        expect(shared, isNot(matches(RegExp(r'navigator\.userAgent\b'))));
      },
    );

    test('leaves its reason where the app reads it', () {
      expect(shared, contains('window.caneyViewsReason'));
      final reader = File('lib/src/windows/web_views.dart').readAsStringSync();
      expect(reader, contains("'caneyViewsReason'"));
      for (final reason in ['engine', 'frame', 'views']) {
        expect(shared, contains('"$reason"'), reason: reason);
      }
    });

    test('checks viewsReason before caney checks and caney_windows=views', () {
      final reasonPos = shared.indexOf('options.viewsReason');
      final framePos = shared.indexOf('window.top !== window');
      final queryPos = shared.indexOf('caney_windows');
      expect(reasonPos, greaterThan(0));
      expect(framePos, greaterThan(reasonPos));
      expect(queryPos, greaterThan(reasonPos));
    });
  });

  group('the engine files', () {
    final shared = File('tool/web/caney_bootstrap.js').readAsStringSync();

    test('are the build\'s own, resolved against the page\'s base', () {
      expect(shared, contains('canvasKitBaseUrl'));
      expect(shared, contains('"canvaskit/"'));
      expect(shared, contains('fontFallbackBaseUrl'));
      expect(shared, contains('"assets/fonts/fallback/"'));
      expect(shared, contains('document.baseURI'));
    });

    test('go to the loader and to initializeEngine', () {
      expect(shared, matches(RegExp(r'load\(\{\s*config')));
      expect(shared, matches(RegExp(r'initializeEngine\(\{\s*\.\.\.')));
    });

    test('come from a CDN only where the app says so', () {
      expect(shared, isNot(contains('gstatic')));
      expect(shared, isNot(contains('http')));
      expect(shared, isNot(contains('caney-engine-source')));
      expect(shared, contains('"engineFiles"'));
      expect(shared, contains('"build"'));
      expect(shared, contains('"cdn"'));
    });
  });

  test('the kept mode reaches the first paint', () {
    final script = File('tool/web/caney_mode.js').readAsStringSync();
    final style = File('tool/web/caney_splash.css').readAsStringSync();
    expect(script, contains('caney-looks'));
    expect(style, contains('var(--caney-ground, var(--caney-splash-bg))'));
    for (final mode in ['light', 'dark']) {
      expect(style, contains(':root[data-caney-mode="$mode"]'), reason: mode);
    }
    for (final page in [
      'tool/web/index.html',
      'tool/new_app/web/index.html',
      'tool/gallery/web/index.html',
    ]) {
      final html = File(page).readAsStringSync();
      final at = html.indexOf('<script src="caney_mode.js"></script>');
      expect(at, greaterThan(0), reason: page);
      expect(at, lessThan(html.indexOf('caney_splash.css')), reason: page);
    }
  });

  group('the monospace face', () {
    final shared = File('tool/web/caney_bootstrap.js').readAsStringSync();

    test('is fetched only where the page asks, below its base', () {
      expect(shared, contains('"monospace"'));
      expect(shared, contains('assets/fonts/monospace/'));
      expect(shared, contains('"regular.ttf", "bold.ttf"'));
      expect(shared, contains('opts.monospace ? monospaceFace() : undefined'));
      expect(shared, contains('document.baseURI'));
    });

    test('holds the first frame back a bounded while', () {
      expect(shared, matches(RegExp(r'faceWait = [1-9]\d\d;')));
      final wait = shared.indexOf('Promise.race([face');
      expect(wait, greaterThan(shared.indexOf('initializeEngine(')));
      expect(shared.indexOf('engine.runApp()'), greaterThan(wait));
    });

    test('is taken in by caney\'s web plugin, under the name monospace', () {
      final plugin = File('lib/src/web/caney_web.dart').readAsStringSync();
      expect(shared, contains('window.caneyMonospace'));
      expect(plugin, contains("@JS('caneyMonospace')"));
      expect(plugin, contains("fontFamily: 'monospace'"));
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('pluginClass: CaneyWeb'));
      expect(pubspec, contains('fileName: src/web/caney_web.dart'));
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
      final shared = File('tool/web/caney_bootstrap.js').readAsStringSync();
      expect(shared, contains('caney-load'));
      expect(script, contains('caney-load'));
    });

    test('is a page a strict content security policy allows', () {
      expect(page, isNot(contains('style=')));
      expect(page, isNot(matches(RegExp(r'<style|<script(?![^>]*\bsrc=)'))));
      expect(page, isNot(contains('onload')));
      expect(page, contains('aria-live'));
      expect(page, contains('caney_splash.css'));
      expect(page, contains('caney_splash.js'));
      expect(page, contains('caney_bootstrap.js'));
      expect(
        page.indexOf('caney_bootstrap.js'),
        lessThan(page.indexOf('flutter_bootstrap.js')),
      );
    });

    test('says so when the start is slow or failed, with the app\'s words', () {
      final shared = File('tool/web/caney_bootstrap.js').readAsStringSync();
      expect(shared, contains('"failed"'));
      expect(shared, isNot(contains('unhandledrejection')));
      expect(shared, isNot(contains("addEventListener('error'")));
      expect(RegExp(r'console\.\w+').allMatches(shared).map((e) => e[0]), [
        'console.warn',
      ]);
      for (final name in ['slow', 'failed', 'reload']) {
        expect(script, contains('data-text-'), reason: name);
        expect(script, contains('"$name"'), reason: name);
      }
      expect(script, contains('data-slow-seconds'));
      expect(script, contains('location.reload'));
      expect(script, isNot(contains('innerHTML')));
      expect(script, isNot(contains('eval(')));
      expect(style, contains('data-state="failed"'));
      expect(page, contains('data-text-failed'));
      expect(page, contains('data-slow-seconds'));
    });

    test("says its own words in the page's language", () {
      expect(script, contains('documentElement.lang'));
      for (final word in [
        'Loading…',
        'Cargando…',
        'The app could not start.',
        'No se pudo abrir la app.',
        'Reload',
        'Cargar de nuevo',
      ]) {
        expect(script, contains(word), reason: word);
      }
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
