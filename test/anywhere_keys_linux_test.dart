// The keys of Linux: the GlobalShortcuts portal against a bus of its own in the test's process, with a stand-in portal: no session bus is touched.
// And what the X11 part reads of a keyboard. The D-Bus package's server answers no client on Windows, and its client signs in nowhere on macOS.
@TestOn('linux')
library;

import 'dart:async';

import 'package:caney/shell.dart';
import 'package:caney/src/anywhere_keys/anywhere_system.dart';
import 'package:caney/src/anywhere_keys/portal_anywhere_keys.dart';
import 'package:caney/src/anywhere_keys/x11_anywhere_keys.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';

const _name = 'org.freedesktop.portal.Desktop';
const _shortcuts = 'org.freedesktop.portal.GlobalShortcuts';

/// A bus that starts the portal by [start] when it is asked for.
final class _Bus extends DBusServer {
  Future<void> Function()? start;

  @override
  Future<DBusServerStartServiceResult> startServiceByName(String name) async {
    if (start == null) return DBusServerStartServiceResult.notFound;
    await start!();
    return DBusServerStartServiceResult.success;
  }
}

final class _Session extends DBusObject {
  _Session(super.path, this.portal);

  final _Portal portal;

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    portal.said.add('close');
    return DBusMethodSuccessResponse();
  }
}

/// A portal that gives every shortcut the keys of [gives], once [decided].
final class _Portal extends DBusObject {
  _Portal() : super(DBusObjectPath('/org/freedesktop/portal/desktop'));

  final said = <String>[];
  Map<String, String> gives = {};
  int answer = 0;
  Future<void> decided = Future.value();
  bool knowsKeys = true;
  late DBusObjectPath session;

  static DBusValue shown(Map<String, String> keys) =>
      DBusArray(DBusSignature('(sa{sv})'), [
        for (final MapEntry(:key, :value) in keys.entries)
          DBusStruct([
            DBusString(key),
            DBusDict.stringVariant({'trigger_description': DBusString(value)}),
          ]),
      ]);

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    final values = call.values;
    if (call.name == 'Register') {
      said.add('register ${values.first.asString()}');
      return DBusMethodSuccessResponse();
    }
    if (!knowsKeys) return DBusMethodErrorResponse.unknownInterface();
    final options = values.last.asStringVariantDict();
    final sender = call.sender!.substring(1).replaceAll('.', '_');
    final request = DBusObjectPath(
      '/org/freedesktop/portal/desktop/request/$sender/'
      '${options['handle_token']!.asString()}',
    );
    Future<void> respond(int code, Map<String, DBusValue> results) async {
      await client!.emitSignal(
        path: request,
        interface: 'org.freedesktop.portal.Request',
        name: 'Response',
        values: [DBusUint32(code), DBusDict.stringVariant(results)],
      );
    }

    switch (call.name) {
      case 'CreateSession':
        final token = options['session_handle_token']!.asString();
        session = DBusObjectPath(
          '/org/freedesktop/portal/desktop/session/$sender/$token',
        );
        await client!.registerObject(_Session(session, this));
        said.add('session');
        unawaited(respond(0, {'session_handle': DBusString(session.value)}));
      case 'BindShortcuts':
        said.add(
          [
            'bind',
            for (final each in values[1].asArray())
              if (each case DBusStruct(
                children: [DBusString(value: final id), final DBusDict about],
              ))
                '$id=${about.asStringVariantDict()['preferred_trigger']!.asString()}',
          ].join(' '),
        );
        unawaited(
          decided.then((_) => respond(answer, {'shortcuts': shown(gives)})),
        );
    }
    return DBusMethodSuccessResponse([request]);
  }

  Future<void> press(String id, {DBusClient? by}) => (by ?? client!).emitSignal(
    path: path,
    interface: _shortcuts,
    name: 'Activated',
    values: [
      session,
      DBusString(id),
      const DBusUint64(1),
      DBusDict.stringVariant({'activation_token': const DBusString('token')}),
    ],
  );
}

final class _Host implements AnywhereHost {
  final told = <String>[];
  @override
  void pressed(String id, {String? token}) => told.add('$id $token');
  @override
  void changed(String id, AnywhereKey key) =>
      told.add('$id ${key.state.name} ${key.chosen}');
}

AnywhereWish _wish(String id, String keys) =>
    (id: id, what: 'Do $id', keys: ShortcutTable.parse(keys)!);

Future<void> _until(bool Function() held) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!held() && DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(held(), isTrue);
}

void main() {
  late _Bus server;
  late DBusAddress address;
  late _Portal portal;
  late _Host host;
  final clients = <DBusClient>[];

  DBusClient client() {
    final client = DBusClient(address);
    clients.add(client);
    return client;
  }

  Future<DBusClient> appear(_Portal portal) async {
    final bus = client();
    await bus.registerObject(portal);
    await bus.requestName(_name);
    return bus;
  }

  setUp(() async {
    server = _Bus();
    address = await server.listenAddress(
      DBusAddress.tcp('localhost', family: DBusAddressTcpFamily.ipv4),
    );
    portal = _Portal();
    host = _Host();
  });
  tearDown(() async {
    for (final client in clients) {
      await client.close();
    }
    clients.clear();
    await server.close();
  });

  PortalAnywhereKeys system({
    String? appId = 'org.example.app',
    Duration quick = const Duration(seconds: 8),
  }) {
    final keys = PortalAnywhereKeys(
      connect: () async => DBusClient(address),
      appId: () => appId,
      quick: quick,
    );
    addTearDown(keys.stop);
    return keys;
  }

  test('the keys the person has, and a press with its token', () async {
    await appear(portal);
    portal.gives = {'a': 'Meta+K', 'b': ''};
    final keys = system();
    final wishes = [_wish('a', 'Ctrl+Alt+K'), _wish('b', 'Cmd+Space')];
    expect(await keys.set(wishes, host), {
      'a': const AnywhereKey(AnywhereKeyState.on, chosen: 'Meta+K'),
      'b': const AnywhereKey(AnywhereKeyState.refused),
    });
    expect(portal.said, [
      'register org.example.app',
      'session',
      'bind a=CTRL+ALT+k b=LOGO+space',
    ]);
    // Another program on the bus says so, and then the portal.
    await portal.press('b', by: client());
    await portal.press('a');
    await _until(() => host.told.isNotEmpty);
    expect(host.told, ['a token']);

    // The person changes them in the desktop's settings.
    await portal.client!.emitSignal(
      path: portal.path,
      interface: _shortcuts,
      name: 'ShortcutsChanged',
      values: [
        portal.session,
        _Portal.shown({'a': 'Meta+J', 'b': 'F9'}),
      ],
    );
    await _until(() => host.told.length == 3);
    expect(host.told.skip(1), ['a on Meta+J', 'b on F9']);
    // The same again asks nobody.
    expect((await keys.set([...wishes], host))['b']!.chosen, 'F9');
    expect(portal.said, hasLength(3));
  });

  test('others are asked for in a session of their own', () async {
    await appear(portal);
    portal.gives = {'a': 'A', 'b': 'B'};
    final keys = system();
    await keys.set([_wish('a', 'Ctrl+Alt+K')], host);
    final before = portal.session;
    portal.said.clear();
    await keys.set([_wish('a', 'Ctrl+Alt+K'), _wish('b', 'F13')], host);
    expect(portal.said, ['close', 'session', 'bind a=CTRL+ALT+k b=F13']);
    expect(portal.session, isNot(before));
    await keys.stop();
    expect(portal.said.last, 'close');
  });

  test('while the person is asked it is said so', () async {
    await appear(portal);
    portal.gives = {'a': 'Meta+K'};
    final decided = Completer<void>();
    portal.decided = decided.future;
    final keys = system(quick: const Duration(milliseconds: 300));
    expect(await keys.set([_wish('a', 'Ctrl+Alt+K')], host), {
      'a': const AnywhereKey(AnywhereKeyState.waiting),
    });
    decided.complete();
    await _until(() => host.told.isNotEmpty);
    expect(host.told, ['a on Meta+K']);
  });

  test('the person says no', () async {
    await appear(portal);
    portal.answer = 1;
    final keys = system();
    final wishes = [_wish('a', 'Ctrl+Alt+K')];
    const refused = {'a': AnywhereKey(AnywhereKeyState.refused)};
    expect(await keys.set(wishes, host), refused);
    expect(await keys.set([...wishes], host), refused);
    expect(portal.said, hasLength(3), reason: 'they are asked once');
  });

  test('a portal that starts again is asked again', () async {
    final bus = await appear(portal);
    portal.gives = {'a': 'Meta+K'};
    final keys = system();
    await keys.set([_wish('a', 'Ctrl+Alt+K')], host);
    final next = _Portal()..gives = {'a': 'Meta+J'};
    server.start = () => appear(next);
    await bus.releaseName(_name);
    await _until(() => host.told.isNotEmpty);
    expect(host.told, ['a on Meta+J']);
    expect(next.said.first, 'register org.example.app');
    await next.press('a');
    await _until(() => host.told.length == 2);

    server.start = null;
    await next.client!.releaseName(_name);
    await _until(() => host.told.length == 3);
    expect(host.told.last, 'a notHere null');
  });

  test('a portal that starts again while the person is asked', () async {
    final bus = await appear(portal);
    portal.decided = Completer<void>().future;
    final keys = system(quick: const Duration(milliseconds: 1500));
    final answers = keys.set([_wish('a', 'Ctrl+Alt+K')], host);
    await _until(() => portal.said.length == 3);
    final next = _Portal()..gives = {'a': 'Meta+J'};
    server.start = () => appear(next);
    await bus.releaseName(_name);
    // What the caller shows is the last it is told.
    expect(await answers, {
      'a': const AnywhereKey(AnywhereKeyState.on, chosen: 'Meta+J'),
    });
    expect(host.told, everyElement('a on Meta+J'));
  });

  // Of the bus itself, this one and whoever is there besides.
  Future<int> connections() async => [
    for (final name in await client().listNames())
      if (name.startsWith(':')) name,
  ].length;

  test('none here: no portal, and one without such keys', () async {
    const none = {'a': AnywhereKey(AnywhereKeyState.notHere)};
    expect(await connections(), 1);
    final keys = system(appId: null);
    for (final chord in ['Ctrl+Alt+K', 'Ctrl+Alt+J', 'Ctrl+Alt+K']) {
      expect(await keys.set([_wish('a', chord)], host), none);
    }
    expect(await connections(), 3, reason: 'one alone listens for a portal');
    portal.knowsKeys = false;
    await appear(portal);
    await _until(() => host.told.isNotEmpty);
    expect(host.told, ['a notHere null']);
    expect(await keys.set([_wish('a', 'Ctrl+Alt+J')], host), none);
    await keys.stop();
    // The portal's and the three that asked.
    expect(await connections(), 4);
  });

  test(
    'a portal that comes later is asked then, as is one that comes back',
    () async {
      portal.gives = {'a': 'Meta+K'};
      final keys = system();
      expect(await keys.set([_wish('a', 'Ctrl+Alt+K')], host), {
        'a': const AnywhereKey(AnywhereKeyState.notHere),
      });
      final bus = await appear(portal);
      await _until(() => host.told.isNotEmpty);
      expect(host.told, ['a on Meta+K']);
      expect(portal.said, [
        'register org.example.app',
        'session',
        'bind a=CTRL+ALT+k',
      ]);
      await portal.press('a');
      await _until(() => host.told.length == 2);

      await bus.releaseName(_name);
      await _until(() => host.told.length == 3);
      expect(host.told.last, 'a notHere null');
      await bus.requestName(_name);
      await _until(() => host.told.length == 4);
      expect(host.told.last, 'a on Meta+K');

      // Nobody listens without keys to have.
      await keys.stop();
      await bus.releaseName(_name);
      await bus.requestName(_name);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(host.told, hasLength(4));
      expect(await connections(), 2);
    },
  );

  test('keys as the shortcuts specification writes them', () {
    String trigger(String keys) => portalTrigger(ShortcutTable.parse(keys)!);
    expect(trigger('Ctrl+Shift+PageUp'), 'CTRL+SHIFT+Page_Up');
    expect(trigger('Alt+`'), 'ALT+grave');
    expect(trigger('Cmd+Left'), 'LOGO+Left');
  });

  test('the key of X11 that types a character', () {
    int sym(String keys) => keysymOf(ShortcutTable.parse(keys)!.trigger);
    expect(
      [sym('K'), sym('F1'), sym('F24'), sym('Space'), sym('Left')],
      [0x6B, 0xFFBE, 0xFFD5, 0x20, 0xFF51],
    );
    // Two for each code, from 8 on: `a A`, `1 !`, `! a`.
    const keysyms = [0x61, 0x41, 0x31, 0x21, 0x21, 0x61];
    expect(codeOf(0x61, keysyms, width: 2, first: 8), 8);
    expect(codeOf(0x21, keysyms, width: 2, first: 8), 10);
    expect(codeOf(0x41, keysyms, width: 2, first: 8), 8);
    expect(codeOf(0x7A, keysyms, width: 2, first: 8), isNull);
  });
}
