// Runs on the VM and in a browser, where an int shift is 32 bits wide: flutter test --platform chrome test/popup_names_test.dart
@TestOn('vm || browser')
library;

import 'dart:math';

import 'package:caney/src/windows/popup_names.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a page names its pop-ups by a random part and a number', () {
    final names = PopupNames();
    final first = names.next();
    expect(first, matches(RegExp(r'^caney-window-[0-9a-f]{32}-0$')));
    expect(names.next(), endsWith('-1'));
    expect(names.next().split('-')[2], first.split('-')[2]);
  });

  test('two pages do not share a name', () {
    expect(PopupNames().next(), isNot(PopupNames().next()));
    expect(PopupNames(Random(1)).next(), isNot(PopupNames(Random(2)).next()));
  });

  test('the part comes from the random source given', () {
    expect(PopupNames(Random(3)).next(), PopupNames(Random(3)).next());
  });
}
