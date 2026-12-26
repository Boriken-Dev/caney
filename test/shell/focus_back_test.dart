// Where the focus goes when what had it is gone: to the list from a detail that is closed, to the next row from one that is removed.
import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

class _Runs extends StatefulWidget {
  const _Runs();

  @override
  State<_Runs> createState() => _RunsState();
}

class _RunsState extends State<_Runs> {
  final runs = [for (var i = 0; i < 6; i++) 'run $i'];
  final other = FocusNode();
  final opened = <String>[];
  String? chosen = 'run 3';

  @override
  void dispose() {
    other.dispose();
    super.dispose();
  }

  void _drop(String run) => setState(() => runs.remove(run));

  @override
  Widget build(BuildContext context) => ListDetail(
    listMin: 200,
    detailMin: 200,
    size: 560,
    onClose: () => setState(() => chosen = null),
    list: Column(
      children: [
        TextButton(
          focusNode: other,
          onPressed: () {},
          child: const Text('new'),
        ),
        Expanded(
          child: ItemTable<String>(
            rows: runs,
            rowId: (run) => run,
            cardsBelow: 0,
            onOpen: opened.add,
            columns: [
              ItemColumn(
                id: 'name',
                label: 'Name',
                cell: (_, run) => Text(run),
              ),
              ItemColumn(
                id: 'do',
                label: 'Do',
                width: 280,
                actions: true,
                cell: (_, run) => Row(
                  children: [
                    TextButton(
                      onPressed: () => _drop(run),
                      child: Text('drop $run'),
                    ),
                    TextButton(
                      onPressed: () {
                        _drop(run);
                        other.requestFocus();
                      },
                      child: const Text('move'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ),
    detail: chosen == null
        ? null
        : TextButton(
            onPressed: () => setState(() => chosen = null),
            child: const Text('close'),
          ),
  );
}

void main() {
  Future<_RunsState> start(WidgetTester tester) async {
    setSize(tester, 1300, 700);
    await tester.pumpWidget(const MaterialApp(home: Material(child: _Runs())));
    return tester.state(find.byType(_Runs));
  }

  Future<void> pressAt(WidgetTester tester, Finder what) async {
    Focus.of(tester.element(what)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
  }

  String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

  testWidgets(
    'the list has it where the detail beside it is closed, at the row '
    'that had it',
    (tester) async {
      final runs = await start(tester);
      await tester.tap(find.text('run 2'));
      await tester.pumpAndSettle();
      await pressAt(tester, find.text('close'));
      expect(find.text('close'), findsNothing);
      expect(focused(), 'rows');
      runs.opened.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(runs.opened, ['run 2']);
    },
  );

  testWidgets('the list has it where the detail beside it is closed and the '
      'list never had it', (tester) async {
    final runs = await start(tester);
    await pressAt(tester, find.text('close'));
    expect(find.text('close'), findsNothing);
    expect(runs.other.hasPrimaryFocus, isTrue);
  });

  for (final (dropped, next) in [('run 2', 'run 3'), ('run 5', 'run 4')]) {
    testWidgets('the row after $dropped has it once that one is removed by its '
        'own button', (tester) async {
      final runs = await start(tester);
      await pressAt(tester, find.text('drop $dropped'));
      expect(find.text('drop $dropped'), findsNothing);
      expect(focused(), 'rows');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(runs.opened, [next]);
    });
  }

  testWidgets('what the app gives the focus to as a row goes keeps it', (
    tester,
  ) async {
    final runs = await start(tester);
    await pressAt(tester, find.text('move').at(2));
    expect(runs.runs, hasLength(5));
    expect(runs.other.hasPrimaryFocus, isTrue);
  });
}
