// Two windows whose size and place are remembered: `CANEY_DESKTOP_PLACES` names a folder, `places.json` there is the store and
// `views.json` says how large each window is drawn. Driven from outside, by `check_linux.sh --only places` and `places.ps1`: a script moves
// and sizes the windows, closes the main one, which ends the app, and starts it again.
import 'dart:convert';
import 'dart:io';

import 'package:caney/caney.dart';
import 'package:flutter/widgets.dart';

const _main = 'caney places main', _side = 'caney places side';

final _sizes = <String, Size>{};
late String _folder;

void runPlacesCheck(String folder) {
  _folder = folder;
  WindowsHost.run(
    const _Main(),
    mainWindow: const MainWindow(size: Size(700, 500), title: _main),
    places: WindowPlaces(
      fileLayoutStore('$folder/places.json'),
      onError: (error, _) => stderr.writeln('places: $error'),
    ),
  );
}

final class _Main extends StatefulWidget {
  const _Main();

  @override
  State<_Main> createState() => _MainState();
}

final class _MainState extends State<_Main> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppWindows.of(context).open(
        WindowRequest(
          kind: 'side',
          title: _side,
          size: const Size(420, 320),
          builder: (_) => const _Told(_side),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => const _Told(_main);
}

final class _Told extends StatelessWidget {
  const _Told(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final view = View.of(context);
    MediaQuery.maybeSizeOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        _sizes[title] = box.biggest;
        final part = File('$_folder/views.part')
          ..writeAsStringSync(
            jsonEncode({
              for (final MapEntry(:key, :value) in _sizes.entries)
                key: [value.width, value.height, view.devicePixelRatio],
            }),
          );
        part.renameSync('$_folder/views.json');
        return const ColoredBox(color: Color(0xFF204060));
      },
    );
  }
}
