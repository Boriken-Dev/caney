// The checks the app runs on itself on macOS when CANEY_DESKTOP_CHECK names a folder (`tool/desktop_test/check_macos.sh` runs it),
// with no mouse and no keyboard of the person's:
//
// - drops: the runner's driver (`macos/Runner/CheckDriver.swift`) calls caney's drop view in each window as AppKit calls a drag
//   destination, with a stand-in NSDraggingInfo over a pasteboard holding real files; the view asks this isolate synchronously;
// - pastes: the driver fills a pasteboard of its own, which caney reads in place of the general one (so the person's is left
//   alone), and posts Cmd+V to the view's window as key events.
//
// Each result is a line of `results.txt`: `PASS name`, `FAIL name: why` or `NOTE text`; `DONE` ends it, and the app closes its main
// window, which ends it.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

// ignore_for_file: implementation_imports
import 'package:caney/caney.dart' show WindowFile;
import 'package:caney/src/files/listen_io.dart';
import 'package:caney/src/files/macos_plugin.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'main.dart';

const _drive = MethodChannel('caney_check/drive');

late final File _results;
var _passed = 0;
var _failed = 0;

void _line(String text) =>
    _results.writeAsStringSync('$text\n', mode: FileMode.append, flush: true);

void _check(String name, bool ok, [String why = '']) {
  if (ok) {
    _passed++;
    _line('PASS $name');
  } else {
    _failed++;
    _line('FAIL $name: $why');
  }
}

Future<void> _frames([int count = 3]) async {
  for (var i = 0; i < count; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await WidgetsBinding.instance.endOfFrame;
  }
}

Future<bool> _until(
  bool Function() done, {
  Duration within = const Duration(seconds: 10),
}) async {
  final end = DateTime.now().add(within);
  while (!done()) {
    if (DateTime.now().isAfter(end)) return false;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  return true;
}

/// Reads the driver's pasteboard (`CheckDriver.pasteboard`, named by the process) in place of the general one, before the app's
/// areas ask for the files.
void prepareMacChecks() {
  // This app is the test of the package's drops and pastes.
  // ignore: invalid_use_of_visible_for_testing_member
  desktopFilesForTesting = macDesktopFiles(
    MacPluginCalls(pasteboard: 'caney.check.$pid'),
  );
}

/// The centre of [key]'s box in its view, logical pixels from the top left, shifted by [dx].
List<double> _point(GlobalKey key, {double dx = 0}) {
  final box = key.currentContext!.findRenderObject()! as RenderBox;
  final centre = box.localToGlobal(box.size.center(Offset(dx, 0)));
  return [centre.dx, centre.dy];
}

/// One drag: each step `[kind, point, operations]` (kind 0 enter, 1 over, 2 exit, 3 drop; operations 1 copy, 2 move only).
Future<List<int>> _drag(
  int view,
  List<(int, List<double>, int)> steps, {
  List<String> paths = const [],
  bool promised = false,
}) async {
  final answers = await _drive.invokeListMethod<int>('drag', {
    'view': view,
    'paths': paths,
    'promised': promised,
    'steps': [
      for (final (kind, at, operations) in steps)
        [kind.toDouble(), at[0], at[1], operations.toDouble()],
    ],
  });
  return answers!;
}

const _copy = 1, _none = 0;

List<String> _since(int mark) => heard.sublist(mark);

bool _overNow(int view, String area) {
  final prefix = 'view $view $area over ';
  final last = heard.lastWhere(
    (line) => line.startsWith(prefix),
    orElse: () => '${prefix}false',
  );
  return last.endsWith('true');
}

Future<void> _drops(int view, List<String> files, String tag) async {
  final panel = panels[view]!;
  final has = await _drive.invokeMethod<bool>('hasDropView', {'view': view});
  _check('$tag: caney\'s drop view is over view $view', has == true);
  if (has != true) return;
  final names = files.map((path) => path.split('/').last).join(', ');
  final inner = _point(panel.inner);
  final outer = _point(panel.outer, dx: 40);
  final hidden = _point(panel.hidden);
  final outside = _point(panel.inner, dx: -2000);

  var mark = heard.length;
  var got = await _drag(view, [(0, inner, 1)], paths: files);
  await _frames();
  _check(
    '$tag view $view: enter over the inner area copies, and it is told',
    got.single == _copy && _overNow(view, 'inner') && !_overNow(view, 'outer'),
    '$got ${_since(mark)}',
  );
  got = await _drag(view, [(1, outer, 1)], paths: files);
  await _frames();
  _check(
    '$tag view $view: over the outer area the outer is over and the inner not',
    got.single == _copy && _overNow(view, 'outer') && !_overNow(view, 'inner'),
    '$got ${_since(mark)}',
  );
  got = await _drag(view, [(1, outside, 1)], paths: files);
  await _frames();
  _check(
    '$tag view $view: outside every area none, and nothing is over',
    got.single == _none && !_overNow(view, 'outer') && !_overNow(view, 'inner'),
    '$got',
  );
  got = await _drag(view, [(1, inner, 2)], paths: files);
  await _frames();
  _check(
    '$tag view $view: a source that only moves gets none',
    got.single == _none && !_overNow(view, 'inner'),
    '$got',
  );
  await _drag(view, [(2, inner, 1)], paths: files);

  mark = heard.length;
  got = await _drag(view, [(0, inner, 1), (3, inner, 1)], paths: files);
  await _frames();
  final dropped = _since(mark)
      .where((line) => line.contains('dropped'))
      .toList();
  _check(
    '$tag view $view: a drop on the inner area reaches it alone, once, with each name',
    got[1] == 1 &&
        dropped.length == 1 &&
        dropped.single == 'view $view inner dropped $names',
    '$got $dropped',
  );
  _check(
    '$tag view $view: after the drop nothing is over, and the field shows nothing',
    !_overNow(view, 'inner') &&
        !_overNow(view, 'outer') &&
        panel.text.text.isEmpty,
  );

  mark = heard.length;
  got = await _drag(view, [(0, hidden, 1), (3, hidden, 1)], paths: files);
  await _frames();
  final underHidden = _since(mark)
      .where((line) => line.contains('dropped'))
      .toList();
  _check(
    '$tag view $view: a hidden area takes nothing: the outer one under it does',
    got[1] == 1 &&
        underHidden.length == 1 &&
        underHidden.single.startsWith('view $view outer dropped'),
    '$underHidden',
  );

  mark = heard.length;
  got = await _drag(view, [(0, inner, 1), (3, inner, 1)], promised: true);
  await _frames();
  _check(
    '$tag view $view: files only promised get none, and nobody is given anything',
    got[0] == _none &&
        got[1] == 0 &&
        _since(mark).every((line) => !line.contains('dropped')),
    '$got ${_since(mark)}',
  );
}

Future<void> _droppedFiles(int view, List<String> files) async {
  final count = dropped.length;
  await _drag(view, [
    (0, _point(panels[view]!.inner), 1),
    (3, _point(panels[view]!.inner), 1),
  ], paths: files);
  await _frames();
  final given = dropped.length == count + 1
      ? dropped.last
      : const <WindowFile>[];
  final sizes = [for (final path in files) File(path).lengthSync()];
  _check(
    'view $view: the files dropped have their paths and sizes',
    given.map((file) => file.path).join('|') == files.join('|') &&
        given.map((file) => file.size).join('|') == sizes.join('|'),
    '${given.map((file) => '${file.path} ${file.size}')}',
  );
}

Future<void> _folderDrop(int view, String parent) async {
  final inside = Directory('$parent/a folder')..createSync();
  final count = dropped.length;
  final at = _point(panels[view]!.inner);
  final got = await _drag(view, [(0, at, 1), (3, at, 1)], paths: [inside.path]);
  await _frames();
  final given = dropped.length == count + 1
      ? dropped.last
      : const <WindowFile>[];
  var read = 'not read';
  if (given.length == 1) {
    try {
      await given.single.readAsBytes();
      read = 'read';
    } on FileSystemException {
      read = 'FileSystemException';
    }
  }
  _check(
    'view $view: a folder dropped is given with its path, no size, and bytes that cannot be read',
    got[1] == 1 &&
        given.length == 1 &&
        given.single.path == inside.path &&
        given.single.size == null &&
        read == 'FileSystemException',
    '$got ${given.map((file) => '${file.path} ${file.size}')} $read',
  );
}

Future<Uint8List> _png() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    const Rect.fromLTWH(0, 0, 3, 3),
    ui.Paint()..color = const Color(0xFF00FF00),
  );
  final image = await recorder.endRecording().toImage(3, 3);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

bool _same(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Future<void> _pastes(int view, List<String> files) async {
  final panel = panels[view]!;
  panel.field.requestFocus();
  await _frames();
  _check('view $view: the field has the focus', panel.field.hasFocus);
  final png = await _png();

  // What the area was given, whether the key went on toward the field, and the field's text. The field reads the general
  // pasteboard through the engine, so its text is not checked: the key going on is.
  Future<(List<String>, bool)> pasteOf(
    Map<String, Object> board, {
    bool command = true,
  }) async {
    panel.text.clear();
    final mark = heard.length;
    await _drive.invokeMethod<void>('setPasteboard', board);
    await _drive.invokeMethod<bool>('pressCmdV', {
      'view': view,
      'command': command,
    });
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await _frames();
    final lines = _since(mark);
    return (
      lines.where((line) => line.contains('pasted')).toList(),
      lines.contains('view $view paste key went on'),
    );
  }

  final names = files.map((path) => path.split('/').last);
  var (lines, wentOn) = await pasteOf({'paths': files});
  _check(
    'view $view: Cmd+V of files gives them, with their paths, and the key stops there',
    lines.length == 1 &&
        lines.single ==
            'view $view pasted ${names.map((name) => '$name null true').join(', ')}' &&
        !wentOn &&
        pasted.last.map((file) => file.path).join('|') == files.join('|'),
    '$lines $wentOn',
  );

  (lines, wentOn) = await pasteOf({'paths': files, 'text': names.join('\r')});
  _check(
    'view $view: Cmd+V of files with their names as text, as Finder copies them, gives the files',
    lines.length == 1 && !wentOn,
    '$lines $wentOn',
  );

  (lines, wentOn) = await pasteOf({'paths': files, 'text': 'a note'});
  _check(
    'view $view: Cmd+V of files with other text goes on to the field, gives nothing',
    lines.isEmpty && wentOn,
    '$lines $wentOn',
  );

  (lines, wentOn) = await pasteOf({'png': png});
  final pngBytes = lines.length == 1
      ? await pasted.last.single.readAsBytes()
      : Uint8List(0);
  _check(
    'view $view: Cmd+V of a PNG gives image.png, its bytes as they were',
    lines.length == 1 &&
        lines.single == 'view $view pasted image.png image/png false' &&
        !wentOn &&
        _same(pngBytes, png),
    '$lines $wentOn',
  );

  (lines, wentOn) = await pasteOf({'png': png, 'tiff': true});
  var decoded = '';
  if (lines.length == 1) {
    final codec = await ui.instantiateImageCodec(
      await pasted.last.single.readAsBytes(),
    );
    final frame = await codec.getNextFrame();
    final pixels = (await frame.image.toByteData())!.buffer.asUint8List();
    // Green, give or take a colour profile.
    final green =
        pixels[0] < 60 && pixels[1] > 200 && pixels[2] < 60 && pixels[3] == 255;
    decoded = '${frame.image.width}x${frame.image.height} $green';
    frame.image.dispose();
    codec.dispose();
  }
  _check(
    'view $view: Cmd+V of a TIFF gives a PNG of it',
    lines.length == 1 && !wentOn && decoded == '3x3 true',
    '$lines $wentOn $decoded',
  );

  (lines, wentOn) = await pasteOf({'text': 'plain words'});
  _check(
    'view $view: Cmd+V of text alone goes on to the field',
    lines.isEmpty && wentOn,
    '$lines $wentOn',
  );

  (lines, wentOn) = await pasteOf({'text': 'cells', 'png': png, 'tiff': true});
  _check(
    'view $view: Cmd+V of text and a picture goes on to the field, gives no picture',
    lines.isEmpty && wentOn,
    '$lines $wentOn',
  );

  (lines, wentOn) = await pasteOf({'paths': files}, command: false);
  _check('view $view: Ctrl+V is no paste on a Mac', lines.isEmpty, '$lines');
}

/// Runs the checks and closes the app.
Future<void> runMacChecks(String folderPath) async {
  final folder = Directory(folderPath)..createSync(recursive: true);
  _results = File('${folder.path}/results.txt')..writeAsStringSync('');
  WidgetsBinding.instance.focusManager.lifecyclePolicy = .keepFocused;
  try {
    _line(
      'NOTE pastes read a pasteboard of the driver\'s, and the field\'s own text paste is not seen',
    );
    await _until(() => panels.isNotEmpty);
    await _frames(5);
    // The plug-in answers its channel after the first frames: the areas attach then.
    final end = DateTime.now().add(const Duration(seconds: 10));
    var attached = false;
    while (!attached && DateTime.now().isBefore(end)) {
      attached =
          await _drive.invokeMethod<bool>('hasDropView', {
            'view': panels.keys.first,
          }) ==
          true;
      if (!attached) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
    _check('caney\'s drop view is over the first view', attached);
    final files = Directory('${folder.path}/files')..createSync();
    final paths = <String>[];
    for (final name in ['a.txt', 'Ñandú 日本 ✓.txt', 'b c.pdf']) {
      final file = File('${files.path}/$name')
        ..writeAsStringSync('caney $name');
      paths.add(file.resolveSymbolicLinksSync());
    }
    final first = panels.keys.single;
    final handle = panels[first]!.openWindow!();
    _check('a second window opens', handle != null);
    await _until(() => panels.length == 2);
    await _frames(10);
    final second = panels.keys.firstWhere((view) => view != first);

    await _drops(first, paths, 'first');
    await _drops(second, paths, 'second');
    await _droppedFiles(first, paths);
    await _folderDrop(first, files.path);
    await _pastes(first, paths);
    await _pastes(second, paths);

    // The app's onFiles closes the window the drop is on, inside the drop.
    onDropped = (view) {
      if (view == second) handle!.close();
    };
    final at = _point(panels[second]!.inner);
    var got = await _drag(
      second,
      [(0, at, 1), (3, at, 1)],
      paths: [paths.first],
    );
    onDropped = null;
    _check(
      'a drop whose onFiles closes its window is taken',
      got.length == 2 && got[1] == 1,
      '$got',
    );
    await _until(() => panels.length == 1);
    await _frames(5);
    _check('the second window is gone', panels.length == 1);

    // The app's onFiles takes away every area of the first window: its drop view goes with the frame after.
    onDropped = (view) => withoutAreas.value = {first};
    final firstAt = _point(panels[first]!.inner);
    got = await _drag(
      first,
      [(0, firstAt, 1), (3, firstAt, 1)],
      paths: [paths.first],
    );
    onDropped = null;
    await _frames(5);
    final still = await _drive.invokeMethod<bool>('hasDropView', {
      'view': first,
    });
    _check(
      'a drop whose onFiles takes the window\'s areas away is taken, and the drop view goes after',
      got[1] == 1 && still == false,
      '$got $still',
    );
    withoutAreas.value = const {};
    await _frames(5);
    await _drops(first, paths, 'after the second window closed');
  } catch (error, stack) {
    _check('the checks ran to the end', false, '$error\n$stack');
  }
  _line('DONE $_passed passed, $_failed failed');
  await _drive.invokeMethod<void>('end');
  await _drive.invokeMethod<void>('close', {'view': panels.keys.first});
}
