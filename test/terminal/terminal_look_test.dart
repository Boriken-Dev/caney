// The colours a terminal ships with: read as text and as the ground of text.
import 'package:caney/src/sign_in/background.dart' show contrastRatio;
import 'package:caney/terminal.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'the light colours read on the ground, and the default text on them',
    () {
      const look = TerminalLook.light;
      for (final (at, colour) in look.colors.indexed) {
        if (at == 0 || at == 8) continue;
        expect(
          contrastRatio(colour, look.background),
          greaterThanOrEqualTo(4.5),
          reason: 'text in colour $at',
        );
        expect(
          contrastRatio(look.foreground, colour),
          greaterThanOrEqualTo(4.5),
          reason: 'text on colour $at',
        );
      }
    },
  );
}
