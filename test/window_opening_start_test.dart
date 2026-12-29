// `AppWindows.open` in the first build of an app, which is in no frame. Over a binding of its own and a plain `test`:
// `testWidgets` mounts inside a frame.
import 'package:caney/src/windows/app_windows.dart';
import 'package:caney/src/windows/seam.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart' show addTearDown, expect, test;

final class _Opens extends StatefulWidget {
  const _Opens(this.open);

  final VoidCallback open;

  @override
  State<_Opens> createState() => _OpensState();
}

final class _OpensState extends State<_Opens> {
  @override
  void initState() {
    super.initState();
    widget.open();
  }

  @override
  Widget build(BuildContext context) =>
      const Directionality(textDirection: TextDirection.ltr, child: Text('m'));
}

void main() {
  test('a window asked for in the first build of an app is made once it is '
      'there', () async {
    final binding = AppStartBinding();
    final errors = <Object>[];
    final was = FlutterError.onError;
    FlutterError.onError = (details) => errors.add(details.exception);
    addTearDown(() => FlutterError.onError = was);
    final windows = FlutterWindows();
    final rootThere = <bool>[];
    binding.onWindow = () => rootThere.add(binding.rootElement != null);

    runApp(
      windows.host(
        _Opens(() {
          windows.open(
            WindowRequest(
              kind: 'doc',
              title: 'T',
              builder: (_) => const SizedBox(),
            ),
          );
        }),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(rootThere, [true]);
    // The window itself is none here: nothing but that is said.
    expect(errors.map((it) => '$it'), [
      'Unsupported operation: a test of the start has no windows',
    ]);
  });
}
