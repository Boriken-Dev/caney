// WebAuthn's own JSON: PasskeyRequest.fromJson and PasskeyAssertion.toJson.
//
// The request is the "Authentication" example of Web Authentication Level 3, section 1.3.3 (a challenge, `timeout: 300000`, one
// `allowCredentials` entry of type "public-key"; the second example adds `extensions: { 'credProps': true }`), written as the JSON
// of PublicKeyCredentialRequestOptionsJSON (section 5.1.9) with its bytes in base64url. The response is the shape of
// AuthenticationResponseJSON, AuthenticatorAssertionResponseJSON and AuthenticationExtensionsClientOutputsJSON in section 5.1.
import 'dart:convert';

import 'package:caney/caney.dart';
import 'package:caney/src/sign_in/passkey_codec.dart';
import 'package:flutter_test/flutter_test.dart';

final _challenge = encodeBase64Url(List.generate(32, (i) => i * 7 % 256));
final _credential = encodeBase64Url(List.generate(16, (i) => 200 - i));

Map<String, Object?> _options({Map<String, Object?> more = const {}}) => {
  'challenge': _challenge,
  'timeout': 300000,
  'allowCredentials': [
    {'type': 'public-key', 'id': _credential},
  ],
  ...more,
};

Matcher _refuses(String names, {List<String> without = const []}) => throwsA(
  isA<FormatException>().having(
    (e) => e.message,
    'message',
    allOf([contains(names), for (final w in without) isNot(contains(w))]),
  ),
);

void main() {
  group('PasskeyRequest.fromJson', () {
    test('reads the options of the section 1.3.3 example', () {
      final request = PasskeyRequest.fromJson(_options());
      expect(request.challenge, _challenge);
      expect(request.timeout, const Duration(milliseconds: 300000));
      expect(request.allowCredentials, [_credential]);
      expect(request.userVerification, 'preferred');
      expect(request.rpId, isNull);
      expect(request.origin, isNull);
    });

    test('takes the options with or without the outer publicKey', () {
      final bare = PasskeyRequest.fromJson(
        _options(more: {'rpId': 'example.com'}),
      );
      final wrapped = PasskeyRequest.fromJson({
        'publicKey': _options(
          more: {'rpId': 'example.com', 'userVerification': 'required'},
        ),
      });
      expect(bare.rpId, 'example.com');
      expect(wrapped.rpId, 'example.com');
      expect(wrapped.userVerification, 'required');
      expect(wrapped.challenge, bare.challenge);
    });

    test('reads what a JSON text decodes to', () {
      final text = jsonEncode({'publicKey': _options()});
      final request = PasskeyRequest.fromJson(
        jsonDecode(text) as Map<String, Object?>,
      );
      expect(request.allowCredentials, [_credential]);
    });

    test('an empty list of credentials, an empty extensions and hints are accepted', () {
      final request = PasskeyRequest.fromJson({
        'challenge': _challenge,
        'allowCredentials': <Object?>[],
        'extensions': <String, Object?>{},
        'hints': ['hybrid', 'security-key'],
      });
      expect(request.allowCredentials, isEmpty);
      expect(request.timeout, isNull);
    });

    test(
      'reads what a server sends for a credential whose transports it knows',
      () {
        final request = PasskeyRequest.fromJson({
          'publicKey': _options(
            more: {
              'allowCredentials': [
                {
                  'type': 'public-key',
                  'id': _credential,
                  'transports': ['internal', 'hybrid', 'a-new-one'],
                },
              ],
            },
          ),
        });
        expect(request.allowCredentials, [_credential]);
      },
    );

    test('a member the class does not carry is refused, by name', () {
      expect(
        () =>
            PasskeyRequest.fromJson(_options(more: {'attestation': 'direct'})),
        _refuses('attestation'),
      );
    });

    test('a member beside publicKey is named, not publicKey', () {
      expect(
        () => PasskeyRequest.fromJson({
          'publicKey': _options(),
          'mediation': 'conditional',
        }),
        _refuses('mediation', without: ['publicKey']),
      );
    });

    test('every member the class does not carry is named', () {
      expect(
        () => PasskeyRequest.fromJson(
          _options(more: {'mediation': 'conditional', 'x': 1}),
        ),
        _refuses('mediation, x'),
      );
    });

    test('an extension a sign-in does without is left out', () {
      final request = PasskeyRequest.fromJson(
        _options(
          more: {
            'extensions': {
              'credProps': true,
              'appidExclude': 'https://portal.example',
              'uvm': true,
            },
          },
        ),
      );
      expect(request.challenge, _challenge);
    });

    test('members that are null are absent', () {
      final request = PasskeyRequest.fromJson({
        'challenge': _challenge,
        'rpId': null,
        'timeout': null,
        'allowCredentials': null,
        'userVerification': null,
        'extensions': null,
      });
      expect(request.rpId, isNull);
      expect(request.userVerification, 'preferred');
    });

    test('an extension is refused, naming it and not its value', () {
      expect(
        () => PasskeyRequest.fromJson(
          _options(
            more: {
              'extensions': {'prf': 'value-of-the-extension'},
            },
          ),
        ),
        _refuses('extensions', without: ['value-of-the-extension']),
      );
      expect(
        () => PasskeyRequest.fromJson(
          _options(
            more: {
              'extensions': {'appid': 'https://portal.example', 'uvm': true},
            },
          ),
        ),
        _refuses('appid', without: ['uvm']),
      );
      expect(
        () => PasskeyRequest.fromJson({
          'publicKey': _options(
            more: {
              'extensions': {
                'largeBlob': {'read': true},
              },
            },
          ),
        }),
        _refuses('largeBlob'),
      );
    });

    test('a credential of a type other than public-key is refused', () {
      expect(
        () => PasskeyRequest.fromJson({
          'challenge': _challenge,
          'allowCredentials': [
            {'type': 'password', 'id': _credential},
          ],
        }),
        _refuses('type'),
      );
    });

    test('a bad challenge is refused without being quoted', () {
      expect(() => PasskeyRequest.fromJson({}), _refuses('challenge'));
      expect(
        () => PasskeyRequest.fromJson({'challenge': 5}),
        _refuses('challenge'),
      );
      expect(
        () => PasskeyRequest.fromJson({'challenge': 'q!zsecret'}),
        _refuses('challenge', without: ['q!zsecret']),
      );
    });

    test('a padded challenge or credential id is made canonical', () {
      final request = PasskeyRequest.fromJson({
        'challenge': 'AAECAw==',
        'allowCredentials': [
          {'type': 'public-key', 'id': 'AQI='},
        ],
      });
      expect(request.challenge, 'AAECAw');
      expect(request.allowCredentials, ['AQI']);
    });

    test('what is not base64url is refused, however Dart would decode it', () {
      for (final bad in ['AA%3D%3D', 'a+/b', 'ab=c', '', '=', 'A']) {
        expect(
          () => PasskeyRequest.fromJson({'challenge': bad}),
          _refuses('challenge'),
          reason: 'challenge "$bad"',
        );
        expect(
          () => PasskeyRequest.fromJson({
            'challenge': _challenge,
            'allowCredentials': [
              {'type': 'public-key', 'id': bad},
            ],
          }),
          _refuses('allowCredentials'),
          reason: 'id "$bad"',
        );
      }
    });

    test('a bad credential id, timeout or user verification is refused', () {
      expect(
        () => PasskeyRequest.fromJson({
          'challenge': _challenge,
          'allowCredentials': [
            {'type': 'public-key', 'id': 'bad id!'},
          ],
        }),
        _refuses('allowCredentials'),
      );
      expect(
        () => PasskeyRequest.fromJson({
          'challenge': _challenge,
          'timeout': '300000',
        }),
        _refuses('timeout'),
      );
      expect(
        () => PasskeyRequest.fromJson({
          'challenge': _challenge,
          'userVerification': 'always',
        }),
        _refuses('userVerification'),
      );
      expect(
        () => PasskeyRequest.fromJson({'challenge': _challenge, 'rpId': 7}),
        _refuses('rpId'),
      );
    });
  });

  group('PasskeyAssertion.toJson', () {
    const assertion = PasskeyAssertion(
      id: 'AQIDBA',
      rawId: 'AQIDBA',
      authenticatorData: 'YXV0aA',
      clientDataJson: 'Y2xpZW50',
      signature: 'c2ln',
      userHandle: 'dXNlcg',
    );

    test('is the AuthenticationResponseJSON of section 5.1', () {
      expect(assertion.toJson(), {
        'id': 'AQIDBA',
        'rawId': 'AQIDBA',
        'response': {
          'clientDataJSON': 'Y2xpZW50',
          'authenticatorData': 'YXV0aA',
          'signature': 'c2ln',
          'userHandle': 'dXNlcg',
        },
        'clientExtensionResults': <String, Object?>{},
        'type': 'public-key',
      });
    });

    test('leaves the user handle out when there is none', () {
      const none = PasskeyAssertion(
        id: 'a',
        rawId: 'a',
        authenticatorData: 'b',
        clientDataJson: 'c',
        signature: 'd',
      );
      final response = none.toJson()['response']! as Map<String, Object?>;
      expect(response.containsKey('userHandle'), isFalse);
    });

    test('encodes as JSON text', () {
      final text = jsonEncode(assertion.toJson());
      expect(jsonDecode(text), assertion.toJson());
    });
  });
}
