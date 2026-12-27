// Text that can be selected, where a browser has what no other system has: its own menu of a right press.
@TestOn('browser')
library;

import 'package:caney/caney.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import 'shell/frame_support.dart';
import 'shell/text_support.dart';

/// Whether the browser's menu would be kept away from the press that goes on.
bool _held() {
  final event = web.MouseEvent(
    'contextmenu',
    web.MouseEventInit(bubbles: true, cancelable: true),
  );
  web.document.body!.dispatchEvent(event);
  return event.defaultPrevented;
}

/// Whether the browser's menu was kept away from the last right press while the button was down.
late bool atPress;

Future<void> _rightPress(WidgetTester tester, Finder on) async {
  await tester.pumpAndSettle();
  final press = await tester.startGesture(
    tester.getCenter(on),
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryButton,
  );
  atPress = _held();
  await press.up();
  await tester.pumpAndSettle();
}

Widget _menu(Widget child) => Align(
  alignment: Alignment.topLeft,
  child: MenuArea(
    items: () => [ShellMenuItem(label: 'Rename', onPressed: () {})],
    child: child,
  ),
);

Widget _frame(Widget main) => host(
  ShellFrame(
    layout: ShellLayout(),
    sections: [
      AppSection(
        id: 'one',
        label: 'One',
        icon: Icons.circle_outlined,
        main: (_) => main,
      ),
    ],
  ),
);

void main() {
  // A hold of an earlier test waits for a browser's event that no test's press brings: take it.
  setUp(_held);

  testWidgets('a menu of the app\'s on words keeps the browser\'s away', (
    tester,
  ) async {
    setSize(tester, 1000);
    await tester.pumpWidget(_frame(_menu(const Text('a thing'))));
    await _rightPress(tester, find.text('a thing'));
    expect(find.text('Rename'), findsOne);
    expect(atPress, isTrue);
  });

  testWidgets('text of the app\'s own that can be selected, inside such a '
      'menu, keeps the browser\'s', (tester) async {
    setSize(tester, 1000);
    await tester.pumpWidget(
      _frame(_menu(const SelectionArea(child: Text('its own')))),
    );
    await _rightPress(tester, find.text('its own'));
    expect(atPress, isFalse);
  });

  testWidgets('a right press with words selected hands them to the browser\'s '
      'menu', (tester) async {
    final copies = Copies(tester);
    setSize(tester, 1000);
    await tester.pumpWidget(
      _frame(
        const Align(alignment: Alignment.topLeft, child: Text('words to take')),
      ),
    );
    expect(
      await dragCopy(tester, copies, find.text('words to take')),
      'words to take',
    );
    await _rightPress(tester, find.text('words to take'));
    expect(web.window.getSelection()!.toString(), 'words to take');
    expect(_held(), isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
