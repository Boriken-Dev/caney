// KeepAwake in a browser, over a stand-in for `navigator.wakeLock` whose answers and releases the test gives, and for whether the
// page shows. The browser's own locks, and a window of the app in front of a hidden page, are keep_awake.mjs's.
@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:caney/playback.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

/// One lock the stand-in gave.
final class _Sentinel {
  _Sentinel() {
    object['released'] = false.toJS;
    object['addEventListener'] = ((JSString type, JSFunction listener) {
      if (type.toDart == 'release') _listeners.add(listener);
    }).toJS;
    object['release'] = (() {
      drop();
      return Future<void>.value().toJS;
    }).toJS;
  }

  final object = JSObject();
  final _listeners = <JSFunction>[];
  var released = false;

  /// The browser, or a release, lets it go.
  void drop() {
    if (released) return;
    released = true;
    object['released'] = true.toJS;
    for (final listener in _listeners) {
      listener.callAsFunction(null, web.Event('release'));
    }
  }
}

/// `navigator.wakeLock`, and whether the page shows.
final class _Browser {
  _Browser() {
    final lock = JSObject();
    lock['request'] = ((JSString type) {
      expect(type.toDart, 'screen');
      final answer = Completer<JSObject>();
      requests.add(answer);
      return answer.future.toJS;
    }).toJS;
    _define(web.window.navigator as JSObject, 'wakeLock', () => lock);
    _define(
      web.document as JSObject,
      'visibilityState',
      () => (visible ? 'visible' : 'hidden').toJS,
    );
  }

  final requests = <Completer<JSObject>>[];
  final sentinels = <_Sentinel>[];
  var visible = true;

  static void _define(JSObject on, String name, JSAny Function() get) {
    final object = globalContext['Object']! as JSObject;
    object.callMethod<JSAny?>(
      'defineProperty'.toJS,
      on,
      name.toJS,
      JSObject()
        ..['get'] = get.toJS
        ..['configurable'] = true.toJS,
    );
  }

  void restore() {
    (web.window.navigator as JSObject).delete('wakeLock'.toJS);
    (web.document as JSObject).delete('visibilityState'.toJS);
  }

  /// Gives the lock the last request asked for.
  Future<_Sentinel> grant() async {
    final sentinel = _Sentinel();
    sentinels.add(sentinel);
    requests.last.complete(sentinel.object);
    await _turn();
    return sentinel;
  }

  Future<void> refuse() async {
    requests.last.completeError(Exception('NotAllowedError: a battery saver'));
    await _turn();
  }

  Future<void> show(bool now) async {
    visible = now;
    // As a browser does: a hidden page's locks are let go, then it says so.
    if (!now) {
      for (final sentinel in sentinels) {
        sentinel.drop();
      }
    }
    web.document.dispatchEvent(web.Event('visibilitychange'));
    await _turn();
  }
}

Future<void> _turn() => Future<void>.delayed(const Duration(milliseconds: 10));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Browser browser;
  final holds = <KeepAwake>[];

  KeepAwake hold() {
    final made = KeepAwake.hold(why: 'A film plays');
    holds.add(made);
    return made;
  }

  setUp(() => browser = _Browser());
  tearDown(() async {
    for (final each in holds) {
      each.release();
    }
    holds.clear();
    // What is still on its way is answered, so that nothing waits into the next test.
    for (final request in browser.requests) {
      if (!request.isCompleted) request.complete(_Sentinel().object);
    }
    await _turn();
    browser.restore();
  });

  test('asks for the screen, and is active once answered', () async {
    expect(KeepAwake.available, isTrue);
    final held = hold();
    expect(browser.requests, hasLength(1));
    expect(held.active.value, isFalse);
    await browser.grant();
    expect(held.active.value, isTrue);
  });

  test('with no reason is the caller\'s mistake, and asks nothing', () {
    expect(() => KeepAwake.hold(why: ''), throwsArgumentError);
    expect(browser.requests, isEmpty);
  });

  test('several holds are counted: one lock, let go with the last', () async {
    final first = hold();
    final second = hold();
    expect(browser.requests, hasLength(1));
    final lock = await browser.grant();
    final third = hold();
    expect(browser.requests, hasLength(1));
    expect(third.active.value, isTrue);
    first.release();
    first.release();
    third.release();
    await _turn();
    expect(lock.released, isFalse);
    expect((first.active.value, second.active.value), (false, true));
    second.release();
    await _turn();
    expect(lock.released, isTrue);
    expect(second.active.value, isFalse);
  });

  test('released while the request is on its way, it holds nothing', () async {
    final held = hold()..release();
    final lock = await browser.grant();
    expect(lock.released, isTrue);
    expect(held.active.value, isFalse);
  });

  test('released and held again on the way, the one request serves', () async {
    hold().release();
    final held = hold();
    expect(browser.requests, hasLength(1));
    final lock = await browser.grant();
    expect(lock.released, isFalse);
    expect(held.active.value, isTrue);
  });

  test('a refusal is not active, and throws nothing', () async {
    final held = hold();
    await browser.refuse();
    expect(held.active.value, isFalse);
    expect(browser.requests, hasLength(1));
    // The next showing of the page asks again.
    await browser.show(false);
    await browser.show(true);
    expect(browser.requests, hasLength(2));
    await browser.grant();
    expect(held.active.value, isTrue);
  });

  test('let go as the page hides, and asked again as it shows', () async {
    final held = hold();
    await browser.grant();
    final said = <bool>[];
    held.active.addListener(() => said.add(held.active.value));
    await browser.show(false);
    expect(held.active.value, isFalse);
    expect(browser.requests, hasLength(1));
    await browser.show(true);
    expect(browser.requests, hasLength(2));
    await browser.grant();
    expect(held.active.value, isTrue);
    expect(said, [false, true]);
  });

  test('held while the page is hidden, asked when it shows', () async {
    await browser.show(false);
    final held = hold();
    expect(browser.requests, isEmpty);
    expect(held.active.value, isFalse);
    await browser.show(true);
    expect(browser.requests, hasLength(1));
  });

  test('a lock the browser takes back is not active any more', () async {
    final held = hold();
    final lock = await browser.grant();
    lock.drop();
    await _turn();
    expect(held.active.value, isFalse);
  });

  test('after the last release the page is not watched', () async {
    hold().release();
    await browser.grant();
    await browser.show(false);
    await browser.show(true);
    expect(browser.requests, hasLength(1));
  });
}
