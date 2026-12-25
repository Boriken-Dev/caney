// A ShellFrame on a phone that is turned: the main view keeps its State and its scroll through every form, and is not made again.
import 'package:caney/shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

int _made = 0;

class _Films extends StatefulWidget {
  const _Films();

  @override
  State<_Films> createState() => _FilmsState();
}

class _FilmsState extends State<_Films> {
  @override
  void initState() {
    super.initState();
    _made++;
  }

  @override
  Widget build(BuildContext context) => ListView.builder(
    itemExtent: 120,
    itemCount: 200,
    itemBuilder: (_, index) => Text('film $index'),
  );
}

Widget _app(ShellLayout layout, {required bool over}) => host(
  ShellFrame(
    layout: layout,
    breakpoints: const ShellBreakpoints(phone: 600, compact: 600, wide: 840),
    topBar: const SizedBox(height: 56, child: Text('bar')),
    topBarOver: over ? {...ShellForm.values} : const {},
    railHead: over ? null : const SizedBox(height: 40, child: Text('head')),
    sections: [
      AppSection(
        id: 'films',
        label: 'Films',
        icon: Icons.movie,
        main: (_) => const _Films(),
      ),
      section('b', side: true),
      section('c'),
    ],
  ),
);

double _place(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(_Films),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position
    .pixels;

void main() {
  for (final over in [false, true]) {
    testWidgets('its place is kept turned and turned back, the bar over the '
        'sections $over', (tester) async {
      final layout = ShellLayout();
      addTearDown(layout.dispose);
      _made = 0;
      setSize(tester, 390, 844);
      await tester.pumpWidget(_app(layout, over: over));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(_Films), const Offset(0, -500));
      await tester.pumpAndSettle();
      final place = _place(tester);
      expect(place, greaterThan(400));
      final forms = <ShellForm>{};
      for (final (width, height) in [
        (844.0, 390.0),
        (390.0, 844.0),
        (700.0, 900.0),
        (1200.0, 900.0),
        (390.0, 844.0),
      ]) {
        setSize(tester, width, height);
        await tester.pumpAndSettle();
        forms.add(ShellFrame.of(tester.element(find.byType(_Films))).form);
        expect(tester.takeException(), isNull, reason: '$width x $height');
        expect(_place(tester), place, reason: '$width x $height');
      }
      expect(forms, {
        ShellForm.phone,
        ShellForm.iconRail,
        ShellForm.labelledRail,
      });
      expect(_made, 1);
    });
  }
}
