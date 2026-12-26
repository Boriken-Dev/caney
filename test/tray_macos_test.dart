// The tray of macOS over a stand-in for caney's plug-in: runs anywhere.
import 'package:caney/src/tray/macos_tray.dart';
import 'package:caney/src/tray/tray.dart';
import 'package:caney/src/tray/tray_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Host implements TrayHost {
  final told = <TrayState>[];
  @override
  bool get opens => true;
  @override
  void changed(TrayState state) => told.add(state);
  @override
  void opened({String? token}) {}
  @override
  List<TrayLine> menu() => const [];
  @override
  void chosen(int id, {String? token}) {}
  @override
  Future<void> sessionEnds() async {}
}

void _paint(Canvas canvas, Size size, Brightness bar) =>
    canvas.drawRect(Offset.zero & size, Paint());

void main() {
  late List<String> calls;
  late _Host host;
  setUp(() {
    calls = [];
    host = _Host();
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('caney/tray'), (
          call,
        ) async {
          final arguments = call.arguments as Map<Object?, Object?>?;
          calls.add('${call.method} ${arguments?['tooltip']}');
          return null;
        });
  });

  testWidgets('the icon is shown once, and then looks otherwise', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final tray = MacTray();
      expect(
        await tray.start(host, const TrayLook(tooltip: 'App', paint: _paint)),
        TrayState.shown,
      );
      tray.update(const TrayLook(tooltip: 'Busy', paint: _paint));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await tray.stop();
      expect(calls, ['show App', 'look Busy', 'remove null']);
      expect(host.told, isEmpty);
    });
  });

  testWidgets('a first picture that fails is made good by the next', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final tray = MacTray();
      final state = await tray.start(
        host,
        TrayLook(tooltip: 'Bad', paint: (_, _, _) => throw 'bad'),
      );
      expect(tester.takeException(), 'bad');
      expect([state, calls], [TrayState.noTray, isEmpty]);
      tray.update(const TrayLook(tooltip: 'App', paint: _paint));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(calls, ['show App']);
      expect(host.told, [TrayState.shown]);
      await tray.stop();
    });
  });
}
