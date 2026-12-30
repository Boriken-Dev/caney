import 'dart:async';

import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// What an app shows, as an address.
final class _Screen extends ChangeNotifier {
  Uri at = Uri(path: '/');

  void go(String address) {
    at = Uri.parse(address);
    notifyListeners();
  }
}

void main() {
  late TestPageAddress history;
  late _Screen screen;
  late BuildContext context;

  Future<void> start(WidgetTester tester) async {
    history = TestPageAddress();
    screen = _Screen();
    final address = ScreenAddress(
      information: addressRouteInformationProvider(history),
      follows: true,
      changes: screen,
      shown: () => screen.at,
      show: (uri) => screen.go('$uri'),
      home: (built) {
        context = built;
        return const Scaffold();
      },
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      address.dispose();
    });
    await tester.pumpWidget(MaterialApp.router(routerConfig: address.config));
    await tester.pumpAndSettle();
  }

  Future<void> go(WidgetTester tester, String to) async {
    screen.go(to);
    await tester.pumpAndSettle();
  }

  Future<void> browserBack(WidgetTester tester, [int steps = 1]) async {
    history.personBack(steps);
    await tester.pumpAndSettle();
  }

  group('dialogs with addresses', () {
    Future<void> open(WidgetTester tester, String at) async {
      showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(title: Text(at)),
      );
      screen.go(at);
      await tester.pumpAndSettle();
    }

    testWidgets("the browser's Back goes to the entry under", (tester) async {
      await start(tester);
      await go(tester, '/list');
      await open(tester, '/settings');
      await browserBack(tester);
      expect('${screen.at}', '/list');
      expect(find.text('/settings'), findsNothing);
      expect(history.routes, ['/', '>/list', '/settings']);
    });

    testWidgets('one that belongs to the address typed stays', (tester) async {
      await start(tester);
      await open(tester, '/settings');
      await open(tester, '/settings/delivery');
      history.type('/settings');
      await tester.pumpAndSettle();
      expect(find.text('/settings/delivery'), findsNothing);
      expect(find.text('/settings'), findsOneWidget);
      expect('${screen.at}', '/settings');
    });

    testWidgets('and both go at an address neither is shown at', (
      tester,
    ) async {
      await start(tester);
      await open(tester, '/settings');
      await open(tester, '/settings/delivery');
      history.type('/list');
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group("the browser's Back over a dialog", () {
    Future<void> listed(WidgetTester tester) async {
      await start(tester);
      await go(tester, '/list');
    }

    Future<void> ask(
      WidgetTester tester, {
      bool shell = false,
      bool Function(ShellDismissal cause)? dismissible,
    }) async {
      if (shell) {
        unawaited(
          showShellDialog<void>(
            context,
            builder: (_) =>
                const ShellDialog(title: 'Asks', body: Text('body')),
            dismissible: dismissible,
          ),
        );
      } else {
        showDialog<void>(
          context: context,
          builder: (_) => const AlertDialog(title: Text('Asks')),
        );
      }
      await tester.pumpAndSettle();
    }

    for (final shell in [false, true]) {
      final kind = shell ? 'a ShellDialog' : 'a plain dialog';
      testWidgets('that is $kind closes it, and the address stays', (
        tester,
      ) async {
        await listed(tester);
        await ask(tester, shell: shell);
        await browserBack(tester);
        expect(find.text('Asks'), findsNothing);
        expect('${screen.at}', '/list');
        expect(history.routes, ['/', '>/list']);
        await browserBack(tester);
        expect('${screen.at}', '/');
      });
    }

    testWidgets('that is held asks, and stays', (tester) async {
      await listed(tester);
      final asked = <ShellDismissal>[];
      await ask(
        tester,
        shell: true,
        dismissible: (cause) {
          asked.add(cause);
          return false;
        },
      );
      await browserBack(tester);
      expect(find.text('Asks'), findsOneWidget);
      expect(asked, [ShellDismissal.back]);
      expect(history.routes, ['/', '>/list']);
    });

    testWidgets('jumping several entries goes there', (tester) async {
      await listed(tester);
      await go(tester, '/list/2');
      await ask(tester);
      await browserBack(tester, 2);
      expect('${screen.at}', '/');
      expect(find.text('Asks'), findsNothing);
      expect(history.routes, ['>/', '/list', '/list/2']);
    });

    testWidgets('there at the entry under too goes by the history', (
      tester,
    ) async {
      await listed(tester);
      await ask(tester);
      await go(tester, '/list?page=2');
      await go(tester, '/list/2');
      await browserBack(tester);
      expect('${screen.at}', '/list?page=2');
      expect(history.routes, ['/', '>/list?page=2', '/list/2']);
    });
  });
}
