// The open and save dialogs of Windows through stand-ins for the system's calls: no dialog opens, and these run on every platform.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show AppExitResponse;

import 'package:caney/shell.dart';
import 'package:caney/src/files/calls_io.dart' show fileDialogsForTesting;
import 'package:caney/src/files/win32_dialogs.dart';
import 'package:caney/src/windows/app_end.dart';
import 'package:caney/src/windows/app_life.dart';
import 'package:caney/src/windows/main_keeper.dart';
import 'package:caney/src/windows/main_show.dart';
import 'package:caney/window_files.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _failed = 0x80004005 - 0x100000000;

/// The dialog and the calls of its thread: [log] is what was done, in order.
final class _Calls implements DialogThreadCalls, ComDialog {
  final log = <String>[];
  int initialized = 0;
  int created = 0;
  int shown = 0;
  List<String>? chosen = [r'C:\a\one.txt'];

  /// Run inside `show`, with the thread's timer running.
  void Function(_Calls calls)? whileShown;

  /// Run inside `setFolder`, which the shell may take long over.
  void Function(_Calls calls)? whileSet;

  /// Run inside `initialize` and `create`.
  void Function(_Calls calls)? whileInitialize, whileCreate;
  void Function()? _tick;
  bool window = true;
  @override
  bool cancelled = false;

  void tick() => _tick?.call();

  @override
  int initialize() {
    log.add('initialize');
    whileInitialize?.call(this);
    return initialized;
  }

  @override
  void uninitialize() => log.add('uninitialize');

  @override
  ({ComDialog? dialog, int result}) create({required bool save}) {
    log.add('create ${save ? 'save' : 'open'}');
    whileCreate?.call(this);
    return (dialog: created < 0 ? null : this, result: created);
  }

  @override
  void Function() every(void Function() tick) {
    log.add('timer');
    _tick = tick;
    return () {
      log.add('timer stopped');
      _tick = null;
    };
  }

  @override
  bool isWindow(int handle) => window;

  /// What Windows answers for a long path, by what it is asked.
  Map<String, String> long = {};
  final asked = <String>[];

  @override
  String? longPath(String path) {
    asked.add(path);
    return long[path];
  }

  int options = 0;

  @override
  void addOptions(int added) => options |= added;

  List<String>? filters;
  String? name;
  String? extension;

  @override
  void setFilters(List<String> patterns) => filters = patterns;

  @override
  void setName(String value) => name = value;

  String? folder;

  @override
  void setFolder(String path) {
    folder = path;
    log.add('folder');
    whileSet?.call(this);
  }

  @override
  void setDefaultExtension(String value) => extension = value;

  int? owner;

  @override
  int show(int handle) {
    owner = handle;
    log.add('show');
    whileShown?.call(this);
    return shown;
  }

  @override
  List<String>? results() {
    log.add('results');
    return chosen;
  }

  @override
  void close() => log.add('close');

  @override
  void release() => log.add('release');
}

DialogAsk _open({bool multiple = true, List<String> extensions = const []}) =>
    OpenAsk(multiple: multiple, extensions: extensions);

DialogAsk _save(String name) => SaveAsk(name);

final class _Running implements RunningDialog {
  _Running(this.ask, this.owner, this.log);

  final DialogAsk ask;
  final int owner;
  final List<String> log;
  final answer = Completer<DialogOutcome>();

  /// A dialog that does not go: `cancelNow` gives up on it, and its answer is the test's to give.
  bool silent = false;

  /// One that is only slow: given up on at first, gone when it is asked again.
  bool slow = false;

  /// One whose thread throws as it is asked to close.
  bool failsAsItCloses = false;

  @override
  Future<DialogOutcome> get outcome => answer.future;

  @override
  void cancel() {
    log.add('cancel $owner');
    if (answer.isCompleted) return;
    if (failsAsItCloses) {
      answer.completeError(StateError('the thread failed'));
    } else {
      answer.complete(const DialogCancelled());
    }
  }

  @override
  bool cancelNow({bool again = false}) {
    log.add('cancel now $owner${again ? ' again' : ''}');
    if (silent || slow && !again) return false;
    if (!answer.isCompleted) answer.complete(const DialogCancelled());
    return true;
  }
}

final class _Host implements DialogHost {
  final log = <String>[];
  final dialogs = <_Running>[];
  final ends = <int, void Function()>{};
  Map<int, int> windows = {0: 100, 1: 101};
  Object? fails;

  @override
  int windowOf(int viewId) => windows[viewId] ?? 0;

  @override
  void endProcess() => log.add('end process');

  @override
  void Function() watchEnd(int window, void Function() ending) {
    ends[window] = ending;
    return () {
      log.add('unwatch $window');
      ends.remove(window);
    };
  }

  @override
  RunningDialog start(DialogAsk ask, int owner) {
    if (fails case final error?) throw error;
    log.add('start $owner');
    final dialog = _Running(ask, owner, log);
    dialogs.add(dialog);
    return dialog;
  }
}

void main() {
  group('a dialog on its thread', () {
    test('a folder: it chooses folders of the file system alone, opened where '
        'it was asked to', () {
      final calls = _Calls()..chosen = [r'C:\a\b'];
      final outcome = runDialog(calls, const FolderAsk(r'C:\a'), 100);
      expect((outcome as DialogChosen).paths, [r'C:\a\b']);
      expect(
        calls.options,
        fosForceFileSystem | fosNoChangeDir | fosPathMustExist | fosPickFolders,
      );
      expect(calls.filters, isNull);
      expect(calls.name, isNull);
      expect(calls.extension, isNull);
      expect(calls.folder, r'C:\a');
      expect(calls.log, [
        'initialize',
        'create open',
        'folder',
        'timer',
        'show',
        'timer stopped',
        'results',
        'release',
        'uninitialize',
      ]);
    });

    test('a folder to start at may be written with forward slashes, and none '
        'is asked for without one', () {
      final slashes = _Calls();
      runDialog(slashes, const FolderAsk('C:/a/b'), 100);
      expect(slashes.folder, r'C:\a\b');
      for (final start in [null, '']) {
        final none = _Calls();
        runDialog(none, FolderAsk(start), 100);
        expect(none.folder, isNull);
      }
    });

    test('what has no path in the file system is refused, not answered '
        'empty', () {
      final calls = _Calls()..chosen = [''];
      expect(
        runDialog(calls, const FolderAsk(null), 100),
        isA<DialogRefused>(),
      );
    });

    test('a path the shell shortened comes back whole', () {
      final calls = _Calls()
        ..chosen = [r'C:\Temp\LONGFO~1\AFILE~1.TXT', r'\\host\s\LONGFO~1\b.txt']
        ..long = {
          r'\\?\C:\Temp\LONGFO~1\AFILE~1.TXT':
              r'\\?\C:\Temp\long folder\a file.txt',
          r'\\?\UNC\host\s\LONGFO~1\b.txt': r'\\?\UNC\host\s\long folder\b.txt',
        };
      expect((runDialog(calls, _open(), 100) as DialogChosen).paths, [
        r'C:\Temp\long folder\a file.txt',
        r'\\host\s\long folder\b.txt',
      ]);
    });

    test('a file to be saved, not there yet, has its folders made whole', () {
      final calls = _Calls()
        ..chosen = [r'C:\Temp\LONGFO~1\new ~ file.txt']
        ..long = {r'\\?\C:\Temp\LONGFO~1': r'\\?\C:\Temp\long folder'};
      expect((runDialog(calls, _save('a.txt'), 100) as DialogChosen).paths, [
        r'C:\Temp\long folder\new ~ file.txt',
      ]);
    });

    test('a path comes without the mark of a long one', () {
      final calls = _Calls()
        ..chosen = [
          r'\\?\C:\a\one.txt',
          r'\\?\UNC\host\s\two.txt',
          r'\\?\Volume{1}\three.txt',
          r'C:\a\four.txt',
        ];
      expect((runDialog(calls, _open(), 100) as DialogChosen).paths, [
        r'C:\a\one.txt',
        r'\\host\s\two.txt',
        r'\\?\Volume{1}\three.txt',
        r'C:\a\four.txt',
      ]);
      // Nothing is asked of Windows about a path with no short name in it.
      expect(calls.asked, isEmpty);
    });

    test('open for several files: its options, its filter and what was chosen, '
        'and everything let go', () {
      final calls = _Calls()..chosen = [r'C:\a\one.txt', r'\\host\s\two.pdf'];
      final outcome = runDialog(calls, _open(extensions: ['txt', 'pdf']), 100);
      expect((outcome as DialogChosen).paths, calls.chosen);
      expect(
        calls.options,
        fosForceFileSystem |
            fosNoChangeDir |
            fosPathMustExist |
            fosFileMustExist |
            fosAllowMultiSelect,
      );
      expect(calls.filters, ['*.txt;*.pdf']);
      expect(calls.name, isNull);
      expect(calls.extension, isNull);
      expect(calls.owner, 100);
      expect(calls.log, [
        'initialize',
        'create open',
        'timer',
        'show',
        'timer stopped',
        'results',
        'release',
        'uninitialize',
      ]);
    });

    test('open for one file of any kind has no filter', () {
      final calls = _Calls();
      runDialog(calls, _open(multiple: false), 100);
      expect(calls.options & fosAllowMultiSelect, 0);
      expect(calls.filters, isNull);
    });

    test('save asks before it writes over, suggests the name and gives it its '
        'extension when the person leaves it out', () {
      final calls = _Calls();
      runDialog(calls, _save('Ñandú report.v2.csv'), 100);
      expect(calls.log, contains('create save'));
      expect(
        calls.options,
        fosForceFileSystem |
            fosNoChangeDir |
            fosPathMustExist |
            fosOverwritePrompt,
      );
      expect(calls.name, 'Ñandú report.v2.csv');
      expect(calls.extension, 'csv');
      expect(calls.filters, ['*.csv', '*.*']);
    });

    test('a save dialog opens at the folder asked for, and one with no name '
        'suggests none', () {
      final calls = _Calls();
      runDialog(calls, const SaveAsk('a.txt', start: 'C:/a/b'), 100);
      expect(calls.folder, r'C:\a\b');
      expect(calls.name, 'a.txt');
      final bare = _Calls();
      runDialog(bare, const SaveAsk(null), 100);
      expect(bare.log, contains('show'));
      expect(bare.log, isNot(contains('folder')));
      expect(bare.name, isNull);
      expect(bare.extension, isNull);
      expect(bare.filters, isNull);
      expect(bare.options & fosOverwritePrompt, fosOverwritePrompt);
    });

    test('a suggested name with no extension gets none', () {
      for (final name in ['README', '.env', 'dot.']) {
        final calls = _Calls();
        runDialog(calls, _save(name), 100);
        expect(calls.extension, isNull, reason: name);
        expect(calls.filters, isNull, reason: name);
      }
    });

    // `%NAME%` is a variable to the save dialog, and the others are in no file name.
    test(
      'a suggested name has nothing the dialog takes for something else',
      () {
        expect(suggestedName('x%OS%y.txt'), 'x_OS_y.txt');
        expect(suggestedName('%USERPROFILE%.txt'), '_USERPROFILE_.txt');
        expect(suggestedName('50%.txt'), '50_.txt');
        expect(suggestedName('a<b>c"d|e?f*g.txt'), 'a_b_c_d_e_f_g.txt');
        expect(
          suggestedName("Ñandú (v2) #1 & 'x';.csv"),
          "Ñandú (v2) #1 & 'x';.csv",
        );
      },
    );

    test(
      'a suggested name longer than a file name can be is cut, its extension '
      'kept',
      () {
        final longest = 'n' * 251;
        expect(suggestedName('$longest.txt'), '$longest.txt');
        expect(suggestedName('${longest}more.txt'), '$longest.txt');
        expect(suggestedName('n' * 300), 'n' * 255);
        expect(suggestedName('a.${'x' * 300}'), 'a.${'x' * 253}');
        // Never between the halves of a character outside the basic plane.
        final cut = suggestedName('${'n' * 250}\u{1F600}.txt');
        expect(cut, '${'n' * 250}.txt');
      },
    );

    test('an end longer than a dozen characters is no extension: the whole is '
        'cut', () {
      expect(
        suggestedName('${'n' * 300}.${'e' * 12}'),
        '${'n' * 242}.${'e' * 12}',
      );
      expect(
        suggestedName('${'n' * 250}.${'e' * 13}'),
        '${'n' * 250}.${'e' * 4}',
      );
    });

    test('a name that was cut ends in no dot or space, and is never an '
        'extension alone', () {
      expect(suggestedName('${'n' * 249}. and more.txt'), '${'n' * 249}.txt');
      expect(suggestedName('${'n' * 253} . and more'), 'n' * 253);
      expect(suggestedName('${'n' * 254}.${'x' * 300}'), 'n' * 254);
      expect(suggestedName('${' ' * 300}.txt'), '_.txt');
      expect(suggestedName('.' * 300), '_');
    });

    test('the save dialog is given that name, and its extension', () {
      final calls = _Calls();
      runDialog(calls, _save('100%.c?v'), 100);
      expect(calls.name, '100_.c_v');
      expect(calls.extension, 'c_v');
      expect(calls.filters, ['*.c_v', '*.*']);
    });

    test('closed by the person is cancelled', () {
      final calls = _Calls()..shown = dialogCancelled;
      expect(runDialog(calls, _open(), 100), isA<DialogCancelled>());
      expect(calls.log, isNot(contains('results')));
      expect(calls.log.sublist(calls.log.length - 2), [
        'release',
        'uninitialize',
      ]);
    });

    test('a dialog that fails is refused, with its HRESULT', () {
      final calls = _Calls()..shown = _failed;
      final outcome = runDialog(calls, _open(), 100);
      expect((outcome as DialogRefused).why, contains('0x80004005'));
      expect(calls.log, contains('release'));
    });

    test('no COM, and no dialog object, are refused', () {
      final apartment = _Calls()..initialized = _failed;
      expect(runDialog(apartment, _open(), 100), isA<DialogRefused>());
      expect(apartment.log, ['initialize']);
      final dialog = _Calls()..created = _failed;
      expect(runDialog(dialog, _open(), 100), isA<DialogRefused>());
      expect(dialog.log, ['initialize', 'create open', 'uninitialize']);
    });

    test('a request that is cancelled already reaches neither OleInitialize '
        'nor CoCreateInstance', () {
      for (final calls in [
        _Calls()..cancelled = true,
        _Calls()..window = false,
      ]) {
        expect(runDialog(calls, _open(), 100), isA<DialogCancelled>());
        expect(calls.log, isEmpty);
      }
      final between = _Calls()
        ..whileInitialize = (calls) => calls.cancelled = true;
      expect(runDialog(between, _open(), 100), isA<DialogCancelled>());
      expect(between.log, ['initialize', 'uninitialize']);
    });

    test('a request cancelled meanwhile is cancelled, not refused, where COM '
        'or the dialog cannot be had', () {
      final apartment = _Calls()
        ..initialized = _failed
        ..whileInitialize = (calls) => calls.cancelled = true;
      expect(runDialog(apartment, _open(), 100), isA<DialogCancelled>());
      final dialog = _Calls()
        ..created = _failed
        ..whileCreate = (calls) => calls.cancelled = true;
      expect(runDialog(dialog, _open(), 100), isA<DialogCancelled>());
    });

    test('asked to close before it is set up, nothing is set on it: the folder '
        'to start at may be on a share that answers nothing', () {
      for (final calls in [
        _Calls()..whileCreate = (calls) => calls.cancelled = true,
        _Calls()..whileCreate = (calls) => calls.window = false,
      ]) {
        expect(
          runDialog(calls, const FolderAsk(r'\\gone\share'), 100),
          isA<DialogCancelled>(),
        );
        expect(calls.folder, isNull);
        expect(calls.log, isNot(contains('show')));
        expect(calls.options, 0);
        expect(calls.log, contains('release'));
      }
    });

    test('asked to close while it is set up, it is not shown', () {
      final calls = _Calls()..whileSet = (calls) => calls.cancelled = true;
      expect(
        runDialog(calls, const FolderAsk(r'C:\a'), 100),
        isA<DialogCancelled>(),
      );
      expect(calls.log, isNot(contains('show')));
    });

    test('while it is shown it closes when the app asks, or when its window '
        'is gone, and not before', () {
      for (final ask in <void Function(_Calls)>[
        (calls) => calls.cancelled = true,
        (calls) => calls.window = false,
      ]) {
        final calls = _Calls()..shown = dialogCancelled;
        calls.whileShown = (calls) {
          calls.tick();
          expect(calls.log, isNot(contains('close')));
          ask(calls);
          calls.tick();
          expect(calls.log, contains('close'));
        };
        expect(runDialog(calls, _open(), 100), isA<DialogCancelled>());
      }
    });

    test('a failure of a dialog that was asked to close is cancelled', () {
      final calls = _Calls()
        ..shown = _failed
        ..whileShown = (calls) => calls.cancelled = true;
      expect(runDialog(calls, _open(), 100), isA<DialogCancelled>());
    });

    test('a choice that cannot be read is refused', () {
      final calls = _Calls()..chosen = null;
      expect(runDialog(calls, _open(), 100), isA<DialogRefused>());
    });

    test('a call that throws leaves nothing held', () {
      final calls = _Calls()..whileShown = (_) => throw StateError('show');
      expect(() => runDialog(calls, _open(), 100), throwsStateError);
      expect(calls.log.sublist(calls.log.length - 3), [
        'timer stopped',
        'release',
        'uninitialize',
      ]);
    });
  });

  group("the app's dialogs", () {
    late _Host host;
    late FileDialogs dialogs;

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      host = _Host();
      dialogs = FileDialogs(host);
    });

    // A test that fails leaves no dialog for the next one's end to wait for.
    tearDown(() {
      for (final dialog in host.dialogs) {
        if (!dialog.answer.isCompleted) {
          dialog.answer.complete(const DialogCancelled());
        }
      }
    });

    test('a dialog belongs to the window of the view that asked', () async {
      final answer = dialogs.show(1, _open());
      expect(host.log, ['start 101']);
      host.dialogs.single.answer.complete(const DialogChosen(['x']));
      expect(await answer, isA<DialogChosen>());
      expect(host.log, ['start 101', 'unwatch 101']);
    });

    test('no window, no dialog: refused', () async {
      expect(await dialogs.show(7, _open()), isA<DialogRefused>());
      expect(await dialogs.show(null, _open()), isA<DialogRefused>());
      expect(host.log, isEmpty);
    });

    test('a window has one dialog at a time', () async {
      final first = dialogs.show(0, _open());
      expect(await dialogs.show(0, _save('a.txt')), isA<DialogRefused>());
      expect(host.dialogs, hasLength(1));
      host.dialogs.single.answer.complete(const DialogCancelled());
      await first;
      unawaited(dialogs.show(0, _open()));
      expect(host.dialogs, hasLength(2));
      host.dialogs.last.answer.complete(const DialogCancelled());
    });

    test('two windows have a dialog each, answered in any order', () async {
      final main = dialogs.show(0, _open());
      final second = dialogs.show(1, _open());
      host.dialogs.first.answer.complete(const DialogChosen(['main']));
      expect((await main as DialogChosen).paths, ['main']);
      host.dialogs.last.answer.complete(const DialogChosen(['second']));
      expect((await second as DialogChosen).paths, ['second']);
    });

    // The main window made in Dart, of view 0.
    MainKeeper mainWindow({bool startShown = true}) {
      mainShowForTesting = const NoMainShow();
      var isMinimized = false;
      final keeper = MainKeeper(
        view: 0,
        isMinimized: () => isMinimized,
        minimizeWindow: () => isMinimized = true,
        startShown: startShown,
      );
      addTearDown(() {
        keeper.dispose();
        mainShowForTesting = null;
        appLife.reachable.value = null;
      });
      return keeper;
    }

    for (final reachable in [false, true]) {
      // Hidden where the person can get the window back without it, and minimised for that where they cannot.
      test(
        'hiding the main window cancels the dialog over it, and it asks for '
        'none until it is back (${reachable ? 'hidden' : 'minimised'})',
        () async {
          final keeper = mainWindow();
          appLife.reachable.value = reachable;
          final main = dialogs.show(0, _open());
          final second = dialogs.show(1, _open());
          host.log.clear();
          keeper.hide();
          expect(host.log, ['cancel 100']);
          expect(await main, isA<DialogCancelled>());
          expect(await dialogs.show(0, _open()), isA<DialogRefused>());
          expect(host.dialogs, hasLength(2));
          host.dialogs.last.answer.complete(const DialogCancelled());
          await second;

          keeper.show();
          unawaited(dialogs.show(0, _open()));
          expect(host.dialogs, hasLength(3));
          host.dialogs.last.answer.complete(const DialogCancelled());
        },
      );
    }

    for (final reachable in [false, true]) {
      test('a minimise by the person that hides the main window cancels the dialog '
          'over it (${reachable ? 'hidden' : 'minimised'})', () async {
        final keeper = mainWindow();
        appLife.reachable.value = reachable;
        final main = dialogs.show(0, _open());
        host.log.clear();
        keeper
          ..minimizeHides = true
          ..minimizeWindow()
          ..minimizedByPerson();
        expect(host.log, ['cancel 100']);
        expect(await main, isA<DialogCancelled>());
        expect(await dialogs.show(0, _open()), isA<DialogRefused>());
        keeper.show();
      });
    }

    test('minimising the main window leaves its dialog', () async {
      final keeper = mainWindow();
      final main = dialogs.show(0, _open());
      host.log.clear();
      keeper.minimize();
      expect(host.log, isEmpty);
      host.dialogs.single.answer.complete(const DialogCancelled());
      await main;
    });

    test('a main window that has not been on the screen asks for no dialog, '
        'and once the person has it back it does', () async {
      final keeper = mainWindow(startShown: false);
      expect(await dialogs.show(0, _open()), isA<DialogRefused>());
      expect(host.dialogs, isEmpty);
      unawaited(dialogs.show(1, _open()));
      expect(host.dialogs, hasLength(1), reason: 'another window');
      host.dialogs.single.answer.complete(const DialogCancelled());
      keeper.show();
      unawaited(dialogs.show(0, _open()));
      expect(host.dialogs, hasLength(2));
      host.dialogs.last.answer.complete(const DialogCancelled());
    });

    test('a window that goes takes its own dialog with it', () async {
      final main = dialogs.show(0, _open());
      final second = dialogs.show(1, _open());
      host.ends[101]!();
      expect(await second, isA<DialogCancelled>());
      expect(host.log, isNot(contains('cancel now 100')));
      host.dialogs.first.answer.complete(const DialogCancelled());
      await main;
      expect(host.ends, isEmpty);
    });

    test(
      'an app ending at once closes every dialog before it goes on',
      () async {
        final main = dialogs.show(0, _open());
        final second = dialogs.show(1, _open());
        appEnd.settleAtOnce();
        expect(host.log, containsAll(['cancel now 100', 'cancel now 101']));
        expect(host.log, isNot(contains('end process')));
        await Future.wait([main, second]);
        host.log.clear();
        appEnd.settleAtOnce();
        expect(host.log, isEmpty, reason: 'nothing is left to close');
      },
    );

    // The engine does not finish ending while a dialog's isolate is inside `Show`.
    test('an engine ending with a dialog that does not go ends the process, '
        'after everything else that ends at once', () async {
      final main = dialogs.show(0, _open());
      final second = dialogs.show(1, _open());
      host.dialogs.first.silent = true;
      Future<void> other() async {}
      appEnd.add(other, atOnce: () => host.log.add('other work'));
      addTearDown(() => appEnd.remove(other));
      host.log.clear();
      // Not as the session ends, or a window goes: there is still work to be done then.
      appEnd.settleAtOnce();
      expect(host.log, ['cancel now 100', 'cancel now 101', 'other work']);
      appEnd.engineEnds();
      expect(host.log.skip(3), ['cancel now 100 again', 'end process']);
      host.dialogs.first.answer.complete(const DialogCancelled());
      await Future.wait([main, second]);
    });

    test(
      'a dialog given up on that has answered since ends no process',
      () async {
        final main = dialogs.show(0, _open());
        host.dialogs.single.silent = true;
        appEnd.settleAtOnce();
        host.dialogs.single.answer.complete(const DialogCancelled());
        await main;
        host.log.clear();
        appEnd.engineEnds();
        expect(host.log, isEmpty);
      },
    );

    test(
      "one that is only slow is asked again at the engine's end, and ends no "
      'process',
      () async {
        final main = dialogs.show(0, _open());
        host.dialogs.single.slow = true;
        appEnd.settleAtOnce();
        appEnd.engineEnds();
        expect(host.log, isNot(contains('end process')));
        expect(host.log.last, 'cancel now 100 again');
        await main;
      },
    );

    test(
      "one given up on as its window went is asked again at the engine's end, "
      'which ends the process if it stays',
      () async {
        final second = dialogs.show(1, _open());
        host.dialogs.single.silent = true;
        host.ends[101]!();
        host.log.clear();
        appEnd.engineEnds();
        expect(host.log, [
          'cancel now 101',
          'cancel now 101 again',
          'end process',
        ]);
        host.dialogs.single.answer.complete(const DialogCancelled());
        await second;
      },
    );

    test('a dialog opened after the others were closed at once is there at the '
        "engine's end too", () async {
      final main = dialogs.show(0, _open());
      host.dialogs.single.silent = true;
      appEnd.settleAtOnce();
      final second = dialogs.show(1, _open());
      host.dialogs.last.silent = true;
      host.dialogs.first.answer.complete(const DialogCancelled());
      await main;
      host.log.clear();
      appEnd.engineEnds();
      expect(
        host.log,
        containsAllInOrder(['cancel now 101 again', 'end process']),
      );
      host.dialogs.last.answer.complete(const DialogCancelled());
      await second;
    });

    testWidgets('a refused exit leaves the dialogs', (tester) async {
      final listener = AppLifecycleListener(
        onExitRequested: () async => AppExitResponse.cancel,
      );
      addTearDown(listener.dispose);
      final main = dialogs.show(0, _open());
      host.log.clear();
      AppExitResponse? answer;
      unawaited(
        tester.binding.handleRequestAppExit().then((it) => answer = it),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(answer, AppExitResponse.cancel);
      expect(host.log, isEmpty);
      host.dialogs.single.answer.complete(const DialogCancelled());
      await main;
    });

    test(
      'no dialog once the app is ending: its windows take no input',
      () async {
        appLife.stage.value = LifeStage.ending;
        addTearDown(() => appLife.stage.value = LifeStage.on);
        expect(await dialogs.show(0, _open()), isA<DialogRefused>());
        expect(host.dialogs, isEmpty);
      },
    );

    test(
      'a dialog that fails as the app ends does not call the end off',
      () async {
        final main = dialogs.show(0, _open());
        host.dialogs.single.failsAsItCloses = true;
        await appEnd.settle();
        expect(await main, isA<DialogRefused>());
      },
    );

    test(
      'a window that goes with a dialog that does not go ends nothing',
      () async {
        final second = dialogs.show(1, _open());
        host.dialogs.single.silent = true;
        host.ends[101]!();
        expect(host.log, isNot(contains('end process')));
        host.dialogs.single.answer.complete(const DialogCancelled());
        await second;
      },
    );

    test('an app ending in good order closes every dialog and waits', () async {
      final main = dialogs.show(0, _open());
      await appEnd.settle();
      expect(host.log, contains('cancel 100'));
      expect(await main, isA<DialogCancelled>());
    });

    test(
      'a thread that does not start is refused, and the window is free',
      () async {
        host.fails = StateError('no thread');
        expect(await dialogs.show(0, _open()), isA<DialogRefused>());
        host.fails = null;
        unawaited(dialogs.show(0, _open()));
        expect(host.dialogs, hasLength(1));
        host.dialogs.single.answer.complete(const DialogCancelled());
      },
    );
  });

  test('an open dialog begins where it was asked to', () {
    final calls = _Calls();
    runDialog(calls, const OpenAsk(multiple: false, start: 'C:/a'), 100);
    expect(calls.folder, r'C:\a');
  });

  group('pickFiles and saveFile over them', () {
    late Directory work;
    late _Host host;
    late BuildContext context;

    setUp(() {
      work = Directory.systemTemp.createTempSync('caney-dialogs-');
      host = _Host();
      fileDialogsForTesting = FileDialogs(host);
    });
    tearDown(() {
      fileDialogsForTesting = null;
      work.deleteSync(recursive: true);
    });

    Future<void> pumpContext(WidgetTester tester) async {
      await tester.pumpWidget(
        Builder(
          builder: (built) {
            context = built;
            return const SizedBox();
          },
        ),
      );
      host.windows = {View.of(context).viewId: 100};
    }

    // With the system's real time, which a dialog's answer needs. A wait nobody answers ends here: left to the test's own ten
    // minutes, `runAsync` stays unfinished and every test after it waits ten more.
    Future<void> real(WidgetTester tester, Future<void> Function() body) =>
        tester.runAsync(() => body().timeout(const Duration(seconds: 10)));

    testWidgets('pickFolder: where it starts, and its three answers', (
      tester,
    ) async {
      await pumpContext(tester);
      await real(tester, () async {
        final picked = pickFolder(context, start: r'C:\a');
        expect((host.dialogs.single.ask as FolderAsk).start, r'C:\a');
        expect(host.dialogs.single.owner, 100);
        host.dialogs.single.answer.complete(DialogChosen([work.path]));
        expect((await picked as PickedFolder).path, work.path);
        final cancelled = pickFolder(context);
        expect((host.dialogs.last.ask as FolderAsk).start, isNull);
        host.dialogs.last.answer.complete(const DialogCancelled());
        expect(await cancelled, isA<FolderCancelled>());
        final refused = pickFolder(context);
        host.dialogs.last.answer.complete(const DialogRefused('no'));
        expect(await refused, isA<FolderRefused>());
      });
    });

    testWidgets('pickNewFile: what it suggests, its three answers, and '
        'nothing written', (tester) async {
      await pumpContext(tester);
      await real(tester, () async {
        final picked = pickNewFile(context, name: 'notes.db', start: r'C:\a');
        final ask = host.dialogs.single.ask as SaveAsk;
        expect(ask.name, 'notes.db');
        expect(ask.start, r'C:\a');
        expect(host.dialogs.single.owner, 100);
        final target = '${work.path}/chosen.db';
        host.dialogs.single.answer.complete(DialogChosen([target]));
        expect((await picked as PickedNewFile).path, target);
        expect(work.listSync(), isEmpty);
        final cancelled = pickNewFile(context);
        expect((host.dialogs.last.ask as SaveAsk).name, isNull);
        host.dialogs.last.answer.complete(const DialogCancelled());
        expect(await cancelled, isA<NewFileCancelled>());
        final refused = pickNewFile(context);
        host.dialogs.last.answer.complete(const DialogRefused('no'));
        expect(await refused, isA<NewFileRefused>());
      });
    });

    testWidgets('a window has one dialog at a time, of any of the four', (
      tester,
    ) async {
      await pumpContext(tester);
      await real(tester, () async {
        final files = pickFiles(context);
        expect(await pickFolder(context), isA<FolderRefused>());
        host.dialogs.single.answer.complete(const DialogCancelled());
        await files;
        final folder = pickFolder(context);
        expect(await pickFiles(context), isA<PickRefused>());
        expect(
          await saveFile(context, name: 'a.txt', bytes: Uint8List(0)),
          isA<SaveRefused>(),
        );
        expect(await pickNewFile(context), isA<NewFileRefused>());
        host.dialogs.last.answer.complete(const DialogCancelled());
        expect(await folder, isA<FolderCancelled>());
      });
    });

    testWidgets('pickExistingOrNewFile: It is there opens at the start, and '
        'with a dialog open in the window nothing is asked', (tester) async {
      late BuildContext inside;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (built) {
              inside = built;
              return const SizedBox();
            },
          ),
        ),
      );
      host.windows = {View.of(inside).viewId: 100};

      NewFileAnswer? first;
      unawaited(
        pickExistingOrNewFile(
          inside,
          start: r'C:\a',
        ).then((answer) => first = answer),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('It is there'));
      await tester.pumpAndSettle();
      final ask = host.dialogs.single.ask as OpenAsk;
      expect(ask.multiple, isFalse);
      expect(ask.start, r'C:\a');

      NewFileAnswer? second;
      unawaited(
        pickExistingOrNewFile(inside).then((answer) => second = answer),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ShellDialog), findsNothing);
      expect(second, isA<NewFileRefused>());
      expect(host.dialogs, hasLength(1));

      host.dialogs.single.answer.complete(const DialogCancelled());
      await tester.pumpAndSettle();
      expect(first, isA<NewFileCancelled>());

      // A dialog of another call in the window: no question either.
      final folder = pickFolder(inside);
      NewFileAnswer? third;
      unawaited(pickExistingOrNewFile(inside).then((answer) => third = answer));
      await tester.pumpAndSettle();
      expect(find.byType(ShellDialog), findsNothing);
      expect(third, isA<NewFileRefused>());
      host.dialogs.last.answer.complete(const DialogCancelled());
      expect(await folder, isA<FolderCancelled>());
    });

    testWidgets('pickFiles: the filter and how many, and the files chosen', (
      tester,
    ) async {
      await pumpContext(tester);
      final file = File('${work.path}/Ñandú.txt')..writeAsStringSync('a note');
      await real(tester, () async {
        final answer = pickFiles(context, accept: ['.PDF', 'text/plain']);
        final ask = host.dialogs.single.ask as OpenAsk;
        expect(ask.multiple, isTrue);
        expect(ask.extensions, ['pdf', 'txt']);
        expect(host.dialogs.single.owner, 100);
        host.dialogs.single.answer.complete(DialogChosen([file.path]));
        final files = (await answer as PickedFiles).files;
        expect(files.single.name, 'Ñandú.txt');
        expect(files.single.size, 6);
        expect(files.single.path, file.path);
      });
    });

    testWidgets('pickFiles: cancelled and refused are told apart', (
      tester,
    ) async {
      await pumpContext(tester);
      await real(tester, () async {
        final cancelled = pickFiles(context, multiple: false);
        expect((host.dialogs.single.ask as OpenAsk).multiple, isFalse);
        host.dialogs.single.answer.complete(const DialogCancelled());
        expect(await cancelled, isA<PickCancelled>());
        final refused = pickFiles(context);
        host.dialogs.last.answer.complete(const DialogRefused('0x80004005'));
        expect(await refused, isA<PickRefused>());
        host.windows = {};
        expect(await pickFiles(context), isA<PickRefused>());
      });
    });

    testWidgets('saveFile: writes where the person chose, and nothing when '
        'there is no choice', (tester) async {
      await pumpContext(tester);
      Future<SaveAnswer> save() => saveFile(
        context,
        name: 'report.txt',
        bytes: Uint8List.fromList('the report'.codeUnits),
      );
      await real(tester, () async {
        final saved = save();
        expect((host.dialogs.single.ask as SaveAsk).name, 'report.txt');
        final target = '${work.path}/chosen.txt';
        host.dialogs.single.answer.complete(DialogChosen([target]));
        expect((await saved as Saved).path, target);
        expect(File(target).readAsStringSync(), 'the report');
        File(target).deleteSync();
        final cancelled = save();
        host.dialogs.last.answer.complete(const DialogCancelled());
        expect(await cancelled, isA<SaveCancelled>());
        final refused = save();
        host.dialogs.last.answer.complete(const DialogRefused('no'));
        expect(await refused, isA<SaveRefused>());
        expect(work.listSync(), isEmpty);
      });
    });
  });
}
