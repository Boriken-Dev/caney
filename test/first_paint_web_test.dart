@TestOn('browser')
library;

import 'package:caney/appearance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

String? _kept([String name = 'mode']) => web.window.localStorage.getItem(
  'caney.$name:${web.URL(web.document.baseURI).pathname}',
);

Appearance _appearance(String mode) {
  final appearance = Appearance(
    looks: [BasicLooks.neutral],
    choice: AppearanceChoice(mode: mode),
  );
  addTearDown(appearance.dispose);
  return appearance;
}

Widget _app(Appearance appearance, Widget child) => AppearanceBuilder(
  appearance: appearance,
  builder: (context, look) =>
      Directionality(textDirection: TextDirection.ltr, child: child),
);

void main() {
  testWidgets('keeps the mode where the page reads it before the app runs', (
    tester,
  ) async {
    final appearance = _appearance('dark');
    // Made, and drawn by nothing: a preview, or one that is being set up.
    _appearance('light');
    expect(_kept(), isNull);
    await tester.pumpWidget(_app(appearance, const SizedBox()));
    expect(_kept(), 'dark');
    appearance.choose(mode: ThemeMode.light);
    expect(_kept(), 'light');
    // Kept as chosen: a page whose own default is dark would draw that where nothing is kept.
    appearance.choose(mode: ThemeMode.system);
    expect(_kept(), 'system');
    appearance.lockedMode = ThemeMode.dark;
    expect(_kept(), 'dark');
    appearance.lockedMode = null;
    expect(_kept(), 'system');
  });

  testWidgets(
    'keeps the look beside it: the chosen one, else the organisation\'s,'
    ' else the first',
    (tester) async {
      final appearance = Appearance(
        looks: [BasicLooks.neutral, BasicLooks.paper, BasicLooks.slate],
      );
      addTearDown(appearance.dispose);
      await tester.pumpWidget(_app(appearance, const SizedBox()));
      expect(_kept('look'), 'neutral');
      appearance.choose(look: 'paper');
      expect(_kept('look'), 'paper');
      // One that a document brings for a while is not the next load's.
      appearance.shownLook = 'slate';
      expect(_kept('look'), 'paper');
      appearance.lockedLook = 'slate';
      expect(_kept('look'), 'slate');
      appearance.lockedLook = null;
      expect(_kept('look'), 'paper');
      // One that nothing has is drawn as the first.
      appearance.choice = const AppearanceChoice(look: 'gone');
      expect(_kept('look'), 'neutral');
    },
  );

  testWidgets("keeps the app's default, so that the next load draws it", (
    tester,
  ) async {
    final appearance = Appearance(
      looks: [BasicLooks.neutral],
      defaultMode: ThemeMode.dark,
    );
    addTearDown(appearance.dispose);
    await tester.pumpWidget(_app(appearance, const SizedBox()));
    expect(_kept(), 'dark');
  });

  testWidgets('names the key by the address as the browser writes it', (
    tester,
  ) async {
    // As `caney_mode.js` reads it: an escaped letter stays escaped.
    final base = web.HTMLBaseElement()..href = '/a%7Eb/';
    web.document.head!.prepend(base);
    addTearDown(() => base.remove());
    await tester.pumpWidget(_app(_appearance('dark'), const SizedBox()));
    expect(web.window.localStorage.getItem('caney.mode:/a%7Eb/'), 'dark');
    web.window.localStorage.removeItem('caney.mode:/a%7Eb/');
  });

  testWidgets('keeps the outermost mode alone', (tester) async {
    final page = _appearance('dark');
    final preview = _appearance('light');
    await tester.pumpWidget(_app(page, _app(preview, const SizedBox())));
    expect(_kept(), 'dark');
    preview.choose(mode: ThemeMode.system);
    await tester.pump();
    expect(_kept(), 'dark');
    page.choose(mode: ThemeMode.light);
    await tester.pump();
    expect(_kept(), 'light');
    // Another in its place is kept as it comes.
    await tester.pumpWidget(_app(_appearance('dark'), const SizedBox()));
    expect(_kept(), 'dark');
  });
}
