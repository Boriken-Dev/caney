// PictureFrame in a browser: a platform view keeps taps and moves from Flutter, and in full screen Escape is the
// browser's.
@TestOn('chrome')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;

import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

@JS('Object.defineProperty')
external void _define(JSObject on, String name, JSObject how);

// A test has no click to enter full screen with: the document is made to say it is.
void _sayFullScreen() {
  final document = web.document as JSObject;
  final how = JSObject()
    ..setProperty('configurable'.toJS, true.toJS)
    ..setProperty('get'.toJS, (() => web.document.body).toJS);
  _define(document, 'fullscreenElement', how);
  addTearDown(() => document.delete('fullscreenElement'.toJS));
}

// A widget test drops the messages that make a platform view, unless the page's engine is told not to.
void _makePlatformViews() {
  final before = ui_web.TestEnvironment.instance;
  ui_web.TestEnvironment.setUp(
    const ui_web.TestEnvironment(
      forceTestFonts: true,
      disableFontFallbacks: true,
      keepSemanticsDisabledOnUpdate: true,
      defaultToTestUrlStrategy: true,
    ),
  );
  addTearDown(() => ui_web.TestEnvironment.setUp(before));
}

final _video = HtmlElementView.fromTagName(
  tagName: 'iframe',
  onElementCreated: (element) => (element as web.HTMLElement).style.cssText =
      'width:100%;height:100%;border:0',
);

Widget _button(String words) =>
    TextButton(onPressed: () {}, child: Text(words));

/// Two buttons together and a third far along, so that the picture's middle is nearer than the third.
Widget _row() => SizedBox(
  height: 48,
  child: Row(
    children: [
      _button('Play'),
      _button('Forward'),
      const Spacer(),
      _button('Subtitles'),
    ],
  ),
);

/// Whether the focus is on the node a platform view makes for itself.
bool _onView() =>
    FocusManager.instance.primaryFocus?.debugLabel?.startsWith(
      'PlatformView',
    ) ??
    false;

/// The words of the button that has the focus; null where it is on something else.
String? _focused(WidgetTester tester) {
  for (final words in ['Play', 'Forward', 'Subtitles', 'Channel 0']) {
    final at = find.text(words);
    if (at.evaluate().isNotEmpty &&
        Focus.of(tester.element(at)).hasPrimaryFocus) {
      return words;
    }
  }
  return null;
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<PictureLayers> _show(
  WidgetTester tester, {
  WebPointer webPointer = WebPointer.frame,
  Duration hideAfter = const Duration(minutes: 1),
  Steering steering = Steering.pointer,
  GlobalKey<NavigatorState>? navigator,
  Widget? bottom,
}) async {
  _makePlatformViews();
  // What the page's events bring is dropped by a test unless it asks for them.
  tester.binding.shouldPropagateDevicePointerEvents = true;
  addTearDown(() => tester.binding.shouldPropagateDevicePointerEvents = false);
  final layers = PictureLayers();
  final frame = Material(
    child: PictureFrame(
      layers: layers,
      picture: _video,
      webPointer: webPointer,
      hideAfter: hideAfter,
      bottom: bottom ?? _button('Play'),
      lists: {
        'channels': PictureList(
          edge: PictureEdge.start,
          builder: (context) =>
              TextButton(onPressed: () {}, child: const Text('Channel 0')),
        ),
      },
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigator,
      builder: (context, child) => ShellReachScope(
        reach: ShellReach(steering: steering),
        child: child!,
      ),
      home: navigator == null ? frame : const Scaffold(body: Text('before')),
    ),
  );
  navigator?.currentState!.push(MaterialPageRoute<void>(builder: (_) => frame));
  await tester.pumpAndSettle();
  // The page's element comes a frame or two after the widget.
  await tester.pump(const Duration(milliseconds: 100));
  return layers;
}

/// What the page has on top at the middle of [element].
web.Element _topAt(web.Element element) {
  final box = element.getBoundingClientRect();
  return web.document.elementFromPoint(
    box.left + box.width / 2,
    box.top + box.height / 2,
  )!;
}

void _pointer(
  web.Element on,
  String type, {
  int x = 400,
  int y = 300,
  int buttons = 0,
}) => on.dispatchEvent(
  web.PointerEvent(
    type,
    web.PointerEventInit(
      bubbles: true,
      cancelable: true,
      composed: true,
      pointerId: 1,
      pointerType: 'mouse',
      clientX: x,
      clientY: y,
      button: type == 'pointermove' ? -1 : 0,
      buttons: buttons,
    ),
  ),
);

Future<void> _click(WidgetTester tester, web.Element on) async {
  _pointer(on, 'pointerdown', buttons: 1);
  _pointer(on, 'pointerup');
  await tester.pumpAndSettle();
}

void main() {
  // Real frames: only they put a platform view's element in the page, at one pixel of it to one of the test.
  LiveTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets(
    "over a platform view an element of the frame's own takes the pointer",
    (tester) async {
      final layers = await _show(tester);
      final video = web.document.querySelector('iframe')!;
      final over = _topAt(video);
      expect(over.getAttribute('data-caney'), 'picture-catch');

      await _click(tester, over);
      expect(layers.controlsShown, isFalse, reason: 'a tap takes them off');
      await _click(tester, over);
      expect(layers.controlsShown, isTrue);

      layers.hideControls();
      await tester.pumpAndSettle();
      _pointer(over, 'pointermove', x: 200, y: 200);
      _pointer(over, 'pointermove', x: 260, y: 220);
      await tester.pumpAndSettle();
      expect(layers.controlsShown, isTrue, reason: "a mouse's move shows them");
    },
  );

  testWidgets(
    'a platform view in the picture is no stop for the arrows or Tab',
    (tester) async {
      await _show(
        tester,
        webPointer: WebPointer.flutter,
        steering: Steering.arrows,
        bottom: _row(),
      );
      expect(web.document.querySelector('iframe'), isNotNull);
      expect(_focused(tester), 'Play');
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focused(tester), 'Subtitles');
      // Back with Shift+Tab, where the view's node, first in reading order, would be next.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      for (final words in ['Forward', 'Play']) {
        await _key(tester, LogicalKeyboardKey.tab);
        expect(_focused(tester), words);
      }
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_onView(), isFalse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    },
  );

  testWidgets("the frame's own elements under the controls and a list are no "
      'stop either', (tester) async {
    final layers = await _show(
      tester,
      webPointer: WebPointer.picture,
      bottom: _row(),
    );
    final stops = <String?>{};
    for (var i = 0; i < 8; i++) {
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_onView(), isFalse, reason: 'the bars, press $i');
      stops.add(_focused(tester));
    }
    expect(stops..remove(null), {'Play', 'Forward', 'Subtitles'});
    layers.open('channels');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_focused(tester), 'Channel 0');
    for (var i = 0; i < 4; i++) {
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_onView(), isFalse, reason: 'the list, press $i');
    }
  });

  testWidgets('one with a use of its own keeps the pointer, and the controls '
      'stay', (tester) async {
    final layers = await _show(
      tester,
      webPointer: WebPointer.picture,
      hideAfter: const Duration(milliseconds: 300),
    );
    final video = web.document.querySelector('iframe')!;
    expect(_topAt(video).tagName, 'IFRAME');
    // No tap or move would bring them back.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(layers.controlsShown, isTrue);
    // Their buttons are pressed all the same: there is something of the frame's own under them.
    final button = tester.getCenter(find.text('Play'));
    expect(
      web.document
          .elementFromPoint(button.dx, button.dy)!
          .getAttribute('data-caney'),
      'picture-catch',
    );
  });

  testWidgets('Back and Escape close the list, and in full screen Escape is '
      "the browser's", (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    final layers = await _show(
      tester,
      steering: Steering.arrows,
      navigator: navigator,
    );
    layers.open('channels');
    await tester.pumpAndSettle();
    _sayFullScreen();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(layers.openList, 'channels');
    expect(find.byType(PictureFrame), findsOneWidget);
    (web.document as JSObject).delete('fullscreenElement'.toJS);

    for (final step in [
      () => expect(layers.openList, isNull),
      () => expect(layers.controlsShown, isFalse),
      () => expect(find.byType(PictureFrame), findsNothing),
    ]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      step();
    }
  });
}
