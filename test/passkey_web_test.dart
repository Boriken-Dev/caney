@TestOn('browser')
library;

import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a browser with WebAuthn offers passkeys', () {
    expect(PasskeyAuthenticator.platform.available, isTrue);
  });

  test('a request is refused with a challenge that is not base64url', () async {
    await expectLater(
      PasskeyAuthenticator.platform.get(const PasskeyRequest(challenge: '!!')),
      throwsA(isA<Object>()),
    );
  });

  test(
    'the browser is asked, and no authenticator is a PasskeyCancelled',
    () async {
      await expectLater(
        PasskeyAuthenticator.platform.get(
          const PasskeyRequest(
            challenge: 'AAAAAAAAAAAAAAAAAAAAAA',
            timeout: Duration(seconds: 1),
          ),
        ),
        throwsA(isA<PasskeyCancelled>()),
      );
    },
  );
}
