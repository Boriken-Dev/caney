// The open, folder and save dialogs, driven from outside by commands. CANEY_DESKTOP_FILES names a folder: `commands.txt` there is read every
// 50 ms, a command a line, `heard.txt` gets the answers, and `paints.txt` how often each window has drawn (`files.ps1`).
//
//   window                  opens the second window: "window open"
//   open WHO one|many [ACCEPT,...]
//                           `pickFiles` in the window WHO (`main`, `second`): "WHO asks", then "WHO opened PATH|PATH",
//                           "WHO cancelled", "WHO refused" or "WHO threw ERROR"
//   save WHO NAME           `saveFile` with NAME (percent-encoded): "WHO saved PATH" and the others
//   folder WHO [START]      `pickFolder`, from START (percent-encoded): "WHO picked PATH" and the others
//
// An opened file is "PATH?SIZE?LENGTH", the last one of the bytes read back.
//
//   shut                    the app closes the second window: "shut"
//   alive N                 "alive N"
//   end                     `exitApplication(AppExitType.required)`
//   quit                    `exit(0)`
//   refuse, allow           how the app answers an exit it may refuse: "refusing", "allowing"
//   ask                     `exitApplication(AppExitType.cancelable)`: "asked exit" or "asked cancel"
import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:caney/caney.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

final _contexts = <String, BuildContext>{};
final _paints = <String, int>{};

void runFilesCheck(String folder, {required bool dartMain}) {
  WindowsHost.run(
    const _Window('main'),
    mainWindow: dartMain
        ? const MainWindow(size: Size(900, 600), title: 'caney files main')
        : null,
  );
  final heard = File('$folder/heard.txt')..writeAsStringSync('');
  final commands = File('$folder/commands.txt');
  void say(String line) =>
      heard.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
  var done = 0;
  var written = '';
  Timer.periodic(const Duration(milliseconds: 50), (_) {
    final paints = [
      for (final MapEntry(:key, :value) in _paints.entries) '$key=$value',
    ].join(' ');
    if (paints != written) {
      written = paints;
      File('$folder/paints.txt').writeAsStringSync(paints);
    }
    if (!commands.existsSync()) return;
    final lines = commands.readAsStringSync().split('\n');
    // The last piece has no newline yet.
    while (done < lines.length - 1) {
      _command(lines[done++].trim().split(' '), say);
    }
  });
  WidgetsBinding.instance.addPostFrameCallback((_) => say('ready'));
}

Future<void> _command(List<String> words, void Function(String) say) async {
  final [command, ...rest] = words;
  switch (command) {
    case 'window':
      final opened = AppWindows.of(_contexts['main']!).open(
        WindowRequest(
          kind: 'files',
          title: 'caney files second',
          size: const Size(700, 500),
          builder: (_) => const _Window('second'),
          onClosed: () {
            _contexts.remove('second');
            say('second closed');
          },
        ),
      );
      _second = opened;
      say(opened == null ? 'window refused' : 'window open');
    case 'open' || 'save' || 'folder':
      final who = rest.first;
      say('$who asks');
      try {
        if (command == 'open') {
          final answer = await pickFiles(
            _contexts[who]!,
            multiple: rest[1] == 'many',
            accept: rest.length > 2 ? rest[2].split(',') : const [],
          );
          say(switch (answer) {
            PickedFiles(:final files) =>
              '$who opened ${[for (final file in files) '${file.path}?${file.size}?${(await file.readAsBytes()).length}'].join('|')}',
            PickCancelled() => '$who cancelled',
            PickRefused() => '$who refused',
          });
        } else if (command == 'folder') {
          final answer = await pickFolder(
            _contexts[who]!,
            start: rest.length > 1 ? Uri.decodeComponent(rest[1]) : null,
          );
          say(switch (answer) {
            PickedFolder(:final path) => '$who picked $path',
            FolderCancelled() => '$who cancelled',
            FolderRefused() => '$who refused',
          });
        } else {
          final answer = await saveFile(
            _contexts[who]!,
            name: Uri.decodeComponent(rest[1]),
            bytes: Uint8List.fromList('saved by $who\n'.codeUnits),
            mimeType: 'text/plain',
          );
          say(switch (answer) {
            Saved(:final path) => '$who saved $path',
            SaveCancelled() => '$who cancelled',
            SaveRefused() => '$who refused',
          });
        }
      } catch (error) {
        say('$who threw ${'$error'.replaceAll('\n', ' ')}');
      }
    case 'shut':
      _second?.close();
      say('shut');
    case 'alive':
      say('alive ${rest.first}');
    case 'end':
      say('ending');
      await ServicesBinding.instance.exitApplication(AppExitType.required);
    case 'quit':
      exit(0);
    case 'refuse' || 'allow':
      _refuses = command == 'refuse';
      _exits ??= AppLifecycleListener(
        onExitRequested: () async =>
            _refuses ? AppExitResponse.cancel : AppExitResponse.exit,
      );
      say(_refuses ? 'refusing' : 'allowing');
    case 'ask':
      final answer = await ServicesBinding.instance.exitApplication(
        AppExitType.cancelable,
      );
      say('asked ${answer.name}');
    default:
      say('unknown $command');
  }
}

AppWindowHandle? _second;

AppLifecycleListener? _exits;
var _refuses = false;

/// A window that draws ten times a second and counts it.
final class _Window extends StatefulWidget {
  const _Window(this.who);

  final String who;

  @override
  State<_Window> createState() => _WindowState();
}

final class _WindowState extends State<_Window> {
  late final Timer _timer;
  var _tick = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => setState(() => _tick++),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _contexts[widget.who] = context;
    return CustomPaint(painter: _Count(widget.who, _tick));
  }
}

final class _Count extends CustomPainter {
  const _Count(this.who, this.tick);

  final String who;
  final int tick;

  @override
  void paint(Canvas canvas, Size size) {
    _paints[who] = (_paints[who] ?? 0) + 1;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Color(0xFF204060 + (tick % 64)),
    );
  }

  @override
  bool shouldRepaint(_Count old) => old.tick != tick;
}
