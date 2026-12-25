// LinuxBus over stand-in clients of the D-Bus package, so that no bus is needed.
import 'dart:async';

import 'package:caney/src/notify/linux_bus.dart';
import 'package:caney/src/notify/linux_notifier.dart' show BusFailure;
import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';

/// A client that opens no socket; [hang] holds its answer to `nameHasOwner` for as long as the test lets it.
final class _Client extends DBusClient {
  _Client(super.address, {this.hang});

  /// What `nameHasOwner` waits for, when set.
  final Completer<bool>? hang;
  final closed = <int>[];
  var disconnected = false;

  @override
  Future<void> ping([String destination = 'org.freedesktop.DBus']) async {}

  @override
  Future<bool> nameHasOwner(String name) => hang?.future ?? Future.value(true);

  @override
  Future<DBusMethodSuccessResponse> callMethod({
    String? destination,
    required DBusObjectPath path,
    String? interface,
    required String name,
    Iterable<DBusValue> values = const [],
    DBusSignature? replySignature,
    bool noReplyExpected = false,
    bool noAutoStart = false,
    bool allowInteractiveAuthorization = false,
  }) async {
    if (name == 'CloseNotification') {
      closed.add((values.single as DBusUint32).value);
    }
    return DBusMethodSuccessResponse();
  }

  @override
  Future<void> close() async => disconnected = true;
}

void main() {
  test(
    'a notice shown before a call timed out is closed on a new connection',
    () async {
      final clients = <_Client>[];
      final bus = LinuxBus(
        timeout: const Duration(milliseconds: 50),
        environment: {'DBUS_SESSION_BUS_ADDRESS': 'unix:path=/caney/test'},
        clientFactory: (address) {
          // The first connection never answers `nameHasOwner`; the second does.
          final client = _Client(
            address,
            hang: clients.isEmpty ? Completer<bool>() : null,
          );
          clients.add(client);
          return client;
        },
      );
      await expectLater(bus.hasServer(), throwsA(isA<BusFailure>()));
      expect(clients, hasLength(1));
      expect(clients.first.disconnected, isTrue);
      await bus.closeNotification(7);
      expect(clients, hasLength(2));
      expect(clients.last.closed, [7]);
      await bus.close();
    },
  );

  test('closes made together after a dropped connection share the one that is made', () async {
    final clients = <_Client>[];
    final bus = LinuxBus(
      timeout: const Duration(milliseconds: 50),
      environment: {'DBUS_SESSION_BUS_ADDRESS': 'unix:path=/caney/test'},
      clientFactory: (address) {
        final client = _Client(
          address,
          hang: clients.isEmpty ? Completer<bool>() : null,
        );
        clients.add(client);
        return client;
      },
    );
    await bus.hasServer().then<void>((_) {}, onError: (Object _) {});
    await Future.wait([
      for (var id = 1; id <= 5; id++) bus.closeNotification(id),
    ]);
    expect(clients, hasLength(2));
    expect(clients.last.closed, [1, 2, 3, 4, 5]);
    await bus.close();
  });

  test('nothing is closed once the bus is closed', () async {
    final clients = <_Client>[];
    final bus = LinuxBus(
      environment: {'DBUS_SESSION_BUS_ADDRESS': 'unix:path=/caney/test'},
      clientFactory: (address) {
        final client = _Client(address);
        clients.add(client);
        return client;
      },
    );
    await bus.close();
    await bus.closeNotification(1);
    expect(clients, isEmpty);
  });
}
