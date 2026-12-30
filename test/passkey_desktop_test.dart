@TestOn('vm')
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:caney/caney.dart';
import 'package:caney/src/sign_in/passkey_codec.dart';
import 'package:caney/src/sign_in/passkey_macos.dart';
import 'package:caney/src/sign_in/passkey_windows.dart';
import 'package:caney/src/sign_in/passkey_windows_native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(List<int> values) => Uint8List.fromList(values);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Windows request mapping', () {
    test('a request becomes the webauthn.dll inputs', () {
      final native = mapWindowsRequest(
        PasskeyRequest(
          challenge: encodeBase64Url(_bytes([1, 2, 3, 250])),
          rpId: 'portal.example',
          origin: 'https://portal.example',
          allowCredentials: [
            encodeBase64Url(_bytes([9, 8])),
            encodeBase64Url(_bytes([7])),
          ],
          userVerification: 'required',
          timeout: const Duration(seconds: 30),
        ),
      );
      expect(native.rpId, 'portal.example');
      expect(native.timeoutMs, 30000);
      expect(native.userVerification, webAuthnUserVerificationRequired);
      expect(native.credentialIds, [
        _bytes([9, 8]),
        _bytes([7]),
      ]);
      final data = jsonDecode(utf8.decode(native.clientDataJson)) as Map;
      expect(data, {
        'type': 'webauthn.get',
        'challenge': 'AQID-g',
        'origin': 'https://portal.example',
        'crossOrigin': false,
      });
    });

    test('a padded challenge is signed without its padding', () {
      final native = mapWindowsRequest(
        const PasskeyRequest(
          challenge: 'AAECAw==',
          rpId: 'portal.example',
          origin: 'https://portal.example',
        ),
      );
      final data = jsonDecode(utf8.decode(native.clientDataJson)) as Map;
      expect(data['challenge'], 'AAECAw');
    });

    test('defaults: no timeout, preferred verification, no credentials', () {
      final native = mapWindowsRequest(
        const PasskeyRequest(
          challenge: 'AAAA',
          rpId: 'portal.example',
          origin: 'https://portal.example',
        ),
      );
      expect(native.timeoutMs, webAuthnDefaultTimeoutMs);
      expect(native.userVerification, webAuthnUserVerificationPreferred);
      expect(native.credentialIds, isEmpty);
    });

    test('an origin the app names is the one signed', () {
      final native = mapWindowsRequest(
        const PasskeyRequest(
          challenge: 'AAAA',
          rpId: 'portal.example',
          origin: 'https://app.portal.example',
          userVerification: 'discouraged',
        ),
      );
      expect(native.userVerification, webAuthnUserVerificationDiscouraged);
      expect(
        (jsonDecode(utf8.decode(native.clientDataJson)) as Map)['origin'],
        'https://app.portal.example',
      );
    });

    test('a request with no origin or with an odd verification is refused', () {
      expect(
        () => mapWindowsRequest(
          const PasskeyRequest(challenge: 'AAAA', rpId: 'portal.example'),
        ),
        throwsArgumentError,
      );
      expect(
        () => mapWindowsRequest(
          const PasskeyRequest(
            challenge: 'AAAA',
            rpId: 'portal.example',
            origin: 'https://portal.example',
            userVerification: 'always',
          ),
        ),
        throwsArgumentError,
      );
    });
  });

  // What a browser checks of the page it shows, and Windows does not.
  group('the site of a desktop request', () {
    String? site(String origin, String? rpId) => mapWindowsRequest(
      PasskeyRequest(challenge: 'AAAA', rpId: rpId, origin: origin),
    ).rpId;

    test('is the host of the origin, or a domain it is under', () {
      expect(site('https://a.portal.example', null), 'a.portal.example');
      for (final (origin, rpId) in [
        ('https://portal.example', 'portal.example'),
        ('https://a.portal.example:8443', 'a.portal.example'),
        ('https://a.b.portal.example', 'portal.example'),
        ('https://A.Portal.example/', 'portal.example'),
        ('https://intranet', 'intranet'),
        ('http://localhost:8080', 'localhost'),
      ]) {
        expect(site(origin, rpId), rpId, reason: '$origin, $rpId');
      }
    });

    test('is no other, and nobody is asked', () async {
      var asked = 0;
      final passkeys = WindowsPasskeys(
        available: true,
        call: (_) async {
          asked++;
          throw const WebAuthnError(0x80090036);
        },
      );
      for (final (origin, rpId) in [
        ('https://portal.example', 'bank.example'),
        ('https://portal.example', 'a.portal.example'),
        ('https://evilportal.example', 'portal.example'),
        ('https://portal.example.evil.example', 'portal.example'),
        ('https://portal.example', 'example'),
        ('https://portal.example', '.example'),
        ('https://a.portal.example', '.portal.example'),
        ('https://a.portal.example', 'portal.example.'),
        ('https://a.portal.example.', 'example.'),
        ('https://a.portal.example', 'Portal.Example'),
        ('https://a.portal.example', 'https://portal.example'),
        ('https://portal.example', ''),
        ('https://127.0.0.1', '0.0.1'),
        ('https://127.0.0.0x1', '0.0.0x1'),
        ('https://[::ffff:1.2.3.4]', '2.3.4'),
        // No passkey belongs to these, whatever is named.
        ('https://127.0.0.1', '127.0.0.1'),
        ('https://127.0.0.1', null),
        ('https://127.1.', null),
        ('https://[::1]', null),
        ('http://portal.example', null),
        ('http://intranet', 'intranet'),
        ('http://localhost.evil.example', null),
      ]) {
        await expectLater(
          passkeys.get(
            PasskeyRequest(challenge: 'AAAA', rpId: rpId, origin: origin),
          ),
          throwsA(isA<PasskeySiteRefused>()),
          reason: '$origin, $rpId',
        );
      }
      expect(asked, 0);
    });

    test('a host in other letters is signed in ASCII', () {
      expect(
        site('https://Bücher.example:8443', 'xn--bcher-kva.example'),
        'xn--bcher-kva.example',
      );
      expect(
        PasskeyRequest.originOf(Uri.parse('https://bücher.example/app/?a#b')),
        'https://xn--bcher-kva.example',
      );
      expect(
        PasskeyRequest.originOf(Uri.parse('http://u:p@[::1]:8080/x')),
        'http://[::1]:8080',
      );
    });

    test('an address that states no origin is an error without it', () {
      for (final make in <void Function()>[
        () => site('https://u:secret-word@portal.example', 'portal.example'),
        () => site('https://portal.example/secret-word', 'portal.example'),
        () => PasskeyRequest.originOf(Uri.parse('ftp://u:secret-word@host/')),
        () => PasskeyRequest.originOf(Uri.parse('secret-word')),
        () => PasskeyRequest.originOf(
          Uri.parse('https://u:secret-word@bad%20host/'),
        ),
      ]) {
        expect(
          make,
          throwsA(
            isA<ArgumentError>().having(
              (error) => '$error',
              'text',
              isNot(contains('secret-word')),
            ),
          ),
        );
      }
    });

    test('an origin that is none is the app\'s mistake', () {
      for (final origin in [
        '',
        'portal.example',
        'https://portal.example ',
        'https://portal.example\n',
        'https://bank.example\u0000.evil.example',
        'https://portal.example:99999',
        'https://portal.example:-1',
        'https://portal.example:0',
        'https://portal.example/sign-in',
        'https://portal.example?a',
        'https://bank.example@portal.example',
        'file:///portal.example',
      ]) {
        expect(
          () => site(origin, 'portal.example'),
          throwsArgumentError,
          reason: origin,
        );
      }
    });

    test('what is signed is the origin the app gave', () {
      final native = mapWindowsRequest(
        PasskeyRequest.fromJson(const {
          'challenge': 'AAAA',
          'rpId': 'portal.example',
        }, origin: 'https://A.portal.example:443/'),
      );
      expect(
        (jsonDecode(utf8.decode(native.clientDataJson)) as Map)['origin'],
        'https://a.portal.example',
      );
      expect(
        () => PasskeyRequest.fromJson(const {
          'challenge': 'AAAA',
          'origin': 'https://bank.example',
        }),
        throwsFormatException,
      );
    });

    test('macOS is held to an origin that is given', () async {
      await expectLater(
        MacosPasskeys().get(
          const PasskeyRequest(
            challenge: 'AAAA',
            rpId: 'bank.example',
            origin: 'https://portal.example',
          ),
        ),
        throwsA(isA<PasskeySiteRefused>()),
      );
      for (final rpId in [null, '']) {
        await expectLater(
          MacosPasskeys().get(PasskeyRequest(challenge: 'AAAA', rpId: rpId)),
          throwsArgumentError,
        );
      }
    });
  });

  group('Windows authenticator with a stand-in call', () {
    test(
      'the answer comes back as base64url, the client data included',
      () async {
        late WebAuthnGetRequest seen;
        final passkeys = WindowsPasskeys(
          available: true,
          call: (request) async {
            seen = request;
            return WebAuthnAssertion(
              credentialId: _bytes([1, 2, 3]),
              authenticatorData: _bytes([4, 5]),
              signature: _bytes([6, 7, 8]),
              userHandle: _bytes([9]),
            );
          },
        );
        final assertion = await passkeys.get(
          const PasskeyRequest(
            challenge: 'AAAA',
            rpId: 'portal.example',
            origin: 'https://portal.example',
          ),
        );
        expect(assertion.id, 'AQID');
        expect(assertion.rawId, 'AQID');
        expect(assertion.authenticatorData, 'BAU');
        expect(assertion.signature, 'BgcI');
        expect(assertion.userHandle, 'CQ');
        expect(decodeBase64Url(assertion.clientDataJson), seen.clientDataJson);
      },
    );

    test('no user handle stays null', () async {
      final passkeys = WindowsPasskeys(
        available: true,
        call: (_) async => WebAuthnAssertion(
          credentialId: _bytes([1]),
          authenticatorData: _bytes([2]),
          signature: _bytes([3]),
          userHandle: Uint8List(0),
        ),
      );
      final assertion = await passkeys.get(
        const PasskeyRequest(
          challenge: 'AAAA',
          rpId: 'portal.example',
          origin: 'https://portal.example',
        ),
      );
      expect(assertion.userHandle, isNull);
    });

    test(
      'a dismissed Windows dialog is a PasskeyCancelled, other errors stay',
      () async {
        Future<PasskeyAssertion> failing(int code) =>
            WindowsPasskeys(
              available: true,
              call: (_) async => throw WebAuthnError(code),
            ).get(
              const PasskeyRequest(
                challenge: 'AAAA',
                rpId: 'portal.example',
                origin: 'https://portal.example',
              ),
            );
        await expectLater(
          failing(0x80090036),
          throwsA(isA<PasskeyCancelled>()),
        );
        await expectLater(
          failing(0x800704C7),
          throwsA(isA<PasskeyCancelled>()),
        );
        await expectLater(failing(0x80090027), throwsA(isA<WebAuthnError>()));
      },
    );

    test('without webauthn.dll it is not available and refuses', () async {
      final passkeys = WindowsPasskeys(
        available: false,
        call: (_) async => throw StateError('never called'),
      );
      expect(passkeys.available, isFalse);
      await expectLater(
        passkeys.get(
          const PasskeyRequest(
            challenge: 'AAAA',
            rpId: 'portal.example',
            origin: 'https://portal.example',
          ),
        ),
        throwsUnsupportedError,
      );
    });
  });

  group('webauthn.dll structures', () {
    final windows = Platform.isWindows;
    const reason = 'needs Windows';

    test('the request is laid out as webauthn.h reads it', () {
      final native = mapWindowsRequest(
        PasskeyRequest(
          challenge: 'AAAA',
          rpId: 'portal.example',
          origin: 'https://portal.example',
          allowCredentials: [
            encodeBase64Url(_bytes([9, 8, 7])),
          ],
          userVerification: 'required',
          timeout: const Duration(seconds: 5),
        ),
      );
      final encoded = EncodedGetRequest(native);
      addTearDown(encoded.free);
      final words = encoded.options.cast<Uint32>();
      expect(words[0], 1, reason: 'dwVersion');
      expect(words[1], 5000, reason: 'dwTimeoutMilliseconds');
      expect(words[2], 1, reason: 'credential count');
      expect(
        words[11],
        1,
        reason: 'dwUserVerificationRequirement at offset 44',
      );
      final list = encoded.options.cast<Uint64>()[2];
      expect(list, isNot(0), reason: 'pCredentials at offset 16');
      final credential = Pointer<Uint8>.fromAddress(list);
      expect(credential.cast<Uint32>()[1], 3, reason: 'cbId');
      expect(credential.cast<Uint32>()[0], 1, reason: 'dwVersion');
      expect(
        encoded.rpId.cast<Uint16>().asTypedList(14),
        'portal.example'.codeUnits,
      );
      expect(encoded.rpId[14], 0, reason: 'NUL terminated');
      final clientData = encoded.clientData.cast<Uint32>();
      expect(clientData[0], 1);
      expect(clientData[1], native.clientDataJson.length);
    }, skip: windows ? false : reason);

    test('an assertion is read back as bytes', () {
      // A WEBAUTHN_ASSERTION written at webauthn.h's offsets (64-bit): the reader must follow them.
      final alloc = DynamicLibrary.open('ole32.dll')
          .lookupFunction<
            Pointer<Void> Function(IntPtr),
            Pointer<Void> Function(int)
          >('CoTaskMemAlloc');
      final free = DynamicLibrary.open('ole32.dll')
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('CoTaskMemFree');
      final memory = alloc(72 + 16);
      addTearDown(() => free(memory));
      final base = memory.cast<Uint8>();
      for (var i = 0; i < 88; i++) {
        base[i] = 0;
      }
      final dataAt = base + 72;
      dataAt.asTypedList(16).setAll(0, List.generate(16, (i) => i + 1));
      void number(int offset, int value) =>
          (base + offset).cast<Uint32>().value = value;
      void pointer(int offset, int at) =>
          (base + offset).cast<Pointer<Uint8>>().value = dataAt + at;
      number(0, 1);
      number(4, 3);
      pointer(8, 0); // authenticator data: 1, 2, 3
      number(16, 2);
      pointer(24, 3); // signature: 4, 5
      number(36, 4);
      pointer(40, 5); // credential id: 6, 7, 8, 9
      number(56, 1);
      pointer(64, 9); // user id: 10
      final read = readAssertion(memory);
      expect(read.authenticatorData, [1, 2, 3]);
      expect(read.signature, [4, 5]);
      expect(read.credentialId, [6, 7, 8, 9]);
      expect(read.userHandle, [10]);
    }, skip: windows ? false : reason);

    test('webauthn.dll has the calls used', () {
      expect(webAuthnPresent(), isTrue);
      expect(webAuthnApiVersion(), greaterThanOrEqualTo(1));
    }, skip: windows ? false : reason);
  });

  group('macOS channel', () {
    const channel = MethodChannel('caney/passkeys-test');
    MethodCall? seen;

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      seen = null;
    });

    void answer(Future<Object?> Function(MethodCall call) handler) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) {
            seen = call;
            return handler(call);
          });
    }

    test(
      'the request goes as bytes and the answer comes back as base64url',
      () async {
        answer(
          (_) async => {
            'credentialId': _bytes([1, 2, 3]),
            'authenticatorData': _bytes([4, 5]),
            'clientDataJSON': _bytes([123, 125]),
            'signature': _bytes([6, 7, 8]),
            'userHandle': _bytes([9]),
          },
        );
        final assertion = await MacosPasskeys(channel: channel).get(
          PasskeyRequest(
            challenge: 'AQID-g',
            rpId: 'portal.example',
            allowCredentials: [
              encodeBase64Url(_bytes([9, 8])),
            ],
            userVerification: 'required',
          ),
        );
        expect(seen!.method, 'get');
        final arguments = seen!.arguments as Map;
        expect(arguments['rpId'], 'portal.example');
        expect(arguments['challenge'], _bytes([1, 2, 3, 250]));
        expect(arguments['allowCredentials'], [
          _bytes([9, 8]),
        ]);
        expect(arguments['userVerification'], 'required');
        expect(assertion.id, 'AQID');
        expect(assertion.authenticatorData, 'BAU');
        expect(assertion.clientDataJson, 'e30');
        expect(assertion.signature, 'BgcI');
        expect(assertion.userHandle, 'CQ');
      },
    );

    test('a dismissed sheet is a PasskeyCancelled', () async {
      answer((_) async => throw PlatformException(code: 'cancelled'));
      await expectLater(
        MacosPasskeys(
          channel: channel,
        ).get(const PasskeyRequest(challenge: 'AAAA', rpId: 'portal.example')),
        throwsA(isA<PasskeyCancelled>()),
      );
    });

    test('a build without the plugin is unsupported', () async {
      await expectLater(
        MacosPasskeys(
          channel: channel,
        ).get(const PasskeyRequest(challenge: 'AAAA', rpId: 'portal.example')),
        throwsUnsupportedError,
      );
    });
  });

  test(
    'this platform: Linux says not available, the others offer passkeys',
    () {
      final passkeys = PasskeyAuthenticator.platform;
      if (Platform.isLinux) {
        expect(passkeys.available, isFalse);
      } else if (Platform.isMacOS) {
        expect(passkeys.available, isTrue);
      } else if (Platform.isWindows) {
        expect(passkeys.available, webAuthnPresent());
      }
    },
  );
}
