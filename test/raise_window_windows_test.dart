// Windows that are never shown: where they are among the others is Windows' own answer.
@TestOn('windows')
library;

import 'dart:ffi';

import 'package:caney/src/notify/win32_toasts.dart';
import 'package:caney/src/windows/app_life.dart';
import 'package:caney/src/windows/main_keeper.dart';
import 'package:caney/src/windows/main_show.dart';
import 'package:caney/src/windows/win32_raise.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a window is raised over another, and is not topmost after it', () {
    final app = _window();
    final other = _window();
    addTearDown(() => [app, other].forEach(_destroy));
    expect(_isOver(other, app), isTrue);
    raiseWindow(app);
    expect(_isOver(app, other), isTrue);
    expect(_isTopmost(app), isFalse);
  });

  test('one the app keeps topmost stays so', () {
    final app = _window(topmost: true);
    addTearDown(() => _destroy(app));
    raiseWindow(app);
    expect(_isTopmost(app), isTrue);
  });

  test(
    'a topmost dialog of the window, or of a dialog of its, stays topmost and '
    'nothing is moved',
    () {
      final app = _window();
      final dialog = _window(owner: app);
      final inner = _window(topmost: true, owner: dialog);
      final other = _window();
      addTearDown(() => [other, app].forEach(_destroy));
      raiseWindow(app);
      expect([app, dialog, inner].map(_isTopmost), [false, false, true]);
      expect(_isOver(other, app), isTrue);
    },
  );

  test('another window\'s topmost dialog keeps nothing from being raised', () {
    final app = _window();
    final other = _window();
    final dialog = _window(topmost: true, owner: other);
    addTearDown(() => [app, other].forEach(_destroy));
    raiseWindow(app);
    expect(_isOver(app, other), isTrue);
    expect(_isTopmost(dialog), isTrue);
  });

  group('with Windows\' answers', () {
    late _Answers windows;
    late int main;

    setUp(() {
      windows = _Answers();
      main = 7;
      final toasts = Win32Toasts.instance;
      final (calls, window) = (raiseCalls, toasts.clickedWindow);
      toasts.clickedWindow = () => main;
      raiseCalls = windows;
      addTearDown(() {
        raiseCalls = calls;
        toasts.clickedWindow = window;
      });
    });

    void click() => Win32Toasts.instance.bringToFront();
    const raised = ['foreground 7', 'over 7', 'under 7'];

    test('a click whose window is refused the front raises it', () {
      click();
      expect(windows.done, raised);
    });

    test('one that is given the front is not raised', () {
      windows.givesFront = true;
      click();
      expect(windows.done, ['foreground 7']);
    });

    test('a minimized one is brought back first', () {
      windows.minimized = true;
      click();
      expect(windows.done, ['restore 7', ...raised]);
    });

    test('no window in front counts as Windows\' own', () {
      windows.front = [null, null];
      click();
      expect(windows.done, raised);
    });

    test('a person who has gone on is left alone, before the click is heard or '
        'as it is', () {
      const notice = 'Windows.UI.Core.CoreWindow';
      for (final front in [
        ['Notepad', 'Notepad'],
        ['Notepad', notice],
        ['Notepad', null],
        [notice, 'CabinetWClass'],
      ]) {
        windows
          ..front = front
          ..done.clear();
        click();
        expect(windows.done, ['foreground 7'], reason: '$front');
      }
    });

    test('a hidden window is not touched, nor none', () {
      windows.visible = false;
      click();
      windows.visible = true;
      main = 0;
      click();
      expect(windows.done, isEmpty);
    });

    test('a main window that is away comes back by its keeper before it is '
        'raised, and not once the app ends', () {
      mainShowForTesting = _Show(windows.done);
      final keeper = MainKeeper(
        view: 7,
        isMinimized: () => false,
        minimizeWindow: () {},
        startShown: false,
      );
      addTearDown(() {
        keeper.dispose();
        mainShowForTesting = null;
        appLife.stage.value = LifeStage.on;
      });
      appLife.stage.value = LifeStage.ending;
      main = 0;
      click();
      expect(windows.done, isEmpty);
      appLife.stage.value = LifeStage.on;
      main = 7;
      click();
      expect(windows.done, ['show', ...raised]);
      expect(keeper.shown.value, isTrue);
    });

    test('a window that did not go under the topmost ones again is put there '
        'once more', () {
      windows.fails = {'under'};
      click();
      expect(windows.done, [...raised, 'under 7']);
    });

    test('one that could not be put over them is left', () {
      windows.fails = {'over'};
      click();
      expect(windows.done, ['foreground 7', 'over 7']);
    });
  });
}

/// Windows' answers, and what it was told.
final class _Answers implements RaiseCalls {
  final done = <String>[];
  bool visible = true, minimized = false, givesFront = false;

  /// The class in front as the click is heard, and after the front was asked for.
  List<String?> front = List.filled(2, 'Windows.UI.Core.CoreWindow');

  /// The placings that fail, each time.
  Set<String> fails = {};

  @override
  bool isVisible(int window) => visible;

  @override
  bool isMinimized(int window) => minimized;

  @override
  void restore(int window) => done.add('restore $window');

  @override
  bool setForeground(int window) {
    done.add('foreground $window');
    return givesFront;
  }

  @override
  String? frontClass() => front[done.contains('foreground 7') ? 1 : 0];

  @override
  bool isTopmost(int window) => false;

  @override
  bool ownsTopmost(int window) => false;

  @override
  bool place(int window, {required bool topmost}) {
    final how = topmost ? 'over' : 'under';
    done.add('$how $window');
    return !fails.contains(how);
  }
}

final _user32 = DynamicLibrary.open('user32.dll');
final _destroy = _user32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('DestroyWindow');
final _next = _user32
    .lookupFunction<IntPtr Function(IntPtr, Uint32), int Function(int, int)>(
      'GetWindow',
    );
final _style = _user32
    .lookupFunction<IntPtr Function(IntPtr, Int32), int Function(int, int)>(
      'GetWindowLongPtrW',
    );
const _exTopmost = 0x8;

bool _isTopmost(int window) => _style(window, -20) & _exTopmost != 0;

bool _isOver(int above, int below) {
  // GW_HWNDNEXT: the next one down.
  for (var at = _next(above, 2); at != 0; at = _next(at, 2)) {
    if (at == below) return true;
  }
  return false;
}

// A popup of the system's class STATIC, without WS_VISIBLE.
int _window({bool topmost = false, int owner = 0}) {
  final kind = DynamicLibrary.open('ole32.dll')
      .lookupFunction<
        Pointer<Void> Function(IntPtr),
        Pointer<Void> Function(int)
      >('CoTaskMemAlloc')(14)
      .cast<Uint16>();
  kind.asTypedList(7).setAll(0, [...'STATIC'.codeUnits, 0]);
  final made =
      _user32.lookupFunction<
        IntPtr Function(
          Uint32,
          Pointer<Uint16>,
          Pointer<Uint16>,
          Uint32,
          Int32,
          Int32,
          Int32,
          Int32,
          IntPtr,
          IntPtr,
          IntPtr,
          IntPtr,
        ),
        int Function(
          int,
          Pointer<Uint16>,
          Pointer<Uint16>,
          int,
          int,
          int,
          int,
          int,
          int,
          int,
          int,
          int,
        )
      >('CreateWindowExW')(
        topmost ? _exTopmost : 0,
        kind,
        kind,
        0x80000000,
        0,
        0,
        10,
        10,
        owner,
        0,
        0,
        0,
      );
  expect(made, isNot(0));
  return made;
}

final class _Show implements MainShow {
  _Show(this.log);

  final List<String> log;

  @override
  void show(int view, {required bool minimized}) => log.add('show');

  @override
  bool isMinimizedByPerson(int view) => false;

  @override
  bool get unminimizesToHide => false;

  @override
  Object? noSuchMethod(Invocation invocation) => null;
}
