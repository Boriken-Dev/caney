// A link: what a press, the middle button, Ctrl, the menu and the keys do; what is offered with and without an address.
import 'package:caney/caney.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _did = <String>[];

Widget _link({
  Uri? address,
  bool aside = true,
  ShellMenuItems? menu,
  String? label,
  FocusNode? node,
}) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: AppLink(
        address: address,
        focusNode: node,
        label: label,
        menu: menu,
        onOpen: () => _did.add('open'),
        onOpenAside: aside ? () => _did.add('aside') : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('A run'),
            TextButton(
              onPressed: () => _did.add('stop'),
              child: const Text('Stop'),
            ),
          ],
        ),
      ),
    ),
  ),
);

Future<void> _with(
  WidgetTester tester,
  LogicalKeyboardKey held,
  Future<void> Function() run,
) async {
  await tester.sendKeyDownEvent(held);
  await run();
  await tester.sendKeyUpEvent(held);
  await tester.pumpAndSettle();
}

void main() {
  setUp(_did.clear);

  testWidgets(
    'a press opens it here; the middle button and Ctrl or Cmd aside; a button '
    'in it is its own',
    (tester) async {
      await tester.pumpWidget(_link());
      await tester.tap(find.text('A run'));
      await tester.tap(find.text('A run'), buttons: kMiddleMouseButton);
      final mac = defaultTargetPlatform == TargetPlatform.macOS;
      await _with(
        tester,
        mac ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft,
        () => tester.tap(find.text('A run')),
      );
      await tester.tap(find.text('Stop'));
      expect(_did, ['open', 'aside', 'aside', 'stop']);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }),
  );

  testWidgets('with nowhere aside every press opens it here', (tester) async {
    await tester.pumpWidget(_link(aside: false));
    await _with(
      tester,
      LogicalKeyboardKey.controlLeft,
      () => tester.tap(find.text('A run')),
    );
    await tester.tap(find.text('A run'), buttons: kMiddleMouseButton);
    expect(_did, ['open']);
    await tester.tap(find.text('A run'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Open in a new tab'), findsNothing);
    expect(find.text('Copy the address'), findsNothing);
  });

  testWidgets('the menu by the right button, a held finger and the keys', (
    tester,
  ) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(
      _link(
        node: node,
        address: Uri.parse('https://casa.example/#/run/3'),
        menu: () => [
          ShellMenuItem(label: 'Rename', onPressed: () => _did.add('rename')),
        ],
      ),
    );
    await tester.tap(find.text('A run'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open in a new window'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('A run'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    node.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(_did, ['aside', 'rename', 'open']);
    expect(node.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _with(
      tester,
      LogicalKeyboardKey.controlLeft,
      () => tester.sendKeyEvent(LogicalKeyboardKey.enter),
    );
    expect(_did, ['aside', 'rename', 'open', 'open', 'aside']);
  });

  testWidgets('its address is copied, and shown where it cannot be', (
    tester,
  ) async {
    var works = true;
    String? held;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          if (!works) throw PlatformException(code: 'busy');
          held = (call.arguments as Map)['text'] as String;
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
    final notices = ShellNotices();
    addTearDown(notices.dispose);
    await tester.pumpWidget(
      ShellNoticesScope(
        notices: notices,
        child: _link(address: Uri.parse('https://casa.example/#/run/3')),
      ),
    );
    Future<void> copy() async {
      await tester.tap(find.text('A run'), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy the address'));
      await tester.pumpAndSettle();
    }

    await copy();
    expect(held, 'https://casa.example/#/run/3');
    expect(notices.current?.text, 'Copied');
    notices.dismiss();
    works = false;
    await copy();
    expect(notices.current?.text, contains('https://casa.example/#/run/3'));
    notices.dismiss();
  });

  testWidgets('is one link to a screen reader, and the button in it another '
      'node', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_link());
    expect(
      tester.getSemantics(find.text('A run')),
      isSemantics(
        label: 'A run',
        isLink: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
        customActions: [
          CustomSemanticsAction(label: const ShellWords().openMenu),
        ],
      ),
    );
    expect(
      tester.getSemantics(find.text('Stop')),
      isSemantics(label: 'Stop', isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });
}
