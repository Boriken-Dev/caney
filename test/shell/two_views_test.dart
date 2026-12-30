// A panel that goes out to a window that is a view of its own, as in a browser and on a desktop: its body is one widget moved from one
// view to the other, with its state, and its fields take the pointer, the focus and the keyboard there and back.
import 'dart:async';

import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

const _words = ShellWords();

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

class _Notes extends StatefulWidget {
  const _Notes();

  @override
  State<_Notes> createState() => _NotesState();
}

class _NotesState extends State<_Notes> {
  final text = TextEditingController();
  final focus = FocusNode();

  @override
  void dispose() {
    text.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextField(controller: text, focusNode: focus),
      Expanded(
        child: ListView(
          children: [for (var i = 0; i < 50; i++) Text('line $i')],
        ),
      ),
    ],
  );
}

Future<void> _tapIn(WidgetTester tester, Finder finder) async {
  final view = View.of(tester.element(finder)).viewId;
  final at = tester.getCenter(finder);
  tester.binding
    ..handlePointerEvent(
      PointerDownEvent(viewId: view, position: at, pointer: 7),
    )
    ..handlePointerEvent(
      PointerUpEvent(viewId: view, position: at, pointer: 7),
    );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a dialog leaves another view free to autofocus', (tester) async {
    final showField = ValueNotifier(false);
    final field = FocusNode();
    addTearDown(showField.dispose);
    addTearDown(field.dispose);
    late BuildContext page;
    await tester.pumpWidget(
      wrapWithView: false,
      ViewCollection(
        views: [
          View(
            view: tester.view,
            child: host(
              Builder(
                builder: (context) {
                  page = context;
                  return const SizedBox();
                },
              ),
            ),
          ),
          View(
            view: _SecondView(tester.view),
            child: host(
              Scaffold(
                body: ValueListenableBuilder(
                  valueListenable: showField,
                  builder: (_, show, _) => show
                      ? TextField(autofocus: true, focusNode: field)
                      : const SizedBox(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    unawaited(
      showShellDialog<void>(
        page,
        builder: (_) => const ShellDialog(title: 'Filters', body: SizedBox()),
      ),
    );
    await tester.pumpAndSettle();
    showField.value = true;
    await tester.pumpAndSettle();
    expect(field.hasPrimaryFocus, isTrue);
  });

  for (final (typedFirst, byPerson, keep) in [
    (false, false, true),
    (false, true, true),
    (true, false, true),
    (true, true, true),
    (true, true, false),
  ]) {
    testWidgets(
      'a panel goes out to another view and back with its state (typed first: $typedFirst, closed by the person: $byPerson, kept: $keep)',
      (tester) async {
        setSize(tester, 1300);
        final windows = FakeWindows();
        addTearDown(windows.dispose);
        final layout = ShellLayout()..setPanelOpen(PanelSlot.right, true);
        addTearDown(layout.dispose);
        final second = _SecondView(tester.view);
        await tester.pumpWidget(
          wrapWithView: false,
          AppWindowsScope(
            windows: windows,
            child: ListenableBuilder(
              listenable: windows,
              builder: (context, _) => ViewCollection(
                views: [
                  View(
                    view: tester.view,
                    child: host(
                      ShellFrame(
                        sections: threeSections(),
                        layout: layout,
                        right: ShellPanel(
                          title: 'Notes',
                          keep: keep,
                          body: (_) => const _Notes(),
                        ),
                      ),
                    ),
                  ),
                  for (final window in windows.windows)
                    View(
                      key: ValueKey(window.id),
                      view: second,
                      child: Builder(builder: window.request.builder),
                    ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final field = find.byType(EditableText);
        final notes = tester.state<_NotesState>(find.byType(_Notes));
        Future<void> type(String text) async {
          await _tapIn(tester, field);
          expect(notes.focus.hasPrimaryFocus, isTrue, reason: 'typing $text');
          expect(tester.testTextInput.isVisible, isTrue);
          tester.testTextInput.updateEditingValue(
            TextEditingValue(
              text: text,
              selection: TextSelection.collapsed(offset: text.length),
            ),
          );
          await tester.pump();
          expect(notes.text.text, text);
        }

        if (typedFirst) await type('beside');
        await _tapIn(tester, find.byTooltip(_words.panelMenu));
        await _tapIn(tester, panelWindowEntry);
        expect(View.of(tester.element(field)).viewId, 100);
        expect(tester.state(find.byType(_Notes)), same(notes));
        await type('in the window');
        if (byPerson) {
          windows.windows.single.close();
          await tester.pumpAndSettle();
        } else {
          await _tapIn(tester, find.byTooltip(_words.panelBack));
        }
        expect(View.of(tester.element(field)).viewId, isNot(100));
        expect(tester.state(find.byType(_Notes)), same(notes));
        expect(notes.text.text, 'in the window');
        await type('back');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
