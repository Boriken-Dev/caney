// KeepAwake against the system itself: the assertion is there with its reason while something holds, and gone after.
@TestOn('mac-os')
library;

import 'dart:io';

import 'package:caney/playback.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pmset lists the hold by its reason until it is released', () async {
    final why = 'caney test $pid: a film';
    Future<Iterable<String>> held() async {
      final said = await Process.run('/usr/bin/pmset', ['-g', 'assertions']);
      return '${said.stdout}'
          .split('\n')
          .where((line) => line.contains('$pid'));
    }

    expect(KeepAwake.available, isTrue);
    expect(await held(), isEmpty);
    final hold = KeepAwake.hold(why: why);
    addTearDown(hold.release);
    expect(hold.active.value, isTrue);
    expect(
      await held(),
      contains(
        allOf(contains('PreventUserIdleDisplaySleep'), contains('caney test')),
      ),
    );
    hold.release();
    expect(await held(), isEmpty);
  });
}
