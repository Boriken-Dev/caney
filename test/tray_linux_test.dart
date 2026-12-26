// The Linux tray against a bus of its own in the test's process, with a stand-in panel: no session bus is touched. The D-Bus package's server
// answers no client on Windows, and its client signs in nowhere on macOS.
@TestOn('linux')
library;

import 'dart:async';
import 'dart:io';

import 'package:caney/src/tray/linux_tray.dart';
import 'package:caney/src/tray/tray.dart';
import 'package:caney/src/tray/tray_system.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _watcher = 'org.kde.StatusNotifierWatcher';

final class _Watcher extends DBusObject {
  _Watcher() : super(DBusObjectPath('/StatusNotifierWatcher'));

  final joined = <String>[];
  bool hosts = true, refuses = false;
  Duration slow = Duration.zero;

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (call.name != 'RegisterStatusNotifierItem') {
      return DBusMethodErrorResponse.unknownMethod();
    }
    joined.add(call.values.single.asString());
    if (refuses) return DBusMethodErrorResponse.failed();
    await Future<void>.delayed(slow);
    return DBusMethodSuccessResponse();
  }

  @override
  Future<DBusMethodResponse> getProperty(String interface, String name) async =>
      name == 'IsStatusNotifierHostRegistered'
      ? DBusGetPropertyResponse(DBusBoolean(hosts))
      : DBusMethodErrorResponse.unknownProperty();
}

/// It hears who has a name [late] after it asked.
final class _Client extends DBusClient {
  _Client(super.address, this.late);

  final Duration late;

  @override
  Future<String?> getNameOwner(String name) async {
    await Future<void>.delayed(late);
    return super.getNameOwner(name);
  }
}

// Nothing is looked at anew within a test: only what the panel tells counts.
const _never = Duration(minutes: 1);

final class _Host implements TrayHost {
  _Host({this.opens = true});

  @override
  final bool opens;
  final told = <String>[];
  String first = 'Open';

  @override
  void changed(TrayState state) => told.add(state.name);
  @override
  void opened({String? token}) => told.add('opened $token');
  @override
  List<TrayLine> menu() => [
    TrayLine(
      id: first.hashCode & 0xFFFF,
      label: first,
      divider: false,
      checked: null,
      enabled: true,
      children: null,
    ),
    const TrayLine(
      id: 100001,
      label: '',
      divider: true,
      checked: null,
      enabled: false,
      children: null,
    ),
    const TrayLine(
      id: 100002,
      label: 'my_file',
      divider: false,
      checked: true,
      enabled: false,
      children: [
        TrayLine(
          id: 100003,
          label: 'Inside',
          divider: false,
          checked: null,
          enabled: true,
          children: null,
        ),
      ],
    ),
  ];
  @override
  void chosen(int id, {String? token}) => told.add('chosen $id $token');
  @override
  Future<void> sessionEnds() async {}
}

void _paint(Canvas canvas, Size size, Brightness bar) => canvas.drawRect(
  Offset.zero & size,
  Paint()..color = const Color(0xFF102030),
);

const _look = TrayLook(tooltip: 'App', paint: _paint);

Future<void> _until(bool Function() held) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!held() && DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(held(), isTrue);
}

void main() {
  late DBusServer server;
  late DBusAddress address;
  final clients = <DBusClient>[];

  setUp(() async {
    server = DBusServer();
    address = await server.listenAddress(
      DBusAddress.tcp('localhost', family: DBusAddressTcpFamily.ipv4),
    );
  });
  tearDown(() async {
    for (final client in clients) {
      await client.close();
    }
    clients.clear();
    await server.close();
  });

  DBusClient client() {
    final client = DBusClient(address);
    clients.add(client);
    return client;
  }

  Future<(_Watcher, DBusClient)> panel({bool hosts = true}) async {
    final watcher = _Watcher()..hosts = hosts;
    final bus = client();
    await bus.registerObject(watcher);
    await bus.requestName(_watcher);
    return (watcher, bus);
  }

  Future<(LinuxTray, TrayState)> start(
    _Host host, {
    // A busy computer may keep the test waiting for a second or two.
    Duration patience = const Duration(seconds: 10),
    TrayLook look = _look,
    Duration pause = const Duration(milliseconds: 200),
    Duration late = Duration.zero,
  }) async {
    final tray = LinuxTray(
      connect: () async {
        final client = _Client(address, late);
        await client.ping().timeout(const Duration(seconds: 8));
        return client;
      },
      patience: patience,
      pause: (_) => pause,
    );
    // Also where the test fails: a tray that goes on would join the next one's bus.
    addTearDown(tray.stop);
    return (tray, await tray.start(host, look));
  }

  Future<List<DBusValue>> menuCall(
    DBusClient bus,
    String item,
    String name,
    List<DBusValue> values,
  ) async => (await bus.callMethod(
    destination: item,
    path: DBusObjectPath('/MenuBar'),
    interface: 'com.canonical.dbusmenu',
    name: name,
    values: values,
  )).values;

  Future<DBusMethodSuccessResponse> itemCall(
    DBusClient bus,
    String item,
    String name,
    List<DBusValue> values,
  ) => bus.callMethod(
    destination: item,
    path: DBusObjectPath('/StatusNotifierItem'),
    interface: 'org.kde.StatusNotifierItem',
    name: name,
    values: values,
  );

  const spot = [DBusInt32(0), DBusInt32(0)];

  test('the panel gets the icon, its pictures and its words', () async {
    final (watcher, bus) = await panel();
    final host = _Host();
    final (_, state) = await start(host);
    expect(state, TrayState.shown);
    final all = await DBusRemoteObject(
      bus,
      name: watcher.joined.single,
      path: DBusObjectPath('/StatusNotifierItem'),
    ).getAllProperties('org.kde.StatusNotifierItem');
    expect(all['Title'], const DBusString('App'));
    expect(all['ItemIsMenu'], const DBusBoolean(false));
    expect(all['Menu'], DBusObjectPath('/MenuBar'));
    expect(all['ToolTip']!.signature, DBusSignature('(sa(iiay)ss)'));
    final pictures = all['IconPixmap']!.asArray();
    expect(pictures, hasLength(LinuxTray.sizes.length));
    final first = pictures.first.asStruct();
    expect(first[0], const DBusInt32(16));
    expect(first[2].asByteArray().take(4), [0xFF, 0x10, 0x20, 0x30]);
  });

  test('a click opens, with the token that came before it, once', () async {
    final (watcher, bus) = await panel();
    final host = _Host();
    await start(host);
    final item = watcher.joined.single;
    await itemCall(bus, item, 'ProvideXdgActivationToken', const [
      DBusString('abc'),
    ]);
    await itemCall(bus, item, 'Activate', spot);
    await itemCall(bus, item, 'Activate', spot);
    await _until(() => host.told.length == 2);
    expect(host.told, ['opened abc', 'opened null']);
  });

  test('without onOpen the panel is told to open the menu', () async {
    final (watcher, bus) = await panel();
    await start(_Host(opens: false));
    final item = watcher.joined.single;
    await expectLater(
      itemCall(bus, item, 'Activate', spot),
      throwsA(isA<DBusUnknownMethodException>()),
    );
  });

  test('the menu, as it is when it opens', () async {
    final (watcher, bus) = await panel();
    final host = _Host();
    await start(host);
    final item = watcher.joined.single;
    Future<(int, List<DBusValue>)> layout() async {
      final values = await menuCall(bus, item, 'GetLayout', [
        const DBusInt32(0),
        const DBusInt32(-1),
        DBusArray.string(const []),
      ]);
      return (
        values[0].asUint32(),
        values[1].asStruct()[2].asVariantArray().toList(),
      );
    }

    final (before, lines) = await layout();
    expect(lines, hasLength(3));
    final file = lines[2].asStruct();
    // `_` marks a key in a panel's menu.
    expect(file[1].asStringVariantDict(), {
      'children-display': const DBusString('submenu'),
      'label': const DBusString('my__file'),
      'enabled': const DBusBoolean(false),
      'toggle-type': const DBusString('checkmark'),
      'toggle-state': const DBusInt32(1),
    });
    expect(file[2].asVariantArray(), hasLength(1));
    expect(
      (await menuCall(bus, item, 'AboutToShow', const [DBusInt32(0)])).single,
      const DBusBoolean(false),
    );
    host.first = 'Open (3)';
    expect(
      (await menuCall(bus, item, 'AboutToShow', const [DBusInt32(0)])).single,
      const DBusBoolean(true),
    );
    final (after, changed) = await layout();
    expect(after, greaterThan(before));
    expect(
      changed.first.asStruct()[1].asStringVariantDict()['label'],
      const DBusString('Open (3)'),
    );
    await menuCall(bus, item, 'Event', const [
      DBusInt32(100003),
      DBusString('clicked'),
      DBusVariant(DBusInt32(0)),
      DBusUint32(0),
    ]);
    await _until(() => host.told.isNotEmpty);
    expect(host.told, ['chosen 100003 null']);
  });

  test(
    'a new look is told, and the menu only where it is another one',
    () async {
      final (watcher, bus) = await panel();
      final host = _Host();
      final (tray, _) = await start(host);
      final item = watcher.joined.single;
      final heard = <String>[];
      DBusSignalStream(
        bus,
        sender: item,
      ).listen((signal) => heard.add(signal.name));
      await menuCall(bus, item, 'GetLayout', [
        const DBusInt32(0),
        const DBusInt32(-1),
        DBusArray.string(const []),
      ]);
      tray.update(_look);
      await _until(() => heard.contains('NewIcon'));
      expect(heard, ['NewIcon']);
      host.first = 'Other';
      tray.update(const TrayLook(tooltip: 'Busy', paint: _paint));
      await _until(() => heard.contains('NewTitle'));
      expect(heard, containsAll(['LayoutUpdated', 'NewToolTip', 'NewTitle']));
    },
  );

  test('no panel, then one, then none', () async {
    final host = _Host();
    final (_, state) = await start(
      host,
      patience: const Duration(milliseconds: 300),
      pause: _never,
    );
    expect(state, TrayState.noTray);
    final (watcher, bus) = await panel(hosts: false);
    await _until(() => watcher.joined.length == 1);
    // It has asked the panel by then, and asks no more by itself.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(host.told, isNot(contains('shown')));
    watcher.hosts = true;
    await watcher.emitSignal(_watcher, 'StatusNotifierHostRegistered');
    await _until(() => host.told.contains('shown'));
    await bus.releaseName(_watcher);
    await _until(() => host.told.last == 'noTray');
    // One that starts again is told of the icon.
    await bus.requestName(_watcher);
    await _until(() => host.told.last == 'shown');
    expect(watcher.joined, hasLength(2));
  });

  test('a panel that comes while it is waited for', () async {
    final host = _Host();
    final starting = start(host, pause: _never);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await panel();
    final (_, state) = await starting;
    expect(state, TrayState.shown);
  });

  test(
    'a panel that lets its name go and takes it again is told of the icon',
    () async {
      final (watcher, bus) = await panel();
      final host = _Host();
      // Late enough that the panel has its name again by then.
      await start(host, pause: _never, late: const Duration(milliseconds: 300));
      await bus.releaseName(_watcher);
      await bus.requestName(_watcher);
      await _until(() => watcher.joined.length == 2);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(host.told, isNot(contains('noTray')));
    },
  );

  test(
    'what a panel answers late says nothing once it was told anew',
    () async {
      final (watcher, bus) = await panel();
      // Past the time that the tray waits for an answer, so it asks the panel anew before this one comes.
      watcher.slow = const Duration(milliseconds: 4500);
      final host = _Host();
      final starting = start(
        host,
        pause: _never,
        patience: const Duration(milliseconds: 6000),
      );
      await _until(() => watcher.joined.length == 1);
      watcher.refuses = true;
      await bus.releaseName(_watcher);
      await bus.requestName(_watcher);
      expect((await starting).$2, TrayState.noTray);
      expect(watcher.joined, hasLength(2));
      expect(host.told, isEmpty);
    },
  );

  test(
    'an icon that the panel refuses is not there, and is offered again',
    () async {
      final (watcher, _) = await panel();
      watcher.refuses = true;
      final host = _Host();
      final (_, state) = await start(
        host,
        patience: const Duration(milliseconds: 700),
      );
      expect(state, TrayState.noTray);
      await watcher.emitSignal(_watcher, 'StatusNotifierHostRegistered');
      await _until(() => watcher.joined.length > 3);
      expect(host.told, isEmpty);
      watcher.refuses = false;
      await _until(() => host.told.isNotEmpty);
      expect(host.told, ['shown']);
    },
  );

  test('a panel that answers late has the icon, told once', () async {
    final (watcher, _) = await panel();
    watcher.slow = const Duration(milliseconds: 3600);
    final host = _Host();
    final (_, state) = await start(host, patience: const Duration(seconds: 3));
    expect(state, TrayState.noTray);
    await _until(() => host.told.isNotEmpty);
    expect(host.told, ['shown']);
    expect(watcher.joined, hasLength(1));
  });

  test(
    'a bus that ends takes the icon with it, and another one gets it',
    () async {
      final (_, _) = await panel();
      final host = _Host();
      final (_, state) = await start(host);
      expect(state, TrayState.shown);
      await server.close();
      for (final client in clients) {
        unawaited(client.close().catchError((Object _) {}));
      }
      clients.clear();
      await _until(() => host.told.isNotEmpty);
      expect(host.told, ['noTray']);
      server = DBusServer();
      address = await server.listenAddress(
        DBusAddress.tcp('localhost', family: DBusAddressTcpFamily.ipv4),
      );
      final (watcher, bus) = await panel();
      await _until(() => host.told.length == 2);
      expect(host.told, ['noTray', 'shown']);
      // With its menu, and it acts.
      await itemCall(bus, watcher.joined.single, 'Activate', spot);
      await menuCall(bus, watcher.joined.single, 'GetLayout', [
        const DBusInt32(0),
        const DBusInt32(-1),
        DBusArray.string(const []),
      ]);
      await _until(() => host.told.contains('opened null'));
    },
  );

  test('no picture is no icon, and the first good one brings it', () async {
    final (watcher, _) = await panel();
    final host = _Host();
    final reported = <Object>[];
    final before = FlutterError.onError;
    FlutterError.onError = (details) => reported.add(details.exception);
    addTearDown(() => FlutterError.onError = before);
    final (tray, state) = await start(
      host,
      look: TrayLook(tooltip: 'Bad', paint: (_, _, _) => throw 'bad'),
    );
    expect(reported, ['bad']);
    expect(state, TrayState.noTray);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(watcher.joined, isEmpty);
    tray.update(_look);
    await _until(() => host.told.isNotEmpty);
    expect(host.told, ['shown']);
  });

  test('asked for the lines of no menu, it tells all of them', () async {
    final (watcher, bus) = await panel();
    await start(_Host());
    final item = watcher.joined.single;
    await menuCall(bus, item, 'AboutToShow', const [DBusInt32(0)]);
    final all = await menuCall(bus, item, 'GetGroupProperties', [
      DBusArray.int32(const []),
      DBusArray.string(const []),
    ]);
    expect(all.single.asArray(), hasLength(4));
  });

  test('no bus is no tray', () async {
    final tray = LinuxTray(
      connect: () async => throw const SocketException('none'),
    );
    addTearDown(tray.stop);
    expect(await tray.start(_Host(), _look), TrayState.noTray);
  });
}
