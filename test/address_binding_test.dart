// No test here may start Flutter's binding: what is asked is what is said
// without it.
import 'package:caney/shell.dart';
import 'package:caney/windows.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final made = <String, Object Function()>{
    'ShellRoutes': () => ShellRoutes(home: (_) => const SizedBox()),
    'ScreenAddress': () => ScreenAddress(
      home: (_) => const SizedBox(),
      changes: ValueNotifier(0),
      shown: () => null,
      show: (_) {},
    ),
    'pageRouteInformationProvider': pageRouteInformationProvider,
  };
  for (final MapEntry(key: name, value: make) in made.entries) {
    test('$name before the binding says in words what is missing', () {
      expect(
        make,
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('WidgetsFlutterBinding.ensureInitialized()'),
          ),
        ),
      );
    });
  }
}
