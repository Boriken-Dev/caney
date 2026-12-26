// The thread of the Windows tray with a stand-in for the taskbar: nothing is put in the tray, no menu opens and no window comes to the front.
@TestOn('windows')
library;

import 'dart:async';
import 'dart:ffi' hide Size;
import 'dart:isolate';
import 'dart:typed_data';

import 'package:caney/src/tray/tray.dart';
import 'package:caney/src/tray/tray_system.dart';
import 'package:caney/src/tray/win32_tray.dart';
import 'package:caney/src/tray/win32_tray_thread.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final _user32 = DynamicLibrary.open('user32.dll');
final _alloc = DynamicLibrary.open('ole32.dll')
    .lookupFunction<
      Pointer<Uint16> Function(IntPtr),
      Pointer<Uint16> Function(int)
    >('CoTaskMemAlloc');
final _post = _user32
    .lookupFunction<
      Int32 Function(IntPtr, Uint32, UintPtr, IntPtr),
      int Function(int, int, int, int)
    >('PostMessageW');
final _send = _user32
    .lookupFunction<
      IntPtr Function(IntPtr, Uint32, UintPtr, IntPtr),
      int Function(int, int, int, int)
    >('SendMessageW');
final _isWindow = _user32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsWindow');
final _isVisible = _user32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
      'IsWindowVisible',
    );
final _register = _user32
    .lookupFunction<
      Uint32 Function(Pointer<Uint16>),
      int Function(Pointer<Uint16>)
    >('RegisterWindowMessageW');

final _kernel32 = DynamicLibrary.open('kernel32.dll');
final _event = _kernel32
    .lookupFunction<
      IntPtr Function(IntPtr, Int32, Int32, IntPtr),
      int Function(int, int, int, int)
    >('CreateEventW');
final _set = _kernel32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('SetEvent');
final _reset = _kernel32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('ResetEvent');
final _waitFor = _kernel32
    .lookupFunction<Uint32 Function(IntPtr, Uint32), int Function(int, int)>(
      'WaitForSingleObject',
    );
final _peek = _user32
    .lookupFunction<
      Int32 Function(Pointer<Uint16>, IntPtr, Uint32, Uint32, Uint32),
      int Function(Pointer<Uint16>, int, int, int, int)
    >('PeekMessageW');
final _isMenu = _user32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsMenu');

int _taskbarCreated() {
  const name = 'TaskbarCreated';
  final text = _alloc((name.length + 1) * 2);
  text.asTypedList(name.length + 1)
    ..setAll(0, name.codeUnits)
    ..[name.length] = 0;
  return _register(text);
}

// What the taskbar does, in the thread's isolate: [refuse] calls to add are refused, [line] is what the person chooses.
// While the event [gone] is set there is none.
TrayShell _taskbar(
  SendPort said, {
  int refuse = 0,
  int line = 0,
  int gone = 0,
  int holds = 0,
}) {
  var left = refuse;
  bool isGone() => gone != 0 && _waitFor(gone, 0) == 0;
  return (
    notify: (message, address) {
      final data = Pointer<TrayIconData>.fromAddress(address).ref;
      final tooltip = String.fromCharCodes([
        for (var i = 0; i < 128 && data.tooltip[i] != 0; i++) data.tooltip[i],
      ]);
      final refused = message < trayDelete && (left > 0 || isGone());
      if (refused && message == trayAdd && left > 0) left--;
      said.send((
        message,
        tooltip,
        data.icon.address != 0,
        data.bytes,
        data.window.address,
      ));
      return !refused;
    },
    taskbar: () => !isGone(),
    popup: (menu, x, y, window) {
      said.send(('popup', x, y));
      // An open menu takes the thread's messages meanwhile.
      final message = _alloc(48);
      while (holds != 0 && _waitFor(holds, 10) != 0) {
        _peek(message, 0, 0, 0, 1);
      }
      return line;
    },
    toFront: (window) => said.send(('front', window)),
    pause: (failures) => const Duration(milliseconds: 20),
    patience: Duration(milliseconds: refuse > 5 ? 50 : 5000),
  );
}

final class _Host implements TrayHost {
  _Host({this.opens = true});

  @override
  final bool opens;
  final told = <String>[];
  Completer<void>? ending;
  List<TrayLine> lines = const [
    TrayLine(
      id: 7,
      label: 'Open & go',
      divider: false,
      checked: null,
      enabled: true,
      children: null,
    ),
    TrayLine(
      id: 8,
      label: '',
      divider: true,
      checked: null,
      enabled: false,
      children: null,
    ),
    TrayLine(
      id: 9,
      label: 'More',
      divider: false,
      checked: null,
      enabled: true,
      children: [
        TrayLine(
          id: 10,
          label: 'About',
          divider: false,
          checked: true,
          enabled: true,
          children: null,
        ),
      ],
    ),
  ];

  @override
  void changed(TrayState state) => told.add(state.name);
  @override
  void opened({String? token}) => told.add('opened');
  @override
  List<TrayLine> menu() => lines;
  @override
  void chosen(int id, {String? token}) => told.add('chosen $id');
  @override
  Future<void> sessionEnds() async {
    told.add('ends');
    await ending?.future;
    told.add('settled');
  }
}

void _paint(Canvas canvas, Size size, Brightness bar) =>
    canvas.drawRect(Offset.zero & size, Paint());

Future<void> _until(bool Function() held) async {
  final end = DateTime.now().add(const Duration(seconds: 8));
  while (!held() && DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(held(), isTrue);
}

void main() {
  late ReceivePort port;
  late List<Object?> said;
  setUp(() {
    said = [];
    port = ReceivePort()..listen(said.add);
  });
  tearDown(() => port.close());

  List<int> calls() => [
    for (final line in said)
      if (line case (final int message, String _, bool _, int _, int _))
        message,
  ];
  int window() => said
      .whereType<(int, String, bool, int, int)>()
      .map((line) => line.$5)
      .last;

  Future<(Win32Tray, TrayState)> start(
    _Host host, {
    int refuse = 0,
    int line = 0,
    int gone = 0,
    int holds = 0,
    TrayLook look = const TrayLook(tooltip: 'App', paint: _paint),
  }) async {
    final tray = Win32Tray(
      shell: _taskbar(
        port.sendPort,
        refuse: refuse,
        line: line,
        gone: gone,
        holds: holds,
      ),
    );
    final state = await tray.start(host, look);
    return (tray, state);
  }

  void icon(int event, [int x = 0, int y = 0]) => _post(
    window(),
    trayCallback,
    (x & 0xFFFF) | (y & 0xFFFF) << 16,
    event | 1 << 16,
  );

  test('the icon is added with its tooltip, changed, and taken away', () async {
    final host = _Host();
    final (tray, state) = await start(host);
    expect(state, TrayState.shown);
    // NIM_ADD, NIM_SETVERSION; the size is of NOTIFYICONDATAW on 64 bits.
    expect(calls(), [trayAdd, 4]);
    expect(said.first, (trayAdd, 'App', true, 976, window()));
    expect(_isVisible(window()), 0);
    tray.update(TrayLook(tooltip: 'x' * 200, paint: _paint));
    await _until(() => calls().contains(trayModify));
    expect(said.whereType<(int, String, bool, int, int)>().last.$2, 'x' * 127);
    final helper = window();
    await tray.stop();
    expect(calls().last, trayDelete);
    expect(_isWindow(helper), 0);
  });

  test('a taskbar that is not there yet is asked again', () async {
    final host = _Host();
    final (tray, state) = await start(host, refuse: 2);
    expect(state, TrayState.shown);
    await tray.stop();
  });

  test('one that stays away is told, and its coming too', () async {
    final host = _Host();
    final (tray, state) = await start(host, refuse: 20);
    expect(state, TrayState.noTray);
    await _until(() => host.told.contains('shown'));
    expect(host.told, ['shown']);
    await tray.stop();
  });

  test('a new taskbar gets the icon again, unasked', () async {
    final host = _Host();
    final (tray, _) = await start(host);
    said.removeWhere(
      (line) => line is (int, String, bool, int, int) && line.$1 == 4,
    );
    _post(window(), _taskbarCreated(), 0, 0);
    await _until(() => calls().where((call) => call == trayAdd).length == 2);
    expect(host.told, isEmpty);
    await tray.stop();
  });

  test('a taskbar that goes is told, and one that comes', () async {
    final gone = _event(0, 1, 0, 0);
    final host = _Host();
    final since = Stopwatch()..start();
    final (tray, state) = await start(host, gone: gone);
    expect(state, TrayState.shown);
    _set(gone);
    // Nothing is asked of the icon meanwhile.
    await _until(() => host.told.isNotEmpty);
    expect(host.told, ['noTray']);
    // The five seconds that a first icon may take are not waited for.
    expect(since.elapsed, lessThan(const Duration(seconds: 4)));
    _reset(gone);
    await _until(() => host.told.length == 2);
    expect(host.told, ['noTray', 'shown']);
    await tray.stop();
  });

  testWidgets('a first picture that fails is made good by the next', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final host = _Host();
      final (tray, state) = await start(
        host,
        look: TrayLook(tooltip: 'Bad', paint: (_, _, _) => throw 'bad'),
      );
      expect(tester.takeException(), 'bad');
      expect(state, TrayState.noTray);
      tray.update(const TrayLook(tooltip: 'App', paint: _paint));
      await _until(() => host.told.isNotEmpty);
      expect(host.told, ['shown']);
      await tray.stop();
    });
  });

  test(
    'of menus that come together the last one opens, and none is left',
    () async {
      final told = <TrayEvent>[];
      final holds = _event(0, 1, 0, 0);
      final thread = (await startTrayThread(
        told.add,
        opens: true,
        shell: _taskbar(port.sendPort, holds: holds, line: 1),
      ))!;
      final menus = [
        for (var i = 0; i < 4; i++) makeTrayMenu(_Host().lines).$1,
      ];
      for (final (serial, menu) in menus.take(3).indexed) {
        thread.menu(serial, menu);
      }
      List<(int, int)> closed() => [
        for (final event in told)
          if (event is TrayMenuClosed) (event.serial, event.line),
      ];
      await _until(() => said.contains(('popup', 0, 0)));
      expect(closed(), [(0, 0), (1, 0)]);
      // One more while it is open.
      thread.menu(3, menus[3]);
      await _until(() => closed().length == 3);
      _set(holds);
      await _until(() => closed().length == 4);
      expect(closed().toSet(), {(0, 0), (1, 0), (2, 1), (3, 0)});
      await thread.end();
      expect(menus.map(_isMenu), everyElement(0));
    },
  );

  test('a click opens, Enter once though it is told twice', () async {
    final host = _Host();
    final (tray, _) = await start(host);
    icon(0x400);
    await _until(() => host.told.length == 1);
    icon(0x401);
    icon(0x401);
    icon(0x200);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(host.told, ['opened', 'opened']);
    // The right to come to the front is taken with the click.
    expect(said, contains(('front', window())));
    await tray.stop();
  });

  test('the menu opens at the click, left of the first screen too', () async {
    final host = _Host();
    // The lines that can be chosen are counted from 1: the second is in the menu beside.
    final (tray, _) = await start(host, line: 2);
    icon(0x7B, -20, 900);
    await _until(() => host.told.isNotEmpty);
    expect(said, contains(('popup', -20, 900)));
    expect(host.told, ['chosen 10']);
    expect(calls(), isNot(contains(trayFocus)));
    await tray.stop();
  });

  test('without onOpen a click opens the menu; nothing chosen gives the keyboard back', () async {
    final host = _Host(opens: false);
    final (tray, _) = await start(host);
    icon(0x400, 5, 6);
    await _until(() => calls().contains(trayFocus));
    expect(said, contains(('popup', 5, 6)));
    expect(host.told, isEmpty);
    await tray.stop();
  });

  test('a menu with no lines does not open, and the next one does', () async {
    final host = _Host();
    final lines = host.lines;
    host.lines = const [];
    final (tray, _) = await start(host, line: 1);
    icon(0x7B);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(host.told, isEmpty);
    host.lines = lines;
    icon(0x7B);
    await _until(() => host.told.isNotEmpty);
    expect(host.told, ['chosen 7']);
    await tray.stop();
  });

  test('the end of the session waits for the last work', () async {
    final host = _Host()..ending = Completer();
    final (tray, _) = await start(host);
    final at = window();
    final answered = _endOf(at);
    await _until(() => host.told.contains('ends'));
    var over = false;
    unawaited(answered.whenComplete(() => over = true));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(over, isFalse);
    host.ending!.complete();
    await answered;
    expect(host.told, ['ends', 'settled']);
    await tray.stop();
  });

  test('a tooltip is not cut in the middle of a character', () {
    expect(trayTooltip('${'x' * 126}\u{1F600}'), 'x' * 126);
    expect(trayTooltip('${'x' * 125}\u{1F600}'), '${'x' * 125}\u{1F600}');
  });

  test('a label is shown as it is written', () {
    expect(trayLabel('R&D\tnow'), 'R&&D now');
  });

  test('an icon and a menu are made', () {
    final icon = makeTrayIcon((size: 16, pixels: Uint8List(16 * 16 * 4)));
    expect(icon, isNot(0));
    final (menu, ids) = makeTrayMenu(_Host().lines);
    expect(menu, isNot(0));
    expect(ids, [7, 10]);
    expect(trayIconSize(), greaterThanOrEqualTo(16));
    trayBar();
  });
}

// As the system does: from another thread, which waits for the answer.
Future<int> _endOf(int window) => Isolate.run(() => _send(window, 0x16, 1, 0));
