// With text that can be selected, every press, hold and drag does what it does without: the same hands over the same
// controls, on and off, and what they did compared. Two things may differ: a mouse's drag that starts on words, and a
// finger held on words that nothing else takes.
import 'package:caney/caney.dart';
import 'package:caney/terminal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';
import 'text_support.dart';

typedef _Log = void Function(Object what);

/// One thing on the screen, the app's gestures around or in it, and where the hands go.
class _Case {
  _Case(
    this.name,
    this.build, {
    required this.at,
    this.around,
    this.differs = const {},
    this.state,
  });

  final String name;
  final Widget Function(_Log log) build;

  /// An app's own widget around the whole frame.
  final Widget Function(Widget frame, _Log log)? around;
  final Offset Function(WidgetTester tester) at;

  /// The gestures that are the selection's: by mouse a drag from words, by finger a hold on them.
  final Set<(PointerDeviceKind, String)> differs;

  /// What is read off the screen after a gesture.
  final Object? Function(WidgetTester tester)? state;
}

const _mouse = PointerDeviceKind.mouse;
const _finger = PointerDeviceKind.touch;

const _dragsFromWords = {
  (_mouse, 'drag along'),
  (_mouse, 'drag down'),
  (_mouse, 'press, press and drag'),
  (_mouse, 'press, press and drag down'),
  (_mouse, 'hold and drag'),
};

const _holdsOnWords = {(_finger, 'hold'), (_finger, 'hold and drag')};

Offset Function(WidgetTester) _on(Finder finder) =>
    (tester) => tester.getCenter(finder);

Offset Function(WidgetTester) _words(String words) => _on(find.text(words));

Widget _value<T>(T start, Widget Function(T value, void Function(T) set) of) {
  var value = start;
  return StatefulBuilder(
    builder: (context, set) => of(value, (now) => set(() => value = now)),
  );
}

class _Player extends StatelessWidget {
  const _Player(this.log);

  final _Log log;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => log('player tapped'),
    child: const SizedBox.expand(child: Text('player words')),
  );
}

class _View implements PlatformViewController {
  _View(this.log);

  final _Log log;

  @override
  int get viewId => 7;

  @override
  Future<void> dispatchPointerEvent(PointerEvent event) async {
    if (event is PointerDownEvent || event is PointerUpEvent) {
      log('view ${event.runtimeType}');
    }
  }

  @override
  Future<void> clearFocus() async {}

  @override
  Future<void> rejectGesture({int? gestureId}) async {}

  @override
  Future<void> dispose() async {}

  @override
  Future<void> create({Size? size, Offset? position}) async {}

  @override
  bool get awaitingCreation => false;
}

final _cases = <_Case>[
  _Case(
    'a checkbox',
    (log) => _value(false, (value, set) {
      return Checkbox(
        value: value,
        onChanged: (now) {
          log('checkbox $now');
          set(now!);
        },
      );
    }),
    at: _on(find.byType(Checkbox)),
  ),
  _Case(
    'a switch',
    (log) => _value(false, (value, set) {
      return Switch(
        value: value,
        onChanged: (now) {
          log('switch $now');
          set(now);
        },
      );
    }),
    at: _on(find.byType(Switch)),
  ),
  _Case(
    'a list tile',
    (log) =>
        ListTile(title: const Text('tile words'), onTap: () => log('tile')),
    at: _words('tile words'),
  ),
  _Case(
    'a chip',
    (log) => ActionChip(
      label: const Text('chip words'),
      onPressed: () => log('chip'),
    ),
    at: _words('chip words'),
  ),
  _Case(
    'an ink well round an icon',
    (log) => InkWell(
      onTap: () => log('ink'),
      child: const SizedBox.square(dimension: 60, child: Icon(Icons.add)),
    ),
    at: _on(find.byIcon(Icons.add)),
  ),
  _Case(
    'a detector of taps',
    (log) => GestureDetector(
      onTap: () => log('tap'),
      child: const Text('detector words'),
    ),
    at: _words('detector words'),
  ),
  _Case(
    'a detector of downs and ups',
    (log) => GestureDetector(
      onTapDown: (_) => log('down'),
      onTapUp: (_) => log('up'),
      onTapCancel: () => log('cancel'),
      child: const Text('pressed words'),
    ),
    at: _words('pressed words'),
    differs: {..._dragsFromWords, ..._holdsOnWords},
  ),
  _Case('a canvas', (log) {
    var moved = Offset.zero;
    return GestureDetector(
      onTapDown: (_) => log('canvas down'),
      onTapUp: (_) => log('canvas up'),
      onPanStart: (_) => log('pan'),
      onPanUpdate: (details) => moved += details.delta,
      onPanEnd: (_) => log('panned ${moved.dx.round()} ${moved.dy.round()}'),
      child: const ColoredBox(
        key: ValueKey('canvas'),
        color: Color(0xff808080),
        child: SizedBox.expand(),
      ),
    );
  }, at: _on(find.byKey(const ValueKey('canvas')))),
  _Case(
    'a detector of the right button',
    (log) => GestureDetector(
      onSecondaryTapUp: (_) => log('right'),
      child: const Text('right words'),
    ),
    at: _words('right words'),
    differs: {..._dragsFromWords, ..._holdsOnWords},
  ),
  _Case(
    'a detector of long presses',
    (log) => GestureDetector(
      onLongPress: () => log('long'),
      child: const Text('long words'),
    ),
    at: _words('long words'),
    differs: _dragsFromWords,
  ),
  _Case(
    'a button',
    (log) => TextButton(
      onPressed: () => log('button'),
      child: const Text('button words'),
    ),
    at: _words('button words'),
  ),
  _Case(
    'a slider',
    (log) => _value(0.5, (value, set) {
      return Slider(
        value: value,
        onChanged: (now) {
          set(now);
        },
        onChangeEnd: (now) => log('slid to ${now.toStringAsFixed(2)}'),
      );
    }),
    at: _on(find.byType(Slider)),
  ),
  _Case(
    'a draggable',
    (log) => Draggable<int>(
      data: 1,
      feedback: const SizedBox.square(dimension: 9),
      onDragStarted: () => log('carried'),
      onDragEnd: (_) => log('dropped'),
      child: const Text('carried words'),
    ),
    at: _words('carried words'),
  ),
  _Case(
    'a canvas with words on it',
    (log) => GestureDetector(
      onPanStart: (_) => log('pan'),
      onPanEnd: (_) => log('panned'),
      child: const ColoredBox(
        color: Color(0xff808080),
        child: SizedBox(
          width: 200,
          height: 100,
          child: Center(child: Text('words on it')),
        ),
      ),
    ),
    at: _words('words on it'),
  ),
  _Case(
    'a scrollbar\'s thumb',
    (log) => const _Bar(),
    at: (tester) =>
        tester.getTopRight(find.byType(Scrollbar)) + const Offset(-4, 8),
    state: (tester) => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(_Bar),
            matching: find.byType(Scrollable),
          ),
        )
        .position
        .pixels
        .round(),
  ),
  _Case(
    'a dismissible',
    (log) => Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 200,
        height: 60,
        child: Dismissible(
          key: const ValueKey('gone'),
          onDismissed: (_) => log('dismissed'),
          child: const Center(child: Text('swiped words')),
        ),
      ),
    ),
    at: (tester) => tester.any(find.text('swiped words'))
        ? tester.getCenter(find.text('swiped words'))
        : Offset.zero,
    differs: _holdsOnWords,
  ),
  _Case(
    'a list put in order',
    (log) => _value(['first item', 'second item', 'third item'], (items, set) {
      return ReorderableListView(
        onReorderItem: (from, to) {
          log('moved $from to $to');
          final next = [...items];
          next.insert(to, next.removeAt(from));
          set(next);
        },
        children: [
          for (final item in items)
            SizedBox(key: ValueKey(item), height: 40, child: Text(item)),
        ],
      );
    }),
    at: _words('first item'),
    // By mouse the list is put in order by its handle: a drag from the words selects.
    differs: _dragsFromWords,
  ),
  _Case(
    'a card that is pressed',
    (log) => MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => log('card'),
        child: const Padding(
          padding: EdgeInsets.all(12),
          child: Text('card words'),
        ),
      ),
    ),
    at: _words('card words'),
  ),
  _Case(
    'words, an app\'s taps around',
    (log) => const Text('plain words'),
    around: (frame, log) =>
        GestureDetector(onTap: () => log('around'), child: frame),
    at: _words('plain words'),
    differs: {..._dragsFromWords, ..._holdsOnWords},
  ),
  _Case(
    'words, an app\'s long press around',
    (log) => const Text('plain words'),
    around: (frame, log) =>
        GestureDetector(onLongPress: () => log('around'), child: frame),
    at: _words('plain words'),
    differs: _dragsFromWords,
  ),
  _Case(
    'words, an app\'s right button around',
    (log) => const Text('plain words'),
    around: (frame, log) =>
        GestureDetector(onSecondaryTapUp: (_) => log('around'), child: frame),
    at: _words('plain words'),
    differs: {..._dragsFromWords, ..._holdsOnWords},
  ),
  _Case(
    'an empty place, an app\'s taps around',
    (log) => const EmptyState(icon: Icons.inbox, title: 'Nothing yet'),
    around: (frame, log) =>
        GestureDetector(onTap: () => log('around'), child: frame),
    at: _on(find.byIcon(Icons.inbox)),
  ),
  _Case(
    'a picture, an app\'s hands around',
    (log) => const ColoredBox(
      key: ValueKey('picture'),
      color: Color(0xff808080),
      child: SizedBox.expand(),
    ),
    around: (frame, log) => GestureDetector(
      onTap: () => log('around'),
      onLongPress: () => log('around, long'),
      onSecondaryTapUp: (_) => log('around, right'),
      child: frame,
    ),
    at: _on(find.byKey(const ValueKey('picture'))),
  ),
  _Case(
    'a plot',
    (log) => SeriesPlot(
      label: 'Recording',
      values: const [1, 3, 2, 5, 4],
      axis: PlotAxis(first: 0, last: 100, format: (v) => '${v.round()}'),
      valueAxis: PlotAxis(format: (v) => '${v.round()}'),
      onRangeSettled: (range) =>
          log('range ${range.start.round()} ${range.end.round()}'),
      onRangeChanged: (_) {},
      onPosition: (at) => log('position ${at.round()}'),
    ),
    at: _on(find.byType(SeriesPlot)),
  ),
  _Case(
    'a grid',
    (log) => IntensityGrid(
      label: 'Grid',
      values: const [1, 2, 3, 4],
      rows: 2,
      columns: 2,
      rowAxis: PlotAxis(format: (v) => '${v.round()}'),
      columnAxis: PlotAxis(format: (v) => '${v.round()}'),
      valueAxis: PlotAxis(format: (v) => '${v.round()}'),
    ),
    at: _on(find.byType(IntensityGrid)),
  ),
  _Case('a terminal', (log) {
    final screen = TerminalScreen(
      onInput: (bytes) => log('typed ${bytes.length}'),
    );
    addTearDown(screen.dispose);
    return TerminalScreenView(screen);
  }, at: _on(find.byType(TerminalScreenView))),
  _Case('a picture surface', (log) {
    final size = ValueNotifier<Size?>(const Size(200, 100));
    final host = PictureHost(WidgetPicture(_Player(log), size: size));
    addTearDown(host.dispose);
    return PictureSurface(host: host, takesPointer: true);
  }, at: _on(find.byType(PictureSurface))),
  _Case(
    'a pointer lock area',
    (log) => PointerLockArea(
      onMotion: (_) {},
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => log('locked tap'),
        child: const Center(child: Text('remote words')),
      ),
    ),
    at: _words('remote words'),
  ),
  _Case(
    'a platform view',
    (log) => PlatformViewSurface(
      controller: _View(log),
      hitTestBehavior: PlatformViewHitTestBehavior.opaque,
      gestureRecognizers: const {},
    ),
    at: _on(find.byType(PlatformViewSurface)),
  ),
];

class _Bar extends StatefulWidget {
  const _Bar();

  @override
  State<_Bar> createState() => _BarState();
}

class _BarState extends State<_Bar> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
    child: Scrollbar(
      controller: _scroll,
      thumbVisibility: true,
      interactive: true,
      child: ListView.builder(
        controller: _scroll,
        itemCount: 100,
        itemExtent: 30,
        itemBuilder: (_, i) => Text('row $i of the bar, long enough to reach'),
      ),
    ),
  );
}

const _gestures = [
  'press',
  'slow press',
  'hold',
  'drag along',
  'drag down',
  'press, press and drag',
  'press, press and drag down',
  'hold and drag',
  'double press',
  'right press held',
];

Future<void> _do(
  WidgetTester tester,
  String gesture,
  PointerDeviceKind kind,
  Offset at,
) async {
  Future<void> drag(TestGesture held, Offset step) async {
    for (var i = 0; i < 4; i++) {
      await held.moveBy(step);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await held.up();
  }

  Future<TestGesture> down() => tester.startGesture(
    at,
    kind: kind,
    buttons: gesture == 'right press held' ? kSecondaryButton : kPrimaryButton,
  );

  final twice = gesture.startsWith('press, press') || gesture == 'double press';
  if (twice) {
    await tester.tapAt(at, kind: kind);
    await tester.pump(const Duration(milliseconds: 100));
  }
  final held = await down();
  await tester.pump(
    Duration(
      milliseconds: switch (gesture) {
        'slow press' || 'right press held' => 200,
        'press, press and drag' || 'press, press and drag down' => 150,
        'hold' || 'hold and drag' => 800,
        _ => 30,
      },
    ),
  );
  switch (gesture) {
    case 'drag down' || 'press, press and drag down':
      await drag(held, const Offset(0, 30));
    case 'drag along' || 'press, press and drag' || 'hold and drag':
      await drag(held, const Offset(30, 0));
    default:
      await held.up();
  }
  await tester.pumpAndSettle();
  await tester.pump(kDoubleTapTimeout);
  await tester.pumpAndSettle();
}

/// What the app heard of [gesture], and what was left, with the field focused first.
Future<List<Object>> _heard(
  WidgetTester tester,
  _Case one,
  String gesture,
  PointerDeviceKind kind, {
  required bool on,
}) async {
  final heard = <Object>[];
  final field = FocusNode(debugLabel: 'the app\'s field');
  addTearDown(field.dispose);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  Widget app = ShellFrame(
    layout: ShellLayout(),
    selectableText: on,
    sections: [
      AppSection(
        id: 'a',
        label: 'A',
        icon: Icons.circle_outlined,
        main: (_) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 300, child: TextField(focusNode: field)),
            const SizedBox(height: 40),
            SizedBox(width: 500, height: 300, child: one.build(heard.add)),
          ],
        ),
      ),
    ],
  );
  app = one.around?.call(app, heard.add) ?? app;
  await tester.pumpWidget(host(app));
  await tester.pumpAndSettle();
  field.requestFocus();
  await tester.pumpAndSettle();
  heard.clear();
  await _do(tester, gesture, kind, one.at(tester));
  heard.add('field ${field.hasFocus}');
  if (one.state?.call(tester) case final state?) heard.add('left at $state');
  return heard;
}

void main() {
  for (final one in _cases) {
    for (final (kind, hand, platform) in [
      (_mouse, 'a mouse', TargetPlatform.windows),
      (_finger, 'a finger', TargetPlatform.android),
    ]) {
      testWidgets('${one.name}, by $hand: as with no text to select', (
        tester,
      ) async {
        Copies(tester);
        setSize(tester, 1000);
        final differences = <String>[];
        for (final gesture in _gestures) {
          if (kind == _finger && gesture == 'right press held') continue;
          if (one.differs.contains((kind, gesture))) continue;
          final off = await _heard(tester, one, gesture, kind, on: false);
          final on = await _heard(tester, one, gesture, kind, on: true);
          if (!listEquals(off, on)) {
            differences.add('$gesture: off $off, on $on');
          }
        }
        expect(differences, isEmpty);
      }, variant: TargetPlatformVariant.only(platform));
    }
  }
}
