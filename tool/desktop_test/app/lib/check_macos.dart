// The checks the app runs on itself on macOS when CANEY_DESKTOP_CHECK names a folder (`tool/desktop_test/check_macos.sh` runs it),
// with no mouse and no keyboard of the person's:
//
// - drops: the runner's driver (`macos/Runner/CheckDriver.swift`) calls caney's drop view in each window as AppKit calls a drag
//   destination, with a stand-in NSDraggingInfo over a pasteboard holding real files; the view asks this isolate synchronously;
// - pastes: the driver fills a pasteboard of its own, which caney reads in place of the general one (so the person's is left
//   alone), and posts Cmd+V to the view's window as key events;
// - drag sessions: AppKit runs a real one from a window of the driver's to a point of the view, and finds the destination itself.
//
// Each result is a line of `results.txt`: `PASS name`, `FAIL name: why` or `NOTE text`; `DONE` ends it, and the app closes its main
// window, which ends it.
import 'dart:async';
import 'dart:io';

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

/// Frames waited for that did not come within 5 seconds: a check goes on and says so at the end, rather than waiting forever.
var _framesMissed = 0;

Future<void> _frames([int count = 3]) async {
  for (var i = 0; i < count; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await WidgetsBinding.instance.endOfFrame.timeout(
      const Duration(seconds: 5),
      onTimeout: () => _framesMissed++,
    );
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
/// areas ask for the files. The plug-in is asked over a channel at once, so the binding is made first.
void prepareMacChecks() {
  WidgetsFlutterBinding.ensureInitialized();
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

/// [path] as macOS gives it back: its file URLs name a file in decomposed form, so the `Ñandú` written here comes back as `N` and a
/// combining tilde, `u` and a combining acute. Only the characters of these checks' names are mapped.
String _asGiven(String path) =>
    path.replaceAll('Ñ', 'N\u0303').replaceAll('ú', 'u\u0301');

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
  final names = files.map((path) => _asGiven(path).split('/').last).join(', ');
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

/// Drag sessions AppKit runs itself (`CheckDriver.sessionDrag`): AppKit's own search finds caney's drop view and calls it, and
/// the files come from the session's pasteboard.
Future<void> _sessionDrops(int view, List<String> files) async {
  final names = files.map((path) => _asGiven(path).split('/').last).join(', ');
  final inner = _point(panels[view]!.inner);
  var mark = heard.length;
  var got = await _drive.invokeMethod<int>('sessionDrag', {
    'view': view,
    'x': inner[0],
    'y': inner[1],
    'paths': files,
  });
  await _frames();
  var lines = _since(mark);
  final dropped = lines.where((line) => line.contains('dropped')).toList();
  _check(
    'view $view: a drag session AppKit runs onto the inner area: it is given the files once, nothing is over after, and the source sees a copy',
    got == 1 &&
        dropped.length == 1 &&
        dropped.single == 'view $view inner dropped $names' &&
        !_overNow(view, 'inner'),
    '$got $lines',
  );
  // While AppKit runs the session the main run loop's timers barely fire (once in a second, measured in a plain AppKit
  // program), so whether a frame shows the area as over before the drop is told, not checked.
  _line(
    'NOTE view $view: during the session the inner area was '
    '${lines.contains('view $view inner over true') ? '' : 'not '}built as over',
  );
  // Inside the view, in the panel's margin, outside every area.
  mark = heard.length;
  got = await _drive.invokeMethod<int>('sessionDrag', {
    'view': view,
    'x': 8.0,
    'y': 8.0,
    'paths': files,
  });
  await _frames();
  lines = _since(mark);
  _check(
    'view $view: a drag session that ends outside every area ends with none, and nobody is given anything',
    got == 0 && lines.every((line) => !line.contains('dropped')),
    '$got $lines',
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
    given.map((file) => file.path).join('|') == files.map(_asGiven).join('|') &&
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

/// A PNG of 3 by 3 green pixels, made here and not by the engine: under a Metal stand-in the engine draws nothing, so a picture it
/// renders or decodes reads back empty.
Uint8List _png() {
  List<int> chunk(String type, List<int> data) {
    final body = [...type.codeUnits, ...data];
    return [..._bigEndian(data.length), ...body, ..._bigEndian(_crc(body))];
  }

  final rows = [
    for (var y = 0; y < 3; y++) ...[
      0,
      for (var x = 0; x < 3; x++) ...[0, 255, 0, 255],
    ],
  ];
  return Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
    ...chunk('IHDR', [..._bigEndian(3), ..._bigEndian(3), 8, 6, 0, 0, 0]),
    ...chunk('IDAT', ZLibCodec().encode(rows)),
    ...chunk('IEND', const []),
  ]);
}

List<int> _bigEndian(int value) => [
  (value >> 24) & 0xFF,
  (value >> 16) & 0xFF,
  (value >> 8) & 0xFF,
  value & 0xFF,
];

int _crc(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = crc & 1 != 0 ? 0xEDB88320 ^ (crc >> 1) : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}

/// The size of an 8-bit RGB or RGBA [png] and whether its first pixel is green, give or take a colour profile, read without the
/// engine. The first pixel of the first row is stored as it is whatever the row's filter.
String _sizeAndGreen(Uint8List png) {
  final data = ByteData.sublistView(png);
  var at = 8;
  var width = 0, height = 0, channels = 0;
  final compressed = <int>[];
  while (at + 8 <= png.length) {
    final length = data.getUint32(at);
    final type = String.fromCharCodes(png.sublist(at + 4, at + 8));
    final body = png.sublist(at + 8, at + 8 + length);
    if (type == 'IHDR') {
      width = data.getUint32(at + 8);
      height = data.getUint32(at + 12);
      if (body[8] != 8) return '${width}x$height depth ${body[8]}';
      channels = switch (body[9]) {
        2 => 3,
        6 => 4,
        _ => 0,
      };
    } else if (type == 'IDAT') {
      compressed.addAll(body);
    }
    at += 12 + length;
  }
  if (channels == 0) return '${width}x$height not RGB';
  final rows = ZLibCodec().decode(compressed);
  final alpha = channels == 4 ? rows[4] : 255;
  final green = rows[1] < 60 && rows[2] > 200 && rows[3] < 60 && alpha == 255;
  return '${width}x$height $green';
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
  final png = _png();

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

  final names = files.map((path) => _asGiven(path).split('/').last);
  var (lines, wentOn) = await pasteOf({'paths': files});
  _check(
    'view $view: Cmd+V of files gives them, with their paths, and the key stops there',
    lines.length == 1 &&
        lines.single ==
            'view $view pasted ${names.map((name) => '$name null true').join(', ')}' &&
        !wentOn &&
        pasted.last.map((file) => file.path).join('|') ==
            files.map(_asGiven).join('|'),
    '$lines $wentOn',
  );

  (lines, wentOn) = await pasteOf({'paths': files, 'text': names.join('\r')});
  _check(
    'view $view: Cmd+V of files with their names as text, as Finder copies them, gives the files',
    lines.length == 1 && !wentOn,
    '$lines $wentOn',
  );

  // Text written precomposed (`Ñandú` as one letter and one more), as a person's text usually is, names the same files.
  (lines, wentOn) = await pasteOf({
    'paths': files,
    'text': files.map((path) => path.split('/').last).join('\r'),
  });
  _check(
    'view $view: Cmd+V of files with their names written precomposed gives the files',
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
  final decoded = lines.length == 1
      ? _sizeAndGreen(await pasted.last.single.readAsBytes())
      : '';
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

/// Whether caney's drop view is over [view] within 10 seconds: the plug-in answers its channel after the first frames, and the
/// areas attach then.
Future<bool> _attached(int view) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (DateTime.now().isBefore(end)) {
    if (await _drive.invokeMethod<bool>('hasDropView', {'view': view}) ==
        true) {
      return true;
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  return false;
}

/// Three files made in [folder], one with a name that is not ASCII; their paths.
List<String> _files(Directory folder) => [
  for (final name in ['a.txt', 'Ñandú 日本 ✓.txt', 'b c.pdf'])
    (File(
      '${folder.path}/$name',
    )..writeAsStringSync('caney $name')).resolveSymbolicLinksSync(),
];

/// Under `restart_macos.sh`: at each start opens the second window and says so in `starts.txt`; after the restarts asked for
/// (CANEY_DESKTOP_RESTARTS, 3 by default), checks drops and pastes in both windows and closes the app.
Future<void> runMacRestartCheck(String folderPath) async {
  final folder = Directory(folderPath)..createSync(recursive: true);
  final starts = File('${folder.path}/starts.txt');
  final start = starts.existsSync() ? starts.readAsLinesSync().length + 1 : 1;
  final restarts =
      int.tryParse(Platform.environment['CANEY_DESKTOP_RESTARTS'] ?? '') ?? 3;
  WidgetsBinding.instance.focusManager.lifecyclePolicy = .keepFocused;
  await _until(() => panels.isNotEmpty);
  await _frames(5);
  final handle = panels[panels.keys.first]!.openWindow!();
  await _until(() => panels.length == 2);
  await _frames(10);
  if (start <= restarts) {
    starts.writeAsStringSync(
      'ready $start $pid ${panels.length}\n',
      mode: FileMode.append,
      flush: true,
    );
    return;
  }
  _results = File('${folder.path}/results.txt')..writeAsStringSync('');
  try {
    _line('NOTE start $start, after $restarts restarts');
    _check('the second window opens again', handle != null);
    final windows = await _drive.invokeMethod<int>('flutterWindows');
    _check(
      'the app has its two windows, none left from an earlier start',
      windows == 2,
      '$windows',
    );
    final files = Directory('${folder.path}/files')..createSync();
    final paths = _files(files);
    for (final view in panels.keys.toList()) {
      _check(
        'view $view: caney\'s drop view is over it',
        await _attached(view),
      );
      await _drops(view, paths, 'after the restarts');
      await _pastes(view, paths);
      await _sessionDrops(view, paths);
    }
  } catch (error, stack) {
    _check('the checks ran to the end', false, '$error\n$stack');
  }
  _check(
    'every frame waited for came',
    _framesMissed == 0,
    '$_framesMissed missed',
  );
  _line('DONE $_passed passed, $_failed failed');
  await _drive.invokeMethod<void>('end');
  await _drive.invokeMethod<void>('close', {'view': panels.keys.first});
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
    _check(
      'caney\'s drop view is over the first view',
      await _attached(panels.keys.first),
    );
    final files = Directory('${folder.path}/files')..createSync();
    final paths = _files(files);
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
    await _sessionDrops(first, paths);
    await _sessionDrops(second, paths);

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

    // The app quits with a drop area in a second window: AppKit closes that window after the engine ended Dart, and the app
    // still ends with exit code 0 (check_macos.sh reads it).
    final last = panels[first]!.openWindow!();
    await _until(() => panels.length == 2);
    await _frames(5);
    final third = panels.keys.firstWhere((view) => view != first);
    _check(
      'a second window opens again, with caney\'s drop view, to be open as the app quits',
      last != null && await _attached(third),
    );
  } catch (error, stack) {
    _check('the checks ran to the end', false, '$error\n$stack');
  }
  _check(
    'every frame waited for came',
    _framesMissed == 0,
    '$_framesMissed missed',
  );
  _line('DONE $_passed passed, $_failed failed');
  await _drive.invokeMethod<void>('end');
  await _drive.invokeMethod<void>('close', {'view': panels.keys.first});
}
