// CommandPalette: items at once or from an async source, the filter, arrow keys, Enter and Escape, the chosen row in view, a late
// answer to an old query, text at twice its size, right to left, the app's words and the colours of the look.
import 'dart:async';

import 'package:caney/look.dart';
import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(
  Widget child, {
  TextDirection? direction,
  double scale = 1,
  ThemeData? theme,
}) => MaterialApp(
  theme: theme,
  builder: (context, home) => Directionality(
    textDirection: direction ?? TextDirection.ltr,
    child: MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: home!,
    ),
  ),
  home: Scaffold(
    body: Align(alignment: Alignment.topCenter, child: child),
  ),
);

List<CommandItem> _items(List<String> log) => [
  for (final (name, detail) in const [
    ('Open settings', 'Preferences and accounts'),
    ('Open the log', 'Everything that happened'),
    ('New session', 'Start from nothing'),
    ('Close session', null),
  ])
    CommandItem(
      label: name,
      detail: detail,
      icon: Icons.chevron_right,
      run: () => log.add(name),
    ),
];

Finder get _field => find.byType(TextField);

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(_field, text);
  await tester.pump();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

bool _isRow(Widget widget) {
  final key = widget.key;
  return key is ValueKey<String> && key.value.startsWith('command ');
}

/// The row that shows [label].
Finder _row(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate(_isRow),
);

/// The labels of the rows, in order.
Iterable<String> _shown(WidgetTester tester) => [
  for (final row in find.byWidgetPredicate(_isRow).evaluate())
    tester
        .widget<Text>(
          find
              .descendant(
                of: find.byWidget(row.widget),
                matching: find.byType(Text),
              )
              .first,
        )
        .data!,
];

class _Spanish extends ShellWords {
  const _Spanish();
  @override
  String get paletteHint => 'Escribe para buscar';
  @override
  String get paletteNothing => 'Nada coincide';
}

void main() {
  group('items given at once', () {
    testWidgets('lists them in order with their detail', (tester) async {
      await tester.pumpWidget(
        _host(CommandPalette(items: _items([]), onClose: () {})),
      );
      expect(_shown(tester), [
        'Open settings',
        'Open the log',
        'New session',
        'Close session',
      ]);
      expect(find.text('Preferences and accounts'), findsOneWidget);
    });

    testWidgets(
      'takes the focus, filters by every word in the label or detail, in any case',
      (tester) async {
        await tester.pumpWidget(
          _host(CommandPalette(items: _items([]), onClose: () {})),
        );
        expect(
          tester
              .state<EditableTextState>(find.byType(EditableText))
              .widget
              .focusNode
              .hasPrimaryFocus,
          isTrue,
        );
        await _type(tester, 'OPEN log');
        expect(_shown(tester), ['Open the log']);
        await _type(tester, 'happened');
        expect(_shown(tester), ['Open the log'], reason: 'the detail counts');
        await _type(tester, 'sess');
        expect(_shown(tester), ['New session', 'Close session']);
        await _type(tester, 'zzz');
        expect(_shown(tester), isEmpty);
        expect(find.text(const ShellWords().paletteNothing), findsOneWidget);
      },
    );

    testWidgets('finds letters with marks by the plain ones', (tester) async {
      final items = [
        CommandItem(label: 'Envíos de camión', run: () {}),
        CommandItem(label: 'Camion', run: () {}),
      ];
      await tester.pumpWidget(
        _host(CommandPalette(items: items, onClose: () {})),
      );
      await _type(tester, 'envios');
      expect(_shown(tester), ['Envíos de camión']);
      // The label that is the query comes first, mark or none.
      await _type(tester, 'camión');
      expect(_shown(tester), ['Camion', 'Envíos de camión']);
    });

    testWidgets(
      'a label that is the query, then one that begins with it, come first',
      (tester) async {
        final items = [
          for (final name in const [
            'Reopen log',
            'Log',
            'Logs of the day',
            'Open log',
          ])
            CommandItem(label: name, run: () {}),
        ];
        await tester.pumpWidget(
          _host(CommandPalette(items: items, onClose: () {})),
        );
        await _type(tester, 'log');
        expect(_shown(tester), [
          'Log',
          'Logs of the day',
          'Reopen log',
          'Open log',
        ]);
      },
    );

    testWidgets('OK of a remote runs what is chosen', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(_host(CommandPalette(items: _items(log))));
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.select);
      expect(log, ['Open the log']);
    });

    testWidgets('Enter runs the first match, after closing', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(
        _host(
          CommandPalette(items: _items(log), onClose: () => log.add('closed')),
        ),
      );
      await _type(tester, 'session');
      await _press(tester, LogicalKeyboardKey.enter);
      expect(log, ['closed', 'New session']);
    });

    testWidgets(
      'the arrows move the chosen row, which Enter runs; the chosen row is selected for a screen reader',
      (tester) async {
        final handle = tester.ensureSemantics();
        final log = <String>[];
        await tester.pumpWidget(
          _host(CommandPalette(items: _items(log), onClose: () {})),
        );
        expect(
          find.semantics.byLabel(RegExp('^Open settings')),
          findsOneWidget,
        );
        await _press(tester, LogicalKeyboardKey.arrowDown);
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(
          tester.getSemantics(_row('New session')),
          isSemantics(isSelected: true, hasSelectedState: true, isButton: true),
        );
        expect(
          tester.getSemantics(_row('Open settings')),
          isSemantics(
            isSelected: false,
            hasSelectedState: true,
            isButton: true,
          ),
        );
        await _press(tester, LogicalKeyboardKey.arrowUp);
        await _press(tester, LogicalKeyboardKey.arrowUp);
        await _press(tester, LogicalKeyboardKey.arrowUp);
        expect(
          tester.getSemantics(_row('Close session')),
          isSemantics(isSelected: true, hasSelectedState: true, isButton: true),
          reason: 'up from the first goes to the last',
        );
        await _press(tester, LogicalKeyboardKey.arrowDown);
        await _press(tester, LogicalKeyboardKey.arrowDown);
        await _press(tester, LogicalKeyboardKey.enter);
        expect(log, ['Open the log']);
        handle.dispose();
      },
    );

    testWidgets('typing puts the chosen row back at the first', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(
        _host(CommandPalette(items: _items(log), onClose: () {})),
      );
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _type(tester, 'open');
      await _press(tester, LogicalKeyboardKey.enter);
      expect(log, ['Open settings']);
    });

    testWidgets('Escape closes and runs nothing', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(
        _host(
          CommandPalette(items: _items(log), onClose: () => log.add('closed')),
        ),
      );
      await _press(tester, LogicalKeyboardKey.escape);
      expect(log, ['closed']);
    });

    testWidgets('a tap runs a row', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(
        _host(
          CommandPalette(items: _items(log), onClose: () => log.add('closed')),
        ),
      );
      await tester.tap(_row('Close session'));
      expect(log, ['closed', 'Close session']);
    });

    testWidgets(
      'Enter and the arrows belong to an input method while it is composing',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(_host(CommandPalette(items: _items(log))));
        await tester.showKeyboard(_field);
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'open',
            selection: TextSelection.collapsed(offset: 4),
            composing: TextRange(start: 0, end: 4),
          ),
        );
        await tester.pump();
        await _press(tester, LogicalKeyboardKey.arrowDown);
        await _press(tester, LogicalKeyboardKey.enter);
        expect(log, isEmpty);
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'open',
            selection: TextSelection.collapsed(offset: 4),
          ),
        );
        await tester.pump();
        await _press(tester, LogicalKeyboardKey.enter);
        expect(log, ['Open settings']);
      },
    );

    testWidgets('Enter with nothing matching runs nothing and does not close', (
      tester,
    ) async {
      final log = <String>[];
      await tester.pumpWidget(
        _host(
          CommandPalette(items: _items(log), onClose: () => log.add('closed')),
        ),
      );
      await _type(tester, 'zzz');
      await _press(tester, LogicalKeyboardKey.enter);
      expect(log, isEmpty);
    });

    testWidgets('keeps the chosen row in view in a short window', (
      tester,
    ) async {
      final items = [
        for (var i = 0; i < 40; i++) CommandItem(label: 'Item $i', run: () {}),
      ];
      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 260,
            child: CommandPalette(items: items, onClose: () {}),
          ),
        ),
      );
      final list = find.byType(SingleChildScrollView);
      for (var i = 0; i < 30; i++) {
        await _press(tester, LogicalKeyboardKey.arrowDown);
      }
      await tester.pumpAndSettle();
      final row = tester.getRect(_row('Item 30'));
      final view = tester.getRect(list);
      expect(row.top, greaterThanOrEqualTo(view.top - 1));
      expect(row.bottom, lessThanOrEqualTo(view.bottom + 1));
      for (var i = 0; i < 30; i++) {
        await _press(tester, LogicalKeyboardKey.arrowUp);
      }
      await tester.pumpAndSettle();
      expect(
        tester.getRect(_row('Item 0')).top,
        greaterThanOrEqualTo(tester.getRect(list).top - 1),
      );
    });

    testWidgets(
      'shows at most limit rows and says how many matched to a screen reader',
      (tester) async {
        final handle = tester.ensureSemantics();
        final items = [
          for (var i = 0; i < 30; i++)
            CommandItem(label: 'Item $i', run: () {}),
        ];
        await tester.pumpWidget(
          _host(CommandPalette(items: items, limit: 10, onClose: () {})),
        );
        expect(_shown(tester), hasLength(10));
        expect(
          find.semantics.byLabel('First 10 of 30 results'),
          findsOneWidget,
        );
        await _type(tester, 'Item 2');
        expect(
          find.semantics.byLabel('First 10 of 12 results'),
          findsOneWidget,
        );
        await _type(tester, 'Item 29');
        expect(find.semantics.byLabel('1 result'), findsOneWidget);
        handle.dispose();
      },
    );
  });

  group('symbols, keywords and groups', () {
    List<CommandItem> grouped(List<String> log) => [
      CommandItem(
        label: 'Go to runs',
        group: 'Go to',
        run: () => log.add('runs'),
      ),
      CommandItem(label: 'Sign out', run: () => log.add('out')),
      CommandItem(
        label: 'New run',
        group: 'Make',
        keywords: const ['create', 'start'],
        run: () => log.add('new'),
      ),
      CommandItem(
        label: 'Go to settings',
        group: 'Go to',
        run: () => log.add('settings'),
      ),
      CommandItem(label: 'Help', run: () => log.add('help')),
    ];

    testWidgets('a symbol is drawn in place of the icon', (tester) async {
      await tester.pumpWidget(
        _host(
          CommandPalette(
            items: [
              CommandItem(
                label: 'Drawn',
                icon: Icons.add,
                symbol: const SizedBox(key: ValueKey('symbol'), width: 18),
                run: () {},
              ),
            ],
            onClose: () {},
          ),
        ),
      );
      expect(find.byKey(const ValueKey('symbol')), findsOneWidget);
      expect(find.byIcon(Icons.add), findsNothing);
    });

    testWidgets(
      'keywords match after the label and the detail and are never shown',
      (tester) async {
        await tester.pumpWidget(
          _host(CommandPalette(items: grouped([]), onClose: () {})),
        );
        expect(find.text('create'), findsNothing);
        await _type(tester, 'create');
        expect(_shown(tester), ['New run']);
        expect(
          find.textContaining('create'),
          findsOneWidget,
          reason: 'the field',
        );
        await _type(tester, 'run');
        expect(
          _shown(tester),
          ['Go to runs', 'New run'],
          reason:
              'a label that begins with the text is not ranked by a keyword',
        );
      },
    );

    testWidgets(
      'ungrouped rows come first, then the groups in the order they first appear, each under its heading',
      (tester) async {
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(
          _host(CommandPalette(items: grouped([]), onClose: () {})),
        );
        expect(_shown(tester), [
          'Sign out',
          'Help',
          'Go to runs',
          'Go to settings',
          'New run',
        ]);
        final goTo = tester.getRect(find.text('Go to'));
        final make = tester.getRect(find.text('Make'));
        expect(goTo.top, greaterThan(tester.getRect(_row('Help')).bottom - 1));
        expect(
          goTo.bottom,
          lessThan(tester.getRect(_row('Go to runs')).top + 1),
        );
        expect(
          make.top,
          greaterThan(tester.getRect(_row('Go to settings')).bottom - 1),
        );
        expect(
          tester.getSemantics(find.text('Make')),
          isSemantics(label: 'Make', isHeader: true),
          reason: 'a screen reader hears the group',
        );
        handle.dispose();
      },
    );

    testWidgets(
      'the arrows pass over headings, and Enter runs the row chosen',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(
          _host(CommandPalette(items: grouped(log), onClose: () {})),
        );
        await _press(tester, LogicalKeyboardKey.arrowDown);
        await _press(tester, LogicalKeyboardKey.arrowDown);
        await _press(tester, LogicalKeyboardKey.enter);
        expect(log, ['runs']);
      },
    );

    testWidgets('a filter that empties a group hides its heading', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(CommandPalette(items: grouped([]), onClose: () {})),
      );
      await _type(tester, 'settings');
      expect(_shown(tester), ['Go to settings']);
      expect(find.text('Go to'), findsOneWidget);
      expect(find.text('Make'), findsNothing);
    });
  });

  group('an async source', () {
    testWidgets(
      'is asked for the empty query, then for each query, and its answer is shown',
      (tester) async {
        final asked = <String>[];
        await tester.pumpWidget(
          _host(
            CommandPalette(
              source: (query) async {
                asked.add(query);
                return [CommandItem(label: 'Result for "$query"', run: () {})];
              },
              onClose: () {},
            ),
          ),
        );
        await tester.pump();
        expect(asked, ['']);
        expect(_shown(tester), ['Result for ""']);
        await _type(tester, 'abc');
        await tester.pump();
        expect(asked, ['', 'abc']);
        expect(_shown(tester), ['Result for "abc"']);
      },
    );

    testWidgets('a late answer to an old query is dropped', (tester) async {
      final answers = <String, Completer<List<CommandItem>>>{};
      await tester.pumpWidget(
        _host(
          CommandPalette(
            source: (query) =>
                (answers[query] = Completer<List<CommandItem>>()).future,
            onClose: () {},
          ),
        ),
      );
      answers['']!.complete(const []);
      await tester.pump();
      await _type(tester, 'a');
      await _type(tester, 'ab');
      answers['ab']!.complete([CommandItem(label: 'for ab', run: () {})]);
      await tester.pump();
      expect(_shown(tester), ['for ab']);
      answers['a']!.complete([CommandItem(label: 'for a', run: () {})]);
      await tester.pump();
      expect(_shown(tester), ['for ab'], reason: 'the old answer came late');
    });

    testWidgets(
      'says it is searching, runs nothing on Enter meanwhile, and is not stuck by a failure',
      (tester) async {
        final log = <String>[];
        final pending = Completer<List<CommandItem>>();
        var fail = false;
        await tester.pumpWidget(
          _host(
            CommandPalette(
              source: (query) {
                if (fail) {
                  return Future<List<CommandItem>>.error(StateError('no'));
                }
                return query.isEmpty
                    ? Future.value([
                        CommandItem(
                          label: 'First',
                          run: () => log.add('first'),
                        ),
                      ])
                    : pending.future;
              },
              onClose: () => log.add('closed'),
            ),
          ),
        );
        await tester.pump();
        await _type(tester, 'x');
        expect(find.text(const ShellWords().paletteSearching), findsOneWidget);
        expect(_shown(tester), isEmpty);
        await _press(tester, LogicalKeyboardKey.enter);
        expect(log, isEmpty);
        fail = true;
        await _type(tester, 'xy');
        await tester.pump();
        expect(find.text(const ShellWords().paletteFailed), findsOneWidget);
        expect(tester.takeException(), isNull);
        pending.complete(const []);
        await tester.pump();
        expect(
          find.text(const ShellWords().paletteFailed),
          findsOneWidget,
          reason: 'the old answer was dropped',
        );
      },
    );

    testWidgets('a source that answers at once (not a future) works too', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          CommandPalette(
            source: (query) => [CommandItem(label: 'Sync $query', run: () {})],
            onClose: () {},
          ),
        ),
      );
      await tester.pump();
      expect(_shown(tester), ['Sync ']);
    });

    testWidgets('is not given both items and a source', (tester) async {
      expect(
        () => CommandPalette(
          items: const [],
          source: (_) => const [],
          onClose: () {},
        ),
        throwsAssertionError,
      );
      expect(() => CommandPalette(onClose: () {}), throwsAssertionError);
    });

    testWidgets(
      'a palette taken off the screen drops the answer that comes after',
      (tester) async {
        final pending = Completer<List<CommandItem>>();
        await tester.pumpWidget(
          _host(CommandPalette(source: (_) => pending.future, onClose: () {})),
        );
        await tester.pumpWidget(_host(const SizedBox()));
        pending.complete([CommandItem(label: 'late', run: () {})]);
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('asked again', () {
    bool chosen(WidgetTester tester, String label) =>
        tester.widget<Semantics>(_row(label)).properties.selected ?? false;

    testWidgets(
      'items are filtered again for the text typed when refresh tells',
      (tester) async {
        final refresh = ChangeNotifier();
        addTearDown(refresh.dispose);
        final items = [
          CommandItem(id: 'a', label: 'Alpha run', run: () {}),
          CommandItem(id: 'b', label: 'Beta run', run: () {}),
          CommandItem(id: 'c', label: 'Gamma run', run: () {}),
        ];
        await tester.pumpWidget(
          _host(CommandPalette(items: items, refresh: refresh, onClose: () {})),
        );
        await _type(tester, 'run');
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(chosen(tester, 'Beta run'), isTrue);
        items.insert(0, CommandItem(id: 'z', label: 'Zeta run', run: () {}));
        items[2] = CommandItem(id: 'b', label: 'Beta run, renamed', run: () {});
        refresh.notifyListeners();
        await tester.pump();
        expect(_shown(tester), [
          'Zeta run',
          'Alpha run',
          'Beta run, renamed',
          'Gamma run',
        ]);
        expect(
          chosen(tester, 'Beta run, renamed'),
          isTrue,
          reason: 'the same id stays chosen',
        );
        items.removeAt(2);
        refresh.notifyListeners();
        await tester.pump();
        expect(chosen(tester, 'Zeta run'), isTrue, reason: 'gone: the first');
      },
    );

    testWidgets('an arrow key pressed while the source is asked again holds', (
      tester,
    ) async {
      final refresh = ChangeNotifier();
      addTearDown(refresh.dispose);
      final items = _items([]);
      var answer = Completer<List<CommandItem>>()..complete(items);
      await tester.pumpWidget(
        _host(
          CommandPalette(
            source: (_) => answer.future,
            refresh: refresh,
            onClose: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      bool? selected(int row) => tester
          .widget<Semantics>(find.byKey(CommandPalette.rowKey(row)))
          .properties
          .selected;
      answer = Completer();
      refresh.notifyListeners();
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(selected(1), isTrue);
      answer.complete(items);
      await tester.pumpAndSettle();
      expect(selected(1), isTrue, reason: 'the person moved it meanwhile');
    });

    testWidgets('a new list of the same items keeps the chosen row', (
      tester,
    ) async {
      Widget palette() =>
          _host(CommandPalette(items: _items([]), onClose: () {}));
      await tester.pumpWidget(palette());
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await tester.pumpWidget(palette());
      expect(
        tester
            .widget<Semantics>(find.byKey(CommandPalette.rowKey(1)))
            .properties
            .selected,
        isTrue,
      );
    });

    testWidgets('without an id the row is known by its label and group', (
      tester,
    ) async {
      final refresh = ChangeNotifier();
      addTearDown(refresh.dispose);
      final items = [
        CommandItem(label: 'Open', group: 'Files', run: () {}),
        CommandItem(label: 'Open', group: 'Runs', run: () {}),
      ];
      await tester.pumpWidget(
        _host(CommandPalette(items: items, refresh: refresh, onClose: () {})),
      );
      await _press(tester, LogicalKeyboardKey.arrowDown);
      items.insert(0, CommandItem(label: 'Open', group: 'Apps', run: () {}));
      refresh.notifyListeners();
      await tester.pump();
      final rows = find.byWidgetPredicate(_isRow).evaluate().toList();
      expect(rows, hasLength(3));
      expect(
        tester
            .widget<Semantics>(find.byKey(CommandPalette.rowKey(2)))
            .properties
            .selected,
        isTrue,
        reason: 'Open in Runs, now third',
      );
    });

    testWidgets(
      'a source is asked again for the text typed, and its rows stay meanwhile',
      (tester) async {
        final refresh = ChangeNotifier();
        addTearDown(refresh.dispose);
        final asked = <String>[];
        var answer = Completer<List<CommandItem>>();
        await tester.pumpWidget(
          _host(
            CommandPalette(
              source: (query) {
                asked.add(query);
                return answer.future;
              },
              refresh: refresh,
              onClose: () {},
            ),
          ),
        );
        answer.complete([
          CommandItem(id: '1', label: 'One', run: () {}),
          CommandItem(id: '2', label: 'Two', run: () {}),
        ]);
        await tester.pump();
        await _type(tester, 'o');
        answer = Completer();
        final typed = answer;
        typed.complete([
          CommandItem(id: '1', label: 'One', run: () {}),
          CommandItem(id: '2', label: 'Two', run: () {}),
        ]);
        await tester.pump();
        await _press(tester, LogicalKeyboardKey.arrowDown);
        answer = Completer();
        refresh.notifyListeners();
        await tester.pump();
        expect(asked, ['', 'o', 'o']);
        expect(_shown(tester), ['One', 'Two'], reason: 'no flicker');
        expect(find.text(const ShellWords().paletteSearching), findsNothing);
        answer.complete([
          CommandItem(id: '0', label: 'Zero', run: () {}),
          CommandItem(id: '2', label: 'Two', run: () {}),
        ]);
        await tester.pump();
        expect(_shown(tester), ['Zero', 'Two']);
        expect(
          tester
              .widget<Semantics>(find.byKey(CommandPalette.rowKey(1)))
              .properties
              .selected,
          isTrue,
          reason: 'Two stays chosen',
        );
      },
    );

    testWidgets('showCommandPalette passes refresh on', (tester) async {
      final refresh = ChangeNotifier();
      addTearDown(refresh.dispose);
      final items = [CommandItem(label: 'Before', run: () {})];
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showCommandPalette(context, items: items, refresh: refresh),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      items.add(CommandItem(label: 'After', run: () {}));
      refresh.notifyListeners();
      await tester.pump();
      expect(find.text('After'), findsOneWidget);
    });
  });

  group('shown in a dialog', () {
    Widget app(List<String> log) => MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showCommandPalette(context, items: _items(log)),
            child: const Text('open'),
          ),
        ),
      ),
    );

    testWidgets('opens, Enter runs the first row and closes it', (
      tester,
    ) async {
      final log = <String>[];
      await tester.pumpWidget(app(log));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(CommandPalette), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(log, ['Open settings']);
      expect(find.byType(CommandPalette), findsNothing);
    });

    testWidgets('Escape closes it', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(app(log));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(CommandPalette), findsNothing);
      expect(log, isEmpty);
    });
  });

  group('the look, the words, the direction and the text size', () {
    testWidgets('a custom LookTokens colours the chosen row', (tester) async {
      final base = ColorScheme.fromSeed(seedColor: Colors.orange);
      final tokens = LookTokens.fromScheme(base).copyWith(
        accent: const Color(0xFF0088FF),
        surface: const Color(0xFF301030),
      );
      await tester.pumpWidget(
        _host(
          CommandPalette(items: _items([]), onClose: () {}),
          theme: ThemeData(colorScheme: base, extensions: [tokens]),
        ),
      );
      final chosen = tester.widget<Material>(
        find
            .descendant(
              of: _row('Open settings'),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(chosen.color, ShellLook.fromLook(tokens).selected);
      final other = tester.widget<Material>(
        find
            .descendant(
              of: _row('New session'),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(other.color, Colors.transparent);
    });

    testWidgets('the app\'s words replace the English ones', (tester) async {
      await tester.pumpWidget(
        _host(
          ShellWordsScope(
            words: const _Spanish(),
            child: CommandPalette(items: _items([]), onClose: () {}),
          ),
        ),
      );
      expect(find.text('Escribe para buscar'), findsOneWidget);
      await _type(tester, 'zzz');
      expect(find.text('Nada coincide'), findsOneWidget);
    });

    testWidgets('right to left: the icon is on the right, before the label', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          CommandPalette(items: _items([]), onClose: () {}),
          direction: TextDirection.rtl,
        ),
      );
      expect(
        tester.getCenter(find.byIcon(Icons.chevron_right).first).dx,
        greaterThan(tester.getCenter(find.text('Open settings')).dx),
      );
    });

    for (final width in [320.0, 700.0]) {
      testWidgets(
        'does not overflow at twice the text size, ${width.round()} wide',
        (tester) async {
          tester.view.physicalSize = Size(width, 600);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final items = [
            for (var i = 0; i < 8; i++)
              CommandItem(
                label: 'A command with a long long label number $i',
                detail:
                    'And a detail that is longer than the room there is for it',
                icon: Icons.bolt,
                run: () {},
              ),
          ];
          await tester.pumpWidget(
            _host(CommandPalette(items: items, onClose: () {}), scale: 2),
          );
          expect(tester.takeException(), isNull);
          await _type(tester, 'zzz');
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  testWidgets(
    'the arrow keys scroll only for a row out of view, and the first shows its heading',
    (tester) async {
      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 300,
            child: CommandPalette(
              items: [
                for (var i = 0; i < 30; i++)
                  CommandItem(label: 'Item $i', group: 'Things', run: () {}),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final heading = find.textContaining(
        RegExp('things', caseSensitive: false),
      );
      final start = tester.getTopLeft(heading);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(tester.getTopLeft(heading), start);
      for (var i = 0; i < 28; i++) {
        await _press(tester, LogicalKeyboardKey.arrowDown);
      }
      await tester.pump();
      expect(tester.getTopLeft(heading).dy, lessThan(0));
      await _press(tester, LogicalKeyboardKey.arrowDown); // round to the first
      await tester.pump();
      expect(tester.getTopLeft(heading), start);
    },
  );
}
