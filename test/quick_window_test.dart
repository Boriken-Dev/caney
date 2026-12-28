// QuickWindow over the windows of the test's binding, with a stand-in for what the system does.
import 'dart:async';
import 'dart:io' show Platform;

import 'package:caney/caney.dart';
import 'package:caney/src/quick_window/macos_quick_show.dart';
import 'package:caney/src/quick_window/quick_show.dart';
import 'package:caney/src/quick_window/quick_window.dart'
    show quickShowForTesting;
import 'package:caney/src/windows/app_life.dart';
import 'package:caney/src/windows/platform_io.dart' show opensBesideStockView;
import 'package:caney/src/windows/seam.dart';
import 'package:caney/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as material;

/// Says what is asked of the system. [keyboard] is whether a window that opens gets it.
final class _Show implements QuickShow {
  final log = <String>[];
  bool keyboard = true;
  @override
  bool locked = false;
  @override
  bool hiddenCounts = false;
  late QuickView view;

  @override
  void prepare(QuickView view) {
    this.view = view;
    log.add('prepare');
  }

  @override
  Future<bool> open(QuickView view, Size size, String? token) async {
    log.add('open ${size.width}x${size.height} $token');
    if (keyboard) view.activate();
    return keyboard;
  }

  @override
  void resize(QuickView view, Size size) =>
      log.add('resize ${size.width}x${size.height}');

  @override
  Future<void> close(QuickView view, {required bool giveBack}) async =>
      log.add('close $giveBack');
}

/// Contents that keep what was done to them.
final class _Notes extends StatefulWidget {
  const _Notes();

  @override
  State<_Notes> createState() => _NotesState();
}

final class _NotesState extends State<_Notes> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => setState(() => _taps++),
    child: Text('taps $_taps', textDirection: TextDirection.ltr),
  );
}

void main() {
  late _Show show;
  late BuildContext inside;

  setUp(() => quickShowForTesting = show = _Show());
  tearDown(() {
    quickShowForTesting = null;
    QuickWindow.forgetForTesting();
    appLife.stage.value = LifeStage.on;
  });

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(
      managedWindowsRoot(
        size: const Size(400, 300),
        title: 'Main',
        builder: (_, _) => Builder(
          builder: (context) {
            inside = context;
            return const SizedBox();
          },
        ),
      ),
      wrapWithView: false,
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
  }

  QuickWindow window({bool keeps = false, Widget child = const _Notes()}) {
    return QuickWindow(
      windows: AppWindows.of(inside),
      title: 'Find',
      size: const Size(640, 60),
      keeps: keeps,
      builder: (_) => child,
    );
  }

  Future<T> done<T>(WidgetTester tester, Future<T> work) async {
    late T answer;
    var there = false;
    unawaited(
      work.then((it) {
        answer = it;
        there = true;
      }),
    );
    for (var i = 0; i < 10 && !there; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(there, isTrue);
    return answer;
  }

  testWidgets('it opens with the keyboard and goes on Escape', (tester) async {
    await start(tester);
    final quick = window();
    appLife.clicked('token');
    expect(await done(tester, quick.open()), QuickOpening.open);
    expect(quick.isOpen.value, isTrue);
    expect(find.text('taps 0'), findsOneWidget);
    expect(AppWindows.of(inside).windows, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump();
    expect(quick.isOpen.value, isFalse);
    expect(find.text('taps 0'), findsNothing);
    expect(show.log, ['prepare', 'open 640.0x60.0 token', 'close true']);
  });

  testWidgets('a text field in an app of its own leaves Escape to it', (
    tester,
  ) async {
    await start(tester);
    late BuildContext field;
    final quick = window(
      child: material.MaterialApp(
        home: material.Scaffold(
          body: Builder(
            builder: (context) {
              field = context;
              return const material.TextField(autofocus: true);
            },
          ),
        ),
      ),
    );
    await done(tester, quick.open());
    await tester.pumpAndSettle();
    unawaited(
      material.showDialog<void>(
        context: field,
        builder: (_) => const material.AlertDialog(content: Text('Sure?')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Sure?'), findsNothing);
    expect(quick.isOpen.value, isTrue);
    // The menu of the field, and then the window.
    await tester.enterText(find.byType(EditableText), 'word');
    final text = tester.state<EditableTextState>(find.byType(EditableText));
    text.renderEditable.selectWordsInRange(
      from: Offset.zero,
      cause: SelectionChangedCause.longPress,
    );
    expect(text.showToolbar(), isTrue);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(text.selectionOverlay?.toolbarIsVisible, isNot(true));
    expect(quick.isOpen.value, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(quick.isOpen.value, isFalse);
    expect(show.log.last, 'close true');
  });

  Future<void> escape(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  }

  Widget page(Widget child) => material.MaterialApp(
    home: material.Scaffold(body: Center(child: child)),
  );

  testWidgets('Escape closes suggestions first, and then it', (tester) async {
    await start(tester);
    final quick = window(
      child: page(
        material.Autocomplete<String>(
          optionsBuilder: (value) =>
              value.text.isEmpty ? const [] : const ['one', 'two'],
          fieldViewBuilder: (_, text, focus, _) => material.TextField(
            controller: text,
            focusNode: focus,
            autofocus: true,
          ),
        ),
      ),
    );
    await done(tester, quick.open());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'o');
    await tester.pumpAndSettle();
    expect(find.text('two'), findsOneWidget);
    await escape(tester);
    expect(find.text('two'), findsNothing);
    expect(quick.isOpen.value, isTrue);
    await escape(tester);
    expect(quick.isOpen.value, isFalse);
  });

  testWidgets('Escape closes the menu of a field first, and then it', (
    tester,
  ) async {
    await start(tester);
    final quick = window(
      child: page(
        const material.DropdownMenu<int>(
          requestFocusOnTap: true,
          dropdownMenuEntries: [
            material.DropdownMenuEntry(value: 1, label: 'one'),
          ],
        ),
      ),
    );
    await done(tester, quick.open());
    await tester.pumpAndSettle();
    await tester.tap(find.byType(EditableText));
    await tester.pumpAndSettle();
    final menu = tester
        .widget<material.MenuAnchor>(find.byType(material.MenuAnchor))
        .controller!;
    expect(menu.isOpen, isTrue);
    await escape(tester);
    expect([menu.isOpen, quick.isOpen.value], [false, true]);
    await escape(tester);
    expect(quick.isOpen.value, isFalse);
  });

  testWidgets('Escape is an input method\'s while it composes', (tester) async {
    await start(tester);
    final quick = window(
      child: page(const material.TextField(autofocus: true)),
    );
    await done(tester, quick.open());
    await tester.pumpAndSettle();
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    const text = 'ni', all = TextRange(start: 0, end: 2);
    field.updateEditingValue(
      const TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: 2),
        composing: all,
      ),
    );
    await escape(tester);
    expect(quick.isOpen.value, isTrue);
    field.updateEditingValue(
      const TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await escape(tester);
    expect(quick.isOpen.value, isFalse);
  });

  testWidgets('a field in an app with no page leaves Escape to it', (
    tester,
  ) async {
    await start(tester);
    final text = TextEditingController(), focus = FocusNode();
    addTearDown(text.dispose);
    addTearDown(focus.dispose);
    const black = Color(0xFF000000);
    final quick = window(
      child: WidgetsApp(
        color: black,
        builder: (_, _) => Overlay.wrap(
          child: EditableText(
            controller: text,
            focusNode: focus,
            autofocus: true,
            style: const TextStyle(color: black),
            cursorColor: black,
            backgroundCursorColor: black,
          ),
        ),
      ),
    );
    await done(tester, quick.open());
    await tester.pumpAndSettle();
    await escape(tester);
    expect(quick.isOpen.value, isFalse);
  });

  testWidgets('macOS says that it lost the keyboard', (tester) async {
    var lost = 0;
    MacQuickShow(() => lost++);
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'caney/quick',
      const StandardMethodCodec().encodeMethodCall(const MethodCall('lost')),
      (_) {},
    );
    expect(lost, 1);
  });

  testWidgets('nothing of what was done in it stays, unless it is kept', (
    tester,
  ) async {
    await start(tester);
    for (final keeps in [false, true]) {
      final quick = window(keeps: keeps);
      await done(tester, quick.open());
      await tester.tap(find.byType(_Notes));
      await tester.pump();
      expect(find.text('taps 1'), findsOneWidget);
      await done(tester, quick.close());
      await done(tester, quick.open());
      expect(find.text(keeps ? 'taps 1' : 'taps 0'), findsOneWidget);
      await done(tester, quick.dispose());
      expect(find.byType(_Notes), findsNothing);
    }
  });

  testWidgets('it goes as it loses the keyboard, and gives it to nobody', (
    tester,
  ) async {
    await start(tester);
    final quick = window();
    await done(tester, quick.open());
    unawaited(activateWindowOf(inside));
    // The binding of a test tells only the window that gains the keyboard; the other hears of its next change.
    show.view.resize(const Size(640, 60));
    await tester.pump();
    expect(quick.isOpen.value, isFalse);
    expect(show.log.last, 'close false');
  });

  testWidgets(
    'it goes also where it was told while it still had the keyboard',
    (tester) async {
      await start(tester);
      final quick = window();
      await done(tester, quick.open());
      // As Windows says it between two windows of an app: the one that loses the keyboard hears of it first, and nothing after.
      show.view.resize(const Size(640, 60));
      unawaited(activateWindowOf(inside));
      expect(quick.isOpen.value, isTrue);
      await tester.pump(Duration.zero);
      expect(quick.isOpen.value, isFalse);
      expect(show.log.last, 'close false');
    },
  );

  testWidgets(
    'one that did not get the keyboard stays, and the key raises it',
    (tester) async {
      await start(tester);
      show.keyboard = false;
      final quick = window();
      await done(tester, quick.open());
      unawaited(activateWindowOf(inside));
      await tester.pump();
      show.log.clear();
      expect(await done(tester, quick.open()), QuickOpening.behind);
      expect(quick.isOpen.value, isTrue);
      show.keyboard = true;
      await done(tester, quick.toggle());
      expect(quick.isOpen.value, isTrue);
      await done(tester, quick.toggle());
      expect(quick.isOpen.value, isFalse);
      expect(show.log, [
        'open 640.0x60.0 null',
        'open 640.0x60.0 null',
        'close true',
      ]);
    },
  );

  testWidgets(
    'beside the window of a stock runner nothing of it stays',
    (tester) async {
      await tester.pumpWidget(
        WindowsHost.wrap(
          Builder(
            builder: (context) {
              inside = context;
              return const SizedBox();
            },
          ),
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      final quick = window(keeps: true);
      await done(tester, quick.open());
      await done(tester, quick.close());
      expect(show.view.isGone, isFalse);
      show.hiddenCounts = true;
      await done(tester, quick.open());
      await done(tester, quick.close());
      expect(show.view.isGone, isTrue, reason: 'it would count as open');
      show.log.clear();
      expect(await done(tester, quick.open()), QuickOpening.open);
      expect(show.log.first, 'prepare');
      expect(find.byType(_Notes), findsOneWidget);
      await done(tester, quick.dispose());
    },
    // No window opens beside a stock view there.
    skip: !opensBesideStockView(Platform.operatingSystem),
  );

  testWidgets('one is open at a time', (tester) async {
    await start(tester);
    final one = window(), other = window();
    await done(tester, one.open());
    await done(tester, other.open());
    expect([one.isOpen.value, other.isOpen.value], [false, true]);
  });

  testWidgets('a key pressed twice at once opens and closes it', (
    tester,
  ) async {
    await start(tester);
    final quick = window();
    unawaited(quick.toggle());
    await done(tester, quick.toggle());
    expect(quick.isOpen.value, isFalse);
    expect(show.log, ['prepare', 'open 640.0x60.0 null', 'close true']);
  });

  testWidgets('another size, open or not', (tester) async {
    await start(tester);
    final quick = window()..setSize(const Size(640, 80));
    await done(tester, quick.open());
    quick
      ..setSize(const Size(640, 300))
      ..setSize(const Size(640, 300));
    expect(show.log, ['prepare', 'open 640.0x80.0 null', 'resize 640.0x300.0']);
  });

  testWidgets('not while the session is locked, and it goes with a lock', (
    tester,
  ) async {
    final person = TestPersonHere();
    addTearDown(person.dispose);
    await start(tester);
    final quick = window();
    show.locked = true;
    expect(await done(tester, quick.open()), QuickOpening.locked);
    expect(show.log, isEmpty);
    show.locked = false;
    await done(tester, quick.open());
    person.tell(PersonEvent.locked);
    await tester.pump();
    await tester.pump();
    expect(quick.isOpen.value, isFalse);
  });

  testWidgets('a window that is destroyed is made anew', (tester) async {
    await start(tester);
    final quick = window(
      child: Builder(
        builder: (context) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => destroyAsEngine(context),
        ),
      ),
    );
    await done(tester, quick.open());
    await tester.tap(find.byType(GestureDetector));
    await tester.pump();
    await tester.pump();
    expect(quick.isOpen.value, isFalse);
    show.log.clear();
    expect(await done(tester, quick.open()), QuickOpening.open);
    expect(show.log.first, 'prepare');
  });

  testWidgets('none as the app ends, and none without windows', (tester) async {
    await start(tester);
    final quick = window();
    appLife.stage.value = LifeStage.ending;
    expect(await done(tester, quick.open()), QuickOpening.notHere);
    appLife.stage.value = LifeStage.on;

    final none = InlineWindows();
    addTearDown(none.dispose);
    final other = QuickWindow(
      windows: none,
      title: 'Find',
      size: const Size(640, 60),
      builder: (_) => const _Notes(),
    );
    expect(await done(tester, other.open()), QuickOpening.notHere);
    expect(other.isOpen.value, isFalse);
    await done(tester, other.toggle());
    other.setSize(const Size(640, 80));
    await done(tester, other.dispose());
    expect(show.log, isEmpty);
  });

  test('where it opens', () {
    const areas = [
      (area: Rect.fromLTRB(0, 0, 1920, 1040), scale: 1.0),
      (area: Rect.fromLTRB(1920, 0, 4800, 1800), scale: 1.5),
    ];
    expect(
      quickFrame(const Offset(100, 1070), const Size(640, 60), areas),
      const Rect.fromLTWH(640, 208, 640, 60),
      reason: 'over the taskbar the nearest display',
    );
    expect(
      quickFrame(const Offset(2000, 10), const Size(640, 60), areas),
      const Rect.fromLTWH(2880, 360, 960, 90),
    );
    expect(
      quickFrame(Offset.zero, const Size(640, 1000), areas),
      const Rect.fromLTWH(640, 40, 640, 1000),
    );
    expect(
      quickFrame(Offset.zero, const Size(3000, 2000), areas),
      areas.first.area,
    );
  });
}
