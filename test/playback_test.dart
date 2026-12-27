// Where a player's picture shows: a texture in every surface of every view, a widget and an element in the newest surface alone
// (the element's rule is tried through a stand-in for the browser's half), and an element off the web, which shows the placeholder.
import 'dart:io';

import 'package:caney/playback.dart';
import 'package:caney/src/playback/stage.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A second view, whose scenes and semantics go nowhere.
class _SecondView extends TestFlutterView {
  _SecondView(TestFlutterView view)
    : super(
        view: view,
        platformDispatcher: view.platformDispatcher,
        display: view.display,
      );

  @override
  int get viewId => 100;

  @override
  void render(Object scene, {Size? size}) {}

  @override
  void updateSemantics(Object update) {}
}

/// The browser's half as the rule sees it: what is shown where, and what was parked.
final class _FakeStage implements ElementStage {
  final shownIn = <PictureSeat?>[];
  final parked = <PictureSeat>[];
  final left = <PictureSeat>[];
  var disposed = false;

  @override
  final ValueNotifier<PictureMove> move = ValueNotifier(PictureMove.continuous);

  @override
  Widget build(
    BuildContext context,
    PictureSeat seat, {
    required BoxFit fit,
    required bool takesPointer,
  }) => SizedBox.expand(key: ValueKey('slot ${seat.id}'));

  @override
  void showIn(PictureSeat? seat) => shownIn.add(seat);

  @override
  void park(PictureSeat seat) => parked.add(seat);

  @override
  void leave(PictureSeat seat) => left.add(seat);

  @override
  void dispose() => disposed = true;
}

const _placeholder = Key('placeholder');
const _player = Key('player');

/// What a player's widget was asked: how often its `State` was made and let go, and the taps and keys it got.
final class _Log {
  var made = 0;
  var gone = 0;
  var taps = 0;
  var keys = 0;

  /// Its controls' focus.
  final focus = FocusNode(debugLabel: 'player');
}

/// A stand-in for a player's own widget: it fills the box it is given and counts its `State`s.
class _Player extends StatefulWidget {
  const _Player(this.log);

  final _Log log;

  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> {
  @override
  void initState() {
    super.initState();
    widget.log.made++;
  }

  @override
  void dispose() {
    widget.log.gone++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: widget.log.focus,
    onKeyEvent: (_, event) {
      if (event is KeyDownEvent) widget.log.keys++;
      return KeyEventResult.handled;
    },
    child: GestureDetector(
      key: _player,
      behavior: HitTestBehavior.opaque,
      onTap: () => widget.log.taps++,
      child: const SizedBox.expand(),
    ),
  );
}

Widget _surface(PictureHost? host, {Key? key, BoxFit fit = BoxFit.contain}) =>
    PictureSurface(
      key: key,
      host: host,
      fit: fit,
      placeholder: const SizedBox.expand(key: _placeholder),
    );

Widget _box(Widget child, {double width = 400, double height = 400}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, height: height, child: child),
      ),
    );

void main() {
  group('a texture', () {
    testWidgets(
      'shows the placeholder while there is no frame, then the frame\'s texture, and follows each change',
      (tester) async {
        final frame = ValueNotifier<TextureFrame?>(null);
        final host = PictureHost(TexturePicture(frame));
        addTearDown(host.dispose);
        await tester.pumpWidget(_box(_surface(host)));
        expect(find.byKey(_placeholder), findsOneWidget);
        expect(find.byType(Texture), findsNothing);
        expect(host.move.value, PictureMove.continuous);

        frame.value = const TextureFrame(id: 3, size: Size(200, 100));
        await tester.pump();
        expect(find.byKey(_placeholder), findsNothing);
        expect(tester.widget<Texture>(find.byType(Texture)).textureId, 3);
        // Contain: 200 by 100 in 400 by 400 is 400 by 200, centred.
        expect(
          tester.getRect(find.byType(Texture)),
          const Rect.fromLTWH(0, 100, 400, 200),
        );

        frame.value = const TextureFrame(id: 4, size: Size(200, 100));
        await tester.pump();
        expect(tester.widget<Texture>(find.byType(Texture)).textureId, 4);

        frame.value = const TextureFrame(id: 4, size: Size(100, 100));
        await tester.pump();
        expect(
          tester.getRect(find.byType(Texture)),
          const Rect.fromLTWH(0, 0, 400, 400),
        );

        // A quarter turn: 200 by 100 stands as 100 by 200, so contain gives 200 by 400.
        frame.value = const TextureFrame(
          id: 4,
          size: Size(200, 100),
          quarterTurns: 1,
        );
        await tester.pump();
        expect(
          tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns,
          1,
        );
        final turned = tester.getRect(find.byType(Texture));
        expect(turned.width, moreOrLessEquals(200));
        expect(turned.height, moreOrLessEquals(400));
        expect(turned.center, const Offset(200, 200));

        frame.value = null;
        await tester.pump();
        expect(find.byKey(_placeholder), findsOneWidget);
        expect(find.byType(Texture), findsNothing);
      },
    );

    testWidgets('shows in every surface at once, in two views', (tester) async {
      final frame = ValueNotifier<TextureFrame?>(
        const TextureFrame(id: 7, size: Size(320, 180)),
      );
      final host = PictureHost(TexturePicture(frame));
      addTearDown(host.dispose);
      final second = _SecondView(tester.view);
      await tester.pumpWidget(
        wrapWithView: false,
        ViewCollection(
          views: [
            View(
              view: tester.view,
              child: _box(
                Column(
                  children: [
                    Expanded(child: _surface(host)),
                    Expanded(child: _surface(host)),
                  ],
                ),
              ),
            ),
            View(view: second, child: _box(_surface(host))),
          ],
        ),
      );
      final textures = tester
          .widgetList<Texture>(find.byType(Texture))
          .toList();
      expect(textures.map((each) => each.textureId), [7, 7, 7]);
      expect(
        {
          for (final element in find.byType(Texture).evaluate())
            View.of(element).viewId,
        },
        {tester.view.viewId, 100},
      );

      frame.value = const TextureFrame(id: 8, size: Size(320, 180));
      await tester.pump();
      expect(
        tester
            .widgetList<Texture>(find.byType(Texture))
            .map((each) => each.textureId),
        [8, 8, 8],
      );
    });

    testWidgets('fits as the BoxFit says', (tester) async {
      final frame = ValueNotifier<TextureFrame?>(
        const TextureFrame(id: 1, size: Size(200, 100)),
      );
      final host = PictureHost(TexturePicture(frame));
      addTearDown(host.dispose);
      const expected = {
        BoxFit.contain: Rect.fromLTWH(0, 100, 400, 200),
        BoxFit.cover: Rect.fromLTWH(-200, 0, 800, 400),
        BoxFit.fill: Rect.fromLTWH(0, 0, 400, 400),
        BoxFit.fitWidth: Rect.fromLTWH(0, 100, 400, 200),
        BoxFit.fitHeight: Rect.fromLTWH(-200, 0, 800, 400),
        BoxFit.none: Rect.fromLTWH(100, 150, 200, 100),
        BoxFit.scaleDown: Rect.fromLTWH(100, 150, 200, 100),
      };
      for (final MapEntry(key: fit, value: rect) in expected.entries) {
        await tester.pumpWidget(_box(_surface(host, fit: fit)));
        expect(tester.getRect(find.byType(Texture)), rect, reason: '$fit');
      }
      // What is drawn past the surface's own box is cut.
      await tester.pumpWidget(_box(_surface(host, fit: BoxFit.cover)));
      expect(find.byType(ClipRect), findsOneWidget);
    });

    test('a frame is equal by its id, size and turns', () {
      const a = TextureFrame(id: 1, size: Size(2, 3), quarterTurns: 1);
      expect(a, const TextureFrame(id: 1, size: Size(2, 3), quarterTurns: 1));
      expect(
        a.hashCode,
        const TextureFrame(id: 1, size: Size(2, 3), quarterTurns: 1).hashCode,
      );
      expect(
        a,
        isNot(const TextureFrame(id: 2, size: Size(2, 3), quarterTurns: 1)),
      );
      expect(
        a,
        isNot(const TextureFrame(id: 1, size: Size(2, 4), quarterTurns: 1)),
      );
      expect(a, isNot(const TextureFrame(id: 1, size: Size(2, 3))));
    });
  });

  group('no picture to show', () {
    testWidgets(
      'a null host shows the placeholder, and nothing when there is none',
      (tester) async {
        await tester.pumpWidget(_box(_surface(null)));
        expect(find.byKey(_placeholder), findsOneWidget);
        await tester.pumpWidget(_box(const PictureSurface(host: null)));
        expect(find.byType(Texture), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'an element off the web shows the placeholder, and moving it is continuous',
      (tester) async {
        final host = PictureHost(ElementPicture(Object()));
        addTearDown(host.dispose);
        await tester.pumpWidget(_box(_surface(host)));
        expect(find.byKey(_placeholder), findsOneWidget);
        expect(host.move.value, PictureMove.continuous);
      },
    );

    test('a restart says where it was and whether it played', () {
      const restart = PictureRestart(at: Duration(seconds: 4), playing: true);
      expect(restart.at, const Duration(seconds: 4));
      expect(restart.playing, isTrue);
      expect(
        restart,
        const PictureRestart(at: Duration(seconds: 4), playing: true),
      );
      expect(
        restart,
        isNot(const PictureRestart(at: Duration(seconds: 4), playing: false)),
      );
    });
  });

  group('an element, one surface at a time', () {
    late _FakeStage stage;
    late PictureHost host;

    setUp(() {
      stage = _FakeStage();
      debugElementStage = (element, resume) => stage;
      host = PictureHost(ElementPicture(Object()));
    });

    tearDown(() {
      host.dispose();
      debugElementStage = null;
    });

    Finder slots() => find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith('slot'),
    );

    testWidgets(
      'the newest surface shows it, an older one its placeholder, and has it again when the newer goes',
      (tester) async {
        final showSecond = ValueNotifier(false);
        await tester.pumpWidget(
          _box(
            ValueListenableBuilder(
              valueListenable: showSecond,
              builder: (context, second, _) => Column(
                children: [
                  Expanded(child: _surface(host, key: const Key('first'))),
                  if (second)
                    Expanded(child: _surface(host, key: const Key('second'))),
                ],
              ),
            ),
          ),
        );
        Finder inside(String key) =>
            find.descendant(of: find.byKey(Key(key)), matching: slots());
        Finder placeholderOf(String key) => find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byKey(_placeholder),
        );
        expect(inside('first'), findsOneWidget);
        expect(stage.shownIn.last, isNotNull);
        final first = stage.shownIn.last!;

        showSecond.value = true;
        await tester.pumpAndSettle();
        expect(inside('first'), findsNothing);
        expect(placeholderOf('first'), findsOneWidget);
        expect(inside('second'), findsOneWidget);
        expect(stage.shownIn.last, isNot(first));
        final second = stage.shownIn.last!;

        showSecond.value = false;
        await tester.pumpAndSettle();
        expect(stage.parked, contains(second));
        expect(stage.left, [second]);
        expect(stage.shownIn.last, first);
        expect(inside('first'), findsOneWidget);
      },
    );

    testWidgets(
      'a surface whose tickers are off (hidden, kept alive) does not take it',
      (tester) async {
        final hidden = ValueNotifier(false);
        await tester.pumpWidget(
          _box(
            Column(
              children: [
                Expanded(child: _surface(host, key: const Key('first'))),
                Expanded(
                  child: ValueListenableBuilder(
                    valueListenable: hidden,
                    builder: (context, off, child) =>
                        TickerMode(enabled: !off, child: child!),
                    child: _surface(host, key: const Key('second')),
                  ),
                ),
              ],
            ),
          ),
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('second')),
            matching: slots(),
          ),
          findsOneWidget,
        );
        hidden.value = true;
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('first')),
            matching: slots(),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('second')),
            matching: slots(),
          ),
          findsNothing,
        );
        hidden.value = false;
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('second')),
            matching: slots(),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'a surface moved to another view keeps its place and is parked on the way',
      (tester) async {
        final surface = GlobalKey();
        final inSecond = ValueNotifier(false);
        final second = _SecondView(tester.view);
        await tester.pumpWidget(
          wrapWithView: false,
          ValueListenableBuilder(
            valueListenable: inSecond,
            builder: (context, there, _) => ViewCollection(
              views: [
                View(
                  view: tester.view,
                  child: _box(
                    Column(
                      children: [
                        Expanded(
                          child: _surface(host, key: const Key('older')),
                        ),
                        if (!there)
                          Expanded(child: _surface(host, key: surface)),
                      ],
                    ),
                  ),
                ),
                View(
                  view: second,
                  child: _box(
                    there ? _surface(host, key: surface) : const SizedBox(),
                  ),
                ),
              ],
            ),
          ),
        );
        final seat = stage.shownIn.last!;
        inSecond.value = true;
        await tester.pumpAndSettle();
        expect(stage.parked, [seat]);
        expect(stage.shownIn.last, seat);
        final slot = slots().evaluate().single;
        expect(View.of(slot).viewId, 100);
      },
    );

    testWidgets(
      'a surface moved from a place with its tickers off to one with them on counts again',
      (tester) async {
        final surface = GlobalKey();
        final moved = ValueNotifier(false);
        await tester.pumpWidget(
          _box(
            ValueListenableBuilder(
              valueListenable: moved,
              builder: (context, there, _) => Column(
                children: [
                  Expanded(child: _surface(host, key: const Key('older'))),
                  Expanded(
                    child: TickerMode(
                      enabled: false,
                      child: there
                          ? const SizedBox()
                          : _surface(host, key: surface),
                    ),
                  ),
                  Expanded(
                    child: there
                        ? _surface(host, key: surface)
                        : const SizedBox(),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('older')),
            matching: slots(),
          ),
          findsOneWidget,
        );
        moved.value = true;
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: find.byKey(surface), matching: slots()),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('older')),
            matching: slots(),
          ),
          findsNothing,
        );
      },
    );

    testWidgets('a surface given another host leaves the first', (
      tester,
    ) async {
      final other = PictureHost(ElementPicture(Object()));
      addTearDown(other.dispose);
      final which = ValueNotifier(host);
      await tester.pumpWidget(
        _box(
          ValueListenableBuilder(
            valueListenable: which,
            builder: (context, now, _) => _surface(now),
          ),
        ),
      );
      expect(stage.shownIn.last, isNotNull);
      which.value = other;
      await tester.pumpAndSettle();
      // Both hosts share the stand-in: the first is told no seat, the second one.
      expect(stage.shownIn.reversed.take(2), contains(null));
      expect(slots(), findsOneWidget);
    });

    testWidgets(
      'a disposed host shows the placeholder everywhere and lets its stage go',
      (tester) async {
        await tester.pumpWidget(_box(_surface(host)));
        expect(slots(), findsOneWidget);
        host.dispose();
        await tester.pumpAndSettle();
        expect(stage.disposed, isTrue);
        expect(find.byKey(_placeholder), findsOneWidget);
        // A second dispose does nothing.
        host.dispose();
      },
    );

    testWidgets('move is the stage\'s', (tester) async {
      expect(host.move.value, PictureMove.continuous);
      stage.move.value = PictureMove.restarts;
      expect(host.move.value, PictureMove.restarts);
    });
  });

  group('a widget, one surface at a time', () {
    late _Log log;
    late ValueNotifier<Size?> size;
    late PictureHost host;

    setUp(() {
      log = _Log();
      size = ValueNotifier(const Size(200, 100));
      host = PictureHost(WidgetPicture(_Player(log), size: size));
    });

    tearDown(() {
      host.dispose();
      size.dispose();
      log.focus.dispose();
    });

    Finder playerIn(Key surface) =>
        find.descendant(of: find.byKey(surface), matching: find.byKey(_player));
    Finder placeholderIn(Key surface) => find.descendant(
      of: find.byKey(surface),
      matching: find.byKey(_placeholder),
    );

    const first = Key('first');
    const second = Key('second');

    /// Two places one above the other, the second filled while [there] says so.
    Widget two(ValueNotifier<bool> there) => _box(
      ValueListenableBuilder(
        valueListenable: there,
        builder: (context, shown, _) => Column(
          children: [
            Expanded(child: _surface(host, key: first)),
            Expanded(
              child: shown ? _surface(host, key: second) : const SizedBox(),
            ),
          ],
        ),
      ),
    );

    testWidgets(
      'a newer surface takes it with its State, and no frame is without it',
      (tester) async {
        final there = ValueNotifier(false);
        await tester.pumpWidget(two(there));
        expect(playerIn(first), findsOneWidget);
        expect(host.move.value, PictureMove.continuous);

        there.value = true;
        await tester.pump();
        // The frame the newer surface arrives in still draws it where it was.
        expect(find.byKey(_player), findsOneWidget);
        await tester.pump();
        expect(playerIn(second), findsOneWidget);
        expect(playerIn(first), findsNothing);
        expect(placeholderIn(first), findsOneWidget);
        expect(placeholderIn(second), findsNothing);
        expect((log.made, log.gone), (1, 0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'the older surface has it back when the newer leaves the tree, made anew',
      (tester) async {
        final there = ValueNotifier(true);
        await tester.pumpWidget(two(there));
        await tester.pumpAndSettle();
        expect(playerIn(second), findsOneWidget);
        final made = log.made;

        there.value = false;
        await tester.pumpAndSettle();
        expect(playerIn(first), findsOneWidget);
        expect(placeholderIn(first), findsNothing);
        expect(find.byKey(_player), findsOneWidget);
        // The widget left the tree with the surface that drew it.
        expect((log.made, log.gone), (made + 1, made));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a surface built in place of the one that had it takes it with its State',
      (tester) async {
        final tall = ValueNotifier(false);
        await tester.pumpWidget(
          _box(
            ValueListenableBuilder(
              valueListenable: tall,
              builder: (context, column, _) {
                final children = [Expanded(child: _surface(host, key: first))];
                return column
                    ? Column(children: children)
                    : Row(children: children);
              },
            ),
          ),
        );

        tall.value = true;
        await tester.pump();
        expect(playerIn(first), findsOneWidget);
        expect(find.byKey(_placeholder), findsNothing);
        await tester.pumpAndSettle();
        expect(playerIn(first), findsOneWidget);
        expect((log.made, log.gone), (1, 0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a surface that replaces another in the same build takes it with its State',
      (tester) async {
        final which = ValueNotifier(first);
        await tester.pumpWidget(
          _box(
            ValueListenableBuilder(
              valueListenable: which,
              builder: (context, key, _) => _surface(host, key: key),
            ),
          ),
        );

        which.value = second;
        await tester.pump();
        expect(playerIn(second), findsOneWidget);
        expect(find.byKey(_placeholder), findsNothing);
        await tester.pumpAndSettle();
        expect(playerIn(second), findsOneWidget);
        expect((log.made, log.gone), (1, 0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'an older surface takes it, State and all, while the newer has its tickers off',
      (tester) async {
        final hidden = ValueNotifier(false);
        await tester.pumpWidget(
          _box(
            Column(
              children: [
                Expanded(child: _surface(host, key: first)),
                Expanded(
                  child: ValueListenableBuilder(
                    valueListenable: hidden,
                    builder: (context, off, child) =>
                        TickerMode(enabled: !off, child: child!),
                    child: _surface(host, key: second),
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(playerIn(second), findsOneWidget);
        final made = log.made;

        hidden.value = true;
        await tester.pumpAndSettle();
        expect(playerIn(first), findsOneWidget);
        expect(placeholderIn(second), findsOneWidget);
        expect(playerIn(second), findsNothing);
        hidden.value = false;
        await tester.pumpAndSettle();
        expect(playerIn(second), findsOneWidget);
        expect(placeholderIn(first), findsOneWidget);
        expect(log.made, made);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'while every surface is hidden it stays in the tree, not shown, and keeps its State',
      (tester) async {
        final hidden = ValueNotifier(false);
        await tester.pumpWidget(
          _box(
            ValueListenableBuilder(
              valueListenable: hidden,
              builder: (context, off, child) =>
                  TickerMode(enabled: !off, child: child!),
              child: _surface(host, key: first),
            ),
          ),
        );
        expect(playerIn(first), findsOneWidget);

        hidden.value = true;
        await tester.pumpAndSettle();
        expect(find.byKey(_player), findsNothing);
        expect(find.byKey(_player, skipOffstage: false), findsOneWidget);
        expect(placeholderIn(first), findsOneWidget);
        await tester.tapAt(const Offset(200, 200));
        expect(log.taps, 0);

        hidden.value = false;
        await tester.pumpAndSettle();
        expect(playerIn(first), findsOneWidget);
        expect(find.byKey(_placeholder), findsNothing);
        expect((log.made, log.gone), (1, 0));
      },
    );

    testWidgets('hidden, it loses the focus and gets no keys', (tester) async {
      final hidden = ValueNotifier(false);
      await tester.pumpWidget(
        _box(
          ValueListenableBuilder(
            valueListenable: hidden,
            builder: (context, off, child) =>
                TickerMode(enabled: !off, child: child!),
            child: PictureSurface(host: host, takesPointer: true),
          ),
        ),
      );
      log.focus.requestFocus();
      await tester.pump();
      expect(log.focus.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      expect(log.keys, 1);

      hidden.value = true;
      await tester.pumpAndSettle();
      expect(log.focus.hasFocus, isFalse);
      log.focus.requestFocus();
      await tester.pump();
      expect(log.focus.hasFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      expect(log.keys, 1);

      hidden.value = false;
      await tester.pumpAndSettle();
      log.focus.requestFocus();
      await tester.pump();
      expect(log.focus.hasFocus, isTrue);
      expect((log.made, log.gone), (1, 0));
    });

    testWidgets('takes no focus unless takesPointer says so', (tester) async {
      Widget surface(bool takesPointer) =>
          _box(PictureSurface(host: host, takesPointer: takesPointer));
      Future<bool> focused() async {
        log.focus.requestFocus();
        await tester.pump();
        return log.focus.hasFocus;
      }

      await tester.pumpWidget(surface(false));
      expect(await focused(), isFalse);
      await tester.pumpWidget(surface(true));
      expect(await focused(), isTrue);
      // Turned off again, it gives the focus up.
      await tester.pumpWidget(surface(false));
      await tester.pump();
      expect(log.focus.hasFocus, isFalse);
      expect((log.made, log.gone), (1, 0));
    });

    testWidgets('a surface moved with a GlobalKey to another view takes it', (
      tester,
    ) async {
      final surface = GlobalKey();
      final inSecond = ValueNotifier(false);
      final other = _SecondView(tester.view);
      await tester.pumpWidget(
        wrapWithView: false,
        ValueListenableBuilder(
          valueListenable: inSecond,
          builder: (context, there, _) => ViewCollection(
            views: [
              View(
                view: tester.view,
                child: _box(
                  there ? const SizedBox() : _surface(host, key: surface),
                ),
              ),
              View(
                view: other,
                child: _box(
                  there ? _surface(host, key: surface) : const SizedBox(),
                ),
              ),
            ],
          ),
        ),
      );
      expect(View.of(tester.element(find.byKey(_player))).viewId, 0);

      inSecond.value = true;
      await tester.pumpAndSettle();
      expect(View.of(tester.element(find.byKey(_player))).viewId, 100);
      expect((log.made, log.gone), (1, 0));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a surface in another view takes it, and the older one has it back when that view goes',
      (tester) async {
        final open = ValueNotifier(false);
        final other = _SecondView(tester.view);
        await tester.pumpWidget(
          wrapWithView: false,
          ValueListenableBuilder(
            valueListenable: open,
            builder: (context, shown, _) => ViewCollection(
              views: [
                View(view: tester.view, child: _box(_surface(host))),
                if (shown) View(view: other, child: _box(_surface(host))),
              ],
            ),
          ),
        );
        open.value = true;
        await tester.pumpAndSettle();
        expect(View.of(tester.element(find.byKey(_player))).viewId, 100);
        expect((log.made, log.gone), (1, 0));

        open.value = false;
        await tester.pumpAndSettle();
        expect(View.of(tester.element(find.byKey(_player))).viewId, 0);
        expect((log.made, log.gone), (2, 1));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('keeps the aspect of its size in the fit, cut at the box', (
      tester,
    ) async {
      const expected = {
        BoxFit.contain: Rect.fromLTWH(0, 100, 400, 200),
        BoxFit.cover: Rect.fromLTWH(-200, 0, 800, 400),
        BoxFit.fill: Rect.fromLTWH(0, 0, 400, 400),
        BoxFit.fitWidth: Rect.fromLTWH(0, 100, 400, 200),
        BoxFit.fitHeight: Rect.fromLTWH(-200, 0, 800, 400),
        BoxFit.none: Rect.fromLTWH(100, 150, 200, 100),
        BoxFit.scaleDown: Rect.fromLTWH(100, 150, 200, 100),
      };
      for (final MapEntry(key: fit, value: rect) in expected.entries) {
        await tester.pumpWidget(_box(_surface(host, fit: fit)));
        expect(tester.getRect(find.byKey(_player)), rect, reason: '$fit');
      }
      // Past the box nothing is painted: in `scaleDown`, the last above, as in `cover`.
      await tester.pumpWidget(_box(_surface(host, fit: BoxFit.cover)));
      expect(
        find.byType(ClipRect),
        paints..clipRect(rect: const Rect.fromLTWH(0, 0, 400, 400)),
      );
      // The widget is laid out at the size it is shown at, never drawn scaled.
      expect(find.byType(FittedBox), findsNothing);

      await tester.pumpWidget(_box(_surface(host)));
      size.value = const Size(100, 200);
      await tester.pump();
      expect(
        tester.getRect(find.byKey(_player)),
        const Rect.fromLTWH(100, 0, 200, 400),
      );
      expect((log.made, log.gone), (1, 0));
    });

    testWidgets('fills the box under the placeholder while it has no size', (
      tester,
    ) async {
      for (final none in [null, Size.zero]) {
        size.value = none;
        await tester.pumpWidget(_box(_surface(host)));
        expect(
          tester.getRect(find.byKey(_player)),
          const Rect.fromLTWH(0, 0, 400, 400),
          reason: '$none',
        );
        expect(find.byKey(_placeholder), findsOneWidget, reason: '$none');
      }
      size.value = const Size(200, 100);
      await tester.pump();
      expect(find.byKey(_placeholder), findsNothing);
      expect((log.made, log.gone), (1, 0));
    });

    testWidgets('has no pointer unless takesPointer says so', (tester) async {
      var around = 0;
      Widget surface(bool takesPointer) => _box(
        GestureDetector(
          onTap: () => around++,
          child: PictureSurface(host: host, takesPointer: takesPointer),
        ),
      );

      await tester.pumpWidget(surface(false));
      await tester.tapAt(const Offset(200, 200));
      expect((log.taps, around), (0, 1));

      await tester.pumpWidget(surface(true));
      await tester.tapAt(const Offset(200, 200));
      expect((log.taps, around), (1, 1));
      expect((log.made, log.gone), (1, 0));
    });

    testWidgets('a disposed host lets the widget go in every surface', (
      tester,
    ) async {
      await tester.pumpWidget(
        _box(
          Column(
            children: [
              Expanded(child: _surface(host, key: first)),
              Expanded(child: _surface(host, key: second)),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(_player), findsOneWidget);

      host.dispose();
      await tester.pumpAndSettle();
      expect(find.byKey(_player, skipOffstage: false), findsNothing);
      expect(find.byKey(_placeholder), findsNWidgets(2));
      expect(log.gone, log.made);
      expect(tester.takeException(), isNull);
    });
  });

  test('the files a desktop build reaches import no package:web', () {
    for (final name in [
      'picture',
      'host',
      'surface',
      'stage',
      'stage_io',
      'widget_stage',
      'now_playing',
      'now_playing_io',
      'keep_awake',
      'keep_awake_io',
      'keep_awake_system',
      'win32_awake',
      'linux_awake',
      'macos_awake',
    ]) {
      final text = File('lib/src/playback/$name.dart').readAsStringSync();
      expect(text, isNot(contains("import 'package:web")), reason: name);
      expect(text, isNot(contains("import 'dart:js_interop")), reason: name);
    }
    expect(
      File('lib/src/playback/stage_select.dart').readAsStringSync(),
      contains("if (dart.library.js_interop) 'stage_web.dart'"),
    );
    expect(
      File('lib/src/playback/now_playing.dart').readAsStringSync(),
      contains("if (dart.library.js_interop) 'now_playing_web.dart'"),
    );
    expect(
      File('lib/src/playback/keep_awake.dart').readAsStringSync(),
      contains("if (dart.library.js_interop) 'keep_awake_web.dart'"),
    );
  });
}
