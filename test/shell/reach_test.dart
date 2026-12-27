// ShellReach: what an app says once of a television, and what caney's pieces and the app's own make of it.
import 'package:caney/look.dart';
import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  /// An app with [reach] said where it belongs, above the Navigator, or with nothing said.
  Widget app(ShellReach? reach, Widget home, {double text = 1}) => MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        padding: const EdgeInsets.only(top: 24),
        viewPadding: const EdgeInsets.only(top: 24),
        textScaler: TextScaler.linear(text),
      ),
      child: reach == null
          ? child!
          : ShellReachScope(reach: reach, child: child!),
    ),
    home: Material(child: home),
  );

  test('a television is said in one word, and changed by its parts', () {
    const television = ShellReach.television();
    expect(television.steering, Steering.arrows);
    expect(television.copyWith(), television);
    expect(television.copyWith(ring: 6), isNot(television));
    expect(television.copyWith(ring: 6).margin, television.margin);
    expect(const ShellReach().margin, EdgeInsets.zero);
  });

  testWidgets('with a pointer the app\'s own action for an arrow is asked, and '
      'what is below keeps its state when the arrows are all there is', (
    tester,
  ) async {
    var asked = 0;
    Widget app(Steering steering) => MaterialApp(
      actions: {
        ...WidgetsApp.defaultActions,
        DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
          onInvoke: (_) => asked++,
        ),
      },
      builder: (_, child) => ShellReachScope(
        reach: ShellReach(steering: steering),
        child: child!,
      ),
      home: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(
            TraversalDirection.down,
          ),
        },
        child: Material(
          child: StatefulBuilder(
            builder: (context, setState) => TextButton(
              autofocus: true,
              onPressed: () {},
              child: const Text('here'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(app(Steering.pointer));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(asked, 1);
    final state = tester.state(find.byType(StatefulBuilder));
    await tester.pumpWidget(app(Steering.arrows));
    await tester.pump();
    expect(tester.state(find.byType(StatefulBuilder)), same(state));
    // With arrows alone they are the scope's, which knows the parts of a screen.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(asked, 1);
  });

  testWidgets('with nothing said nothing is different', (tester) async {
    late BuildContext at;
    Widget home() => Builder(
      builder: (context) {
        at = context;
        return const SizedBox();
      },
    );
    await tester.pumpWidget(app(null, home()));
    final plain = MediaQuery.of(at);
    expect(ShellReach.of(at), const ShellReach());
    await tester.pumpWidget(app(const ShellReach(), home()));
    expect(MediaQuery.of(at), plain);
  });

  testWidgets(
    'the margin and the text reach a page and a dialog alike, over what the person chose',
    (tester) async {
      late BuildContext at;
      late MediaQueryData inDialog;
      await tester.pumpWidget(
        app(
          const ShellReach.television().copyWith(text: 1.5),
          Builder(
            builder: (context) {
              at = context;
              return const SizedBox();
            },
          ),
          text: 2,
        ),
      );
      void isFar(MediaQueryData media) {
        expect(media.padding, const EdgeInsets.fromLTRB(48, 27 + 24, 48, 27));
        expect(media.viewPadding, media.padding);
        expect(media.textScaler.scale(10), 30);
      }

      isFar(MediaQuery.of(at));
      showDialog<void>(
        context: at,
        useSafeArea: false,
        builder: (context) {
          inDialog = MediaQuery.of(context);
          return const SizedBox();
        },
      );
      await tester.pump();
      isFar(inDialog);
    },
  );

  testWidgets('saying something else keeps the state of what is below', (
    tester,
  ) async {
    const field = TextField(key: ValueKey('typed'));
    await tester.pumpWidget(app(const ShellReach(), field));
    await tester.enterText(find.byType(TextField), 'kept');
    await tester.pumpWidget(app(const ShellReach.television(), field));
    expect(find.text('kept'), findsOneWidget);
  });

  testWidgets(
    'a remote goes from button to button in a page that scrolls, and presses',
    (tester) async {
      final pressed = <String>[];
      Widget button(String name) => SizedBox(
        height: 300,
        child: TextButton(
          autofocus: name == 'one',
          onPressed: () => pressed.add(name),
          child: Text(name),
        ),
      );
      await tester.pumpWidget(
        app(
          const ShellReach.television(),
          SingleChildScrollView(
            primary: true,
            child: Column(
              children: [button('one'), button('two'), button('three')],
            ),
          ),
        ),
      );
      await tester.pump();
      for (final key in [
        LogicalKeyboardKey.select,
        LogicalKeyboardKey.arrowDown,
        // A browser tells no such key to a test.
        kIsWeb ? LogicalKeyboardKey.select : LogicalKeyboardKey.gameButtonA,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.select,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }
      expect(pressed, ['one', 'two', 'three']);
    },
  );

  testWidgets('the arrows in a field stay the field\'s', (tester) async {
    final text = TextEditingController(text: 'abc');
    addTearDown(text.dispose);
    await tester.pumpWidget(
      app(
        const ShellReach.television(),
        Row(
          children: [
            TextButton(onPressed: () {}, child: const Text('beside')),
            Expanded(child: TextField(controller: text, autofocus: true)),
          ],
        ),
      ),
    );
    await tester.pump();
    text.selection = const TextSelection.collapsed(offset: 3);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    expect(field.widget.focusNode.hasPrimaryFocus, isTrue);
    // In a browser the caret is moved by the page's own field, which a test has not.
    if (!kIsWeb) expect(text.selection.baseOffset, 2);
  });

  group('the ring', () {
    /// The width of the ring drawn around the tool button, or null for none.
    Future<double?> ring(
      WidgetTester tester,
      ShellReach? reach,
      FocusHighlightStrategy strategy,
    ) async {
      final before = FocusManager.instance.highlightStrategy;
      FocusManager.instance.highlightStrategy = strategy;
      addTearDown(() => FocusManager.instance.highlightStrategy = before);
      await tester.pumpWidget(
        app(
          reach,
          Center(
            child: ToolButton(
              icon: Icons.tv,
              tooltip: 'Watch',
              onPressed: () {},
            ),
          ),
        ),
      );
      final inside = tester.element(find.byIcon(Icons.tv));
      Focus.of(inside).requestFocus();
      await tester.pump();
      final accent = LookTokens.of(inside).accent;
      for (final box in tester.widgetList<DecoratedBox>(
        find.ancestor(
          of: find.byIcon(Icons.tv),
          matching: find.byType(DecoratedBox),
        ),
      )) {
        final decoration = box.decoration;
        if (box.position != DecorationPosition.foreground ||
            decoration is! BoxDecoration) {
          continue;
        }
        final border = decoration.border;
        if (border is Border && border.top.color == accent) {
          return border.top.width;
        }
      }
      return null;
    }

    testWidgets('is as it was with a pointer', (tester) async {
      expect(
        await ring(tester, null, FocusHighlightStrategy.alwaysTraditional),
        2,
      );
      expect(
        await ring(tester, null, FocusHighlightStrategy.alwaysTouch),
        null,
      );
    });

    testWidgets('is always drawn, and wider, for a remote', (tester) async {
      const far = ShellReach.television();
      expect(await ring(tester, far, FocusHighlightStrategy.alwaysTouch), 4);
    });
  });
}
