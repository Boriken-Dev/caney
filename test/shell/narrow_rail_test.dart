// The narrow rail with names under its icons, a window too low for the labelled one, the rail folded by the person and remembered, and a
// layout read before the first frame.
import 'package:caney/caney.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

const _long = 'Recordings of the old municipal theatre';

AppSection _named(String id, String label, {ValueListenable<int>? badge}) =>
    AppSection(
      id: id,
      label: label,
      icon: Icons.folder,
      badge: badge,
      main: (_) => Counter(id),
    );

List<AppSection> _libraries([int count = 3]) => [
  _named('movies', 'Movies'),
  _named('everything', 'Everything'),
  _named('long', _long),
  for (var i = 3; i < count; i++) _named('s$i', 'Library $i'),
];

ShellLayout _layout([LayoutStore? store]) {
  final layout = ShellLayout(store: store);
  addTearDown(layout.dispose);
  return layout;
}

ShellFrame _frame(
  ShellLayout layout, {
  int count = 3,
  bool names = true,
  ShellBreakpoints breakpoints = const ShellBreakpoints(),
  Widget? head,
}) => ShellFrame(
  sections: _libraries(count),
  layout: layout,
  breakpoints: breakpoints,
  railNames: names,
  railHead: head,
);

ShellFrameControl _control(WidgetTester tester) =>
    ShellFrame.of(tester.element(find.byType(Counter).first));

double _railWidth(WidgetTester tester) =>
    tester.getSize(find.byType(SectionRail)).width;

final class _Kept implements SyncLayoutStore {
  _Kept(this.text);
  String? text;
  int reads = 0;

  @override
  String? readNow() {
    reads++;
    return text;
  }

  @override
  Future<String?> read() async => readNow();
  @override
  Future<void> write(String text) async => this.text = text;
}

final class _Broken implements SyncLayoutStore {
  @override
  String? readNow() => throw StateError('no storage');
  @override
  Future<String?> read() async => readNow();
  @override
  Future<void> write(String text) async {}
}

void main() {
  group('names under the icons', () {
    testWidgets('each on two lines at most, one node each, the badge kept', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      setSize(tester, 1000);
      final badge = ValueNotifier(2);
      addTearDown(badge.dispose);
      await tester.pumpWidget(
        host(
          ShellFrame(
            layout: _layout(),
            railNames: true,
            sections: [
              _named('movies', 'Movies', badge: badge),
              ..._libraries().skip(1),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_railWidth(tester), 88);
      final name = tester.getRect(find.text('Movies'));
      final icon = tester.getRect(find.byIcon(Icons.folder).first);
      expect(name.top, greaterThan(icon.bottom));
      expect(name.center.dx, moreOrLessEquals(icon.center.dx, epsilon: 1));
      expect(
        tester.getSize(find.text(_long)).height,
        lessThan(tester.getSize(find.text('Movies')).height * 2.5),
      );
      expect(find.text('2'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Movies')),
        isSemantics(label: 'Movies, 2 new', isButton: true, isSelected: true),
      );
      handle.dispose();
    });

    testWidgets('a name that is cut is told whole on a held press', (
      tester,
    ) async {
      setSize(tester, 1000);
      await tester.pumpWidget(host(_frame(_layout())));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Movies'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Movies'), findsOneWidget, reason: 'nothing was cut');
      await tester.longPress(find.text(_long));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(_long), findsNWidgets(2));
      await tester.pumpAndSettle(const Duration(seconds: 2));
    });

    testWidgets('grow with the text of the person, and nothing overflows', (
      tester,
    ) async {
      setSize(tester, 1000);
      final badge = ValueNotifier(120);
      addTearDown(badge.dispose);
      await tester.pumpWidget(
        host(
          ShellFrame(
            layout: _layout(),
            railNames: true,
            sections: [
              _named('movies', 'Movies', badge: badge),
              ..._libraries().skip(1),
            ],
          ),
          textScale: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(_railWidth(tester), 176);
      final icon = tester.getRect(find.byIcon(Icons.folder).first);
      final count = tester.getRect(find.text('99+'));
      expect(count.left, greaterThan(icon.center.dx), reason: 'icon seen');
      expect(count.right, lessThan(176));
      expect(tester.takeException(), isNull);
    });

    testWidgets('are not there unless asked', (tester) async {
      setSize(tester, 1000);
      await tester.pumpWidget(host(_frame(_layout(), names: false)));
      await tester.pumpAndSettle();
      expect(_railWidth(tester), 56);
      expect(find.text('Movies'), findsNothing);
    });
  });

  group('a low window', () {
    test('has the narrow rail from `wide`, where there is one', () {
      const points = ShellBreakpoints();
      expect(points.formFor(1400), ShellForm.labelledRail);
      expect(points.formFor(1400, 480), ShellForm.labelledRail);
      expect(points.formFor(1400, 479), ShellForm.iconRail);
      expect(points.formFor(700, 300), ShellForm.drawer);
      expect(points.formFor(500, 300), ShellForm.phone);
      expect(
        const ShellBreakpoints(short: 0).formFor(1400, 100),
        ShellForm.labelledRail,
      );
      expect(
        const ShellBreakpoints(compact: 900, wide: 900).formFor(1000, 300),
        ShellForm.labelledRail,
      );
      expect(points, isNot(const ShellBreakpoints(short: 1)));
    });

    testWidgets('a phone turned on its side shows the section it is in', (
      tester,
    ) async {
      const points = ShellBreakpoints(phone: 600, compact: 600, wide: 840);
      final layout = _layout()..select('s11');
      Widget frame() => host(
        _frame(
          layout,
          count: 14,
          breakpoints: points,
          head: const SizedBox(height: 96),
        ),
      );
      setSize(tester, 390, 844);
      await tester.pumpWidget(frame());
      await tester.pumpAndSettle();
      expect(_control(tester).form, ShellForm.phone);
      setSize(tester, 844, 390);
      await tester.pumpAndSettle();
      expect(_control(tester).form, ShellForm.iconRail);
      expect(
        find.byKey(SectionRail.entryKey('s11')).hitTestable(),
        findsOneWidget,
      );
      // The rail stays from here on, and the window gets lower and lower.
      setSize(tester, 800, 900);
      await tester.pumpAndSettle();
      setSize(tester, 800, 300);
      await tester.pumpAndSettle();
      expect(
        find.byKey(SectionRail.entryKey('s11')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('the rail folded by the person', () {
    testWidgets('either way at any width with a rail, and remembered', (
      tester,
    ) async {
      setSize(tester, 1400, 900);
      final store = _Kept(null);
      await tester.pumpWidget(host(_frame(_layout(store))));
      await tester.pumpAndSettle();
      expect(_control(tester).form, ShellForm.labelledRail);
      _control(tester).toggleRail();
      await tester.pumpAndSettle();
      expect(_control(tester).form, ShellForm.iconRail);
      expect(_railWidth(tester), 88);

      final again = _layout(store);
      expect(again.railLabelled, isFalse);
      again.setRailLabelled(true);
      setSize(tester, 1000, 900);
      await tester.pumpWidget(host(_frame(again)));
      await tester.pumpAndSettle();
      expect(_control(tester).form, ShellForm.labelledRail);
      again.reset();
      await tester.pumpAndSettle();
      expect(_control(tester).form, ShellForm.iconRail, reason: 'the width');
    });

    testWidgets('gives way in a low window and comes back', (tester) async {
      setSize(tester, 1000, 900);
      final layout = _layout()..setRailLabelled(true);
      await tester.pumpWidget(host(_frame(layout)));
      await tester.pumpAndSettle();
      expect(_control(tester).canFoldRail, isTrue);
      setSize(tester, 1000, 390);
      await tester.pumpAndSettle();
      expect(_control(tester).form, ShellForm.iconRail);
      expect(_control(tester).canFoldRail, isFalse);
      _control(tester).toggleRail();
      expect(layout.railLabelled, isTrue, reason: 'nothing to choose there');
      setSize(tester, 1000, 900);
      await tester.pumpAndSettle();
      expect(_control(tester).form, ShellForm.labelledRail);
    });

    testWidgets('changes nothing where there is no rail', (tester) async {
      setSize(tester, 500, 900);
      final layout = _layout()..setRailLabelled(true);
      await tester.pumpWidget(host(_frame(layout)));
      await tester.pumpAndSettle();
      expect(_control(tester).form, ShellForm.phone);
      expect(_control(tester).canFoldRail, isFalse);
    });
  });

  group('a store that is read at once', () {
    testWidgets('gives the first frame', (tester) async {
      setSize(tester, 1400, 900);
      final store = _Kept('{"section":"everything","rail":"narrow"}');
      final layout = _layout(store);
      await tester.pumpWidget(host(_frame(layout)));
      expect(_control(tester).section, 'everything');
      expect(_control(tester).form, ShellForm.iconRail);
      await layout.load();
      layout.select('movies');
      await layout.flush();
      expect(store.reads, 1);
      expect(store.text, contains('"movies"'));
      expect(store.text, contains('"narrow"'));
    });

    test('and throws, once more as it is loaded, or holds something else: the '
        'defaults', () async {
      final told = <Object>[];
      final broken = ShellLayout(
        store: _Broken(),
        onError: (error, _) => told.add(error),
      );
      expect(told.single, isStateError);
      expect(broken.section, isNull);
      await broken.load();
      expect(told, hasLength(2));
      broken.dispose();
      final odd = ShellLayout(store: _Kept('{"rail":7,"section":[]}'));
      expect(odd.railLabelled, isNull);
      expect(odd.section, isNull);
      odd.dispose();
    });
  });

  testWidgets('a kept section hears that it is in front again by its tickers', (
    tester,
  ) async {
    setSize(tester, 1400, 900);
    final heard = <bool>[];
    final layout = _layout();
    await tester.pumpWidget(
      host(
        ShellFrame(
          layout: layout,
          sections: [
            AppSection(
              id: 'a',
              label: 'A',
              icon: Icons.folder,
              main: (_) => Builder(
                builder: (context) {
                  heard.add(TickerMode.valuesOf(context).enabled);
                  return const SizedBox();
                },
              ),
            ),
            _named('b', 'B'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    layout.select('b');
    await tester.pumpAndSettle();
    expect(heard.last, isFalse);
    layout.select('a');
    await tester.pumpAndSettle();
    expect(heard.last, isTrue);
  });
}
