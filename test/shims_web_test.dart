// The shims over windows that come and go: flutter test --platform chrome test/shims_web_test.dart
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:caney/src/windows/view_backend.dart';
import 'package:caney/src/windows/web_views.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

void main() {
  test('a window that was let go is no longer kept', () {
    // Only the bookkeeping is under test: the shims that patch the page stay off.
    globalContext['caneyShimsOff'] = ['all'.toJS].toJS;
    addTearDown(() => globalContext['caneyShimsOff'] = null);
    final frames = [
      for (var i = 0; i < 3; i++)
        web.document.createElement('iframe') as web.HTMLIFrameElement,
    ];
    for (final frame in frames) {
      web.document.body!.append(frame);
      addTearDown(() => frame.remove());
    }
    final shims = Shims();
    for (final frame in frames) {
      shims.attach(frame.contentWindow!);
    }
    expect(shims.attached, 3);
    shims.detach(frames[1].contentWindow!);
    expect(shims.attached, 2);
    shims.detach(frames[1].contentWindow!);
    expect(shims.attached, 2);
    shims.detach(frames[0].contentWindow!);
    shims.detach(frames[2].contentWindow!);
    expect(shims.attached, 0);
  });

  test('a frame asked for before the first window comes once the window has '
      'hidden the page', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final page = web.window as JSObject;
    final object = globalContext['Object'] as JSObject;
    void define(JSObject target, String name, JSFunction get) =>
        object.callMethod<JSAny?>(
          'defineProperty'.toJS,
          target,
          name.toJS,
          JSObject()
            ..['configurable'] = true.toJS
            ..['get'] = get,
        );
    // The window is a frame of the page, and the page one that gets no frame of its own and can be hidden.
    final frame = web.document.createElement('iframe') as web.HTMLIFrameElement;
    web.document.body!.append(frame);
    final popup = frame.contentWindow!;
    final own = {
      for (final name in ['open', 'requestAnimationFrame']) name: page[name],
    };
    var state = 'visible';
    page['requestAnimationFrame'] = ((JSFunction _) => 1.toJS).toJS;
    page['open'] = (() => popup).toJS;
    define(
      web.document as JSObject,
      'visibilityState',
      (() => state.toJS).toJS,
    );
    final prototype =
        (globalContext['Document'] as JSObject)['prototype'] as JSObject;
    final real = object.callMethod<JSObject>(
      'getOwnPropertyDescriptor'.toJS,
      prototype,
      'visibilityState'.toJS,
    );
    define(prototype, 'visibilityState', (() => state.toJS).toJS);
    globalContext['caneyApp'] = JSObject()
      ..['addView'] = ((JSAny? _) => 7.toJS).toJS
      ..['removeView'] = ((JSAny? _) => null).toJS;
    globalContext['caneyShimsOff'] = [
      for (final name in [
        'types',
        'focus',
        'visibility',
        'keys',
        'selection',
        'clipboard',
        'lifecycle',
        'ratio',
      ])
        name.toJS,
    ].toJS;

    final windows = BrowserViewWindows();
    addTearDown(() {
      own.forEach((name, value) => page[name] = value);
      (web.document as JSObject).delete('visibilityState'.toJS);
      object.callMethod<JSAny?>(
        'defineProperty'.toJS,
        prototype,
        'visibilityState'.toJS,
        real,
      );
      globalContext['caneyApp'] = null;
      globalContext['caneyShimsOff'] = null;
      frame.remove();
    });

    var drawn = 0;
    web.window.requestAnimationFrame(((JSNumber _) => drawn++).toJS);
    final window = windows.open(
      ViewWindowSpec(
        size: const Size(100, 100),
        title: 'a tab',
        tab: true,
        onCloseRequested: () {},
        onClosed: () {},
        onChanged: () {},
      ),
    )!;
    addTearDown(window.close);
    expect(drawn, 0);
    state = 'hidden';
    web.document.dispatchEvent(web.Event('visibilitychange'));
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(drawn, 1);
  });
}
