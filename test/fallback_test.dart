// The fallback: what a second copy of the app is told, the link it reaches the opener over, and a backend that owns the window.
import 'dart:async';
import 'dart:ui' show Size;

import 'package:caney/caney.dart';
import 'package:flutter/widgets.dart' show SizedBox;
import 'package:flutter_test/flutter_test.dart';

WindowRequest _request({
  Map<String, String> args = const {},
  WindowPlacement placement = WindowPlacement.auto,
  void Function()? onClosed,
}) => WindowRequest(
  kind: 'run',
  title: 'Run 4f2c',
  args: args,
  placement: placement,
  onClosed: onClosed,
  builder: (_) => const SizedBox(),
);

final class _FakeBackend implements WindowBackend {
  _FakeBackend({this.client = 'panel'});

  @override
  final String client;
  final opened = <(WindowLaunch, Size)>[];
  final focused = <String>[];
  final closedLinks = <String>[];
  final gone = StreamController<int>.broadcast();
  bool failToOpen = false;
  var _ids = 100;

  @override
  Future<int> open(WindowLaunch launch, Size size) async {
    if (failToOpen) throw StateError('no window for you');
    opened.add((launch, size));
    return _ids++;
  }

  @override
  Future<void> focus(String link) async => focused.add(link);

  @override
  Future<void> close(String link) async => closedLinks.add(link);

  @override
  Stream<int> get closed => gone.stream;
}

void main() {
  group('WindowLaunch', () {
    const launch = WindowLaunch(
      link: 'abc123',
      kind: 'run',
      title: 'Run 4f2c',
      session: 's1',
      args: {'run': '4f2c', 'tab': 'logs'},
    );

    test('is an address query and back', () {
      final address = launch.applyTo(
        Uri.parse('https://example.test/app/?theme=dark'),
      );
      expect(
        address.queryParameters['theme'],
        'dark',
        reason: 'the page\'s own query stays',
      );
      expect(WindowLaunch.fromUri(address), launch);
    });

    test('is text and back, and only its own text', () {
      expect(WindowLaunch.decode(launch.encode()), launch);
      expect(WindowLaunch.decode('{"link":"x"}'), isNull);
      expect(WindowLaunch.decode('not json'), isNull);
      expect(WindowLaunch.decode('[1]'), isNull);
    });

    test('an address that is not a second copy\'s holds none', () {
      expect(
        WindowLaunch.fromUri(Uri.parse('https://example.test/?x=1')),
        isNull,
      );
      expect(
        WindowLaunch.fromUri(Uri.parse('https://example.test/?caney_window=')),
        isNull,
      );
    });

    test('takes the text arguments it can and drops the rest', () {
      final address = Uri(
        queryParameters: {'caney_window': 'l', 'caney_args': '{"a":"1","b":2}'},
      );
      expect(WindowLaunch.fromUri(address)!.args, {'a': '1'});
      expect(
        WindowLaunch.fromUri(
          Uri(queryParameters: {'caney_window': 'l', 'caney_args': '{broken'}),
        )!.args,
        isEmpty,
      );
    });

    test('is made from a request', () {
      expect(
        WindowLaunch.of(_request(args: {'run': '1'}), 'id'),
        const WindowLaunch(
          link: 'id',
          kind: 'run',
          title: 'Run 4f2c',
          args: {'run': '1'},
        ),
      );
    });
  });

  group('MemoryWindowLink', () {
    test('carries objects both ways as the text a channel would', () async {
      final (opener, window) = MemoryWindowLink.pair();
      final seenByWindow = window.messages.first;
      final seenByOpener = opener.messages.first;
      final message = {'t': 'draft', 'text': 'héllo', 'n': 1};
      opener.send(message);
      window.send({'t': 'ack'});
      expect(await seenByWindow, message);
      expect(await seenByOpener, {'t': 'ack'});
      message['text'] = 'changed after';
      await opener.close();
      await window.close();
    });

    test('says nothing to a closed end', () async {
      final (opener, window) = MemoryWindowLink.pair();
      final seen = <Map<String, Object?>>[];
      window.messages.listen(seen.add);
      await window.close();
      opener.send({'t': 'late'});
      await Future<void>.delayed(Duration.zero);
      expect(seen, isEmpty);
      await opener.close();
    });
  });

  group('BackendWindows', () {
    late _FakeBackend backend;
    late BackendWindows windows;
    var ids = 0;

    setUp(() {
      backend = _FakeBackend();
      windows = BackendWindows(
        backend,
        linkFor: (id) => MemoryWindowLink.pair().$1,
        newLinkId: () => 'link-${ids++}',
      );
    });
    tearDown(() => windows.dispose());

    test(
      'opens a window at the backend with a launch and a size, and lists it',
      () async {
        final window = windows.open(_request(args: {'run': '1'}))!;
        await window.opened;
        expect(windows.windows, [window]);
        expect(backend.opened.single.$1.kind, 'run');
        expect(backend.opened.single.$1.args, {'run': '1'});
        expect(backend.opened.single.$2, const Size(960, 720));
        expect(window.windowId, 100);
        expect(window.link, isNotNull);
        expect(windows.drawsWidgets, isFalse);
      },
    );

    test('only the panel opens windows', () {
      final other = BackendWindows(
        _FakeBackend(client: 'worker'),
        linkFor: (id) => MemoryWindowLink.pair().$1,
      );
      expect(other.available, isFalse);
      expect(other.open(_request()), isNull);
      expect(other.lastRefusal, WindowRefusal.unavailable);
      expect(windows.open(_request(placement: WindowPlacement.inline)), isNull);
      expect(windows.lastRefusal, WindowRefusal.inline);
    });

    test('the backend closing the window ends it, and a window of another id is left', () async {
      var closed = 0;
      final window = windows.open(_request(onClosed: () => closed++))!;
      final other = windows.open(_request())!;
      await window.opened;
      await other.opened;
      backend.gone.add(999);
      await Future<void>.delayed(Duration.zero);
      expect(windows.windows, hasLength(2));
      backend.gone.add(window.windowId!);
      await window.closed;
      expect(closed, 1);
      expect(windows.windows, [other]);
    });

    test(
      'closing goes to the backend once, and activating focuses its window',
      () async {
        final window = windows.open(_request())!;
        await window.opened;
        window.activate();
        window.close();
        window.close();
        await window.closed;
        expect(backend.focused, ['link-${ids - 1}']);
        expect(backend.closedLinks, ['link-${ids - 1}']);
      },
    );

    test('a window the backend could not make is gone, and says why', () async {
      backend.failToOpen = true;
      final window = windows.open(_request())!;
      await expectLater(window.opened, throwsA(isA<StateError>()));
      await window.closed;
      expect(windows.windows, isEmpty);
    });
  });
}
