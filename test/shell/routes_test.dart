import 'package:caney/caney.dart';
import 'package:caney/testing.dart';
import 'package:flutter/services.dart';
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
  int get length => entries.length;

  @override
  void push(Object? state, String route) => entries.add(route);

  @override
  void replace(Object? state, String route) => entries.last = route;

  @override
  VoidCallback listen(VoidCallback popped) {
    this.popped = popped;
    return () => this.popped = null;
  }

  @override
  List<String>? get keys => null;

  void back() => go(-1);

  @override
  void go(int steps, {String? key}) {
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

  testWidgets('a query goes into the address and comes back with Back', (
    tester,
  ) async {
    await start(tester, '/tasks/2');
    expect(routes.query, isEmpty);
    routes.goTo('tasks', query: {'sort': 'name', 'q': 'late ones'});
    await tester.pumpAndSettle();
    expect(page.entries.last, '/tasks?sort=name&q=late+ones');
    expect(routes.item, isNull);
    routes.goTo('tasks', item: '7', query: {'sort': 'age'});
    await tester.pumpAndSettle();
    expect(page.entries.last, '/tasks/7?sort=age');
    expect(routes.query, {'sort': 'age'});
    page.back();
    await tester.pumpAndSettle();
    expect(routes.item, isNull);
    expect(routes.query, {'sort': 'name', 'q': 'late ones'});
    page.back();
    await tester.pumpAndSettle();
    expect(routes.query, isEmpty);
    expect(page.entries, ['/tasks/2']);
  });

  testWidgets('the query is read from the address a page starts at', (
    tester,
  ) async {
    // As after a reload, or by a link.
    await start(tester, '/tasks/2?sort=name&q=a%20b+c&done');
    expect(find.text('tasks 2'), findsOneWidget);
    expect(routes.query, {'sort': 'name', 'q': 'a b c', 'done': ''});
  });

  testWidgets('a query is any text, and one that is no text is empty', (
    tester,
  ) async {
    await start(tester, '/');
    const asked = {'q': 'a&b=c #ñ?+ 100%', 'a b/c': ''};
    routes.goTo('files', query: asked);
    await tester.pumpAndSettle();
    expect(routes.query, asked);
    final written = page.entries.last;
    await start(tester, written);
    expect(routes.query, asked);
    page.entries.add('/files/2?q=%E9');
    page.popped!();
    await tester.pumpAndSettle();
    expect(routes.query, isEmpty);
    expect((routes.section, routes.item), ('files', '2'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an address without a query is written as it was', (
    tester,
  ) async {
    await start(tester, '/');
    routes.goTo('tasks', item: '2', query: {});
    await tester.pumpAndSettle();
    expect(page.entries.last, '/tasks/2');
    routes.go('settings');
    await tester.pumpAndSettle();
    expect(page.entries, ['/', '/tasks/2', '/settings']);
  });

  testWidgets('an entry is replaced', (tester) async {
    await start(tester, '/tasks');
    routes.go('files');
    await tester.pumpAndSettle();
    routes.goTo('files', query: {'sort': 'age'}, replace: true);
    await tester.pumpAndSettle();
    expect(page.entries, ['/tasks', '/files?sort=age']);
    expect(routes.query, {'sort': 'age'});
    routes.goTo('settings', item: '3', replace: true);
    await tester.pumpAndSettle();
    expect(page.entries, ['/tasks', '/settings/3']);
    expect(find.text('settings 3'), findsOneWidget);
    page.back();
    await tester.pumpAndSettle();
    expect(find.text('tasks null'), findsOneWidget);
  });

  testWidgets('calls with no frame between them leave what they would alone', (
    tester,
  ) async {
    await start(tester, '/tasks');
    routes.goTo('files', replace: true);
    routes.go('settings');
    await tester.pumpAndSettle();
    expect(page.entries, ['/files', '/settings']);
    // What was not yet in the page's history is what is replaced.
    routes.go('tasks');
    routes.goTo('tasks', item: '1', replace: true);
    await tester.pumpAndSettle();
    expect(page.entries, ['/files', '/settings', '/tasks/1']);
  });

  testWidgets("Flutter's own provider is told to replace too", (tester) async {
    final said = <(String, bool)>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.navigation,
      (call) async {
        if (call.method != 'routeInformationUpdated') return null;
        final told = call.arguments as Map;
        said.add((told['uri'] as String, told['replace'] as bool));
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.navigation,
        null,
      ),
    );
    final routes = ShellRoutes(home: (context) => const SizedBox());
    addTearDown(routes.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: routes.config));
    await tester.pumpAndSettle();
    routes.go('files');
    await tester.pumpAndSettle();
    expect(said.last, ('/files', false));
    said.clear();
    routes.goTo('tasks', query: {'sort': 'age'}, replace: true);
    await tester.pumpAndSettle();
    expect(said, isNotEmpty);
    expect(said.toSet(), {('/tasks?sort=age', true)});
  });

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
