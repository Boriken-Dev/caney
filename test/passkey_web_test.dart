// The browser's passkeys, over a stand-in for `navigator.credentials.get`: asked for real, even a headless Chrome on Windows hands
// the request to Windows' own passkey service, which waits for the person at the screen.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

void main() {
  final credentials = web.window.navigator.credentials as JSObject;
  final asked = <web.PublicKeyCredentialRequestOptions>[];

  /// The browser refuses each request with a DOMException called [name].
  void refuse(String name) {
    credentials['get'] = ((web.CredentialRequestOptions options) {
      asked.add(options.publicKey);
      return JSPromise<JSAny?>(
        ((JSFunction resolve, JSFunction reject) {
          reject.callAsFunction(null, web.DOMException('refused', name));
        }).toJS,
      );
    }).toJS;
  }

  setUp(() => refuse('NotAllowedError'));
  tearDown(() {
    credentials.delete('get'.toJS);
    asked.clear();
  });

  test('a browser with WebAuthn offers passkeys', () {
    expect(PasskeyAuthenticator.platform.available, isTrue);
  });

  test('a request is refused with a challenge that is not base64url', () async {
    await expectLater(
      PasskeyAuthenticator.platform.get(const PasskeyRequest(challenge: '!!')),
      throwsA(isA<Object>()),
    );
    expect(asked, isEmpty);
  });

  const request = PasskeyRequest(
    challenge: 'AAAAAAAAAAAAAAAAAAAAAA',
    rpId: 'example.org',
    timeout: Duration(seconds: 1),
  );

  for (final name in ['NotAllowedError', 'AbortError']) {
    test('the browser is asked, and its $name is a PasskeyCancelled', () async {
      refuse(name);
      await expectLater(
        PasskeyAuthenticator.platform.get(request),
        throwsA(isA<PasskeyCancelled>()),
      );
      expect(asked.single.rpId, 'example.org');
      expect(asked.single.timeout, 1000);
      expect(
        (asked.single.challenge as JSArrayBuffer).toDart.lengthInBytes,
        16,
      );
    });
  }

  test('another failure of the browser is not a cancellation', () async {
    refuse('SecurityError');
    await expectLater(
      PasskeyAuthenticator.platform.get(request),
      throwsA(isNot(isA<PasskeyCancelled>())),
    );
  });
}
