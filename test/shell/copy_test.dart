import 'dart:async';

import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'text_clipboard_io.dart'
    if (dart.library.js_interop) 'text_clipboard_web.dart';

/// The field that shows a text to be copied by hand: its text, what of it is selected, and whether the keys are there.
(String, String, bool) _byHand(WidgetTester tester) {
  final field = tester.widget<EditableText>(find.byType(EditableText));
  final value = field.controller.value;
  return (
    value.text,
    value.selection.textInside(value.text),
    field.focusNode.hasFocus,
  );
}

/// Settles after a copy that was refused. A browser's copy command borrows the page's focus, which the engine tells
/// Flutter outside the test's clock: what Flutter schedules for it there runs first, or no focus moves again.
Future<void> _settleRefusal(WidgetTester tester) async {
  await tester.runAsync(() async {});
  await tester.pumpAndSettle();
}

void main() {
  final copied = <Object?>[];
  var refuses = false;
  Completer<void>? waits;

  setUp(() {
    copied.clear();
    refuses = false;
    waits = null;
    standForTheBrowsers((text) {
      if (refuses) throw StateError('refused');
      copied.add(text);
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method != 'Clipboard.setData') return null;
          await waits?.future;
          if (refuses) throw PlatformException(code: 'refused');
          copied.add((call.arguments as Map)['text']);
          return null;
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );

  Widget app(Widget child, {ShellNotices? notices}) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: notices == null
            ? child
            : ShellNoticesScope(
                notices: notices,
                child: Column(
                  children: [
                    child,
                    NoticeView(notices: notices),
                  ],
                ),
              ),
      ),
    ),
  );

  Finder button() => find.byType(IconButton);

  testWidgets('a press copies, says so to everybody and stops saying it', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final told = <bool>[];
    await tester.pumpWidget(app(CopyButton('one two', onCopied: told.add)));
    expect(
      tester.getSemantics(button()),
      isSemantics(label: 'Copy', isButton: true, isLiveRegion: false),
    );
    await tester.tap(button());
    await tester.pump();
    expect(copied, ['one two']);
    expect(told, [true]);
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(
      tester.getSemantics(button()),
      isSemantics(label: 'Copied', isLiveRegion: true),
    );
    expect(find.byType(ShellDialog), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byIcon(Icons.copy), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('where it is refused the text stays on screen, selected', (
    tester,
  ) async {
    refuses = true;
    final told = <bool>[];
    await tester.pumpWidget(
      app(CopyButton('one two\nthree', onCopied: told.add)),
    );
    await tester.tap(button());
    await _settleRefusal(tester);
    expect(told, [false]);
    expect(find.text('Not copied'), findsOneWidget);
    expect(find.text(const ShellWords().copyRefused), findsOneWidget);
    expect(_byHand(tester), ('one two\nthree', 'one two\nthree', true));
    expect(find.byIcon(Icons.check), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(EditableText), findsNothing);
  });

  testWidgets('a button with words says it in its words', (tester) async {
    await tester.pumpWidget(
      app(const CopyButton('code', label: 'Copy the code')),
    );
    await tester.tap(find.text('Copy the code'));
    await tester.pump();
    expect(copied, ['code']);
    expect(find.text('Copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Copy the code'), findsOneWidget);
  });

  testWidgets('what it says is said no longer of another text', (tester) async {
    await tester.pumpWidget(app(const CopyButton('one')));
    await tester.tap(button());
    await tester.pump();
    await tester.pumpWidget(app(const CopyButton('two')));
    expect(find.byIcon(Icons.check), findsNothing);
  });

  testWidgets('it is told although the button has gone', (tester) async {
    refuses = true;
    waits = Completer();
    var there = true;
    late StateSetter set;
    await tester.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return there ? const CopyButton('kept') : const SizedBox();
          },
        ),
      ),
    );
    await tester.tap(button());
    set(() => there = false);
    await tester.pump();
    waits!.complete();
    await tester.pumpAndSettle();
    expect(_byHand(tester), ('kept', 'kept', true));
    // The stand-in for a browser's clipboard answers at once.
  }, skip: kIsWeb);

  testWidgets('a text shown to be copied is selected where it is when the copy '
      'is refused', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(app(const CopyableText('ABCD-1234')));
    expect(find.text('ABCD-1234'), findsOneWidget);
    await tester.tap(button());
    await tester.pump();
    expect(copied, ['ABCD-1234']);
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));

    refuses = true;
    await tester.tap(button());
    await _settleRefusal(tester);
    expect(find.byType(ShellDialog), findsNothing);
    expect(find.text('Not copied'), findsNothing);
    expect(_byHand(tester), ('ABCD-1234', 'ABCD-1234', true));
    final words = find.text(const ShellWords().copyRefused);
    expect(tester.getSemantics(words), isSemantics(isLiveRegion: true));

    refuses = false;
    await tester.tap(button());
    await tester.pumpAndSettle();
    expect(words, findsNothing);
    semantics.dispose();
  });

  testWidgets('a text shown to be copied forgets a refusal with its text', (
    tester,
  ) async {
    refuses = true;
    await tester.pumpWidget(app(const CopyableText('old')));
    await tester.tap(button());
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(const CopyableText('new')));
    expect(find.text('new'), findsOneWidget);
    expect(find.text(const ShellWords().copyRefused), findsNothing);
  });

  testWidgets('copyAndSay says it in a notice that never holds the text', (
    tester,
  ) async {
    final notices = ShellNotices();
    addTearDown(notices.dispose);
    final answers = <bool>[];
    Widget menu(String? done) => app(
      notices: notices,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => answers.add(
            await copyAndSay(context, 'https://example.org/a', done: done),
          ),
          child: const Text('Copy the link'),
        ),
      ),
    );
    await tester.pumpWidget(menu(null));
    await tester.tap(find.text('Copy the link'));
    await tester.pump();
    expect(copied, ['https://example.org/a']);
    expect(answers, [true]);
    expect(find.text('Copied'), findsOneWidget);
    await tester.pumpWidget(menu('The link is copied'));
    await tester.tap(find.text('Copy the link'));
    await tester.pumpAndSettle();
    expect(find.text('The link is copied'), findsOneWidget);

    refuses = true;
    await tester.tap(find.text('Copy the link'));
    await tester.pumpAndSettle();
    expect(answers.last, isFalse);
    expect(_byHand(tester).$2, 'https://example.org/a');
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    notices.dismiss();
    await tester.pumpAndSettle();
  });

  testWidgets('its words are the app\'s', (tester) async {
    refuses = true;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            ShellWordsScope(words: AppWords('es').shell, child: child!),
        home: const Scaffold(body: CopyButton('x')),
      ),
    );
    final semantics = tester.ensureSemantics();
    expect(tester.getSemantics(button()), isSemantics(label: 'Copiar'));
    await tester.tap(button());
    await tester.pumpAndSettle();
    expect(find.text('No se copió'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a remote presses it, and it takes text at twice its size from '
      'right to left', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => ShellReachScope(
          reach: const ShellReach(steering: Steering.arrows),
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: child!,
            ),
          ),
        ),
        home: const Scaffold(
          body: SizedBox(
            width: 200,
            child: Column(
              children: [
                CopyableText('a value that is longer than its room is wide'),
                CopyButton('x', label: 'Copy what is here', autofocus: true),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(copied, ['x']);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
  });
}
