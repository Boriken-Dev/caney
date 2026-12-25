import 'package:caney/caney.dart';
import 'package:caney/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A page's address with its entries, and the browser's own back.
final class _Page implements PageAddress {
  _Page(String route) : entries = [route];

  final List<String> entries;
  VoidCallback? popped;

  @override
  String get route => entries.last;

  @override
  Object? get state => null;

  @override
  void push(Object? state, String route) => entries.add(route);

  @override
  void replace(Object? state, String route) => entries.last = route;

  @override
  VoidCallback listen(VoidCallback popped) {
    this.popped = popped;
    return () => this.popped = null;
  }

  void back() {
    entries.removeLast();
    popped!();
  }
}

void main() {
  late _Page page;
  late ShellRoutes routes;

  Future<void> start(WidgetTester tester, String address) async {
    page = _Page(address);
    routes = ShellRoutes(
      information: addressRouteInformationProvider(page),
      home: (context) => Scaffold(
        body: ListenableBuilder(
          listenable: routes,
          builder: (context, _) => Column(
            children: [
              Text('${routes.section} ${routes.item}'),
              TextButton(
                onPressed: () => showShellDialog<void>(
                  context,
                  builder: (_) =>
                      const ShellDialog(title: 'Asks', body: Text('this')),
                ),
                child: const Text('ask'),
              ),
            ],
          ),
        ),
      ),
    );
    addTearDown(routes.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: routes.config));
    await tester.pumpAndSettle();
  }

  testWidgets('starts at the address, writes it and goes back', (tester) async {
    await start(tester, '/tasks/2');
    expect(find.text('tasks 2'), findsOneWidget);
    routes.go('settings');
    await tester.pumpAndSettle();
    expect(find.text('settings null'), findsOneWidget);
    expect(page.entries, ['/tasks/2', '/settings']);
    page.back();
    await tester.pumpAndSettle();
    expect(find.text('tasks 2'), findsOneWidget);
    expect(page.entries, ['/tasks/2']);
  });

  testWidgets(
    'any text is an id, and an address that is no text names nothing',
    (tester) async {
      await start(tester, '/');
      expect(find.text('null null'), findsOneWidget);
      routes.go('files', 'a/b ñ?');
      await tester.pumpAndSettle();
      expect(page.entries.last, '/files/a%2Fb%20%C3%B1%3F');
      expect(routes.item, 'a/b ñ?');
      page.entries.add('/files/%E9');
      page.popped!();
      await tester.pumpAndSettle();
      expect(routes.section, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('back closes a dialog first and leaves the address', (
    tester,
  ) async {
    await start(tester, '/tasks');
    await tester.tap(find.text('ask'));
    await tester.pumpAndSettle();
    expect(find.text('Asks'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Asks'), findsNothing);
    expect(page.entries, ['/tasks']);
  });
}
