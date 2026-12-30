// PictureFrame: a picture that fills the window, controls that go by themselves, lists over it, and one Back.
import 'dart:async';

import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:caney/sign_in.dart' show contrastRatio;
import 'package:caney/src/shell/open_menus.dart'
    show unwatchMenuBack, watchMenuBack;
import 'package:caney/testing.dart' show walkWithArrows;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _window = Size(800, 600);
const _middle = Offset(400, 300);
const _picture = ColoredBox(color: Colors.green, child: SizedBox.expand());
const _remote = ShellReach(steering: Steering.arrows);

/// What the buttons of a test's controls and lists were pressed for, oldest first.
final _pressed = <String>[];

Widget _button(String words, [VoidCallback? also]) => TextButton(
  onPressed: () {
    _pressed.add(words);
    also?.call();
  },
  child: Text(words),
);

/// The app's part of a test: what it gives a frame, which it may change while the frame is shown.
class _App {
  _App({
    this.picture = _picture,
    this.ground,
    Widget? top,
    Widget? bottom,
    this.lists = const {},
    this.onKey,
    this.child,
    this.tapArea,
    this.start,
    this.hideAfter = const Duration(seconds: 4),
    this.hideWhileFocused = false,
  }) : top =
           top ??
           SizedBox(height: 48, child: Row(children: [_button('Leave')])),
       bottom =
           bottom ??
           SizedBox(
             height: 48,
             child: Row(
               children: [
                 _button('Play'),
                 _button('Channels', () => layers.open('channels')),
               ],
             ),
           );

  static late PictureLayers layers;

  Widget? picture, top, bottom, child;
  WidgetBuilder? ground;
  Map<String, PictureList> lists;
  FocusOnKeyEventCallback? onKey;
  Set<LogicalKeyboardKey>? opens;
  Rect Function(Size size)? tapArea;
  PictureStart? start;
  Duration hideAfter;
  bool hideWhileFocused;

  var mayHide = ValueNotifier(true);
  final _changed = ValueNotifier(0);

  /// Has the frame built again with what is here now.
  void change() => _changed.value++;

  Widget frame() => ListenableBuilder(
    listenable: _changed,
    builder: (context, _) => PictureFrame(
      layers: layers,
      picture: picture,
      ground: ground,
      mayHide: mayHide,
      hideAfter: hideAfter,
      hideWhileFocused: hideWhileFocused,
      top: top,
      bottom: bottom,
      lists: lists,
      onKey: onKey,
      opens: opens,
      tapArea: tapArea,
      start: start,
      child: child,
    ),
  );
}

PictureLayers get _layers => _App.layers;

Future<void> _show(
  WidgetTester tester,
  _App app, {
  ShellReach reach = const ShellReach(),
  Size size = _window,
  TextDirection direction = TextDirection.ltr,
  MediaQueryData Function(MediaQueryData media)? media,
  ThemeData? theme,
  Widget Function(Widget frame)? around,
  bool pushed = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final navigator = GlobalKey<NavigatorState>();
  Widget page() {
    final frame = app.frame();
    return Material(child: around?.call(frame) ?? frame);
  }

  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigator,
      theme: theme,
      builder: (context, child) => ShellReachScope(
        reach: reach,
        child: Directionality(
          textDirection: direction,
          child: Builder(
            builder: (context) => MediaQuery(
              data:
                  media?.call(MediaQuery.of(context)) ?? MediaQuery.of(context),
              child: child!,
            ),
          ),
        ),
      ),
      home: pushed ? const Scaffold(body: Text('before')) : page(),
    ),
  );
  if (pushed) {
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => page()),
    );
  }
  await tester.pumpAndSettle();
}

/// Time goes by, and what it set moving ends.
Future<void> _wait(WidgetTester tester, [int seconds = 0]) async {
  await tester.pump(Duration(seconds: seconds));
  await tester.pumpAndSettle();
}

/// How often each [Focus] is built in [change] and in what it sets going, by its node's label.
Future<Map<String, int>> _focusBuilds(
  WidgetTester tester,
  VoidCallback change,
) async {
  final built = <String, int>{};
  debugOnRebuildDirtyWidget = (element, _) {
    if (element.widget case Focus(:final focusNode)) {
      final label = focusNode?.debugLabel ?? '';
      built[label] = (built[label] ?? 0) + 1;
    }
  };
  addTearDown(() => debugOnRebuildDirtyWidget = null);
  change();
  await tester.pumpAndSettle();
  debugOnRebuildDirtyWidget = null;
  return built;
}

/// Whether what says [words] can be pressed.
bool _within(String words) =>
    find.text(words).hitTestable().evaluate().isNotEmpty;

/// Whether the controls are there for the person.
bool _controls() {
  expect(_within('Play'), _layers.controlsShown);
  return _layers.controlsShown;
}

bool _focused(WidgetTester tester, String words) =>
    Focus.of(tester.element(find.text(words))).hasPrimaryFocus;

void _focusOn(WidgetTester tester, String words) =>
    Focus.of(tester.element(find.text(words))).requestFocus();

/// Whether a control has the focus.
bool _inControls(WidgetTester tester) =>
    ['Leave', 'Play', 'Channels'].any((words) => _focused(tester, words));

/// The key of a keyboard a test sends for one that no keyboard has.
PhysicalKeyboardKey? _physical(LogicalKeyboardKey key) => switch (key) {
  LogicalKeyboardKey.goBack => PhysicalKeyboardKey.f24,
  LogicalKeyboardKey.guide => PhysicalKeyboardKey.f23,
  LogicalKeyboardKey.channelUp => PhysicalKeyboardKey.f22,
  _ => null,
};

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(
    key,
    platform: 'android',
    physicalKey: _physical(key),
  );
  await tester.pumpAndSettle();
}

/// A key held for a while: down, its repeats, up.
Future<void> _held(WidgetTester tester, LogicalKeyboardKey key) async {
  final physical = _physical(key);
  await tester.sendKeyDownEvent(
    key,
    platform: 'android',
    physicalKey: physical,
  );
  await tester.pumpAndSettle();
  for (var i = 0; i < 3; i++) {
    await tester.sendKeyRepeatEvent(
      key,
      platform: 'android',
      physicalKey: physical,
    );
    await tester.pumpAndSettle();
  }
  await tester.sendKeyUpEvent(key, platform: 'android', physicalKey: physical);
  await tester.pumpAndSettle();
}

Future<TestGesture> _mouse(WidgetTester tester, Offset at) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: at);
  addTearDown(mouse.removePointer);
  await tester.pumpAndSettle();
  return mouse;
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

/// A remote's Back as Android tells it with predictive back off: the key, then the system's own Back where nothing
/// took its release, also where something took the press.
Future<void> _androidBack(WidgetTester tester) async {
  const key = LogicalKeyboardKey.goBack;
  await tester.sendKeyDownEvent(
    key,
    platform: 'android',
    physicalKey: _physical(key),
  );
  if (!await tester.sendKeyUpEvent(
    key,
    platform: 'android',
    physicalKey: _physical(key),
  )) {
    await tester.binding.handlePopRoute();
  }
  await tester.pumpAndSettle();
}

Widget _rows(BuildContext context, [int count = 3]) =>
    Column(children: [for (var i = 0; i < count; i++) _button('Channel $i')]);

Map<String, PictureList> _channels({
  PictureEdge edge = PictureEdge.start,
  WidgetBuilder builder = _rows,
  bool Function()? onBack,
  bool walk = true,
  bool takesKeys = true,
  PictureSide side = PictureSide.overPicture,
  bool fillsNarrow = false,
  bool scrolls = true,
}) => {
  'channels': PictureList(
    edge: edge,
    builder: builder,
    onBack: onBack,
    walk: walk,
    takesKeys: takesKeys,
    side: side,
    fillsNarrow: fillsNarrow,
    scrolls: scrolls,
  ),
};

/// The ground of the bar that says [words].
Color _ground(WidgetTester tester, String words) => tester
    .widgetList<Material>(
      find.ancestor(of: find.text(words), matching: find.byType(Material)),
    )
    .firstWhere((material) => material.type == MaterialType.canvas)
    .color!;

/// Where a ground fades into the picture.
final _fades = find.byWidgetPredicate(
  (widget) =>
      widget is DecoratedBox &&
      widget.decoration is BoxDecoration &&
      (widget.decoration as BoxDecoration).gradient != null,
);

/// A menu of caney that is no part of the controls, as on a banner of the app's.
Widget _menuBeside() => Center(
  child: ToolMenu(
    icon: Icons.subtitles,
    tooltip: 'Subtitles',
    items: () => [ShellMenuItem(label: 'English', onPressed: () {})],
  ),
);

/// Keeps what keys the app is told of.
FocusOnKeyEventCallback _hears(List<LogicalKeyboardKey> heard) =>
    (node, event) {
      if (event is KeyDownEvent) heard.add(event.logicalKey);
      return KeyEventResult.ignored;
    };

/// The box of the open list: its ground, which reaches the edges it comes from.
Rect _list(WidgetTester tester) => tester.getRect(
  find
      .ancestor(of: find.text('Channel 0'), matching: find.byType(Material))
      .at(1),
);

Future<void> _open(WidgetTester tester) async {
  _layers.open('channels');
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    _pressed.clear();
    _App.layers = PictureLayers();
    addTearDown(_App.layers.dispose);
  });

  group('the controls go', () {
    testWidgets('after hideAfter while they may, and not while they may not', (
      tester,
    ) async {
      final app = _App(hideWhileFocused: true)..mayHide.value = false;
      await _show(tester, app);
      await _wait(tester, 20);
      expect(_controls(), isTrue);
      app.mayHide.value = true;
      await _wait(tester, 3);
      expect(_controls(), isTrue);
      await _wait(tester, 2);
      expect(_controls(), isFalse);
      app.mayHide.value = false;
      await _wait(tester);
      expect(_controls(), isTrue, reason: 'they come back');
    });

    testWidgets('after the time the app says', (tester) async {
      await _show(tester, _App(hideAfter: const Duration(seconds: 10)));
      await _wait(tester, 8);
      expect(_controls(), isTrue);
      await _wait(tester, 2);
      expect(_controls(), isFalse);
    });

    testWidgets('counted anew at a key, a tap and a move of the mouse', (
      tester,
    ) async {
      final app = _App();
      await _show(tester, app);
      final mouse = await _mouse(tester, _middle);
      for (final act in <Future<void> Function()>[
        () => tester.sendKeyEvent(LogicalKeyboardKey.keyA),
        () async {
          // Down and up again where it counts for nothing else.
          final press = await tester.startGesture(_middle);
          await press.moveBy(const Offset(60, 0));
          await press.up();
        },
        () => mouse.moveBy(const Offset(5, 5)),
      ]) {
        _layers.showControls();
        await _wait(tester, 3);
        await act();
        await _wait(tester, 3);
        expect(_controls(), isTrue);
        await _wait(tester, 2);
        expect(_controls(), isFalse);
      }
    });

    testWidgets("not while a remote's focus is in them", (tester) async {
      await _show(tester, _App(), reach: _remote);
      expect(_inControls(tester), isTrue);
      await _wait(tester, 30);
      expect(_controls(), isTrue);
    });

    testWidgets("not while a keyboard's focus is in them, and then they do", (
      tester,
    ) async {
      await _show(tester, _App());
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_inControls(tester), isTrue);
      await _wait(tester, 30);
      expect(_controls(), isTrue);
      FocusManager.instance.primaryFocus!.unfocus();
      await _wait(tester, 5);
      expect(_controls(), isFalse);
    });

    testWidgets('with hideWhileFocused, a remote key restarts the timer', (
      tester,
    ) async {
      await _show(
        tester,
        _App(
          hideWhileFocused: true,
          bottom: Row(
            children: [
              _button('Play'),
              TextButton(
                autofocus: true,
                onPressed: () => _pressed.add('Subtitles'),
                child: const Text('Subtitles'),
              ),
            ],
          ),
        ),
        reach: _remote,
      );
      expect(_focused(tester, 'Subtitles'), isTrue);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(_focused(tester, 'Play'), isTrue);
      await _wait(tester, 3);
      await _key(tester, LogicalKeyboardKey.guide);
      await _wait(tester, 3);
      expect(_controls(), isTrue);
      await _wait(tester, 2);
      expect(_controls(), isFalse);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'PictureFrame picture',
      );

      await _held(tester, LogicalKeyboardKey.select);
      expect(_controls(), isTrue);
      expect(_focused(tester, 'Subtitles'), isTrue);
      expect(_pressed, isEmpty);
    });

    testWidgets(
      'with hideWhileFocused, a keyboard returns to the last control',
      (tester) async {
        final app = _App(hideWhileFocused: true)
          ..opens = {LogicalKeyboardKey.keyO};
        await _show(tester, app);
        await _key(tester, LogicalKeyboardKey.tab);
        _focusOn(tester, 'Channels');
        await _wait(tester);
        expect(_focused(tester, 'Channels'), isTrue);
        await _wait(tester, 3);
        await _key(tester, LogicalKeyboardKey.keyA);
        await _wait(tester, 3);
        expect(_controls(), isTrue);
        await _wait(tester, 2);
        expect(_controls(), isFalse);

        await _key(tester, LogicalKeyboardKey.enter);
        expect(_controls(), isFalse);
        await _key(tester, LogicalKeyboardKey.keyO);
        expect(_controls(), isTrue);
        expect(_focused(tester, 'Channels'), isTrue);
        expect(_pressed, isEmpty);
      },
    );

    testWidgets('with hideWhileFocused, a focused field keeps the controls', (
      tester,
    ) async {
      final field = FocusNode();
      addTearDown(field.dispose);
      await _show(
        tester,
        _App(
          hideWhileFocused: true,
          bottom: Row(
            children: [
              _button('Play'),
              SizedBox(width: 200, child: TextField(focusNode: field)),
            ],
          ),
        ),
        reach: _remote,
      );
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(field.hasPrimaryFocus, isTrue);
      await _wait(tester, 10);
      expect(_controls(), isTrue);
      _focusOn(tester, 'Play');
      await _wait(tester);
      await _wait(tester, 5);
      expect(_controls(), isFalse);
    });

    testWidgets('not while a pointer is in them', (tester) async {
      await _show(tester, _App(hideWhileFocused: true));
      final mouse = await _mouse(tester, _middle);
      await mouse.moveTo(tester.getCenter(find.text('Play')));
      await _wait(tester, 30);
      expect(_controls(), isTrue);
      await mouse.moveTo(_middle);
      await _wait(tester, 5);
      expect(_controls(), isFalse);
    });

    testWidgets('not while a finger is down on them', (tester) async {
      await _show(tester, _App());
      final finger = await tester.startGesture(
        tester.getCenter(find.text('Play')),
      );
      await _wait(tester, 30);
      expect(_controls(), isTrue);
      await finger.up();
      await _wait(tester, 5);
      expect(_controls(), isFalse);
    });

    testWidgets('not while a list is open', (tester) async {
      await _show(tester, _App(hideWhileFocused: true, lists: _channels()));
      await _open(tester);
      await _wait(tester, 30);
      expect(_layers.controlsShown, isTrue);
      _layers.close();
      await _wait(tester, 5);
      expect(_controls(), isFalse);
    });

    testWidgets('not while a screen reader is on', (tester) async {
      var reader = false;
      final app = _App(hideWhileFocused: true);
      await _show(
        tester,
        app,
        media: (media) => media.copyWith(accessibleNavigation: reader),
      );
      await _wait(tester, 5);
      expect(_controls(), isFalse);
      reader = true;
      // The app's builder is asked again as the system's settings change.
      tester.platformDispatcher.textScaleFactorTestValue = 1.1;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _wait(tester);
      expect(_controls(), isTrue, reason: 'they come back as it turns on');
      await _wait(tester, 30);
      expect(_controls(), isTrue);
    });

    testWidgets('not while a dialog is over the frame', (tester) async {
      late BuildContext context;
      final app = _App(
        hideWhileFocused: true,
        bottom: Builder(
          builder: (inner) {
            context = inner;
            return Row(children: [_button('Play')]);
          },
        ),
      );
      await _show(tester, app, reach: _remote);
      final asked = showShellDialog<void>(
        context,
        builder: (context) =>
            const ShellDialog(title: 'Sound', body: Text('two tracks')),
      );
      await _wait(tester);
      await _wait(tester, 30);
      expect(_layers.controlsShown, isTrue);
      Navigator.of(context, rootNavigator: true).pop();
      await _wait(tester);
      await asked;
      expect(_focused(tester, 'Play'), isTrue);
      await _wait(tester, 5);
      expect(_controls(), isFalse);
    });

    testWidgets('after a bar that the app takes from under the mouse', (
      tester,
    ) async {
      final app = _App();
      await _show(tester, app);
      final mouse = await _mouse(tester, _middle);
      await mouse.moveTo(tester.getCenter(find.text('Play')));
      await _wait(tester);
      app.bottom = null;
      app.change();
      await _wait(tester);
      await _wait(tester, 5);
      expect(_layers.controlsShown, isFalse);
    });

    testWidgets('by a tap or hideControls at any time, unless held', (
      tester,
    ) async {
      final app = _App()..mayHide.value = false;
      await _show(tester, app);
      await tester.tapAt(_middle);
      await _wait(tester);
      expect(_controls(), isFalse);
      await tester.tapAt(_middle);
      await _wait(tester);
      expect(_controls(), isTrue);
      _layers.hideControls();
      await _wait(tester);
      expect(_controls(), isFalse);

      _layers.holdControls();
      await _wait(tester);
      expect(_controls(), isTrue);
      app.mayHide.value = true;
      await tester.tapAt(_middle);
      _layers.hideControls();
      await _wait(tester, 30);
      expect(_controls(), isTrue);
      _layers.holdControls(false);
      await _wait(tester, 5);
      expect(_controls(), isFalse);
    });

    testWidgets(
      'and where hideControls comes before the frame, none are there',
      (tester) async {
        _layers.hideControls();
        await _show(tester, _App());
        expect(_controls(), isFalse);
      },
    );
  });

  group('the tap and the mouse', () {
    testWidgets('a move of the mouse shows them, a resting one does not', (
      tester,
    ) async {
      _layers.hideControls();
      await _show(tester, _App());
      final mouse = await _mouse(tester, _middle);
      await mouse.moveTo(_middle);
      await _wait(tester);
      expect(_controls(), isFalse);
      await mouse.moveBy(const Offset(3, 0));
      await _wait(tester);
      expect(_controls(), isTrue);
    });

    testWidgets('what the picture has a use for never reaches the frame', (
      tester,
    ) async {
      final used = <String>[];
      final app = _App(
        picture: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragEnd: (_) => used.add('drag'),
              onDoubleTap: () => used.add('twice'),
              child: _picture,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: _button('Next page'),
            ),
          ],
        ),
      );
      await _show(tester, app);
      for (final shown in [true, false]) {
        shown ? _layers.showControls() : _layers.hideControls();
        await _wait(tester);
        await tester.tap(find.text('Next page'));
        await tester.dragFrom(_middle, const Offset(200, 0));
        await tester.tapAt(_middle);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(_middle);
        await _wait(tester);
        expect(used, ['drag', 'twice']);
        expect(_pressed, ['Next page']);
        expect(_controls(), shown);
        used.clear();
        _pressed.clear();
      }
      // One tap the picture has no use for is the frame's, once the wait for a second is over.
      await tester.tapAt(_middle);
      await _wait(tester, 1);
      expect(_controls(), isTrue);
    });

    testWidgets('only a tap in the tap area counts', (tester) async {
      await _show(
        tester,
        _App(
          tapArea: (size) =>
              Rect.fromLTWH(size.width / 3, 0, size.width / 3, size.height),
        ),
      );
      for (final at in [const Offset(20, 300), const Offset(780, 300)]) {
        await tester.tapAt(at);
        await _wait(tester);
        expect(_controls(), isTrue);
      }
      await tester.tapAt(_middle);
      await _wait(tester);
      expect(_controls(), isFalse);
    });

    testWidgets(
      'a press on the controls is theirs, between their buttons too',
      (tester) async {
        await _show(tester, _App());
        await tester.tapAt(const Offset(700, 576));
        await _wait(tester);
        expect(_controls(), isTrue);
      },
    );

    testWidgets("the app's own over the picture takes no press by itself", (
      tester,
    ) async {
      var picture = 0;
      await _show(
        tester,
        _App(
          picture: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => picture++,
            child: _picture,
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ColoredBox(
                  color: Colors.black,
                  child: SizedBox(
                    width: 200,
                    height: 60,
                    child: Text('banner'),
                  ),
                ),
                _button('Info'),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('banner'));
      expect(picture, 1);
      await tester.tap(find.text('Info'));
      expect(_pressed, ['Info']);
      expect(picture, 1, reason: 'the button took its own');
    });
  });

  group('the focus at the start', () {
    testWidgets('on the picture: its arrows are the app\'s', (tester) async {
      var page = 0;
      final app = _App(
        start: PictureStart.picture,
        onKey: (node, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            page++;
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
      );
      for (final reach in [const ShellReach(), _remote]) {
        page = 0;
        await _show(tester, app, reach: reach);
        expect(_inControls(tester), isFalse);
        await _key(tester, LogicalKeyboardKey.arrowRight);
        expect(page, 1);
        expect(_inControls(tester), isFalse);
      }
    });

    testWidgets('in the controls where arrows steer, and it is marked', (
      tester,
    ) async {
      _layers.hideControls();
      await _show(tester, _App(), reach: _remote);
      expect(_controls(), isTrue);
      expect(_focused(tester, 'Play'), isTrue, reason: 'the bottom bar first');
      expect(
        FocusManager.instance.highlightMode,
        FocusHighlightMode.traditional,
      );
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focused(tester, 'Channels'), isTrue);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focused(tester, 'Leave'), isTrue);
    });

    testWidgets('in the controls where the app says so', (tester) async {
      await _show(tester, _App(start: PictureStart.controls));
      expect(_focused(tester, 'Play'), isTrue);
    });

    testWidgets(
      'on the picture with a pointer, where OK goes to the controls',
      (tester) async {
        await _show(tester, _App());
        expect(_inControls(tester), isFalse);
        await _key(tester, LogicalKeyboardKey.enter);
        expect(_focused(tester, 'Play'), isTrue);
        expect(_pressed, isEmpty);
      },
    );

    testWidgets('at a picture that comes later too', (tester) async {
      final app = _App(picture: null, ground: (context) => _button('Home'));
      await _show(tester, app, reach: _remote);
      app.picture = _picture;
      app.change();
      await _wait(tester);
      expect(_focused(tester, 'Play'), isTrue);
    });
  });

  group('OK and the arrows while nothing is shown', () {
    for (final key in [
      LogicalKeyboardKey.select,
      // A test in a browser cannot send a pad's button.
      if (!kIsWeb) LogicalKeyboardKey.gameButtonA,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
    ]) {
      testWidgets('show the controls: ${key.debugName}', (tester) async {
        await _show(tester, _App(), reach: _remote);
        _layers.hideControls();
        await _wait(tester);
        expect(_controls(), isFalse);
        await _held(tester, key);
        expect(_controls(), isTrue);
        expect(_focused(tester, 'Play'), isTrue, reason: 'marked, and no more');
        expect(_pressed, isEmpty, reason: 'the rest of the press is nobody\'s');
        expect(
          FocusManager.instance.highlightMode,
          FocusHighlightMode.traditional,
        );
      });
    }

    testWidgets('the next press is what has the focus\'s', (tester) async {
      await _show(tester, _App(), reach: _remote);
      _layers.hideControls();
      await _wait(tester);
      await _key(tester, LogicalKeyboardKey.select);
      await _key(tester, LogicalKeyboardKey.select);
      expect(_pressed, ['Play']);
    });

    testWidgets('no other key does, and none where the app says none', (
      tester,
    ) async {
      final app = _App();
      await _show(tester, app, reach: _remote);
      _layers.hideControls();
      await _wait(tester);
      await _key(tester, LogicalKeyboardKey.keyA);
      expect(_controls(), isFalse);
      app.opens = {};
      app.change();
      await _wait(tester);
      await _key(tester, LogicalKeyboardKey.select);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_controls(), isFalse);
      app.opens = {LogicalKeyboardKey.keyA};
      app.change();
      await _wait(tester);
      await _key(tester, LogicalKeyboardKey.keyA);
      expect(_controls(), isTrue);
    });

    testWidgets("the app's keys are asked first", (tester) async {
      final asked = <LogicalKeyboardKey>[];
      await _show(
        tester,
        _App(
          onKey: (node, event) {
            if (event is KeyDownEvent) asked.add(event.logicalKey);
            return event.logicalKey == LogicalKeyboardKey.select
                ? KeyEventResult.handled
                : KeyEventResult.ignored;
          },
        ),
        reach: _remote,
      );
      _layers.hideControls();
      await _wait(tester);
      await _key(tester, LogicalKeyboardKey.select);
      expect(_controls(), isFalse);
      expect(asked, [LogicalKeyboardKey.select]);
    });

    testWidgets('at the first OK where steering is not known', (tester) async {
      await _show(
        tester,
        _App(),
        reach: const ShellReach(steering: Steering.automatic),
      );
      _layers.hideControls();
      await _wait(tester);
      await _held(tester, LogicalKeyboardKey.select);
      expect(_focused(tester, 'Play'), isTrue);
      expect(_pressed, isEmpty);
    });

    testWidgets(
      'a control has its walk and its OK, and the app the other keys',
      (tester) async {
        final asked = <LogicalKeyboardKey>[];
        await _show(
          tester,
          _App(
            onKey: (node, event) {
              if (event is KeyDownEvent) asked.add(event.logicalKey);
              return KeyEventResult.handled;
            },
          ),
          reach: _remote,
        );
        await _key(tester, LogicalKeyboardKey.arrowRight);
        await _key(tester, LogicalKeyboardKey.arrowRight);
        await _key(tester, LogicalKeyboardKey.select);
        await _key(tester, LogicalKeyboardKey.channelUp);
        expect(_pressed, ['Channels']);
        expect(asked, [LogicalKeyboardKey.channelUp]);
      },
    );
  });

  group('a list', () {
    testWidgets('has the focus while open and gives it back', (tester) async {
      await _show(tester, _App(lists: _channels()), reach: _remote);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.select);
      expect(_layers.openList, 'channels');
      expect(_focused(tester, 'Channel 0'), isTrue);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_focused(tester, 'Channel 1'), isTrue);
      // It does not leave the list, whatever lies around it.
      for (var i = 0; i < 4; i++) {
        await _key(tester, LogicalKeyboardKey.arrowDown);
      }
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focused(tester, 'Channel 2'), isTrue);
      _layers.close();
      await _wait(tester);
      expect(find.text('Channel 0'), findsNothing);
      expect(_focused(tester, 'Channels'), isTrue);
    });

    testWidgets('takes it where it asks to', (tester) async {
      await _show(
        tester,
        _App(
          lists: _channels(
            builder: (context) => Column(
              children: [
                _button('Channel 0'),
                TextButton(
                  autofocus: true,
                  onPressed: () {},
                  child: const Text('Channel 1'),
                ),
              ],
            ),
          ),
        ),
        reach: _remote,
      );
      await _open(tester);
      expect(_focused(tester, 'Channel 1'), isTrue);
    });

    group('scrolls into sight the row that asks for the focus', () {
      Widget row(int i, int asked) => SizedBox(
        height: 48,
        child: TextButton(
          autofocus: i == asked,
          onPressed: () {},
          child: Text('Channel $i'),
        ),
      );
      Future<void> opened(
        WidgetTester tester,
        int asked, {
        required bool scrolls,
        required WidgetBuilder builder,
      }) async {
        for (final size in [_window, const Size(400, 800)]) {
          await _show(
            tester,
            _App(
              lists: _channels(scrolls: scrolls, builder: builder),
            ),
            size: size,
          );
          await _open(tester);
          // A row that is built and not seen is offstage to a finder.
          final words = find.text('Channel $asked', skipOffstage: false);
          expect(
            Focus.of(tester.element(words)).hasPrimaryFocus,
            isTrue,
            reason: '$size',
          );
          final at = tester.getRect(
            find.ancestor(
              of: words,
              matching: find.byType(TextButton, skipOffstage: false),
            ),
          );
          expect(at.bottom, lessThanOrEqualTo(size.height), reason: '$size');
          expect(at.top, greaterThanOrEqualTo(0), reason: '$size');
          expect(_within('Channel $asked'), isTrue, reason: '$size');
          _layers.close();
          await _wait(tester);
        }
      }

      testWidgets('in what the frame scrolls', (tester) async {
        await opened(
          tester,
          50,
          scrolls: true,
          builder: (context) =>
              Column(children: [for (var i = 0; i < 60; i++) row(i, 50)]),
        );
      });

      testWidgets('in a lazy list where it is built', (tester) async {
        await opened(
          tester,
          17,
          scrolls: false,
          builder: (context) => ListView.builder(
            itemCount: 1000,
            itemBuilder: (context, i) => row(i, 17),
          ),
        );
      });

      testWidgets('far down, where the app gives the offset', (tester) async {
        final controllers = <ScrollController>[];
        addTearDown(() {
          for (final each in controllers) {
            each.dispose();
          }
        });
        await opened(
          tester,
          500,
          scrolls: false,
          builder: (context) => _Scrolled(
            // Short of it: the row is built, and below what is seen.
            offset: 500 * 48 - 900,
            made: controllers.add,
            builder: (context, scroll) => ListView.builder(
              controller: scroll,
              itemExtent: 48,
              scrollCacheExtent: const ScrollCacheExtent.pixels(600),
              itemCount: 1000,
              itemBuilder: (context, i) => row(i, 500),
            ),
          ),
        );
      });
    });

    testWidgets('gives it back to the picture', (tester) async {
      var page = 0;
      await _show(
        tester,
        _App(
          lists: _channels(),
          onKey: (node, event) {
            if (event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.pageDown) {
              page++;
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
        ),
      );
      await _open(tester);
      _layers.close();
      await _wait(tester);
      await _key(tester, LogicalKeyboardKey.pageDown);
      expect(page, 1);
      expect(_inControls(tester), isFalse);
    });

    testWidgets('is closed by a tap outside', (tester) async {
      await _show(tester, _App(lists: _channels()));
      await _open(tester);
      await tester.tap(find.text('Channel 1'));
      await _wait(tester);
      expect(_layers.openList, 'channels');
      await tester.tapAt(const Offset(700, 300));
      await _wait(tester);
      expect(_layers.openList, isNull);
      expect(_controls(), isTrue, reason: 'the tap did nothing else');
    });

    testWidgets('lies at its edge, and at the other right to left', (
      tester,
    ) async {
      for (final (edge, direction, at) in [
        (
          PictureEdge.start,
          TextDirection.ltr,
          const Rect.fromLTWH(0, 0, 360, 600),
        ),
        (
          PictureEdge.start,
          TextDirection.rtl,
          const Rect.fromLTWH(440, 0, 360, 600),
        ),
        (
          PictureEdge.end,
          TextDirection.ltr,
          const Rect.fromLTWH(440, 0, 360, 600),
        ),
        (
          PictureEdge.end,
          TextDirection.rtl,
          const Rect.fromLTWH(0, 0, 360, 600),
        ),
        (PictureEdge.all, TextDirection.ltr, Offset.zero & _window),
      ]) {
        await _show(
          tester,
          _App(lists: _channels(edge: edge)),
          direction: direction,
        );
        await _open(tester);
        expect(_list(tester), at, reason: '$edge $direction');
        _layers.close();
        await _wait(tester);
      }
      for (final edge in [PictureEdge.top, PictureEdge.bottom]) {
        await _show(tester, _App(lists: _channels(edge: edge)));
        await _open(tester);
        final box = _list(tester);
        expect(box.width, 800);
        expect(box.height, lessThan(600));
        expect(
          edge == PictureEdge.top ? box.top : box.bottom,
          edge == PictureEdge.top ? 0 : 600,
        );
        _layers.close();
        await _wait(tester);
      }
    });

    testWidgets('takes the whole width of a narrow window where it says so', (
      tester,
    ) async {
      for (final fills in [false, true]) {
        await _show(
          tester,
          _App(lists: _channels(fillsNarrow: fills)),
          size: const Size(700, 600),
        );
        await _open(tester);
        expect(_list(tester).width, fills ? 700 : 360);
        _layers.close();
        await _wait(tester);
      }
    });

    testWidgets('comes from the bottom on a phone, and a drag down closes it', (
      tester,
    ) async {
      const phone = Size(400, 800);
      for (final edge in [
        PictureEdge.start,
        PictureEdge.end,
        PictureEdge.top,
        PictureEdge.bottom,
      ]) {
        await _show(
          tester,
          _App(lists: _channels(edge: edge)),
          size: phone,
        );
        await _open(tester);
        final box = _list(tester);
        expect((box.width, box.bottom), (400, 800), reason: '$edge');
        expect(box.top, greaterThan(100));
        await tester.drag(find.text('Channel 0'), const Offset(0, 250));
        await _wait(tester);
        expect(_layers.openList, isNull, reason: '$edge');
      }
      await _show(
        tester,
        _App(lists: _channels(edge: PictureEdge.all)),
        size: phone,
      );
      await _open(tester);
      expect(_list(tester), Offset.zero & phone);
      await tester.drag(find.text('Channel 0'), const Offset(0, 250));
      await _wait(tester);
      expect(_layers.openList, 'channels');
    });

    testWidgets('has a limited height and scrolls', (tester) async {
      for (final size in [_window, const Size(400, 800)]) {
        await _show(
          tester,
          _App(lists: _channels(builder: (context) => _rows(context, 60))),
          size: size,
        );
        await _open(tester);
        expect(tester.takeException(), isNull);
        expect(_within('Channel 59'), isFalse);
        await tester.ensureVisible(find.text('Channel 59'));
        await _wait(tester);
        expect(_within('Channel 59'), isTrue);
        _layers.close();
        await _wait(tester);
      }
    });

    testWidgets('one that scrolls itself has the height there is', (
      tester,
    ) async {
      for (final size in [_window, const Size(400, 800)]) {
        await _show(
          tester,
          _App(
            lists: _channels(
              scrolls: false,
              builder: (context) => ListView.builder(
                itemCount: 1000,
                itemBuilder: (context, i) => _button('Channel $i'),
              ),
            ),
          ),
          size: size,
        );
        await _open(tester);
        expect(tester.takeException(), isNull);
        expect(_within('Channel 0'), isTrue);
        expect(find.text('Channel 999'), findsNothing);
        _layers.close();
        await _wait(tester);
      }
    });

    testWidgets('has the rest out of a screen reader\'s reach', (tester) async {
      final handle = tester.ensureSemantics();
      await _show(tester, _App(lists: _channels()));
      expect(find.semantics.byLabel('Play'), findsOne);
      await _open(tester);
      expect(find.semantics.byLabel('Play'), findsNothing);
      expect(find.semantics.byLabel('Channel 1'), findsOne);
      expect(find.semantics.byLabel('Close'), findsOne);
      _layers.close();
      await _wait(tester);
      expect(find.semantics.byLabel('Play'), findsOne);
      handle.dispose();
    });

    testWidgets('is drawn again while open', (tester) async {
      var now = 'news';
      final app = _App(lists: _channels(builder: (context) => Text(now)));
      await _show(tester, app);
      await _open(tester);
      expect(find.text('news'), findsOneWidget);
      now = 'sport';
      app.change();
      await _wait(tester);
      expect(find.text('sport'), findsOneWidget);
    });

    testWidgets('that leaves lists closes and gives the focus back', (
      tester,
    ) async {
      final app = _App(lists: _channels());
      await _show(tester, app, reach: _remote);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.select);
      app.lists = {};
      app.change();
      await _wait(tester);
      expect(_layers.openList, isNull);
      expect(find.text('Channel 0'), findsNothing);
      expect(_focused(tester, 'Channels'), isTrue);
    });

    testWidgets('asked for before the frame is there', (tester) async {
      _layers.open('channels');
      await _show(tester, _App(lists: _channels()), reach: _remote);
      expect(_focused(tester, 'Channel 0'), isTrue);
      _layers.close();
      await _wait(tester);
      expect(_layers.openList, isNull);
      // Back on the picture, whose OK goes to the controls.
      await _key(tester, LogicalKeyboardKey.select);
      await _key(tester, LogicalKeyboardKey.select);
      expect(_pressed, ['Play']);
    });

    testWidgets('may come late', (tester) async {
      final app = _App();
      await _show(tester, app, reach: _remote);
      await _open(tester);
      expect(_layers.openList, 'channels');
      expect(_focused(tester, 'Play'), isTrue);
      app.lists = _channels();
      app.change();
      await _wait(tester);
      expect(_focused(tester, 'Channel 0'), isTrue);
      _layers.close();
      await _wait(tester);
      expect(_focused(tester, 'Play'), isTrue);
    });

    testWidgets('gives way to another', (tester) async {
      await _show(
        tester,
        _App(
          lists: {
            ..._channels(),
            'guide': PictureList(
              edge: PictureEdge.all,
              builder: (context) => _button('Tonight'),
            ),
          },
        ),
        reach: _remote,
      );
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.select);
      _layers.open('guide');
      await _wait(tester);
      expect(find.text('Channel 0'), findsNothing);
      expect(_focused(tester, 'Tonight'), isTrue);
      _layers.close();
      await _wait(tester);
      expect(_focused(tester, 'Channels'), isTrue);
    });

    testWidgets('that walks has its arrows, and the app the other keys', (
      tester,
    ) async {
      final asked = <LogicalKeyboardKey>[];
      await _show(
        tester,
        _App(
          lists: _channels(),
          onKey: (node, event) {
            if (event is KeyDownEvent) asked.add(event.logicalKey);
            return KeyEventResult.handled;
          },
        ),
        reach: _remote,
      );
      await _open(tester);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      await _key(tester, LogicalKeyboardKey.guide);
      expect(_pressed, ['Channel 1']);
      expect(asked, [LogicalKeyboardKey.guide]);
    });

    testWidgets('that does not walk leaves every arrow to the app', (
      tester,
    ) async {
      final asked = <LogicalKeyboardKey>[];
      await _show(
        tester,
        _App(
          lists: _channels(walk: false),
          onKey: (node, event) {
            if (event is KeyDownEvent) asked.add(event.logicalKey);
            // Left to the app's own, or not: the walk has none of them.
            return event.logicalKey == LogicalKeyboardKey.arrowDown
                ? KeyEventResult.handled
                : KeyEventResult.ignored;
          },
        ),
        reach: _remote,
      );
      await _open(tester);
      final focus = FocusManager.instance.primaryFocus;
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(asked, [LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowUp]);
      expect(FocusManager.instance.primaryFocus, focus);
      expect(_inControls(tester), isFalse);
    });

    for (final first in [
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.select,
    ]) {
      testWidgets('with its own walk hears the first ${first.keyLabel}', (
        tester,
      ) async {
        final heard = <LogicalKeyboardKey>[];
        await _show(
          tester,
          _App(
            lists: _channels(
              walk: false,
              builder: (_) => TextButton(
                autofocus: first == LogicalKeyboardKey.select,
                onPressed: () => _pressed.add('Channel'),
                child: const Text('Channel'),
              ),
            ),
            onKey: (_, event) {
              if (event is KeyDownEvent) heard.add(event.logicalKey);
              return KeyEventResult.handled;
            },
          ),
          reach: const ShellReach(steering: Steering.automatic),
        );
        await _open(tester);
        final focus = FocusManager.instance.primaryFocus;
        await _key(tester, first);
        expect(heard, [first]);
        expect(_pressed, isEmpty);
        expect(FocusManager.instance.primaryFocus, same(focus));
      });
    }

    testWidgets('that takes no keys stands while they go on to the app', (
      tester,
    ) async {
      var page = 0;
      await _show(
        tester,
        _App(
          start: PictureStart.picture,
          lists: _channels(takesKeys: false),
          onKey: (node, event) {
            if (event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.arrowRight) {
              page++;
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
        ),
        reach: _remote,
      );
      await _open(tester);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(page, 1);
      await tester.tapAt(const Offset(700, 300));
      await _wait(tester);
      expect(_layers.openList, 'channels');
      await _wait(tester, 30);
      expect(find.text('Channel 0'), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(_layers.openList, isNull);
    });

    testWidgets(
      'is dark over a picture, and the viewer\'s own over the ground',
      (tester) async {
        final sides = <String, Brightness>{};
        Widget at(String name) => Builder(
          builder: (context) {
            sides[name] = Theme.of(context).brightness;
            return Text(name);
          },
        );
        final app = _App(
          ground: (context) => const Text('home'),
          bottom: at('controls'),
          lists: {
            'channels': PictureList(
              edge: PictureEdge.start,
              builder: (context) => at('dark'),
            ),
            'own': PictureList(
              edge: PictureEdge.start,
              side: PictureSide.viewer,
              builder: (context) => at('own'),
            ),
          },
        );
        await _show(
          tester,
          app,
          theme: BasicLooks.neutral.theme(Brightness.light),
        );
        for (final picture in [true, false]) {
          app.picture = picture ? _picture : null;
          app.change();
          for (final name in ['channels', 'own']) {
            _layers.open(name);
            await _wait(tester);
          }
          _layers.open('channels');
          await _wait(tester);
          final over = picture ? Brightness.dark : Brightness.light;
          expect(
            (sides['controls'], sides['dark'], sides['own']),
            (over, over, Brightness.light),
            reason: picture ? 'over a picture' : 'over the ground',
          );
          _layers.close();
          await _wait(tester);
        }
      },
    );
  });

  group('Back', () {
    for (final systemFirst in [false, true]) {
      testWidgets(
        'Android Back counts once with system first: $systemFirst',
        (tester) async {
          var steps = 0;
          await _show(
            tester,
            _App(lists: _channels(onBack: () => ++steps == 1)),
            reach: _remote,
            pushed: true,
          );
          await _open(tester);

          Future<void> press() async {
            if (systemFirst) await tester.binding.handlePopRoute();
            await tester.sendKeyEvent(
              LogicalKeyboardKey.goBack,
              physicalKey: _physical(LogicalKeyboardKey.goBack),
            );
            if (!systemFirst) await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
          }

          await press();
          expect(steps, 1);
          expect(_layers.openList, 'channels');
          await press();
          expect(steps, 2);
          expect(_layers.openList, isNull);
          expect(_controls(), isTrue);
          await press();
          expect(_controls(), isFalse);
          expect(find.text('before'), findsNothing);
          await press();
          expect(find.text('before'), findsOneWidget);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.android),
        skip: kIsWeb,
      );
    }

    testWidgets(
      "a press of Android's Back key takes one step",
      (tester) async {
        var steps = 0;
        await _show(
          tester,
          _App(lists: _channels(onBack: () => ++steps == 1)),
          reach: _remote,
          pushed: true,
        );
        await _open(tester);
        await _androidBack(tester);
        expect(steps, 1);
        expect(_layers.openList, 'channels');
        await _androidBack(tester);
        expect(_layers.openList, isNull);
        expect(_controls(), isTrue);
        await _androidBack(tester);
        expect(_controls(), isFalse);
        expect(find.text('before'), findsNothing);
        await _androidBack(tester);
        expect(find.text('before'), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      skip: kIsWeb,
    );

    testWidgets(
      "Android's Back key goes to the app where the frame has no use",
      (tester) async {
        var heard = 0;
        await _show(
          tester,
          _App(lists: _channels()),
          around: (frame) => Focus(
            canRequestFocus: false,
            onKeyEvent: (_, event) {
              if (event.logicalKey != LogicalKeyboardKey.goBack) {
                return KeyEventResult.ignored;
              }
              if (event is KeyDownEvent) heard++;
              return KeyEventResult.handled;
            },
            child: frame,
          ),
        );
        await _androidBack(tester);
        expect(heard, 1);
        // With a list open the key is the frame's, by the system's Back.
        await _open(tester);
        await _androidBack(tester);
        expect(heard, 1);
        expect(_layers.openList, isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    /// The system's Back, Escape and a remote's own key.
    final ways = <String, Future<void> Function(WidgetTester)>{
      "the system's": _back,
      'Escape': (tester) => _held(tester, LogicalKeyboardKey.escape),
      "a remote's key": (tester) => _held(tester, LogicalKeyboardKey.goBack),
    };

    for (final watched in [true, false]) {
      final how = watched ? '' : ', in an app not started by WindowsHost';
      testWidgets('the list, then the controls, then the route$how', (
        tester,
      ) async {
        if (watched) {
          watchMenuBack();
          addTearDown(unwatchMenuBack);
        }
        for (final MapEntry(key: name, value: way) in ways.entries) {
          // A remote's key is no system's Back: a test presses it alone.
          final leaves = name != "a remote's key";
          var inner = 1;
          _layers.close();
          await _show(
            tester,
            _App(lists: _channels(onBack: () => inner-- > 0)),
            reach: _remote,
            pushed: true,
          );
          await _open(tester);
          await way(tester);
          expect(_layers.openList, 'channels', reason: '$name: its own step');
          await way(tester);
          expect(_layers.openList, isNull, reason: name);
          expect(_controls(), isTrue, reason: '$name: once a press');
          await way(tester);
          expect(_controls(), isFalse, reason: name);
          expect(find.text('before'), findsNothing);
          await way(tester);
          expect(
            find.text('before'),
            leaves ? findsOneWidget : findsNothing,
            reason: name,
          );
          await tester.pumpWidget(const SizedBox());
          _layers.showControls();
        }
      }, variant: TargetPlatformVariant({TargetPlatform.windows}));
    }

    group('where steering is not known, and no key has turned it', () {
      const automatic = ShellReach(steering: Steering.automatic);
      Future<void> pushed(WidgetTester tester) async {
        _layers.hideControls();
        await _show(
          tester,
          _App(lists: _channels()),
          reach: automatic,
          pushed: true,
        );
      }

      Steering inForce(WidgetTester tester) =>
          ShellReach.of(tester.element(find.byType(PictureFrame))).steering;

      for (final watched in [true, false]) {
        final how = watched ? '' : ', in an app not started by WindowsHost';
        testWidgets('takes the controls an Enter showed$how', (tester) async {
          if (watched) {
            watchMenuBack();
            addTearDown(unwatchMenuBack);
          }
          for (final MapEntry(key: name, value: way) in ways.entries) {
            await pushed(tester);
            await _key(tester, LogicalKeyboardKey.enter);
            expect(_focused(tester, 'Play'), isTrue);
            expect(inForce(tester), Steering.pointer, reason: 'not turned');
            await way(tester);
            expect(find.text('before'), findsNothing, reason: name);
            expect(_controls(), isFalse, reason: name);
            // With the controls away it is as anywhere. A remote's key is no system's Back.
            if (name != "a remote's key") {
              await way(tester);
              expect(find.text('before'), findsOneWidget, reason: name);
            }
            await tester.pumpWidget(const SizedBox());
            _layers.showControls();
          }
        }, variant: TargetPlatformVariant({TargetPlatform.windows}));
      }

      testWidgets('takes them after a list, and as Enter found them shown', (
        tester,
      ) async {
        await _show(
          tester,
          _App(lists: _channels()),
          reach: automatic,
          pushed: true,
        );
        await _key(tester, LogicalKeyboardKey.enter);
        await _key(tester, LogicalKeyboardKey.tab);
        await _key(tester, LogicalKeyboardKey.enter);
        expect(_layers.openList, 'channels');
        await _back(tester);
        expect(_layers.openList, isNull);
        await _back(tester);
        expect(_controls(), isFalse);
        expect(find.text('before'), findsNothing);
      });

      testWidgets('leaves at once once a mouse is used, as before an Enter', (
        tester,
      ) async {
        for (final entered in [false, true]) {
          await pushed(tester);
          if (entered) await _key(tester, LogicalKeyboardKey.enter);
          final mouse = await _mouse(tester, const Offset(400, 200));
          await mouse.moveBy(const Offset(20, 20));
          await _wait(tester);
          expect(_controls(), isTrue);
          await _back(tester);
          expect(find.text('before'), findsOneWidget, reason: '$entered');
          await mouse.removePointer();
          await tester.pumpWidget(const SizedBox());
          _layers.showControls();
        }
      });

      testWidgets('leaves at once where the controls went since the Enter', (
        tester,
      ) async {
        await pushed(tester);
        await _key(tester, LogicalKeyboardKey.enter);
        _layers.hideControls();
        await _wait(tester);
        _layers.showControls();
        await _wait(tester);
        await _back(tester);
        expect(find.text('before'), findsOneWidget);
      });
    });

    testWidgets('with a pointer leaves at once, controls shown or not', (
      tester,
    ) async {
      for (final way in [ways["the system's"]!, ways['Escape']!]) {
        await _show(tester, _App(), pushed: true);
        expect(_controls(), isTrue);
        await way(tester);
        expect(find.text('before'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('leaves at once where the controls are held, or are none', (
      tester,
    ) async {
      _layers.holdControls();
      await _show(tester, _App(), reach: _remote, pushed: true);
      await _back(tester);
      expect(find.text('before'), findsOneWidget);
    });

    testWidgets("is heard by the app's PopScope once nothing here has it", (
      tester,
    ) async {
      watchMenuBack();
      addTearDown(unwatchMenuBack);
      var asked = 0;
      await _show(
        tester,
        _App(lists: _channels()),
        reach: _remote,
        around: (frame) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (popped, _) => asked++,
          child: frame,
        ),
      );
      for (final way in [ways["the system's"]!, ways['Escape']!]) {
        asked = 0;
        _layers.showControls();
        await _open(tester);
        await way(tester);
        await way(tester);
        expect(asked, 0);
        expect((_layers.openList, _controls()), (null, false));
        await way(tester);
        expect(asked, 1);
      }
    });

    testWidgets('and at the first route, where there is nothing to leave', (
      tester,
    ) async {
      await _show(tester, _App(lists: _channels()));
      await _open(tester);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(_layers.openList, isNull);
      expect(
        await tester.sendKeyEvent(LogicalKeyboardKey.escape),
        isFalse,
        reason: 'nothing of the frame\'s',
      );
    });

    testWidgets('the system is told it is taken only while something is here', (
      tester,
    ) async {
      var takes = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
            takes = call.arguments as bool;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _show(tester, _App(lists: _channels()));
      expect(takes, isFalse);
      await _open(tester);
      expect(takes, isTrue);
      _layers.close();
      await _wait(tester);
      expect(takes, isFalse);
      // A browser's Back changes the address and is not asked.
    }, skip: kIsWeb);

    testWidgets('by layers.back, which says whether it did anything', (
      tester,
    ) async {
      await _show(tester, _App(lists: _channels()), reach: _remote);
      await _open(tester);
      expect(_layers.back(), isTrue);
      await _wait(tester);
      expect(_layers.back(), isTrue);
      await _wait(tester);
      expect((_layers.openList, _controls()), (null, false));
      expect(_layers.back(), isFalse);
    });
  });

  group('the ground', () {
    testWidgets('is there where there is no picture, and kept under one', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var made = 0;
      final app = _App(
        picture: null,
        top: const SizedBox(),
        bottom: const SizedBox(),
        ground: (context) => _Counted(
          onInit: () => made++,
          child: Column(children: [_button('Home'), _button('Guide')]),
        ),
      );
      await _show(tester, app, reach: _remote);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_focused(tester, 'Guide'), isTrue, reason: 'arrows walk it');
      await _key(tester, LogicalKeyboardKey.select);
      expect(_pressed, ['Guide']);
      expect(find.semantics.byLabel('Home'), findsOne);

      app.picture = _picture;
      app.change();
      await _wait(tester);
      expect(find.text('Home'), findsOneWidget, reason: 'built');
      expect(_within('Home'), isFalse);
      expect(find.semantics.byLabel('Home'), findsNothing);
      expect(_focused(tester, 'Guide'), isFalse);
      await _key(tester, LogicalKeyboardKey.select);
      expect(_pressed, ['Guide'], reason: 'out of reach');

      app.picture = null;
      app.change();
      await _wait(tester);
      expect(made, 1);
      expect(_within('Home'), isTrue);
      expect(_focused(tester, 'Guide'), isTrue, reason: 'as it was left');
      handle.dispose();
    });
  });

  group('clear of the edges', () {
    MediaQueryData inset(MediaQueryData media) =>
        media.copyWith(padding: const EdgeInsets.fromLTRB(10, 30, 0, 20));

    testWidgets('the controls and lists, and the picture fills the window', (
      tester,
    ) async {
      await _show(
        tester,
        _App(
          picture: const SizedBox.expand(key: Key('p')),
          lists: _channels(),
        ),
        media: inset,
      );
      expect(tester.getRect(find.byKey(const Key('p'))), Offset.zero & _window);
      expect(
        tester.getTopLeft(find.byType(TextButton).first),
        const Offset(10, 30),
      );
      expect(tester.getRect(find.byType(TextButton).at(1)).bottom, 580);
      expect(_layers.covered.value, const EdgeInsets.only(top: 78, bottom: 68));
      await _open(tester);
      expect(
        tester.getTopLeft(find.text('Channel 0')).dy,
        greaterThanOrEqualTo(30),
      );
      expect(
        tester.getTopLeft(find.byType(TextButton).at(3)).dx,
        greaterThanOrEqualTo(10),
      );
      expect(_layers.covered.value, const EdgeInsets.fromLTRB(370, 78, 0, 68));
      _layers.close();
      _layers.hideControls();
      await _wait(tester);
      expect(_layers.covered.value, EdgeInsets.zero);
    });

    testWidgets('covered says the other side right to left', (tester) async {
      await _show(
        tester,
        _App(lists: _channels()),
        direction: TextDirection.rtl,
      );
      _layers.hideControls();
      await _open(tester);
      expect(_layers.covered.value, const EdgeInsets.only(right: 360));
    });

    testWidgets('each bar lies on a ground that reaches its edges', (
      tester,
    ) async {
      final theme = BasicLooks.neutral.theme(Brightness.light);
      final dark = BasicLooks.neutral.theme(Brightness.dark);
      final app = _App(ground: (context) => const SizedBox.expand());
      // The words read on it whatever the picture's colours: it is the ground of the theme they are drawn in, and
      // lets the picture through a little where that theme is dark.
      void expectGround(ThemeData of, double alpha) {
        final color = of.extension<LookTokens>()!.raised.withValues(
          alpha: alpha,
        );
        expect(
          tester.getRect(
            find
                .ancestor(
                  of: find.text('Play'),
                  matching: find.byWidgetPredicate(
                    (widget) => widget is Material && widget.color == color,
                  ),
                )
                .first,
          ),
          const Rect.fromLTRB(0, 532, 800, 600),
        );
      }

      await _show(tester, app, media: inset, theme: theme);
      expectGround(dark, .89);
      app.picture = null;
      app.change();
      await _wait(tester);
      expectGround(theme, 1);
    });

    testWidgets('covered follows the bars the app gives and takes', (
      tester,
    ) async {
      final app = _App();
      await _show(tester, app);
      expect(_layers.covered.value, const EdgeInsets.only(top: 48, bottom: 48));
      app.top = null;
      app.change();
      await _wait(tester);
      expect(_layers.covered.value, const EdgeInsets.only(bottom: 48));
    });
  });

  testWidgets('a button of the controls hears its press in the same event', (
    tester,
  ) async {
    await _show(tester, _App());
    final press = await tester.startGesture(
      tester.getCenter(find.text('Play')),
    );
    expect(_pressed, isEmpty);
    await press.up();
    expect(_pressed, ['Play']);
    await _wait(tester);
  });

  group('motion and size', () {
    testWidgets('the layers move, and with reduced motion do not', (
      tester,
    ) async {
      for (final still in [false, true]) {
        final app = _App(lists: _channels());
        _layers.showControls();
        await _show(
          tester,
          app,
          media: (media) => media.copyWith(disableAnimations: still),
        );
        final at = tester.getTopLeft(find.text('Play'));
        _layers.hideControls();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(
          tester.getTopLeft(find.text('Play')),
          still ? at : isNot(at),
          reason: 'still $still',
        );
        _layers.open('channels');
        await tester.pump();
        final first = tester.getTopLeft(find.text('Channel 0'));
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.text('Channel 0')),
          still ? first : isNot(first),
        );
        _layers.close();
        await _wait(tester);
      }
    });

    testWidgets('nothing overflows with large text in a small window', (
      tester,
    ) async {
      for (final size in [const Size(320, 240), const Size(700, 200)]) {
        _layers.showControls();
        await _show(
          tester,
          _App(
            top: const Text('A very long title of a film that goes on and on'),
            bottom: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [Text('one'), Text('two'), Text('three'), Text('four')],
            ),
            lists: _channels(builder: (context) => _rows(context, 20)),
          ),
          size: size,
          media: (media) =>
              media.copyWith(textScaler: const TextScaler.linear(3)),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('two'), findsOneWidget);
        await _open(tester);
        expect(tester.takeException(), isNull);
        _layers.close();
        await _wait(tester);
      }
    });
  });

  group('the focus stays in the frame', () {
    for (final how in ['removed', 'disabled']) {
      testWidgets('where the control that had it is $how', (tester) async {
        final heard = <LogicalKeyboardKey>[];
        var gone = false;
        Widget bar() => Row(
          children: [
            if (!gone || how == 'disabled')
              TextButton(
                key: const Key('play'),
                onPressed: gone ? null : () => _pressed.add('Play'),
                child: const Text('Play'),
              ),
            TextButton(
              key: const Key('next'),
              onPressed: () => _pressed.add('Next'),
              child: const Text('Next'),
            ),
          ],
        );
        final app = _App(bottom: bar(), onKey: _hears(heard));
        await _show(tester, app, reach: _remote);
        expect(_focused(tester, 'Play'), isTrue);
        gone = true;
        app.bottom = bar();
        app.change();
        await _wait(tester);
        expect(_focused(tester, 'Next'), isTrue);
        await _key(tester, LogicalKeyboardKey.channelUp);
        expect(heard, [LogicalKeyboardKey.channelUp]);
      });
    }

    testWidgets(
      'and starts there as a dialog closes over a picture that came',
      (tester) async {
        for (final (reach, nested) in [
          (_remote, false),
          (_remote, true),
          (const ShellReach(), false),
        ]) {
          late BuildContext context;
          final app = _App(
            picture: null,
            top: const SizedBox(),
            bottom: Row(children: [_button('Play')]),
            ground: (inner) {
              context = inner;
              return _button('Home');
            },
          );
          await _show(
            tester,
            app,
            reach: reach,
            around: nested
                ? (frame) => Navigator(
                    onGenerateRoute: (_) =>
                        MaterialPageRoute<void>(builder: (_) => frame),
                  )
                : null,
          );
          if (reach == _remote) {
            await _key(tester, LogicalKeyboardKey.arrowDown);
            await _key(tester, LogicalKeyboardKey.arrowDown);
          }
          unawaited(
            showDialog<void>(
              context: context,
              useRootNavigator: true,
              builder: (context) => AlertDialog(actions: [_button('Cancel')]),
            ),
          );
          await _wait(tester);
          _layers.hideControls();
          app.picture = _picture;
          app.change();
          await _wait(tester);
          expect(
            _focused(tester, 'Play'),
            isFalse,
            reason: 'the dialog keeps the focus: $nested',
          );
          Navigator.of(context, rootNavigator: true).pop();
          await _wait(tester);
          if (reach == _remote) {
            expect(_layers.controlsShown, isTrue, reason: 'nested $nested');
            expect(_focused(tester, 'Play'), isTrue, reason: 'nested $nested');
          } else {
            await _key(tester, LogicalKeyboardKey.enter);
            expect(_focused(tester, 'Play'), isTrue);
          }
          await tester.pumpWidget(const SizedBox());
          _layers.showControls();
        }
      },
    );

    testWidgets('and is back with a hidden tab', (tester) async {
      final shown = ValueNotifier(true);
      addTearDown(shown.dispose);
      final heard = <LogicalKeyboardKey>[];
      final app = _App(start: PictureStart.picture, onKey: _hears(heard));
      _layers.hideControls();
      await _show(
        tester,
        app,
        reach: _remote,
        around: (frame) => ValueListenableBuilder(
          valueListenable: shown,
          builder: (context, on, _) => Stack(
            children: [
              KeptAlive(shown: on, child: frame),
              KeptAlive(shown: !on, child: _button('Other tab')),
            ],
          ),
        ),
      );
      for (final value in [false, true]) {
        shown.value = value;
        await _wait(tester);
      }
      await _key(tester, LogicalKeyboardKey.channelUp);
      expect(heard, [LogicalKeyboardKey.channelUp]);
    });

    testWidgets('and after a section of a ShellFrame and back', (tester) async {
      final heard = <LogicalKeyboardKey>[];
      final layout = ShellLayout();
      addTearDown(layout.dispose);
      final app = _App(start: PictureStart.picture, onKey: _hears(heard));
      _layers.hideControls();
      await _show(
        tester,
        app,
        reach: _remote,
        around: (frame) => ShellFrame(
          layout: layout,
          sections: [
            AppSection(
              id: 'film',
              label: 'Film',
              icon: Icons.movie,
              main: (context) => frame,
            ),
            AppSection(
              id: 'other',
              label: 'Other',
              icon: Icons.list,
              main: (context) => _button('Other thing'),
            ),
          ],
        ),
      );
      layout.select('other');
      await _wait(tester);
      layout.select('film');
      await _wait(tester);
      await _key(tester, LogicalKeyboardKey.channelUp);
      expect(heard, [LogicalKeyboardKey.channelUp]);
    });

    testWidgets('and not in controls that have gone with their list', (
      tester,
    ) async {
      await _show(tester, _App(lists: _channels()), reach: _remote);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.select);
      _layers.hideControls();
      _layers.close();
      await _wait(tester);
      expect(_controls(), isFalse);
      await _key(tester, LogicalKeyboardKey.select);
      expect(_focused(tester, 'Channels'), isTrue, reason: 'as it was left');
      expect(_pressed, ['Channels']);
    });
  });

  group('bars that are not shown', () {
    const other = ColoredBox(color: Colors.blue, child: SizedBox.expand());
    int all(Map<String, int> built) => built.values.fold(0, (a, b) => a + b);

    testWidgets('are not built again as another picture comes', (tester) async {
      Future<int> builds(_App app) async {
        await _show(tester, app);
        _layers.hideControls();
        await _wait(tester);
        final built = await _focusBuilds(tester, () {
          app.picture = other;
          app.change();
        });
        return all(built);
      }

      final without = await builds(
        _App()
          ..top = null
          ..bottom = null,
      );
      await tester.pumpWidget(const SizedBox());
      expect(await builds(_App()), without);
    });

    testWidgets('take what the app gives them anew', (tester) async {
      final app = _App();
      await _show(tester, app);
      _layers.hideControls();
      await _wait(tester);
      app.picture = other;
      app.change();
      await _wait(tester);
      app.bottom = SizedBox(
        height: 48,
        child: Row(children: [_button('Next')]),
      );
      app.change();
      await _wait(tester);
      expect(find.text('Play'), findsNothing);
      expect(find.text('Next'), findsOneWidget);

      _layers.showControls();
      await _wait(tester);
      expect(_within('Next'), isTrue);
      _layers.hideControls();
      await _wait(tester);
      expect(_within('Next'), isFalse);
    });
  });

  group('what the picture holds', () {
    // As the focus node a platform view makes over itself, and a button of the picture's own.
    late FocusNode inside;
    setUp(() {
      inside = FocusNode(debugLabel: 'the view');
      addTearDown(inside.dispose);
    });
    Widget held() => Focus(
      focusNode: inside,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _picture,
          Center(child: _button('Turn')),
        ],
      ),
    );
    Widget row() => SizedBox(
      height: 48,
      child: Row(
        children: [
          _button('Play'),
          _button('Channels'),
          const Spacer(),
          _button('Subtitles'),
        ],
      ),
    );
    bool turned(WidgetTester tester) =>
        inside.hasPrimaryFocus || _focused(tester, 'Turn');

    testWidgets('is no stop for the arrows', (tester) async {
      await _show(
        tester,
        _App(picture: held(), bottom: row()),
        reach: _remote,
      );
      expect(_focused(tester, 'Play'), isTrue);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focused(tester, 'Subtitles'), isTrue);
      final walk = await walkWithArrows((key) => _key(tester, key));
      expect(walk.reached, hasLength(4), reason: '$walk');
      expect(walk.missed, isEmpty);
      expect(walk.traps, isEmpty);
      expect(walk.lost, isEmpty);
    });

    testWidgets('is no stop for Tab, from the bars and the app\'s own', (
      tester,
    ) async {
      final app = _App(
        picture: held(),
        bottom: row(),
        child: Align(
          alignment: Alignment.centerRight,
          child: _button('Banner'),
        ),
      );
      await _show(tester, app);
      final stops = <String>{};
      for (var i = 0; i < 12; i++) {
        await _key(tester, LogicalKeyboardKey.tab);
        expect(turned(tester), isFalse, reason: 'press $i');
        for (final words in [
          'Leave',
          'Play',
          'Channels',
          'Subtitles',
          'Banner',
        ]) {
          if (_focused(tester, words)) stops.add(words);
        }
      }
      expect(stops, {'Leave', 'Play', 'Channels', 'Subtitles', 'Banner'});
    });

    testWidgets('has the focus where it is given it, and its keys', (
      tester,
    ) async {
      final heard = <LogicalKeyboardKey>[];
      final app = _App(
        picture: held(),
        bottom: row(),
        start: PictureStart.picture,
        onKey: _hears(heard),
      );
      await _show(tester, app);
      // As a click into a page does it.
      inside.requestFocus();
      await _wait(tester);
      expect(inside.hasPrimaryFocus, isTrue);
      await _key(tester, LogicalKeyboardKey.channelUp);
      expect(heard, [LogicalKeyboardKey.channelUp]);
      expect(inside.hasPrimaryFocus, isTrue);
      // And it is no trap: Tab leaves it for a control.
      await _key(tester, LogicalKeyboardKey.tab);
      expect(turned(tester), isFalse);
      expect(_inControls(tester) || _focused(tester, 'Subtitles'), isTrue);
    });
  });

  group('a control of the bars that asks for the focus', () {
    Widget asks(String words) => TextButton(
      autofocus: true,
      onPressed: () => _pressed.add(words),
      child: Text(words),
    );
    Widget row() => Row(children: [_button('Play'), asks('Subtitles')]);

    testWidgets('has it at a start that shows them', (tester) async {
      _layers.hideControls();
      await _show(tester, _App(bottom: row()), reach: _remote);
      expect(_focused(tester, 'Subtitles'), isTrue);
    });

    testWidgets('has it where it is a ToolButton', (tester) async {
      await _show(
        tester,
        _App(
          bottom: Row(
            children: [
              _button('Back'),
              ToolButton(
                icon: Icons.play_arrow,
                tooltip: 'Play',
                autofocus: true,
                onPressed: () => _pressed.add('Play'),
              ),
            ],
          ),
        ),
        reach: _remote,
      );
      await _key(tester, LogicalKeyboardKey.select);
      expect(_pressed, ['Play']);
    });

    testWidgets('has it each time a key shows them', (tester) async {
      await _show(tester, _App(bottom: row()), reach: _remote);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(_focused(tester, 'Play'), isTrue);
      for (var i = 0; i < 2; i++) {
        _layers.hideControls();
        await _wait(tester);
        await _key(tester, LogicalKeyboardKey.select);
        expect(_focused(tester, 'Subtitles'), isTrue, reason: 'time $i');
        await _key(tester, LogicalKeyboardKey.arrowLeft);
      }
    });

    testWidgets('has it at a picture that comes later, in the top bar too', (
      tester,
    ) async {
      final app = _App(
        picture: null,
        top: Row(children: [_button('Leave'), asks('Info')]),
        ground: (context) => _button('Home'),
      );
      await _show(tester, app, reach: _remote);
      // Another control was used over the ground.
      _focusOn(tester, 'Leave');
      await _wait(tester);
      _focusOn(tester, 'Home');
      await _wait(tester);
      app.picture = _picture;
      app.change();
      await _wait(tester);
      expect(_focused(tester, 'Info'), isTrue);
    });

    testWidgets('has it where it is a text field', (tester) async {
      _layers.hideControls();
      await _show(
        tester,
        _App(
          bottom: Row(
            children: [
              _button('Play'),
              const SizedBox(width: 200, child: TextField(autofocus: true)),
            ],
          ),
        ),
      );
      await _key(tester, LogicalKeyboardKey.enter);
      expect(
        tester.state<EditableTextState>(find.byType(EditableText)),
        isA<EditableTextState>().having(
          (field) => field.widget.focusNode.hasPrimaryFocus,
          'focused',
          isTrue,
        ),
      );
    });

    testWidgets('leaves a start on the picture, and a control that had gone', (
      tester,
    ) async {
      var gone = false;
      Widget bar() => Row(
        children: [
          asks('Subtitles'),
          if (!gone)
            KeyedSubtree(key: const Key('play'), child: _button('Play')),
          KeyedSubtree(key: const Key('next'), child: _button('Next')),
        ],
      );
      final app = _App(bottom: bar(), start: PictureStart.picture);
      await _show(tester, app, reach: _remote);
      expect(_focused(tester, 'Subtitles'), isFalse);
      await _key(tester, LogicalKeyboardKey.select);
      expect(_focused(tester, 'Subtitles'), isTrue);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focused(tester, 'Play'), isTrue);
      // Where what had the focus goes while they are shown, they are not shown anew.
      gone = true;
      app.bottom = bar();
      app.change();
      await _wait(tester);
      expect(_focused(tester, 'Subtitles'), isTrue, reason: 'the first');
    });
  });

  group('a text field', () {
    testWidgets('has the keys that type and edit, before the app', (
      tester,
    ) async {
      for (final reach in [const ShellReach(), _remote]) {
        final heard = <LogicalKeyboardKey>[];
        final words = TextEditingController();
        addTearDown(words.dispose);
        await _show(
          tester,
          _App(
            lists: _channels(
              walk: false,
              builder: (context) =>
                  TextField(autofocus: true, controller: words),
            ),
            onKey: (node, event) {
              if (event is KeyDownEvent) heard.add(event.logicalKey);
              return KeyEventResult.handled;
            },
          ),
          reach: reach,
        );
        await _open(tester);
        for (final typed in ['', 'abc']) {
          words.value = TextEditingValue(
            text: typed,
            selection: TextSelection.collapsed(offset: typed.length),
          );
          heard.clear();
          for (final key in [
            LogicalKeyboardKey.arrowUp,
            LogicalKeyboardKey.arrowDown,
            LogicalKeyboardKey.enter,
            LogicalKeyboardKey.select,
            LogicalKeyboardKey.channelUp,
            LogicalKeyboardKey.digit5,
            LogicalKeyboardKey.space,
            LogicalKeyboardKey.backspace,
            LogicalKeyboardKey.delete,
            LogicalKeyboardKey.home,
            LogicalKeyboardKey.end,
            LogicalKeyboardKey.arrowLeft,
            LogicalKeyboardKey.arrowRight,
          ]) {
            await _key(tester, key);
          }
          expect(heard, [
            LogicalKeyboardKey.arrowUp,
            LogicalKeyboardKey.arrowDown,
            LogicalKeyboardKey.enter,
            LogicalKeyboardKey.select,
            LogicalKeyboardKey.channelUp,
            // An empty field has no use for these two.
            if (typed.isEmpty) ...[
              LogicalKeyboardKey.arrowLeft,
              LogicalKeyboardKey.arrowRight,
            ],
          ], reason: '$typed ${reach.steering}');
        }
        await tester.pumpWidget(const SizedBox());
        _layers.close();
      }
    });

    testWidgets('has every key while it composes, Escape too', (tester) async {
      final heard = <LogicalKeyboardKey>[];
      await _show(
        tester,
        _App(
          lists: _channels(
            builder: (context) => const TextField(autofocus: true),
          ),
          onKey: _hears(heard),
        ),
      );
      await _open(tester);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'ni',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 0, end: 2),
        ),
      );
      await tester.pump();
      await _key(tester, LogicalKeyboardKey.enter);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(_layers.openList, 'channels');
      expect(heard, isEmpty);
    });

    testWidgets('in the controls keeps them', (tester) async {
      await _show(
        tester,
        _App(bottom: const SizedBox(height: 60, child: TextField())),
      );
      await tester.tap(find.byType(TextField));
      await _wait(tester, 30);
      expect(_layers.controlsShown, isTrue);
    });

    testWidgets('in a list is clear of a keyboard, and the picture stays', (
      tester,
    ) async {
      const phone = Size(400, 800);
      await _show(
        tester,
        _App(
          picture: const SizedBox.expand(key: Key('p')),
          lists: _channels(
            builder: (context) => const Column(
              children: [Text('Search'), TextField(autofocus: true)],
            ),
          ),
        ),
        size: phone,
      );
      await _open(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await _wait(tester);
      expect(tester.getRect(find.byType(TextField)).bottom, lessThan(481));
      expect(tester.getRect(find.byKey(const Key('p'))), Offset.zero & phone);
      expect(_layers.covered.value.bottom, greaterThan(320 + 48));
      _layers.close();
      await _wait(tester);
      expect(tester.getRect(find.text('Play')).bottom, lessThan(481));
      expect(_layers.covered.value.bottom, 320 + 48);
    });
  });

  group("a menu of Flutter's own", () {
    for (final (name, reach) in [
      ('opened by a remote', _remote),
      ('opened by a pointer', const ShellReach()),
    ]) {
      testWidgets('$name keeps the controls, and Back closes it first', (
        tester,
      ) async {
        final menu = MenuController();
        final app = _App(
          hideWhileFocused: true,
          bottom: MenuAnchor(
            controller: menu,
            menuChildren: [
              MenuItemButton(onPressed: () {}, child: const Text('Subtitles')),
            ],
            builder: (context, c, _) => _button('Play', c.open),
          ),
        );
        await _show(tester, app, reach: reach, pushed: true);
        Future<void> open() async {
          if (reach == _remote) {
            await _key(tester, LogicalKeyboardKey.arrowRight);
            await _key(tester, LogicalKeyboardKey.select);
          } else {
            await tester.tap(find.text('Play'));
            await _wait(tester);
          }
          expect(menu.isOpen, isTrue);
        }

        await open();
        await _wait(tester, 30);
        expect((menu.isOpen, _layers.controlsShown), (true, true));
        if (reach == _remote) {
          await _back(tester);
          expect((menu.isOpen, _layers.controlsShown), (false, true));
          await open();
          await _key(tester, LogicalKeyboardKey.goBack);
          expect((menu.isOpen, _layers.controlsShown), (false, true));
        } else {
          expect(_layers.back(), isTrue);
          await _wait(tester);
          expect(menu.isOpen, isFalse);
          await _wait(tester, 5);
          expect(_layers.controlsShown, isFalse);
        }
      }, variant: TargetPlatformVariant({TargetPlatform.windows}));
    }
  });

  group("caney's menus", () {
    testWidgets('keep the controls, wherever they are over the frame', (
      tester,
    ) async {
      await _show(tester, _App(child: _menuBeside()));
      await tester.tap(find.byIcon(Icons.subtitles));
      await _wait(tester, 30);
      expect(find.text('English'), findsOneWidget);
      expect(_layers.controlsShown, isTrue);
    });

    for (final watched in [true, false]) {
      testWidgets('close at Back before anything of the frame'
          '${watched ? '' : ', in an app not started by WindowsHost'}', (
        tester,
      ) async {
        if (watched) {
          watchMenuBack();
          addTearDown(unwatchMenuBack);
        }
        _layers.hideControls();
        await _show(tester, _App(child: _menuBeside()), reach: _remote);
        _layers.hideControls();
        await _wait(tester);
        await tester.tap(find.byIcon(Icons.subtitles));
        await _wait(tester);
        // The controls come while the menu is open: it is still the first that Back closes.
        _layers.showControls();
        await _wait(tester);
        await _back(tester);
        expect(find.text('English'), findsNothing);
        expect(_layers.controlsShown, isTrue);
      });
    }
    for (final watched in [true, false]) {
      testWidgets('a BackHandler in the frame goes before its list and controls'
          '${watched ? '' : ', in an app not started by WindowsHost'}', (
        tester,
      ) async {
        if (watched) {
          watchMenuBack();
          addTearDown(unwatchMenuBack);
        }
        var stepped = 0;
        final deep = ValueNotifier(true);
        addTearDown(deep.dispose);
        Widget step(Widget child) => ValueListenableBuilder(
          valueListenable: deep,
          builder: (_, taken, _) => BackHandler(
            onBack: taken
                ? () {
                    stepped++;
                    deep.value = false;
                  }
                : null,
            child: child,
          ),
        );
        for (final inList in [false, true]) {
          stepped = 0;
          deep.value = true;
          await _show(
            tester,
            inList
                ? _App(
                    lists: _channels(
                      builder: (context) => step(_rows(context)),
                    ),
                  )
                : _App(child: step(const SizedBox())),
            reach: _remote,
            pushed: true,
          );
          if (inList) await _open(tester);
          _layers.showControls();
          await _wait(tester);
          (int, bool, String?) now() =>
              (stepped, _layers.controlsShown, _layers.openList);
          final list = inList ? 'channels' : null;
          await _back(tester);
          expect(now(), (1, true, list), reason: 'in a list: $inList');
          await _back(tester);
          expect(now(), (1, inList, null), reason: 'in a list: $inList');
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  });

  testWidgets('a panel that takes no keys has no focus, and takes a press', (
    tester,
  ) async {
    for (final reach in [const ShellReach(), _remote]) {
      _pressed.clear();
      await _show(
        tester,
        _App(lists: _channels(takesKeys: false, edge: PictureEdge.end)),
        reach: reach,
      );
      await _open(tester);
      for (var i = 0; i < 7; i++) {
        await _key(
          tester,
          reach == _remote
              ? LogicalKeyboardKey.arrowRight
              : LogicalKeyboardKey.tab,
        );
        expect(
          [0, 1, 2].any((i) => _focused(tester, 'Channel $i')),
          isFalse,
          reason: '${reach.steering} after $i',
        );
      }
      await tester.tap(find.text('Channel 1'));
      expect(_pressed, ['Channel 1']);
      _layers.close();
      await _wait(tester);
    }
  });

  for (final watched in [true, false]) {
    testWidgets('two frames on one route: Back and the timer serve both'
        '${watched ? '' : ', in an app not started by WindowsHost'}', (
      tester,
    ) async {
      if (watched) {
        watchMenuBack();
        addTearDown(unwatchMenuBack);
      }
      final other = PictureLayers();
      addTearDown(other.dispose);
      await _show(
        tester,
        _App(lists: _channels(), start: PictureStart.picture),
        reach: _remote,
        pushed: true,
        around: (frame) => Row(
          children: [
            Expanded(child: frame),
            Expanded(
              child: PictureFrame(
                layers: other,
                picture: _picture,
                start: PictureStart.picture,
                bottom: _button('PlayB'),
              ),
            ),
          ],
        ),
      );
      await _wait(tester, 6);
      expect((_layers.controlsShown, other.controlsShown), (false, false));
      _layers.showControls();
      other.showControls();
      await _wait(tester);
      await _back(tester);
      expect([_layers.controlsShown, other.controlsShown]..sort(_off), [
        false,
        true,
      ], reason: 'one a press');
      await _back(tester);
      expect((_layers.controlsShown, other.controlsShown), (false, false));
      expect(find.text('before'), findsNothing);
      await _back(tester);
      expect(find.text('before'), findsOneWidget);
    });
  }

  testWidgets('a bar has what the other leaves, the top one at most half', (
    tester,
  ) async {
    const bottom = Column(
      mainAxisSize: MainAxisSize.min,
      children: [SizedBox(height: 120), SizedBox(height: 90)],
    );
    for (final (top, covered) in [
      (48.0, const EdgeInsets.only(top: 48, bottom: 210)),
      (400.0, const EdgeInsets.only(top: 180, bottom: 180)),
    ]) {
      await _show(
        tester,
        _App(
          top: SizedBox(height: top),
          bottom: bottom,
        ),
        size: const Size(780, 360),
      );
      expect(_layers.covered.value, covered);
    }
  });

  testWidgets('a sheet opened again as it goes is where it was', (
    tester,
  ) async {
    await _show(tester, _App(lists: _channels()), size: const Size(400, 800));
    await _open(tester);
    final at = tester.getTopLeft(find.text('Channel 0'));
    await tester.drag(find.text('Channel 0'), const Offset(0, 120));
    await tester.pump(const Duration(milliseconds: 20));
    expect(_layers.openList, isNull);
    await _open(tester);
    expect(tester.getTopLeft(find.text('Channel 0')), at);
  });

  testWidgets('another mayHide is heard, and the one before no more', (
    tester,
  ) async {
    final app = _App();
    final first = app.mayHide;
    await _show(tester, app);
    await _wait(tester, 5);
    expect(_controls(), isFalse);
    app.mayHide = ValueNotifier(false);
    app.change();
    await _wait(tester);
    expect(_controls(), isTrue, reason: 'as it turns false');
    app.mayHide.value = true;
    await _wait(tester);
    await _wait(tester, 5);
    expect(_controls(), isFalse);
    first.value = false;
    await _wait(tester);
    expect(_controls(), isFalse, reason: 'nobody hears it');
  });

  testWidgets('other layers are the frame\'s, and the ones before no more', (
    tester,
  ) async {
    final app = _App(lists: _channels());
    await _show(tester, app);
    final before = _layers;
    _App.layers = PictureLayers();
    addTearDown(_App.layers.dispose);
    app.change();
    await _wait(tester);
    _layers.hideControls();
    await _wait(tester);
    expect(_controls(), isFalse);
    before.open('channels');
    await _wait(tester);
    expect(find.text('Channel 0'), findsNothing);
    await _open(tester);
    expect(find.text('Channel 0'), findsOneWidget);
    expect(before.back(), isTrue, reason: 'its own list, and no frame\'s');
    await _wait(tester);
    expect(_layers.openList, 'channels');
  });

  testWidgets('a list at the top or the bottom is counted in covered', (
    tester,
  ) async {
    for (final edge in [PictureEdge.top, PictureEdge.bottom]) {
      _layers.hideControls();
      await _show(tester, _App(lists: _channels(edge: edge)));
      await _open(tester);
      final height = _list(tester).height;
      expect(
        _layers.covered.value,
        edge == PictureEdge.top
            ? EdgeInsets.only(top: height)
            : EdgeInsets.only(bottom: height),
      );
      _layers.close();
      await _wait(tester);
    }
  });

  testWidgets('a hidden frame has no Back', (tester) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await _show(
      tester,
      _App(lists: _channels()),
      pushed: true,
      around: (frame) => ValueListenableBuilder(
        valueListenable: shown,
        builder: (context, on, _) => KeptAlive(shown: on, child: frame),
      ),
    );
    await _open(tester);
    shown.value = false;
    await _wait(tester);
    await _back(tester);
    expect(find.text('before'), findsOneWidget);
  });

  group('over the ground', () {
    testWidgets('the controls are there, and nothing takes them off', (
      tester,
    ) async {
      final app = _App(ground: (context) => const SizedBox.expand());
      await _show(tester, app);
      await _wait(tester, 6);
      expect(_controls(), isFalse);
      app.picture = null;
      app.change();
      await _wait(tester);
      expect(_within('Play'), isTrue);
      expect(_layers.covered.value, const EdgeInsets.only(top: 48, bottom: 48));
      _layers.showControls();
      _layers.hideControls();
      await _wait(tester, 30);
      await tester.tapAt(_middle);
      final mouse = await _mouse(tester, _middle);
      await mouse.moveBy(const Offset(9, 9));
      await _wait(tester, 30);
      expect(_within('Play'), isTrue);
      expect(_within('Leave'), isTrue);
      // The picture has them as `controlsShown` says, which nothing over the ground turned.
      app.picture = _picture;
      app.change();
      await _wait(tester);
      expect(_controls(), isFalse);
    });

    testWidgets('Back leaves them and goes on', (tester) async {
      for (final picture in [true, false]) {
        final app = _App(picture: picture ? _picture : null);
        await _show(tester, app, reach: _remote, pushed: true);
        app.picture = null;
        app.change();
        await _wait(tester);
        await _back(tester);
        expect(find.text('before'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  testWidgets('a list keeps clear of the edges it reaches, once', (
    tester,
  ) async {
    for (final (edge, fills, left, right) in [
      (PictureEdge.start, false, 48.0, 408.0),
      (PictureEdge.end, false, 392.0, 752.0),
      (PictureEdge.start, true, 48.0, 752.0),
      (PictureEdge.top, false, 48.0, 752.0),
    ]) {
      late EdgeInsets inside;
      await _show(
        tester,
        _App(
          lists: _channels(
            edge: edge,
            fillsNarrow: fills,
            builder: (context) {
              inside = MediaQuery.paddingOf(context);
              return SizedBox(
                key: const Key('rows'),
                width: double.infinity,
                height: 100,
                child: _button('Channel 0'),
              );
            },
          ),
        ),
        media: (media) => media.copyWith(
          padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 27),
        ),
      );
      await _open(tester);
      final rows = tester.getRect(find.byKey(const Key('rows')));
      expect(inside, EdgeInsets.zero, reason: '$edge');
      expect((rows.left, rows.right), (left, right), reason: '$edge $fills');
      _layers.close();
      await _wait(tester);
    }
  });

  group('a bar over a picture', () {
    MediaQueryData inset(MediaQueryData media) =>
        media.copyWith(padding: const EdgeInsets.fromLTRB(10, 30, 0, 20));

    testWidgets('fades into it where its side is dark', (tester) async {
      await _show(
        tester,
        _App(),
        media: inset,
        theme: BasicLooks.neutral.theme(Brightness.light),
      );
      expect(_fades, findsNWidgets(2));
      expect(
        tester.getRect(_fades.first),
        const Rect.fromLTRB(0, 78, 800, 126),
      );
      expect(
        tester.getRect(_fades.last),
        const Rect.fromLTRB(0, 484, 800, 532),
      );
      // What stands clear of the bars stands clear of their fade.
      expect(
        _layers.covered.value,
        const EdgeInsets.only(top: 126, bottom: 116),
      );
      // A press there is the picture's.
      await tester.tapAt(const Offset(400, 500));
      await _wait(tester);
      expect(_controls(), isFalse);
    });

    testWidgets('counts no fade in covered once high contrast takes it', (
      tester,
    ) async {
      final app = _App();
      final theme = BasicLooks.neutral.theme(Brightness.light);
      await _show(tester, app, theme: theme);
      expect(_layers.covered.value, const EdgeInsets.only(top: 96, bottom: 96));
      await _show(
        tester,
        app,
        theme: theme,
        media: (media) => media.copyWith(highContrast: true),
      );
      expect(_fades, findsNothing);
      expect(_layers.covered.value, const EdgeInsets.only(top: 48, bottom: 48));
    });

    testWidgets('lets every look\'s words read over white', (tester) async {
      for (final look in BasicLooks.all) {
        await _show(tester, _App(), theme: look.theme(Brightness.light));
        final theme = Theme.of(tester.element(find.text('Play')));
        final tokens = theme.extension<LookTokens>()!;
        final ground = _ground(tester, 'Play');
        expect(ground.a, lessThan(1), reason: look.id);
        for (final words in [
          theme.colorScheme.onSurface,
          tokens.muted,
          tokens.accent,
        ]) {
          expect(
            contrastRatio(words, Color.alphaBlend(ground, Colors.white)),
            greaterThanOrEqualTo(4.5),
            reason: '${look.id} $words',
          );
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('is solid in high contrast, without a dark side, over the '
        'ground, and a list is always', (tester) async {
      Future<void> solid(
        String why,
        ThemeData theme, {
        bool high = false,
        Widget? picture = _picture,
      }) async {
        await _show(
          tester,
          _App(picture: picture, lists: _channels()),
          theme: theme,
          media: (media) => media.copyWith(highContrast: high),
        );
        expect(_ground(tester, 'Play').a, 1, reason: why);
        expect(_fades, findsNothing, reason: why);
        await tester.pumpWidget(const SizedBox());
      }

      final look = BasicLooks.neutral.theme(Brightness.light);
      await solid('the system asks', look, high: true);
      await solid(
        'the look\'s high contrast',
        BasicLooks.neutral.theme(Brightness.light, highContrast: true),
      );
      await solid('no dark side', ThemeData(brightness: Brightness.light));
      await solid('the ground', look, picture: null);
      await _show(tester, _App(lists: _channels()), theme: look);
      await _open(tester);
      expect(_ground(tester, 'Channel 0').a, 1);
    });
  });

  testWidgets('a screen reader can have the controls back', (tester) async {
    final handle = tester.ensureSemantics();
    _layers.hideControls();
    await _show(tester, _App());
    final picture = find.semantics.byLabel('Show the controls');
    tester.semantics.tap(picture);
    await _wait(tester);
    expect(_controls(), isTrue);
    expect(find.semantics.byLabel('Show the controls'), findsNothing);
    handle.dispose();
  });

  testWidgets('a picture under the layers is not built or laid out again', (
    tester,
  ) async {
    var builds = 0, layouts = 0;
    final app = _App(
      picture: Builder(
        builder: (context) {
          builds++;
          return _Laid(onLayout: () => layouts++, child: _picture);
        },
      ),
      lists: {
        ..._channels(),
        'guide': PictureList(edge: PictureEdge.all, builder: _rows),
      },
    );
    await _show(tester, app, reach: _remote);
    expect(builds, 1);
    final before = (builds, layouts);
    for (final change in <VoidCallback>[
      _layers.hideControls,
      _layers.showControls,
      _layers.holdControls,
      () => _layers.holdControls(false),
      () => _layers.open('channels'),
      () => _layers.open('guide'),
      _layers.close,
      () => app.mayHide.value = false,
      () => app.mayHide.value = true,
      app.change,
      () {
        app.lists = _channels(takesKeys: false);
        app.change();
      },
      () => _layers.open('channels'),
      _layers.close,
    ]) {
      change();
      await _wait(tester);
    }
    await tester.tapAt(_middle);
    await _wait(tester, 10);
    await _key(tester, LogicalKeyboardKey.select);
    expect((builds, layouts), before);
  });
}

/// Keeps a scroll of its own, which begins at [offset].
class _Scrolled extends StatefulWidget {
  const _Scrolled({
    required this.offset,
    required this.made,
    required this.builder,
  });

  final double offset;
  final ValueChanged<ScrollController> made;
  final Widget Function(BuildContext context, ScrollController scroll) builder;

  @override
  State<_Scrolled> createState() => _ScrolledState();
}

class _ScrolledState extends State<_Scrolled> {
  late final _scroll = ScrollController(initialScrollOffset: widget.offset);

  @override
  void initState() {
    super.initState();
    widget.made(_scroll);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _scroll);
}

/// Sorts what is off before what is on.
int _off(bool a, bool b) => (a ? 1 : 0) - (b ? 1 : 0);

class _Counted extends StatefulWidget {
  const _Counted({required this.onInit, required this.child});

  final VoidCallback onInit;
  final Widget child;

  @override
  State<_Counted> createState() => _CountedState();
}

class _CountedState extends State<_Counted> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Says each time it is laid out.
class _Laid extends SingleChildRenderObjectWidget {
  const _Laid({required this.onLayout, required super.child});

  final VoidCallback onLayout;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLaid(onLayout);

  @override
  void updateRenderObject(BuildContext context, _RenderLaid renderObject) =>
      renderObject.onLayout = onLayout;
}

class _RenderLaid extends RenderProxyBox {
  _RenderLaid(this.onLayout);

  VoidCallback onLayout;

  @override
  void performLayout() {
    onLayout();
    super.performLayout();
  }
}
