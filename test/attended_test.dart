import 'package:caney/caney.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'attended follows the app going to the back and coming to the front, and tells each change once',
    (tester) async {
      final windows = InlineWindows();
      addTearDown(windows.dispose);
      final attended = windows.attended;
      expect(attended.value, isTrue);
      final told = <bool>[];
      void listen() => told.add(attended.value);
      attended.addListener(listen);
      addTearDown(() => attended.removeListener(listen));

      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(attended.value, isFalse);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(attended.value, isTrue);
      expect(told, [false, true]);
    },
  );
}
