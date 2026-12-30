// Text can be selected and copied wherever caney shows it, and what is pressed, dragged and typed stays what it was.
import 'dart:async';

import 'package:caney/caney.dart';
// ignore: implementation_imports
import 'package:caney/src/secret_ink.dart' show SecretPicture;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';
import 'text_support.dart';

final _desktop = TargetPlatformVariant.only(TargetPlatform.windows);
final _phone = TargetPlatformVariant.only(TargetPlatform.android);

/// A frame of one section of [main], with another beside it on the rail.
Widget _frame(
  Widget main, {
  Widget? side,
  ShellPanel? right,
  ShellLayout? layout,
}) => ShellFrame(
  layout: layout ?? ShellLayout(),
  right: right,
  sections: [
    AppSection(
      id: 'first',
      label: 'First',
      icon: Icons.circle_outlined,
      main: (_) => main,
      side: side == null ? null : (_) => side,
    ),
    AppSection(
      id: 'second',
      label: 'Second',
      icon: Icons.square_outlined,
      main: (_) => const Text('elsewhere'),
    ),
  ],
);

Widget _lines(List<String> lines, {List<Widget> more = const []}) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [for (final line in lines) Text(line), ...more],
);

/// A page under the app's navigator and no frame.
Widget _page(Widget child) => host(Scaffold(body: child));

bool _isFocused(WidgetTester tester, Finder field) =>
    tester.widget<EditableText>(field).focusNode.hasPrimaryFocus;

void main() {
  group('where text can be selected', () {
    testWidgets('a section\'s main view, a line for each line', (tester) async {
      final copies = Copies(tester);
      setSize(tester, 1300);
      await tester.pumpWidget(
        host(_frame(_lines(['alpha words', 'bravo words']))),
      );
      expect(
        await dragCopy(
          tester,
          copies,
          find.text('alpha words'),
          find.text('bravo words'),
        ),
        'alpha words\nbravo words',
      );
    }, variant: _desktop);

    testWidgets('its side, by itself: a drag from it does not run into the '
        'main view, and a press still chooses', (tester) async {
      final copies = Copies(tester);
      var chosen = 0;
      setSize(tester, 1300);
      await tester.pumpWidget(
        host(
          _frame(
            _lines(['main words']),
            side: SidePane(
              title: 'Places',
              body: ListView(
                children: [
                  SideRow(title: 'north gate', onTap: () => chosen++),
                  SideRow(title: 'south gate', onTap: () => chosen++),
                ],
              ),
            ),
          ),
        ),
      );
      expect(
        await dragCopy(
          tester,
          copies,
          find.text('north gate'),
          find.text('south gate'),
        ),
        'north gate\nsouth gate',
      );
      expect(chosen, 0);
      expect(
        await dragCopy(
          tester,
          copies,
          find.text('north gate'),
          find.text('main words'),
        ),
        isNot(contains('main')),
      );
      chosen = 0;
      await click(tester, tester.getCenter(find.text('south gate')));
      expect(chosen, 1);
    }, variant: _desktop);

    testWidgets(
      'Ctrl+A takes the part the person is in, and nothing beside it',
      (tester) async {
        final copies = Copies(tester);
        setSize(tester, 1300);
        await tester.pumpWidget(
          host(
            _frame(
              _lines(['alpha words', 'bravo words']),
              side: SidePane(title: 'Places', body: _lines(['north gate'])),
            ),
          ),
        );
        await click(tester, tester.getCenter(find.text('alpha words')));
        await selectAllKeys(tester);
        await copyKeys(tester);
        expect(copies.last, 'alpha words\nbravo words');
      },
      variant: _desktop,
    );

    for (final (name, width) in [
      ('beside', 1300.0),
      ('as a sheet', 700.0),
      ('full', 500.0),
    ]) {
      testWidgets('a panel $name, by itself', (tester) async {
        final copies = Copies(tester);
        final layout = ShellLayout();
        setSize(tester, width);
        await tester.pumpWidget(
          host(
            _frame(
              _lines(['main words']),
              layout: layout,
              right: ShellPanel(
                title: 'Details',
                body: (_) => Padding(
                  padding: const EdgeInsets.all(12),
                  child: _lines(['panel first', 'panel second']),
                ),
              ),
            ),
          ),
        );
        layout.setPanelOpen(PanelSlot.right, true);
        await tester.pumpAndSettle();
        expect(
          await dragCopy(
            tester,
            copies,
            find.text('panel first'),
            find.text('panel second'),
          ),
          'panel first\npanel second',
        );
        await selectAllKeys(tester);
        await copyKeys(tester);
        expect(copies.last, 'panel first\npanel second');
      }, variant: _desktop);
    }

    testWidgets('a panel out in a window of its own', (tester) async {
      final copies = Copies(tester);
      final windows = FakeWindows();
      final layout = ShellLayout();
      setSize(tester, 1700);
      await tester.pumpWidget(
        hostWithWindows(
          _frame(
            _lines(['main words']),
            layout: layout,
            right: ShellPanel(
              title: 'Details',
              body: (_) => _lines(['panel first', 'panel second']),
            ),
          ),
          windows,
          1200,
        ),
      );
      layout.setPanelOpen(PanelSlot.right, true);
      await tester.pumpAndSettle();
      await panelToWindow(tester);
      await tester.pumpAndSettle();
      expect(windows.windows, hasLength(1));
      expect(
        await dragCopy(
          tester,
          copies,
          find.text('panel first'),
          find.text('panel second'),
        ),
        'panel first\npanel second',
      );
    }, variant: _desktop);

    for (final (name, width) in [('a dialog', 1000.0), ('its sheet', 500.0)]) {
      testWidgets('$name: the title and the body, not the actions', (
        tester,
      ) async {
        final copies = Copies(tester);
        setSize(tester, width);
        late BuildContext context;
        await tester.pumpWidget(
          _page(
            Builder(
              builder: (at) {
                context = at;
                return const SizedBox();
              },
            ),
          ),
        );
        unawaited(
          showShellDialog<void>(
            context,
            builder: (_) => ShellDialog(
              title: 'Remove the run',
              body: _lines(['its files go too']),
              actions: [
                TextButton(onPressed: () {}, child: const Text('Keep it')),
                FilledButton(onPressed: () {}, child: const Text('Remove')),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        await click(tester, tester.getCenter(find.text('its files go too')));
        await selectAllKeys(tester);
        await copyKeys(tester);
        expect(copies.last, 'Remove the run\nits files go too');
      }, variant: _desktop);
    }

    testWidgets('a list and its detail, each by itself, in a section too', (
      tester,
    ) async {
      final copies = Copies(tester);
      setSize(tester, 1400);
      await tester.pumpWidget(
        host(
          _frame(
            ListDetail(
              list: _lines(['list one', 'list two']),
              detail: _lines(['detail one', 'detail two']),
              onClose: () {},
            ),
          ),
        ),
      );
      await click(tester, tester.getCenter(find.text('list one')));
      await selectAllKeys(tester);
      await copyKeys(tester);
      expect(copies.last, 'list one\nlist two');
      await click(tester, tester.getCenter(find.text('detail one')));
      await selectAllKeys(tester);
      await copyKeys(tester);
      expect(copies.last, 'detail one\ndetail two');
    }, variant: _desktop);

    testWidgets('a place with nothing in it, on a page of its own', (
      tester,
    ) async {
      final copies = Copies(tester);
      await tester.pumpWidget(
        _page(
          const EmptyState(title: 'No runs yet', body: 'Start one to see it.'),
        ),
      );
      expect(
        await dragCopy(
          tester,
          copies,
          find.text('No runs yet'),
          find.text('Start one to see it.'),
        ),
        'No runs yet\nStart one to see it.',
      );
    }, variant: _desktop);

    testWidgets('settings, a name and its value on one line', (tester) async {
      final copies = Copies(tester);
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          const SettingsGroup(
            title: 'Server',
            children: [
              SettingsRow(title: 'Address', control: Text('10.0.0.7')),
              SettingsRow(title: 'Port', control: Text('8443')),
            ],
          ),
        ),
      );
      expect(
        await dragCopy(tester, copies, find.text('Server'), find.text('8443')),
        'Server\nAddress\t10.0.0.7\nPort\t8443',
      );
    }, variant: _desktop);

    testWidgets('a table: a line for each row, a tab between cells, no icon', (
      tester,
    ) async {
      final copies = Copies(tester);
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          ItemTable<(String, String)>(
            rows: const [('alpha', '12 MB'), ('bravo', '7 MB')],
            rowId: (row) => row.$1,
            columns: [
              ItemColumn(
                id: 'name',
                label: 'Name',
                cell: (_, row) =>
                    Row(children: [const Icon(Icons.folder), Text(row.$1)]),
              ),
              ItemColumn(
                id: 'size',
                label: 'Size',
                cell: (_, row) => Text(row.$2),
              ),
            ],
          ),
        ),
      );
      expect(
        await dragCopy(tester, copies, find.text('Name'), find.text('7 MB')),
        'Name\tSize\nalpha\t12 MB\nbravo\t7 MB',
      );
    }, variant: _desktop);

    testWidgets('a widget\'s words among a paragraph\'s, with no space added', (
      tester,
    ) async {
      final copies = Copies(tester);
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          const SelectableTextArea(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: 'before '),
                  WidgetSpan(child: Text('within')),
                  TextSpan(text: ' after'),
                ],
              ),
            ),
          ),
        ),
      );
      final words = find.textContaining('before', findRichText: true);
      expect(await dragCopy(tester, copies, words), 'before within after');
    }, variant: _desktop);

    testWidgets('a notice', (tester) async {
      final copies = Copies(tester);
      final notices = ShellNotices();
      addTearDown(notices.dispose);
      await tester.pumpWidget(_page(NoticeView(notices: notices)));
      notices.show(
        'the port is taken',
        kind: NoticeKind.error,
        duration: ShellNotices.stays,
      );
      await tester.pumpAndSettle();
      expect(
        await dragCopy(tester, copies, find.text('the port is taken')),
        'the port is taken',
      );
    }, variant: _desktop);

    testWidgets('the sign-in screen\'s words', (tester) async {
      final copies = Copies(tester);
      setSize(tester, 1000);
      await tester.pumpWidget(
        host(
          SignInScreen(
            methods: const [
              SignInMethod(SignInMethodKind.password, 'Password'),
            ],
            callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
            brand: const SignInBrand(name: 'Harbour'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(await dragCopy(tester, copies, find.text('Harbour')), 'Harbour');
    }, variant: _desktop);
  });

  group('what is pressed is not text', () {
    testWidgets('the labels of a segmented choice and of a tab strip are in no '
        'selection', (tester) async {
      final copies = Copies(tester);
      setSize(tester, 1300);
      await tester.pumpWidget(
        host(
          _frame(
            _lines(
              ['before'],
              more: [
                SegmentedChoice<int>(
                  label: 'Size',
                  options: const [
                    SegmentOption(value: 1, label: 'Small'),
                    SegmentOption(value: 2, label: 'Large'),
                  ],
                  selected: 1,
                  onChanged: (_) {},
                ),
                TabStrip(
                  label: 'Views',
                  tabs: const [ShellTab(id: 'log', label: 'Log')],
                  selected: 'log',
                  onSelect: (_) {},
                ),
                const Text('after'),
              ],
            ),
          ),
        ),
      );
      await click(tester, tester.getCenter(find.text('before')));
      await selectAllKeys(tester);
      await copyKeys(tester);
      expect(copies.last, 'before\nafter');
    }, variant: _desktop);

    testWidgets('a secret, hidden or shown, is never copied by a selection', (
      tester,
    ) async {
      final copies = Copies(tester);
      setSize(tester, 1300);
      await tester.pumpWidget(
        host(
          _frame(
            _lines(
              ['before'],
              more: [
                SecretText(
                  id: 'login',
                  name: 'password',
                  fetch: () async => 'hunter2',
                ),
                const Text('after'),
              ],
            ),
          ),
        ),
      );
      await click(tester, tester.getCenter(find.text('before')));
      await selectAllKeys(tester);
      await copyKeys(tester);
      expect(copies.last, 'before\nafter');
      await tester.tap(
        find.byTooltip(const ShellWords().secretShow('password')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SecretPicture), findsOne);
      await click(tester, tester.getCenter(find.text('after')));
      await selectAllKeys(tester);
      await copyKeys(tester);
      expect(copies.last, 'before\nafter');
    }, variant: _desktop);

    testWidgets('a button is pressed, however the finger or the mouse moved on '
        'it', (tester) async {
      var pressed = 0;
      setSize(tester, 1300);
      await tester.pumpWidget(
        host(
          _frame(
            _lines(
              ['words'],
              more: [
                FilledButton(
                  onPressed: () => pressed++,
                  child: const Text('Run it now, all of it'),
                ),
              ],
            ),
          ),
        ),
      );
      final words = find.text('Run it now, all of it');
      await click(tester, tester.getCenter(words));
      expect(pressed, 1);
      final slipping = await tester.startGesture(
        tester.getCenter(words),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 150));
      await slipping.moveBy(const Offset(12, 2));
      await tester.pump();
      await slipping.up();
      await tester.pumpAndSettle();
      expect(pressed, 2);
      await tester.pump(kDoubleTapTimeout);
      await tester.longPressAt(tester.getCenter(words));
      await tester.pumpAndSettle();
      expect(pressed, 3, reason: 'a held press');
    }, variant: _desktop);

    testWidgets('a row: a press opens it, one that slips too, a drag over its '
        'words selects them, a double press is two presses', (tester) async {
      final copies = Copies(tester);
      var opened = 0;
      setSize(tester, 1300);
      await tester.pumpWidget(
        host(
          _frame(
            Material(
              child: _lines(
                ['title'],
                more: [
                  InkWell(
                    onTap: () => opened++,
                    child: const SizedBox(
                      height: 40,
                      width: 500,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text('the nightly build of the harbour'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final words = find.text('the nightly build of the harbour');
      await click(tester, tester.getCenter(words));
      expect(opened, 1);
      final slipping = await tester.startGesture(
        tester.getCenter(words),
        kind: PointerDeviceKind.mouse,
      );
      await slipping.moveBy(const Offset(10, 0));
      await tester.pump();
      await slipping.up();
      await tester.pumpAndSettle();
      expect(opened, 2);
      await tester.pump(kDoubleTapTimeout);
      expect(
        await dragCopy(tester, copies, words),
        'the nightly build of the harbour',
      );
      expect(opened, 2, reason: 'a drag is no press');
      final at = tester.getCenter(words);
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 60));
      final second = await tester.startGesture(
        at,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 150));
      await second.up();
      await tester.pumpAndSettle();
      expect(opened, 4);
    }, variant: _desktop);

    testWidgets(
      'a drag that is the app\'s stays the app\'s: a card carried and '
      'a slider',
      (tester) async {
        final copies = Copies(tester);
        var value = 0.0;
        String? carried;
        setSize(tester, 1300);
        await tester.pumpWidget(
          host(
            _frame(
              Material(
                child: _lines(
                  ['words'],
                  more: [
                    const Draggable<String>(
                      data: 'card',
                      feedback: SizedBox(width: 20, height: 20),
                      child: Text('a card to carry'),
                    ),
                    DragTarget<String>(
                      onAcceptWithDetails: (at) => carried = at.data,
                      builder: (_, _, _) => const SizedBox(
                        height: 100,
                        width: 300,
                        child: Text('drop here'),
                      ),
                    ),
                    StatefulBuilder(
                      builder: (context, set) => SizedBox(
                        width: 300,
                        child: Slider(
                          value: value,
                          onChanged: (to) => set(() => value = to),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final held = await tester.startGesture(
          tester.getCenter(find.text('a card to carry')),
          kind: PointerDeviceKind.mouse,
        );
        await held.moveBy(const Offset(0, 10));
        await tester.pump();
        await held.moveTo(tester.getCenter(find.text('drop here')));
        await tester.pump();
        await held.up();
        await tester.pumpAndSettle();
        expect(carried, 'card');
        await tester.drag(
          find.byType(Slider),
          const Offset(80, 0),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(value, greaterThan(0));
        await copyKeys(tester);
        expect(copies.all, isEmpty);
      },
      variant: _desktop,
    );

    testWidgets('the pointer over a button is the button\'s, over words the '
        'caret of text', (tester) async {
      setSize(tester, 1300);
      await tester.pumpWidget(
        host(
          _frame(
            _lines(
              ['some words'],
              more: [
                TextButton(onPressed: () {}, child: const Text('Press me')),
              ],
            ),
          ),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      MouseCursor? cursor() =>
          RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
      await mouse.moveTo(tester.getCenter(find.text('some words')));
      await tester.pump();
      expect(cursor(), SystemMouseCursors.text);
      await mouse.moveTo(tester.getCenter(find.text('Press me')));
      await tester.pump();
      expect(cursor(), isNot(SystemMouseCursors.text));
    }, variant: _desktop);
  });

  group('the keyboard', () {
    testWidgets('a part is no stop for Tab, and nothing opens with the focus '
        'on it', (tester) async {
      setSize(tester, 1000);
      late BuildContext context;
      await tester.pumpWidget(
        _page(
          Builder(
            builder: (at) {
              context = at;
              return const SizedBox();
            },
          ),
        ),
      );
      unawaited(
        showShellDialog<void>(
          context,
          builder: (_) => ShellDialog(
            title: 'Sign the release',
            body: _lines(
              ['words above the fields'],
              more: const [
                TextField(autofocus: true, key: ValueKey('one')),
                TextField(key: ValueKey('two')),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final fields = find.byType(EditableText);
      expect(_isFocused(tester, fields.first), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(_isFocused(tester, fields.last), isTrue);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(_isFocused(tester, fields.first), isTrue);
    }, variant: _desktop);

    testWidgets('the next focus from a dialog\'s scope is its field, not the '
        'words above it', (tester) async {
      setSize(tester, 1000);
      late BuildContext context;
      final inside = GlobalKey();
      await tester.pumpWidget(
        _page(
          Builder(
            builder: (at) {
              context = at;
              return const SizedBox();
            },
          ),
        ),
      );
      unawaited(
        showShellDialog<void>(
          context,
          builder: (_) => ShellDialog(
            key: inside,
            title: 'Name it',
            body: _lines(['words above'], more: const [TextField()]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      FocusScope.of(inside.currentContext!).nextFocus();
      await tester.pumpAndSettle();
      expect(_isFocused(tester, find.byType(EditableText)), isTrue);
    }, variant: _desktop);

    testWidgets('a press on nothing, a button or a row leaves the field its '
        'focus', (tester) async {
      setSize(tester, 1300);
      await tester.pumpWidget(
        host(
          _frame(
            Material(
              child: _lines(
                ['words'],
                more: [
                  // By itself a field gives up the focus at a mouse's press outside it.
                  SizedBox(width: 200, child: TextField(onTapOutside: (_) {})),
                  TextButton(onPressed: () {}, child: const Text('Press me')),
                  InkWell(onTap: () {}, child: const Text('a row')),
                  const SizedBox(key: ValueKey('nothing'), height: 80),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      final field = find.byType(EditableText);
      expect(_isFocused(tester, field), isTrue);
      final nothing = tester.getCenter(find.byKey(const ValueKey('nothing')));
      await click(tester, nothing + const Offset(200, 0));
      expect(_isFocused(tester, field), isTrue, reason: 'nothing');
      await click(tester, tester.getCenter(find.text('Press me')));
      expect(_isFocused(tester, field), isTrue, reason: 'a button');
      await click(tester, tester.getCenter(find.text('a row')));
      expect(_isFocused(tester, field), isTrue, reason: 'a row');
      final held = await tester.startGesture(
        tester.getCenter(find.text('a row')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await held.up();
      await tester.pumpAndSettle();
      expect(_isFocused(tester, field), isTrue, reason: 'a row, held');
    }, variant: _desktop);

    testWidgets('Ctrl+C copies what is selected, in a field what is selected '
        'there, and with nothing selected goes on', (tester) async {
      final copies = Copies(tester);
      var asked = 0;
      setSize(tester, 1300);
      final field = TextEditingController(text: 'in the field');
      addTearDown(field.dispose);
      await tester.pumpWidget(
        CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyC, control: true): () =>
                asked++,
          },
          child: host(
            _frame(
              Material(
                child: _lines(
                  ['outside the field'],
                  more: [
                    SizedBox(width: 200, child: TextField(controller: field)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await click(tester, tester.getCenter(find.text('outside the field')));
      await copyKeys(tester);
      expect(asked, 1, reason: 'nothing is selected');
      expect(copies.all, isEmpty);
      expect(
        await dragCopy(tester, copies, find.text('outside the field')),
        'outside the field',
      );
      expect(asked, 1);
      // In a browser a field's copy is the browser's own.
      if (kIsWeb) return;
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      field.selection = const TextSelection(baseOffset: 0, extentOffset: 6);
      await tester.pump();
      await copyKeys(tester);
      expect(copies.last, 'in the');
      await selectAllKeys(tester);
      await copyKeys(tester);
      expect(copies.last, 'in the field');
    }, variant: _desktop);

    testWidgets('after selecting, the arrows still go from control to control '
        'and the shell\'s shortcuts work', (tester) async {
      final copies = Copies(tester);
      var escaped = 0;
      setSize(tester, 1300);
      await tester.pumpWidget(
        host(
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.f2): () => escaped++,
            },
            child: _frame(
              _lines(
                ['some words'],
                more: [
                  TextButton(onPressed: () {}, child: const Text('below')),
                ],
              ),
            ),
          ),
        ),
      );
      expect(
        await dragCopy(tester, copies, find.text('some words')),
        'some words',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      expect(escaped, 1);
      // In a browser the arrows scroll.
      if (kIsWeb) return;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final button = Focus.of(tester.element(find.text('below')));
      expect(button.hasPrimaryFocus, isTrue);
    }, variant: _desktop);

    testWidgets(
      'a field has each key of its caret as without the area',
      (tester) async {
        final text = TextEditingController();
        addTearDown(text.dispose);
        final field = TextField(controller: text, maxLines: 4, autofocus: true);

        Future<List<String>> caret(Widget page) async {
          await tester.pumpWidget(page);
          await tester.pumpAndSettle();
          final went = <String>[];
          for (final shift in [false, true]) {
            for (final key in [
              LogicalKeyboardKey.arrowDown,
              LogicalKeyboardKey.arrowUp,
              LogicalKeyboardKey.arrowLeft,
              LogicalKeyboardKey.arrowRight,
              LogicalKeyboardKey.home,
              LogicalKeyboardKey.end,
              LogicalKeyboardKey.pageDown,
              LogicalKeyboardKey.pageUp,
            ]) {
              text.value = const TextEditingValue(
                text: 'one\ntwo\nthree',
                selection: TextSelection.collapsed(offset: 5),
              );
              await tester.pump();
              if (shift) {
                await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
              }
              await tester.sendKeyEvent(key);
              if (shift) {
                await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
              }
              await tester.pump();
              final now = text.selection;
              went.add('${key.keyLabel} ${now.baseOffset} ${now.extentOffset}');
            }
          }
          return went;
        }

        final without = await caret(_page(field));
        expect(without.first, 'Arrow Down 9 9');
        expect(await caret(_page(SelectableTextArea(child: field))), without);
        expect(await caret(_page(_frame(field))), without);
        // In a browser the caret's keys are the browser's own.
      },
      variant: _desktop,
      skip: kIsWeb,
    );

    testWidgets('Shift and down take the line below into a selection', (
      tester,
    ) async {
      final copies = Copies(tester);
      await tester.pumpWidget(
        _page(
          SelectableTextArea(child: _lines(['alpha words', 'bravo words'])),
        ),
      );
      await dragCopy(tester, copies, find.text('alpha words'));
      expect(copies.last, 'alpha words');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      await copyKeys(tester);
      expect(copies.last, contains('bravo'));
    }, variant: _desktop);

    testWidgets(
      'a field of one line has up and down as without the area',
      (tester) async {
        final text = TextEditingController(text: 'words');
        addTearDown(text.dispose);
        await tester.pumpWidget(
          _page(_frame(TextField(controller: text, autofocus: true))),
        );
        await tester.pumpAndSettle();
        text.selection = const TextSelection.collapsed(offset: 2);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        expect(text.selection.extentOffset, 5);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        expect(text.selection.extentOffset, 0);
        // In a browser the caret's keys are the browser's own.
      },
      variant: _desktop,
      skip: kIsWeb,
    );

    testWidgets('a table keeps its keys after a drag over its words', (
      tester,
    ) async {
      final copies = Copies(tester);
      final opened = <String>[];
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          ItemTable<String>(
            rows: const ['alpha row', 'bravo row'],
            rowId: (row) => row,
            onOpen: opened.add,
            columns: [
              ItemColumn(
                id: 'name',
                label: 'Name',
                cell: (_, row) => Text(row),
              ),
            ],
          ),
        ),
      );
      expect(
        await dragCopy(tester, copies, find.text('alpha row')),
        'alpha row',
      );
      expect(opened, isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(opened, ['bravo row']);
    }, variant: _desktop);

    testWidgets('a table that selects rows keeps Ctrl+A after a drag over its '
        'words', (tester) async {
      final copies = Copies(tester);
      var selected = <String>{};
      setSize(tester, 900);
      await tester.pumpWidget(
        _page(
          StatefulBuilder(
            builder: (context, set) => ItemTable<String>(
              rows: const ['alpha row', 'bravo row'],
              rowId: (row) => row,
              selected: selected,
              onSelected: (to) => set(() => selected = to),
              columns: [
                ItemColumn(
                  id: 'name',
                  label: 'Name',
                  cell: (_, row) => Text(row),
                ),
              ],
            ),
          ),
        ),
      );
      expect(
        await dragCopy(tester, copies, find.text('alpha row')),
        'alpha row',
      );
      await selectAllKeys(tester);
      expect(selected, {'alpha row', 'bravo row'});
    }, variant: _desktop);
  });

  group('menus and hands', () {
    testWidgets(
      'a MenuArea has its own menu by the right button, and by a held '
      'finger',
      (tester) async {
        setSize(tester, 1300);
        await tester.pumpWidget(
          host(
            _frame(
              Align(
                alignment: Alignment.topLeft,
                child: MenuArea(
                  items: () => [
                    ShellMenuItem(label: 'Rename', onPressed: () {}),
                  ],
                  child: TextButton(
                    onPressed: () {},
                    child: const Text('a thing'),
                  ),
                ),
              ),
            ),
          ),
        );
        final at = tester.getCenter(find.text('a thing'));
        final right = await tester.startGesture(
          at,
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryButton,
        );
        await tester.pump(const Duration(milliseconds: 200));
        await right.up();
        await tester.pumpAndSettle();
        expect(find.text('Rename'), findsOne);
        expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await tester.longPressAt(at);
        await tester.pumpAndSettle();
        expect(find.text('Rename'), findsOne);
        expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
      },
      variant: _desktop,
    );

    testWidgets(
      'a right press on words has Flutter\'s menu, and its Copy '
      'copies as Ctrl+C does',
      (tester) async {
        final copies = Copies(tester);
        setSize(tester, 1300);
        await tester.pumpWidget(host(_frame(_lines(['one two', 'three']))));
        await dragOver(tester, find.text('one two'), find.text('three'));
        await tester.tapAt(
          tester.getCenter(find.text('one two')),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryButton,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Copy'));
        await tester.pumpAndSettle();
        expect(copies.last, 'one two\nthree');
        // A browser has its own menu there.
      },
      variant: _desktop,
      skip: kIsWeb,
    );

    testWidgets('a held finger selects a word on a phone, and the menu copies '
        'it', (tester) async {
      final copies = Copies(tester);
      setSize(tester, 400);
      await tester.pumpWidget(host(_frame(_lines(['harbour']))));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('harbour'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(copies.last, 'harbour');
    }, variant: _phone);

    testWidgets('a swipe along words is the swipe of what is around them', (
      tester,
    ) async {
      var swiped = 0.0;
      await tester.pumpWidget(
        host(
          GestureDetector(
            onHorizontalDragUpdate: (at) => swiped += at.delta.dx,
            child: const Scaffold(
              body: EmptyState(title: 'swipe along these words'),
            ),
          ),
        ),
      );
      await tester.drag(
        find.text('swipe along these words'),
        const Offset(120, 0),
      );
      await tester.pumpAndSettle();
      expect(swiped, greaterThan(50));
    }, variant: _phone);
  });

  group('left alone', () {
    testWidgets('on a television nothing is selectable', (tester) async {
      setSize(tester, 1300);
      await tester.pumpWidget(
        ShellReachScope(
          reach: const ShellReach.television(),
          child: host(_frame(const EmptyState(title: 'nothing here'))),
        ),
      );
      expect(
        find.byWidgetPredicate((w) => w is SelectableRegion),
        findsNothing,
      );
    }, variant: _desktop);

    testWidgets('a SelectableText and a SelectionArea of the app\'s work as '
        'before, inside a part', (tester) async {
      final copies = Copies(tester);
      setSize(tester, 1300);
      await tester.pumpWidget(
        host(
          _frame(
            Material(
              child: _lines(
                [],
                more: const [
                  SelectableText('given as selectable'),
                  SelectionArea(child: Text('in its own area')),
                ],
              ),
            ),
          ),
        ),
      );
      expect(
        await dragCopy(tester, copies, find.text('in its own area')),
        'in its own area',
      );
      // In a browser a field's keys are the browser's own.
      if (kIsWeb) return;
      await tester.tap(find.text('given as selectable'));
      await tester.pumpAndSettle();
      await selectAllKeys(tester);
      await copyKeys(tester);
      expect(copies.last, 'given as selectable');
    }, variant: _desktop);

    testWidgets(
      'a plot, a terminal and a view that takes the keys: no selection '
      'starts there',
      (tester) async {
        final copies = Copies(tester);
        setSize(tester, 1300);
        await tester.pumpWidget(
          host(
            _frame(
              _lines(
                ['words above'],
                more: const [
                  SizedBox(
                    key: ValueKey('keys'),
                    width: 300,
                    height: 80,
                    child: SystemKeysArea(child: Text('their keys go here')),
                  ),
                ],
              ),
            ),
          ),
        );
        expect(
          await dragCopy(tester, copies, find.text('their keys go here')),
          isNull,
        );
        await click(tester, tester.getCenter(find.text('words above')));
        await selectAllKeys(tester);
        await copyKeys(tester);
        expect(copies.last, 'words above');
      },
      variant: _desktop,
    );
  });
}
