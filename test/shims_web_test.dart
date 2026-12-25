// The shims over windows that come and go: flutter test --platform chrome test/shims_web_test.dart
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:caney/src/windows/web_views.dart';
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
}
