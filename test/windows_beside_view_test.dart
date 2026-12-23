@TestOn('vm')
library;

import 'package:caney/src/windows/platform_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('windows open beside the stock runner\'s view on Windows and Linux', () {
    expect(opensBesideStockView('windows'), isTrue);
    expect(opensBesideStockView('linux'), isTrue);
  });

  test(
    'not on macOS, whose engine takes no second view after the runner made one',
    () {
      expect(opensBesideStockView('macos'), isFalse);
    },
  );

  test('nor where there are no native windows', () {
    expect(opensBesideStockView('android'), isFalse);
    expect(opensBesideStockView('ios'), isFalse);
  });
}
