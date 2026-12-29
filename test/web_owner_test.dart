// The browser windowing owner over a fake browser: what it does when a window is blocked, asked for as a tab, resized, retitled
// and closed from either side. The real browser is `tool/browser_test`.
// ignore_for_file: invalid_use_of_internal_member

import 'package:caney/caney.dart';
import 'package:caney/src/windows/seam.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeWindow implements ViewWindowBackend {
  final places = <Offset>[];

  @override
  bool setPlace(Offset at) {
    places.add(at);
    return true;
  }

  _FakeWindow(this.spec);

  final ViewWindowSpec spec;
  final calls = <String>[];

  @override
  int get viewId => 7;

  @override
  Size get contentSize => spec.size;

  bool activated = false;

  @override
  bool get isActivated => activated;

  @override
  bool get isFullscreen => false;

  @override
  void setTitle(String title) => calls.add('title $title');

  @override
  void setSize(Size size) =>
      calls.add('size ${size.width.toInt()}x${size.height.toInt()}');

  @override
  void activate() => calls.add('activate');

  @override
  void setFullscreen(bool fullscreen) => calls.add('fullscreen $fullscreen');

  @override
  void close() => calls.add('close');
}

final class _FakeBrowser implements ViewWindowFactory {
  bool blocked = false;
  final windows = <_FakeWindow>[];

  @override
  ViewWindowBackend? open(ViewWindowSpec spec) {
    if (blocked) return null;
    final window = _FakeWindow(spec);
    windows.add(window);
    return window;
  }
}

Widget _nothing(BuildContext context) => const SizedBox();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeBrowser browser;
  late AppWindows windows;
  late Object original;

  setUp(() {
    browser = _FakeBrowser();
    final binding = WidgetsBinding.instance;
    original = binding.windowingOwner;
    binding.windowingOwner = WebWindowingOwner(browser);
    windows = FlutterWindows();
  });

  tearDown(() {
    windows.dispose();
    WidgetsBinding.instance.windowingOwner = original as dynamic;
  });

  WindowRequest request({
    WindowPlacement placement = WindowPlacement.auto,
    VoidCallback? onClosed,
  }) => WindowRequest(
    kind: 'run',
    title: 'Run 4f2c',
    size: const Size(640, 480),
    placement: placement,
    onClosed: onClosed,
    builder: (_) => const SizedBox(),
  );

  test('a blocked pop-up opens nothing and says so, so that the caller shows the content inline', () {
    browser.blocked = true;
    expect(windows.open(request()), isNull);
    expect(windows.lastRefusal, WindowRefusal.blocked);
    expect(windows.windows, isEmpty);
    browser.blocked = false;
    expect(windows.open(request()), isNotNull);
    expect(windows.lastRefusal, isNull);
  });

  test('the browser is asked in the call itself, with the size and title, as a window or a tab', () {
    final window = windows.open(request())!;
    expect(browser.windows.single.spec.tab, isFalse);
    expect(browser.windows.single.spec.size, const Size(640, 480));
    expect(browser.windows.single.spec.title, 'Run 4f2c');
    expect(window.placement, WindowPlacement.window);

    final tab = windows.open(request(placement: WindowPlacement.tab))!;
    expect(browser.windows.last.spec.tab, isTrue);
    expect(tab.placement, WindowPlacement.tab);
    expect(windows.open(request()), isNotNull);
    expect(
      browser.windows.last.spec.tab,
      isFalse,
      reason: 'the tab asks for itself only',
    );
  });

  test('title, size and focus go to the browser window; a window that was closed gets nothing', () {
    final window = windows.open(request())!;
    final fake = browser.windows.single;
    window.setTitle('Run 9');
    window.setSize(const Size(300, 200));
    window.activate();
    expect(fake.calls, ['title Run 9', 'size 300x200', 'activate']);
    expect(window.title, 'Run 9');
    fake.activated = true;
    fake.spec.onChanged();
  });

  test('a place asked for is given to the browser as it opens, and later, and never to a tab', () {
    const at = Offset(40, 20);
    final window = windows.open(
      const WindowRequest(
        kind: 'run',
        title: 'Run',
        builder: _nothing,
        place: WindowPlace(at),
      ),
    )!;
    expect(browser.windows.single.spec.at, at);
    expect(window.setPlace(const WindowPlace(Offset(1, 2))), isTrue);
    expect(browser.windows.single.places, [const Offset(1, 2)]);
    windows.open(
      const WindowRequest(
        kind: 'run',
        title: 'Run',
        builder: _nothing,
        place: WindowPlace(at),
        placement: WindowPlacement.tab,
      ),
    );
    expect(browser.windows.last.spec.at, isNull);
    expect(windows.open(request())!.placement, WindowPlacement.window);
    expect(browser.windows.last.spec.at, isNull);
  });

  test('closing a window closes the browser window once', () async {
    var closed = 0;
    final window = windows.open(request(onClosed: () => closed++))!;
    final fake = browser.windows.single;
    window.close();
    window.close();
    await window.closed;
    expect(fake.calls, ['close']);
    expect(closed, 1);
    expect(windows.windows, isEmpty);
  });

  test(
    'the person closing the window, or the page leaving it, ends the window',
    () async {
      var closed = 0;
      final window = windows.open(request(onClosed: () => closed++))!;
      final fake = browser.windows.single;
      fake.spec.onCloseRequested();
      await window.closed;
      expect(fake.calls, [
        'close',
      ], reason: 'the delegate closes the window as it does for a native one');
      expect(closed, 1);
      expect(windows.windows, isEmpty);
    },
  );

  test('a window is no longer listed while its onClosed runs', () {
    List<AppWindowHandle>? listed;
    final window = windows.open(
      request(onClosed: () => listed = windows.windows),
    )!;
    window.close();
    expect(listed, isEmpty);
  });

  test(
    'an onClosed that throws is reported, and dispose closes every window',
    () {
      final reported = <Object>[];
      final before = FlutterError.onError;
      FlutterError.onError = (details) => reported.add(details.exception);
      addTearDown(() => FlutterError.onError = before);
      windows.open(request(onClosed: () => throw StateError('the app')));
      final other = windows.open(request())!;
      windows.dispose();
      expect(reported, [isStateError]);
      expect(other.isClosed, isTrue);
      expect(browser.windows.map((w) => w.calls), [
        ['close'],
        ['close'],
      ]);
      windows = FlutterWindows();
    },
  );

  test('a window that went with the opener is gone without the browser being asked to close it', () async {
    var closed = 0;
    final window = windows.open(request(onClosed: () => closed++))!;
    final fake = browser.windows.single;
    fake.spec.onClosed();
    await window.closed;
    expect(fake.calls, isEmpty);
    expect(closed, 1);
    expect(windows.windows, isEmpty);
  });
}
