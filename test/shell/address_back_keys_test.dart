// A browser's Back keys, as a television's remote sends them: one press is one
// step, the app's where it has one and the browser's where not.
import 'dart:async';

import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'address_history.dart';

final _keys = {
  LogicalKeyboardKey.goBack: PhysicalKeyboardKey.f24,
  LogicalKeyboardKey.browserBack: PhysicalKeyboardKey.browserBack,
};

void main() {
  late History history;
  late PageStack<String> stack;
  late BuildContext page;

  List<String> pages() => [for (final each in stack.pages) each.page];

  Future<void> start(WidgetTester tester, {bool follows = true}) async {
    history = History();
    stack = PageStack<String>(
      foot: '/',
      address: Uri.parse,
      read: (address) => address.path,
    );
    final config = stack.config(
      information: addressRouteInformationProvider(history),
      follows: follows,
      home: (context) => Navigator(
        pages: [
          for (final each in stack.pages)
            MaterialPage<void>(
              key: each.key,
              child: Builder(
                builder: (context) {
                  page = context;
                  return Scaffold(body: Text(each.page));
                },
              ),
            ),
        ],
        onDidRemovePage: (each) => stack.removed(each.key!),
      ),
    );
    final made = stack;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      made.dispose();
    });
    await tester.pumpWidget(MaterialApp.router(routerConfig: config));
    await tester.pumpAndSettle();
  }

  Future<void> push(WidgetTester tester, String to) async {
    unawaited(stack.push(to));
    await tester.pumpAndSettle();
  }

  /// Presses [key] down, lets it repeat [repeats] times and lets it up;
  /// whether the press was taken, which in a browser cancels the browser's own.
  Future<bool> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    int repeats = 0,
  }) async {
    final physical = _keys[key]!;
    // The keys as a browser names them.
    final taken = await tester.sendKeyDownEvent(
      key,
      platform: 'web',
      physicalKey: physical,
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < repeats; i++) {
      expect(
        await tester.sendKeyRepeatEvent(
          key,
          platform: 'web',
          physicalKey: physical,
        ),
        taken,
      );
      await tester.pumpAndSettle();
    }
    await tester.sendKeyUpEvent(key, platform: 'web', physicalKey: physical);
    await tester.pumpAndSettle();
    return taken;
  }

  final browsers = TargetPlatformVariant.only(TargetPlatform.linux);

  for (final key in _keys.keys) {
    testWidgets(
      '${key.debugName} takes one page off, and the browser goes back '
      'once',
      variant: browsers,
      (tester) async {
        await start(tester);
        await push(tester, '/a');
        await push(tester, '/b');
        expect(await press(tester, key, repeats: 3), isTrue);
        expect(pages(), ['/', '/a']);
        expect(history.asked, 1);
        expect(history.routes, ['/', '>/a', '/b']);
      },
    );
  }

  testWidgets('at the foot the key is left to the browser', variant: browsers, (
    tester,
  ) async {
    await start(tester);
    expect(await press(tester, LogicalKeyboardKey.goBack), isFalse);
    expect(history.asked, 0);
  });

  testWidgets('a dialog over the page is what goes', variant: browsers, (
    tester,
  ) async {
    await start(tester);
    await push(tester, '/a');
    unawaited(
      showDialog<void>(
        context: page,
        builder: (_) => const AlertDialog(title: Text('Asks')),
      ),
    );
    await tester.pumpAndSettle();
    expect(await press(tester, LogicalKeyboardKey.browserBack), isTrue);
    expect(find.text('Asks'), findsNothing);
    expect(pages(), ['/', '/a']);
  });

  testWidgets('a page pushed on the navigator is popped', variant: browsers, (
    tester,
  ) async {
    await start(tester);
    unawaited(
      Navigator.of(
        page,
        rootNavigator: true,
      ).push(MaterialPageRoute<void>(builder: (_) => const Text('pushed'))),
    );
    await tester.pumpAndSettle();
    expect(await press(tester, LogicalKeyboardKey.goBack), isTrue);
    expect(find.text('pushed'), findsNothing);
  });

  testWidgets(
    'what has the focus and takes the key has it first',
    variant: browsers,
    (tester) async {
      await start(tester);
      await push(tester, '/a');
      var heard = 0;
      final focus = FocusNode(
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent) heard++;
          return KeyEventResult.handled;
        },
      );
      addTearDown(focus.dispose);
      unawaited(
        showDialog<void>(
          context: page,
          builder: (_) => Focus(
            focusNode: focus,
            autofocus: true,
            child: const AlertDialog(title: Text('Its own')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(await press(tester, LogicalKeyboardKey.goBack), isTrue);
      expect(heard, 1);
      expect(find.text('Its own'), findsOneWidget);
    },
  );

  testWidgets(
    "Android's own Back key is left to the system",
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      await start(tester, follows: false);
      await push(tester, '/a');
      expect(await press(tester, LogicalKeyboardKey.goBack), isFalse);
      expect(pages(), ['/', '/a']);
    },
    skip: kIsWeb,
  );
}
