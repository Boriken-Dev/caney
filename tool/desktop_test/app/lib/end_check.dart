// How the app ends on Windows: `CANEY_DESKTOP_END` names a folder, where `end.txt` says in order what happened up to the last moment and
// `places.json` keeps where the windows were. `CANEY_DESKTOP_END_HOW` says how it ends (`end.ps1` runs each):
//
//   close       a person closes the main window (WM_CLOSE is posted to it)
//   quit        the app ends itself, `exitApplication(AppExitType.required)`
//   ask         the app asks for its end, `exitApplication(AppExitType.cancelable)`
//
// With `alone` beside it no second window is open, with `hidden` the main window is hidden first. A secret is on the clipboard meanwhile, for
// longer than the app lives, but for `CANEY_DESKTOP_END_SECRET=none`. `CANEY_DESKTOP_MAIN` is `runner` (the stock runner's window), `dart` (made in Dart, the runner makes none) or
// `stock` (made in Dart, beside the window the stock runner makes and never shows).
import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:caney/caney.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

typedef _FindC = IntPtr Function(Pointer<Uint16>, Pointer<Uint16>);
typedef _Find = int Function(Pointer<Uint16>, Pointer<Uint16>);
typedef _PostC = Int32 Function(IntPtr, Uint32, IntPtr, IntPtr);
typedef _Post = int Function(int, int, int, int);
typedef _ShowC = Int32 Function(IntPtr, Int32);
typedef _Show = int Function(int, int);

final _user32 = DynamicLibrary.open('user32.dll');
final _find = _user32.lookupFunction<_FindC, _Find>('FindWindowW');
final _post = _user32.lookupFunction<_PostC, _Post>('PostMessageW');
final _show = _user32.lookupFunction<_ShowC, _Show>('ShowWindow');
final _alloc = DynamicLibrary.open('ole32.dll')
    .lookupFunction<
      Pointer<Uint16> Function(IntPtr),
      Pointer<Uint16> Function(int)
    >('CoTaskMemAlloc');

// One title in a program that ends: what it takes is not given back.
int _windowNamed(String title) {
  final text = _alloc((title.length + 1) * 2);
  text.asTypedList(title.length + 1)
    ..setAll(0, title.codeUnits)
    ..[title.length] = 0;
  return _find(nullptr, text);
}

const _dartTitle = 'caney end main';

void runEndCheck(String folder, {required bool dartMain}) {
  final said = File('$folder/end.txt');
  void say(String what) =>
      said.writeAsStringSync('$what\n', mode: FileMode.append, flush: true);
  WindowsHost.run(
    _Main(say, dartMain ? _dartTitle : 'caney_desktop_test'),
    mainWindow: dartMain
        ? const MainWindow(size: Size(500, 400), title: _dartTitle)
        : null,
    places: WindowPlaces(
      fileLayoutStore('$folder/places.json'),
      onError: (error, _) => say('places: $error'),
    ),
  );
}

final class _Main extends StatefulWidget {
  const _Main(this.say, this.title);

  final void Function(String what) say;
  final String title;

  @override
  State<_Main> createState() => _MainState();
}

final class _MainState extends State<_Main> {
  late final AppLifecycleListener _asked;

  @override
  void initState() {
    super.initState();
    _asked = AppLifecycleListener(
      onExitRequested: () async {
        widget.say('the app was asked');
        return AppExitResponse.exit;
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void dispose() {
    _asked.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    Future<void> wait(int ms) =>
        Future<void>.delayed(Duration(milliseconds: ms));
    final [how, ...rest] = Platform.environment['CANEY_DESKTOP_END_HOW']!.split(
      ' ',
    );
    await wait(1000);
    if (!mounted) return;
    if (!rest.contains('alone')) {
      final second = AppWindows.of(context).open(
        WindowRequest(
          kind: 'second',
          title: 'caney end second',
          size: const Size(400, 300),
          builder: (_) => const ColoredBox(color: Color(0xFF602040)),
          onClosed: () => widget.say('the second window closed'),
        ),
      );
      widget.say(second == null ? 'FAIL no second window' : 'two windows');
      await wait(1200);
      // Just before the end: only the end itself can keep it.
      second?.setSize(const Size(440, 330));
    }
    if (!mounted) return;
    if (Platform.environment['CANEY_DESKTOP_END_SECRET'] != 'none') {
      final copied = await copySecret(
        context,
        () async => 'caney end secret',
        clearAfter: const Duration(minutes: 5),
      );
      widget.say(copied is SecretCopied ? 'copied' : 'FAIL $copied');
    }
    final main = _windowNamed(widget.title);
    if (main == 0) widget.say('FAIL no main window');
    if (rest.contains('hidden')) {
      _show(main, 0);
      await wait(300);
    }
    widget.say('ends');
    switch (how) {
      case 'close':
        _post(main, 0x0010, 0, 0);
      case 'quit':
        await ServicesBinding.instance.exitApplication(AppExitType.required);
      case 'ask':
        await ServicesBinding.instance.exitApplication(AppExitType.cancelable);
      default:
        widget.say('FAIL what is $how');
    }
  }

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(color: Color(0xFF204060));
}
