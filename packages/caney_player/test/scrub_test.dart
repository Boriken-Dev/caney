import 'package:caney_player/caney_player.dart';
import 'package:caney_player/src/scrub.dart';
import 'package:flutter_test/flutter_test.dart';

/// What an engine may say of an address from inside a list or a manifest, which the way itself does not hold.
void main() {
  final way = PlayerWay(
    name: 'a',
    address: Uri.parse('https://user7:passw0rd@media.example/list.m3u8?t=abcd'),
    packaging: Packaging.hls,
  );

  for (final (name, said, secret) in [
    (
      'a path with a bracket',
      'GET https://cdn.example/a(1)/TICKETabc/s.ts failed',
      'TICKETabc',
    ),
    (
      'an IPv6 host',
      'GET http://[fd00::1]:8080/TICKETabc/s.ts failed',
      'TICKETabc',
    ),
    (
      'a path with a quote',
      "GET https://cdn.example/it's/TICKETabc.ts failed",
      'TICKETabc',
    ),
    (
      'a part with a query',
      'loading seg1.ts?sig=TICKETabc failed',
      'TICKETabc',
    ),
    (
      'a part without a scheme',
      'loading //cdn.example/TICKETabc failed',
      'TICKETabc',
    ),
    ('a path alone', 'loading /TICKETabc/s.ts] failed', 'TICKETabc'),
    (
      'the name and password of the way',
      'login user7:passw0rd refused',
      'passw0rd',
    ),
    ('the password alone', 'the password passw0rd was refused', 'passw0rd'),
  ]) {
    test(name, () {
      expect(scrub(said, way), isNot(contains(secret)));
    });
  }

  test('the words around an address stay', () {
    expect(
      scrub('dash.js 28: "http://[fd00::1]/TICKETabc" is not available', way),
      'dash.js 28: "…" is not available',
    );
  });
}
