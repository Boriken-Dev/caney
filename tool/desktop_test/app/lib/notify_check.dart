// The checks of notices the app runs on itself when CANEY_DESKTOP_NOTIFY names a folder (`tool/desktop_test/notify.ps1` runs it).
//
// Each toast is silent, titled "caney test", under an application id of the check's own (CANEY_DESKTOP_NOTIFY_ID), and taken away
// at once. What Windows holds is read back from its own history (`ToastNotificationHistory.GetHistoryWithId`), and the registry
// with `reg query`. For the click the app minimizes its main window, shows one toast, writes `click-ready.txt` and waits for
// `notify.ps1` to invoke the toast through UI Automation (no pointer, no key); where it cannot (a locked session draws no
// toast), the click is made as Windows makes it, through the delegate's proxy from a thread of the MTA, and a NOTE says so.
// Each result is a line of `results.txt`: `PASS name`, `FAIL name: why` or `NOTE text`; `DONE` ends it and the app exits.
import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:ui' as ui;

// ignore_for_file: implementation_imports
import 'package:caney/notify.dart';
import 'package:caney/src/notify/win32_toasts.dart';
import 'package:caney/src/notify/windows_notifier.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;

final _user32 = DynamicLibrary.open('user32.dll');
final _isIconic = _user32
    .lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>(
      'IsIconic',
    );
final _showWindow = _user32
    .lookupFunction<
      Int32 Function(Pointer<Void>, Int32),
      int Function(Pointer<Void>, int)
    >('ShowWindow');
final _foreground = _user32
    .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
      'GetForegroundWindow',
    );
final _topLevelOf = DynamicLibrary.open('flutter_windows.dll')
    .lookupFunction<
      Pointer<Void> Function(Int64, Int64),
      Pointer<Void> Function(int, int)
    >('InternalFlutterWindows_WindowManager_GetTopLevelWindowHandle');

late File _results;
var _failed = 0;

void _line(String text) =>
    _results.writeAsStringSync('$text\n', mode: FileMode.append, flush: true);

void _check(String name, bool ok, [String why = '']) {
  if (!ok) _failed++;
  _line(ok ? 'PASS $name' : 'FAIL $name: $why');
}

bool _keyThere(String key) =>
    Process.runSync('reg', ['query', 'HKCU\\$key']).exitCode == 0;

Future<bool> _until(bool Function() done, Duration within) async {
  final end = DateTime.now().add(within);
  while (!done()) {
    if (DateTime.now().isAfter(end)) return false;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return true;
}

/// Runs the checks and exits.
Future<void> runNotifyChecks(String folder) async {
  _results = File('$folder\\results.txt');
  await WidgetsBinding.instance.endOfFrame;
  final appId =
      Platform.environment['CANEY_DESKTOP_NOTIFY_ID'] ??
      'caney.test.desktop-check';
  final toasts = Win32Toasts.instance;
  List<String> history() => [
    for (final toast in toasts.history(appId)) '${toast.group}/${toast.tag}',
  ];
  try {
    _check(
      'the id is not registered before the check',
      !_keyThere(appIdKey(appId)) && !_keyThere(appIdSettingsKey(appId)),
      'a key of $appId is there already',
    );
    final notifier = WindowsNotifier(
      toasts,
      appName: 'caney test',
      appId: appId,
    );
    _check(
      'leave is given before any show',
      notifier.leave.value == NotifyLeave.given,
      '${notifier.leave.value} ${toasts.unavailable}',
    );
    _check('ask answers given', await notifier.ask() == NotifyLeave.given);
    _check(
      'reading leave and asking write nothing',
      !_keyThere(appIdKey(appId)) && !_keyThere(appIdSettingsKey(appId)),
    );

    const first = AppNotice(
      id: 'one',
      title: 'caney test',
      body: 'first',
      silent: true,
    );
    _check('show', await notifier.show(first), '${notifier.lastProblem}');
    _check(
      'the id is registered by the first show',
      _keyThere(appIdKey(appId)),
    );
    _check(
      'the history holds the toast',
      history().toString() == '[caney/one]',
      '${history()}',
    );
    _check(
      'the same id replaces it',
      await notifier.show(
            const AppNotice(
              id: 'one',
              title: 'caney test',
              body: 'second',
              silent: true,
            ),
          ) &&
          history().toString() == '[caney/one]',
      '${history()} ${notifier.lastProblem}',
    );
    _check(
      'text of any kind is shown',
      await notifier.show(
        const AppNotice(
          id: 'two',
          title: 'caney test <&>"\'',
          body: 'a\u0001b\uD800c]]>',
          silent: true,
        ),
      ),
      '${notifier.lastProblem}',
    );
    _check(
      'the history holds both',
      (history()..sort()).toString() == '[caney/one, caney/two]',
      '${history()}',
    );
    notifier.withdraw('two');
    notifier.withdraw('one');
    _check(
      'withdraw takes each away',
      await _until(() => history().isEmpty, const Duration(seconds: 5)),
      '${history()}',
    );

    // The click, while the main window is minimized.
    final engine = ui.PlatformDispatcher.instance.engineId!;
    final window = _topLevelOf(engine, 0);
    _showWindow(window, 6); // SW_MINIMIZE
    await _until(() => _isIconic(window) != 0, const Duration(seconds: 5));
    _check('the main window is minimized', _isIconic(window) != 0);
    final opened = <String>[];
    final listening = notifier.opened.listen(opened.add);
    _check(
      'show the toast to click',
      await notifier.show(
        const AppNotice(
          id: 'click',
          title: 'caney test',
          body: 'click',
          silent: true,
        ),
      ),
      '${notifier.lastProblem}',
    );
    File('$folder\\click-ready.txt').writeAsStringSync('ready');
    final byPerson = await _until(
      () => opened.isNotEmpty || File('$folder\\click-done.txt').existsSync(),
      const Duration(seconds: 30),
    );
    final said = File('$folder\\click-done.txt').existsSync()
        ? File('$folder\\click-done.txt').readAsStringSync().trim()
        : 'no answer from notify.ps1';
    await _until(() => opened.isNotEmpty, const Duration(seconds: 5));
    if (byPerson && opened.isNotEmpty) {
      _line('NOTE the click came from Windows: $said');
    } else {
      _line(
        'NOTE Windows raised no click ($said): the click is made through the delegate\'s proxy from a thread of the MTA',
      );
      // ignore: invalid_use_of_visible_for_testing_member
      final answered = await toasts.activateFromMta();
      _check('the proxy answers S_OK', answered == 1, '$answered');
    }
    await _until(() => opened.isNotEmpty, const Duration(seconds: 5));
    _check(
      'opened gives the id once',
      opened.toString() == '[click]',
      '$opened',
    );
    _check(
      'the main window is restored before the id is given',
      _isIconic(window) == 0,
    );
    _line(
      'NOTE the main window ${_foreground() == window ? 'is' : 'is not'} the foreground window',
    );
    await listening.cancel();
    notifier.withdraw('click');

    await notifier.show(
      const AppNotice(id: 'left', title: 'caney test', silent: true),
    );
    notifier.dispose();
    _check(
      'dispose takes away what it showed',
      await _until(() => history().isEmpty, const Duration(seconds: 5)),
      '${history()}',
    );
    _check(
      'Windows keeps a record of the id once it has shown a toast',
      _keyThere(appIdSettingsKey(appId)),
    );
    AppNotifier.forget(appName: 'caney test', appId: appId);
    _check(
      'forget removes the key and Windows\' record',
      !_keyThere(appIdKey(appId)) && !_keyThere(appIdSettingsKey(appId)),
    );
  } catch (error, stack) {
    _check('the checks ran to the end', false, '$error\n$stack');
  }
  _line('DONE $_failed failed');
  exit(0);
}
