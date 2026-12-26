// A secret that is revealed and hidden again: what is drawn, heard and left behind. Nothing here copies: these run in a browser too.
import 'dart:async';

import 'package:caney/secret.dart';
import 'package:caney/shell.dart';
import 'package:caney/src/secret_ink.dart';
import 'package:caney/windows.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

const _secret = 'hunter2-Zebra';

Future<String?> _fetch() async => _secret;

Widget _row(
  Future<String?> Function() fetch, {
  String id = 'a',
  Duration hideAfter = const Duration(seconds: 30),
  double? width,
  AppWindows? windows,
}) => host(
  windows: windows,
  Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        child: SecretText(
          id: id,
          name: 'Password',
          fetch: fetch,
          hideAfter: hideAfter,
        ),
      ),
    ),
  ),
);

// The machine's own session may be locked as the test runs.
class _Windows extends FakeWindows {
  @override
  final ValueNotifier<bool> attended = ValueNotifier(true);
}

Finder get _dots => find.text('•' * 10);
Finder get _seen => find.byType(SecretPicture);

Future<void> _press(WidgetTester tester, [String what = 'Show']) async {
  await tester.tap(find.byTooltip('$what Password'));
  await tester.pumpAndSettle();
}

// Every word the trees of the app hold, which an error's report may print.
String _trees(WidgetTester tester) => [
  tester.binding.rootElement!.toStringDeep(minLevel: DiagnosticLevel.hidden),
  for (final view in tester.binding.renderViews)
    view.toStringDeep(minLevel: DiagnosticLevel.hidden),
].join();

String _heard(WidgetTester tester) => [
  for (final view in tester.binding.renderViews)
    view.owner!.semanticsOwner!.rootSemanticsNode!.toStringDeep(),
].join();

void main() {
  test('letters, digits, signs and what is not seen are told apart', () {
    List<(SecretInk, String)> of(String secret) => secretPieces(secret);
    expect(of('aÑ1٣-_'), [
      (SecretInk.letter, 'a'),
      (SecretInk.letter, 'Ñ'),
      (SecretInk.digit, '1'),
      (SecretInk.digit, '٣'),
      (SecretInk.sign, '-'),
      (SecretInk.sign, '_'),
    ]);
    // One of a letter and its mark, and one of a picture of four people.
    expect(of('n\u0303'), [(SecretInk.letter, 'n\u0303')]);
    expect(of('a b'), [
      (SecretInk.letter, 'a'),
      (SecretInk.space, ' '),
      (SecretInk.letter, 'b'),
    ]);
    expect(of('a\nb'), [
      (SecretInk.letter, 'a'),
      (SecretInk.line, '\n'),
      (SecretInk.letter, 'b'),
    ]);
  });

  test('a character that is not seen is its number', () {
    for (final (secret, numbers) in [
      (' a', ['U+0020']),
      ('a ', ['U+0020']),
      ('a  b', ['U+0020', 'U+0020']),
      ('a\n', ['U+000A']),
      ('a\tb', ['U+0009']),
      ('a\r\nb', ['U+000D']),
      ('a\u00A0b', ['U+00A0']),
      ('a\u200Bb', ['U+200B']),
      ('a\u200Db', ['U+200D']),
      ('a\u202Eb', ['U+202E']),
      ('a\uFEFFb', ['U+FEFF']),
      ('a\u3164b', ['U+3164']),
      ('a\u2800b', ['U+2800']),
      ('\u0301', ['U+0301']),
      ('a\uD800b', ['U+D800']),
      ('a\u0000b', ['U+0000']),
      ('a\u{E0041}b', ['U+E0041']),
    ]) {
      final pieces = secretPieces(secret);
      expect(
        [
          for (final (ink, text) in pieces)
            if (ink == SecretInk.number) text,
        ],
        numbers,
        reason: secret.runes.toString(),
      );
      expect(pieces.map((it) => it.$1), isNot(contains(SecretInk.space)));
    }
  });

  testWidgets('dots, as many for every secret, and nothing is asked', (
    tester,
  ) async {
    var asked = 0;
    await tester.pumpWidget(
      _row(() async {
        asked++;
        return 'x';
      }),
    );
    await tester.pump(const Duration(minutes: 1));
    expect([_dots, _seen], [findsOneWidget, findsNothing]);
    expect(asked, 0);
  });

  testWidgets('a press reveals it, the same button hides it', (tester) async {
    await tester.pumpWidget(_row(_fetch));
    await _press(tester);
    expect([_dots, _seen], [findsNothing, findsOneWidget]);
    await _press(tester, 'Hide');
    expect([_dots, _seen], [findsOneWidget, findsNothing]);
    await _press(tester);
    expect(_seen, findsOneWidget, reason: 'asked for again');
  });

  testWidgets('the keyboard reveals and hides it', (tester) async {
    await tester.pumpWidget(_row(_fetch));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_seen, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_seen, findsNothing);
  });

  testWidgets('it is never in the trees, and nowhere once it is hidden', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_row(_fetch));
    await _press(tester);
    expect(_trees(tester), isNot(contains('hunter2')));
    expect(_heard(tester), contains(_secret));
    await tester.pump(const Duration(seconds: 30));
    expect(_seen, findsNothing);
    expect(_trees(tester), isNot(contains('hunter2')));
    expect(_heard(tester), isNot(contains('hunter2')));
    semantics.dispose();
  });

  testWidgets('a screen reader hears its name, that it is hidden, and the '
      'buttons; a secret is not announced', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_row(_fetch));
    expect(find.bySemanticsLabel('Password: hidden'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('•')), findsNothing);
    for (final what in ['Show', 'Copy']) {
      expect(
        tester.getSemantics(find.byTooltip('$what Password')),
        isSemantics(isButton: true),
      );
    }
    await _press(tester);
    final node = tester.getSemantics(_seen);
    expect(node.label, 'Password: $_secret');
    expect(node.flagsCollection.isLiveRegion, isFalse);
    expect(
      node.attributedLabel.attributes.single,
      isA<SpellOutStringAttribute>().having(
        (it) => it.range,
        'range',
        const TextRange(start: 10, end: 10 + _secret.length),
      ),
    );
    semantics.dispose();
  });

  testWidgets('it hides after its time', (tester) async {
    await tester.pumpWidget(
      _row(_fetch, hideAfter: const Duration(seconds: 8)),
    );
    await _press(tester);
    await tester.pump(const Duration(seconds: 7));
    expect(_seen, findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(_seen, findsNothing);
  });

  testWidgets('it hides once the app is out of use for a while, and at once '
      'when nobody can see it', (tester) async {
    void life(AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);
    final windows = _Windows();
    addTearDown(windows.dispose);
    await tester.pumpWidget(
      _row(_fetch, hideAfter: const Duration(minutes: 5), windows: windows),
    );
    await _press(tester);
    windows.attended.value = false;
    await tester.pump(const Duration(seconds: 14));
    expect(_seen, findsOneWidget);
    // Back in time: the wait begins again.
    windows.attended.value = true;
    await tester.pump(const Duration(seconds: 60));
    expect(_seen, findsOneWidget);
    windows.attended.value = false;
    await tester.pump(const Duration(seconds: 15));
    expect(_seen, findsNothing);
    // One that comes when nobody is here any more.
    await _press(tester);
    expect(_seen, findsOneWidget);
    await tester.pump(const Duration(seconds: 15));
    expect(_seen, findsNothing);

    windows.attended.value = true;
    addTearDown(tester.binding.resetInternalState);
    await _press(tester);
    expect(_seen, findsOneWidget);
    life(AppLifecycleState.inactive);
    life(AppLifecycleState.hidden);
    life(AppLifecycleState.inactive);
    life(AppLifecycleState.resumed);
    await tester.pump();
    expect(_seen, findsNothing);
  });

  testWidgets('nothing of it is left while the window is hidden', (
    tester,
  ) async {
    void life(AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);
    addTearDown(tester.binding.resetInternalState);
    final semantics = tester.ensureSemantics();
    final windows = _Windows();
    addTearDown(windows.dispose);
    await tester.pumpWidget(_row(_fetch, windows: windows));
    await _press(tester);
    expect(_heard(tester), contains(_secret));
    final object = tester.renderObject(_seen) as RenderSecret;
    life(AppLifecycleState.inactive);
    // No frame comes from here on: nothing is pumped.
    life(AppLifecycleState.hidden);
    expect(_seen, findsNothing);
    expect(_heard(tester), isNot(contains('hunter2')));
    expect(object.debugDisposed, isTrue);
    life(AppLifecycleState.inactive);
    life(AppLifecycleState.resumed);
    await tester.pump();

    // The same button, and hidden before the next frame.
    await _press(tester);
    await tester.tap(find.byTooltip('Hide Password'));
    life(AppLifecycleState.inactive);
    life(AppLifecycleState.hidden);
    expect(_heard(tester), isNot(contains('hunter2')));
    life(AppLifecycleState.inactive);
    life(AppLifecycleState.resumed);
    semantics.dispose();
  });

  testWidgets('what is drawn of it goes with the value, before any frame', (
    tester,
  ) async {
    final hold = SecretHold(_secret);
    await tester.pumpWidget(
      host(
        SecretPicture(
          hold,
          name: 'Password',
          style: const TextStyle(fontSize: 14),
          line: Colors.black,
          ground: Colors.grey,
        ),
      ),
    );
    final object = tester.renderObject(_seen) as RenderSecret;
    expect(object.said, contains(_secret));
    expect(object.written, contains('Zebra'));
    hold.drop();
    expect([hold.secret, object.said, object.written], [null, '', '']);
  });

  testWidgets('it goes as a page comes over it, before that one moves', (
    tester,
  ) async {
    await tester.pumpWidget(_row(_fetch));
    await _press(tester);
    final object = tester.renderObject(_seen) as RenderSecret;
    unawaited(
      Navigator.of(tester.element(_seen))
          .push(MaterialPageRoute<void>(builder: (_) => const Material())),
    );
    expect(object.debugDisposed! || object.written.isEmpty, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('and as the app is built with a page over it', (tester) async {
    Widget app(List<String> pages) => host(
      Navigator(
        pages: [
          for (final page in pages)
            MaterialPage(
              key: ValueKey(page),
              child: Material(
                child: page == 'a'
                    ? const SecretText(id: 'a', name: 'Password', fetch: _fetch)
                    : const SizedBox(),
              ),
            ),
        ],
        onDidRemovePage: (_) {},
      ),
    );
    await tester.pumpWidget(app(['a']));
    await _press(tester);
    final object = tester.renderObject(_seen) as RenderSecret;
    await tester.pumpWidget(app(['a', 'b']));
    expect(tester.takeException(), isNull);
    expect(object.debugDisposed! || object.written.isEmpty, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('letters of every language stand in the order they are typed', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        SecretPicture(
          SecretHold('a\u05D0\u05D1\u0633\u0644 1\u05D2\n\u05D0\u05D1'),
          name: 'Password',
          style: const TextStyle(fontSize: 14),
          line: Colors.black,
          ground: Colors.grey,
        ),
      ),
    );
    final object = tester.renderObject(_seen) as RenderSecret;
    double at(String letter, [int from = 0]) => object.leftOf(letter, from);
    final places = [
      for (final letter in ['a', '\u05D0', '\u05D1', '\u0633', '\u0644'])
        at(letter),
      at('1'),
      at('\u05D2'),
    ];
    expect(places, [...places]..sort());
    expect(places.toSet(), hasLength(7));
    final second = object.written.indexOf('\n');
    expect(at('\u05D0', second), lessThan(at('\u05D1', second)));
  });

  testWidgets('it hides in a section that is not shown', (tester) async {
    Widget app({required bool shown}) =>
        TickerMode(enabled: shown, child: _row(_fetch));
    await tester.pumpWidget(app(shown: true));
    await _press(tester);
    expect(_seen, findsOneWidget);
    await tester.pumpWidget(app(shown: false));
    await tester.pumpWidget(app(shown: true));
    expect(_seen, findsNothing);
  });

  testWidgets('a row that shows another secret hides what is seen', (
    tester,
  ) async {
    await tester.pumpWidget(_row(_fetch));
    await _press(tester);
    await tester.pumpWidget(_row(_fetch));
    expect(_seen, findsOneWidget, reason: 'the same secret');
    await tester.pumpWidget(_row(_fetch, id: 'b'));
    expect(_seen, findsNothing);
  });

  testWidgets('a row that is no secret lines up with one', (tester) async {
    await tester.pumpWidget(
      host(
        Material(
          child: SettingsGroup(
            title: 'Login',
            children: [
              SettingsRow(
                title: 'User',
                control: Builder(
                  builder: (context) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Flexible(child: SelectableText('ana')),
                      SizedBox(width: 8 + ToolButton.sizeOf(context)),
                      ToolButton(
                        icon: Icons.copy,
                        tooltip: 'Copy User',
                        onPressed: () {},
                      ),
                    ],
                  ),
                ),
              ),
              const SettingsRow(
                title: 'Password',
                control: SecretText(id: 'a', name: 'Password', fetch: _fetch),
              ),
            ],
          ),
        ),
      ),
    );
    Rect of(Finder what) => tester.getRect(what);
    final (user, password) = (
      of(find.byTooltip('Copy User')),
      of(find.byTooltip('Copy Password')),
    );
    expect([user.left, user.width], [password.left, password.width]);
    expect(of(find.text('ana')).right, of(_dots).right);
    await _press(tester);
    expect(of(find.text('ana')).right, of(_seen).right);
  });

  testWidgets('in a table it stays with its row, and leaves with it', (
    tester,
  ) async {
    Widget table(List<String> rows) => host(
      Material(
        child: ItemTable<String>(
          rows: rows,
          rowId: (row) => row,
          rowName: (row) => row,
          empty: const SizedBox(),
          columns: [
            ItemColumn(id: 'name', label: 'Name', cell: (_, row) => Text(row)),
            ItemColumn(
              id: 'secret',
              label: 'Secret',
              cell: (_, row) =>
                  SecretText(id: row, name: row, fetch: () async => 's $row'),
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(table(['a', 'b', 'c']));
    await tester.tap(find.byTooltip('Show b'));
    await tester.pumpAndSettle();
    final first = tester.getTopLeft(_seen);
    await tester.pumpWidget(table(['b', 'c', 'a']));
    await tester.pump();
    expect(tester.widget<SecretPicture>(_seen).hold.secret, 's b');
    expect(tester.getTopLeft(_seen).dy, lessThan(first.dy));
    await tester.pumpWidget(table(['c', 'a']));
    await tester.pumpAndSettle();
    expect(_seen, findsNothing);
  });

  for (final (where, app) in [
    ('a page', (Widget child) => child),
    // Whose sections are in navigators of their own, under the one a dialog opens in.
    (
      'a section of a frame',
      (Widget child) => ShellFrame(
        layout: ShellLayout(),
        sections: [
          AppSection(
            id: 'a',
            label: 'A',
            icon: Icons.key,
            main: (_) => Align(alignment: Alignment.topLeft, child: child),
          ),
        ],
      ),
    ),
  ]) {
    testWidgets('in $where it hides behind a dialog, which is not waited for', (
      tester,
    ) async {
      late BuildContext inside;
      await tester.pumpWidget(
        host(
          Material(
            child: app(
              Builder(
                builder: (context) {
                  inside = context;
                  return const SecretText(
                    id: 'a',
                    name: 'Password',
                    fetch: _fetch,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await _press(tester);
      expect(_seen, findsOneWidget);
      unawaited(
        showDialog<void>(
          context: inside,
          builder: (_) => const Dialog(child: Text('over it')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(_seen, findsNothing);
      await tester.pumpAndSettle();
      Navigator.of(inside, rootNavigator: true).pop();
      await tester.pumpAndSettle();
      expect(_seen, findsNothing, reason: 'it stays hidden');
    });
  }

  for (final (what, routeOf) in <(String, Route<void> Function(Widget))>[
    (
      'a page',
      (content) => MaterialPageRoute(builder: (_) => Material(child: content)),
    ),
    (
      'a dialog',
      (content) => RawDialogRoute(
        pageBuilder: (_, _, _) => Center(child: Material(child: content)),
      ),
    ),
  ]) {
    testWidgets('one that asks to unlock in $what first is shown after it', (
      tester,
    ) async {
      late BuildContext inside;
      await tester.pumpWidget(
        _row(() async {
          await Navigator.of(inside).push(
            routeOf(
              Builder(
                builder: (context) => TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Unlock'),
                ),
              ),
            ),
          );
          return _secret;
        }),
      );
      inside = tester.element(find.byType(SecretText));
      await _press(tester);
      expect(_seen, findsNothing);
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect(_seen, findsOneWidget);
    });
  }

  testWidgets('one that comes behind a dialog is not shown', (tester) async {
    final late = Completer<String?>();
    await tester.pumpWidget(_row(() => late.future));
    await tester.tap(find.byTooltip('Show Password'));
    await tester.pump();
    unawaited(
      showDialog<void>(
        context: tester.element(find.byType(SecretText)),
        builder: (_) => const Dialog(child: Text('over it')),
      ),
    );
    await tester.pumpAndSettle();
    late.complete(_secret);
    await tester.pumpAndSettle();
    expect(_seen, findsNothing);
  });

  testWidgets('the words of its button and a menu over it leave it seen', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: MenuArea(
              items: () => [ShellMenuItem(label: 'Rename', onPressed: () {})],
              child: const SecretText(id: 'a', name: 'Password', fetch: _fetch),
            ),
          ),
        ),
      ),
    );
    await _press(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byTooltip('Hide Password')));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Hide Password'), findsOneWidget);
    expect(_seen, findsOneWidget);
    await tester.tapAt(tester.getCenter(_seen), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget);
    expect(_seen, findsOneWidget);
  });

  testWidgets('a wait is said, and ends with the same button', (tester) async {
    final late = Completer<String?>();
    await tester.pumpWidget(_row(() => late.future));
    await tester.tap(find.byTooltip('Show Password'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('One moment…'), findsNothing, reason: 'not yet');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('One moment…'), findsOneWidget);
    await _press(tester, 'Hide');
    expect(_dots, findsOneWidget);
    late.complete(_secret);
    await tester.pumpAndSettle();
    expect(_seen, findsNothing, reason: 'nobody waits for it any more');
  });

  testWidgets('what comes after the row is gone or is another\'s is dropped', (
    tester,
  ) async {
    final late = [Completer<String?>(), Completer<String?>()];
    await tester.pumpWidget(_row(() => late[0].future));
    await _press(tester);
    await tester.pumpWidget(_row(() => late[1].future, id: 'b'));
    late[0].complete(_secret);
    await tester.pumpAndSettle();
    expect([_dots, _seen], [findsOneWidget, findsNothing]);
    await _press(tester);
    await tester.pumpWidget(const SizedBox());
    late[1].complete(_secret);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a secret that is not to be had, and one that fails', (
    tester,
  ) async {
    await tester.pumpWidget(_row(() async => null));
    await _press(tester);
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Not available now'), findsOneWidget);

    await tester.pumpWidget(
      _row(() async => throw StateError('no $_secret'), id: 'b'),
    );
    expect(find.text('Not available now'), findsNothing);
    await _press(tester);
    expect(find.text('This did not work. Try again.'), findsOneWidget);
    final told = '${tester.takeException()}';
    expect(told, contains('StateError'));
    expect(told, isNot(contains('hunter2')));
  });

  testWidgets('a long one is whole, in lines, in a narrow place and in large '
      'text', (tester) async {
    setSize(tester, 400);
    final long = 'aB3-' * 40;
    await tester.pumpWidget(_row(() async => long, width: 240));
    await _press(tester);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(SecretText)).width, 240);
    expect(tester.getSize(_seen).height, greaterThan(100));

    Widget picture(double scale, [String? words]) => MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: Material(
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 240,
              child: SecretPicture(
                SecretHold(words ?? long),
                name: 'Password',
                style: const TextStyle(fontSize: 14),
                line: Colors.black,
                ground: Colors.grey,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(picture(1, 'four words of it ' * 10));
    expect(tester.getSize(_seen).height, greaterThan(100), reason: 'spaces');
    await tester.pumpWidget(picture(1));
    final one = tester.getSize(_seen);
    await tester.pumpWidget(picture(2));
    expect(tester.getSize(_seen).height, greaterThan(one.height * 3));
  });
}
