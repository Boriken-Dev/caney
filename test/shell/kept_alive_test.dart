// KeptAlive: built when first shown, then kept laid out and alive while hidden, with its ticker off and no pointer, focus or
// reading, and never an Offstage.
import 'package:caney/shell.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

int _created = 0;

class _Counter extends StatefulWidget {
  const _Counter({super.key});

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;
  int taps = 0;

  @override
  void initState() {
    super.initState();
    _created++;
    controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    )..repeat();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Column(
      children: [
        Text('size ${box.maxWidth.round()}x${box.maxHeight.round()}'),
        Semantics(
          label: 'the counter',
          child: GestureDetector(
            key: const Key('tap'),
            onTap: () => setState(() => taps++),
            child: Container(width: 100, height: 40, color: Colors.red),
          ),
        ),
        const TextField(key: Key('field')),
      ],
    ),
  );
}

_CounterState _state(WidgetTester tester) =>
    tester.state<_CounterState>(find.byType(_Counter));

Widget _app(bool shown, {Widget child = const _Counter(key: Key('counter'))}) =>
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 300,
          height: 200,
          child: Stack(
            fit: StackFit.expand,
            children: [KeptAlive(shown: shown, child: child)],
          ),
        ),
      ),
    );

void main() {
  setUp(() => _created = 0);

  testWidgets('builds the child only when first shown', (tester) async {
    await tester.pumpWidget(_app(false));
    expect(find.byType(_Counter), findsNothing);
    expect(_created, 0);
    await tester.pumpWidget(_app(true));
    expect(find.byType(_Counter), findsOneWidget);
    expect(_created, 1);
  });

  testWidgets('keeps the child\'s State while hidden and when shown again', (
    tester,
  ) async {
    await tester.pumpWidget(_app(true));
    await tester.tap(find.byKey(const Key('tap')));
    await tester.enterText(find.byKey(const Key('field')), 'half a thought');
    await tester.pumpWidget(_app(false));
    expect(find.byType(_Counter, skipOffstage: false), findsOneWidget);
    await tester.pumpWidget(_app(true));
    expect(_created, 1);
    expect(_state(tester).taps, 1);
    expect(find.text('half a thought'), findsOneWidget);
  });

  testWidgets('keeps the child laid out at the full size while hidden', (
    tester,
  ) async {
    await tester.pumpWidget(_app(true));
    expect(find.text('size 300x200'), findsOneWidget);
    await tester.pumpWidget(_app(false));
    expect(tester.getSize(find.byType(_Counter)), const Size(300, 200));
    expect(find.text('size 300x200'), findsOneWidget);
    expect(find.text('size 0x0'), findsNothing);
  });

  testWidgets('a hidden child that is resized is laid out at the new size', (
    tester,
  ) async {
    Widget full(bool shown) => MaterialApp(
      home: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [KeptAlive(shown: shown, child: const _Counter())],
        ),
      ),
    );
    tester.view.physicalSize = const Size(400, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(full(true));
    expect(find.text('size 400x300'), findsOneWidget);
    tester.view.physicalSize = const Size(900, 700);
    await tester.pumpWidget(full(false));
    expect(find.text('size 900x700'), findsOneWidget);
  });

  testWidgets('never uses an Offstage', (tester) async {
    await tester.pumpWidget(_app(false));
    await tester.pumpWidget(_app(true));
    await tester.pumpWidget(_app(false));
    expect(
      find.descendant(
        of: find.byType(KeptAlive),
        matching: find.byType(Offstage, skipOffstage: false),
      ),
      findsNothing,
    );
  });

  testWidgets('turns the child\'s ticker off while hidden', (tester) async {
    await tester.pumpWidget(_app(true));
    await tester.pump(const Duration(seconds: 1));
    final running = _state(tester).controller.value;
    expect(running, greaterThan(0));
    await tester.pumpWidget(_app(false));
    final frozen = _state(tester).controller.value;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 3));
    expect(_state(tester).controller.value, frozen);
    expect(
      TickerMode.of(tester.element(find.byType(_Counter, skipOffstage: false))),
      isFalse,
    );
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
    await tester.pumpWidget(_app(true));
    await tester.pump(const Duration(seconds: 1));
    expect(_state(tester).controller.value, isNot(frozen));
  });

  testWidgets('a hidden child takes no pointer', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              const KeptAlive(shown: true, child: _Counter(key: Key('under'))),
              KeptAlive(
                shown: false,
                child: GestureDetector(
                  key: const Key('over'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => fail('a hidden child took a tap'),
                  child: const SizedBox.expand(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('tap')));
    expect(_state(tester).taps, 1);
  });

  testWidgets('a hidden child has no focus and takes none', (tester) async {
    await tester.pumpWidget(_app(true));
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, isNotNull);
    expect(
      FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<_Counter>(),
      isNotNull,
    );
    await tester.pumpWidget(_app(false));
    final focus = FocusManager.instance.primaryFocus;
    expect(
      focus?.context?.findAncestorWidgetOfExactType<_Counter>(),
      isNull,
      reason: 'the focus left with the child',
    );
    final node = Focus.of(
      tester.element(find.byKey(const Key('field'), skipOffstage: false)),
    );
    node.requestFocus();
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<_Counter>(),
      isNull,
    );
  });

  testWidgets('a hidden child is not read out, and is when shown', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(true));
    expect(find.semantics.byLabel('the counter'), findsOneWidget);
    await tester.pumpWidget(_app(false));
    expect(find.semantics.byLabel('the counter'), findsNothing);
    await tester.pumpWidget(_app(true));
    expect(find.semantics.byLabel('the counter'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a hidden child paints nothing', (tester) async {
    await tester.pumpWidget(_app(false));
    await tester.pumpWidget(_app(true));
    await tester.pumpWidget(_app(false));
    final painted = <RenderObject>[];
    void walk(RenderObject node) {
      if (node is RenderParagraph || node is RenderDecoratedBox) {
        painted.add(node);
      }
      node.visitChildren(walk);
    }

    final opacity = tester.renderObject<RenderOpacity>(
      find.descendant(
        of: find.byType(KeptAlive),
        matching: find.byType(Opacity, skipOffstage: false),
      ),
    );
    expect(opacity.opacity, 0);
    walk(opacity);
    expect(painted, isNotEmpty, reason: 'it is laid out, only not painted');
  });

  testWidgets('shownOf tells a widget whether it is in front', (tester) async {
    final seen = <bool>[];
    Widget app(bool shown, bool outer) => MaterialApp(
      home: KeptAlive(
        shown: outer,
        child: KeptAlive(
          shown: shown,
          child: Builder(
            builder: (context) {
              seen.add(KeptAlive.shownOf(context));
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    await tester.pumpWidget(app(true, true));
    expect(seen.last, isTrue);
    await tester.pumpWidget(app(false, true));
    expect(seen.last, isFalse);
    await tester.pumpWidget(app(true, false));
    expect(seen.last, isFalse, reason: 'a hidden parent hides it too');
    expect(
      KeptAlive.shownOf(tester.element(find.byType(MaterialApp))),
      isTrue,
      reason: 'outside any KeptAlive it is in front',
    );
  });
}
