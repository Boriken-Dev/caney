// What is copied or cut from a field that shows a secret: `SecretField` and its menu, over the stand-in for a desktop's clipboard.
@TestOn('vm')
library;

import 'dart:ui' show SemanticsAction;

import 'package:caney/secret.dart';
import 'package:caney/sign_in.dart';
import 'package:caney/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_support.dart';

const _secret = 'hunter2 zebra';
const _desktops = {
  TargetPlatform.windows,
  TargetPlatform.linux,
  TargetPlatform.macOS,
};
const _phones = {TargetPlatform.android, TargetPlatform.iOS};

final _windows = TargetPlatformVariant.only(TargetPlatform.windows);

// A SecretField around the field [build] makes with its menu.
Widget _around(
  Widget Function(EditableTextContextMenuBuilder menu) build, {
  Duration? clearAfter = const Duration(seconds: 30),
}) => SecretField(
  clearAfter: clearAfter,
  builder: (context, menu) => build(menu),
);

void main() {
  late TestDesktopFiles files;

  // What Flutter's own copy put on the clipboard, or gave to another program.
  late List<String> plain;

  setUp(() {
    plain = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          switch (call.method) {
            case 'Clipboard.setData':
              plain.add((call.arguments as Map)['text'] as String);
            case 'Clipboard.hasStrings':
              return {'value': true};
            case 'Share.invoke' || 'LookUp.invoke' || 'SearchWeb.invoke':
              plain.add('${call.arguments}');
          }
          return null;
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );

  void use() {
    files = TestDesktopFiles();
    addTearDown(files.dispose);
  }

  String? there() => files.written?.text?.value;

  Future<TextEditingController> show(
    WidgetTester tester, {
    bool obscured = false,
    bool readOnly = false,
    Duration? clearAfter = const Duration(seconds: 30),
    Widget Function(Widget field)? around,
    Widget Function(Widget field, EditableTextContextMenuBuilder menu)? inside,
    EditableTextContextMenuBuilder Function(
      EditableTextContextMenuBuilder ours,
    )?
    menuOf,
    bool systemMenu = false,
  }) async {
    final text = TextEditingController(text: _secret);
    addTearDown(text.dispose);
    final field = _around(clearAfter: clearAfter, (menu) {
      final textField = TextField(
        controller: text,
        autofocus: true,
        obscureText: obscured,
        readOnly: readOnly,
        contextMenuBuilder: menuOf?.call(menu) ?? menu,
        decoration: InputDecoration(
          labelText: 'Password',
          suffixIcon: IconButton(
            tooltip: 'Show',
            icon: const Icon(Icons.visibility),
            onPressed: () {},
          ),
        ),
      );
      return inside?.call(textField, menu) ?? textField;
    });
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(supportsShowingSystemContextMenu: systemMenu),
          child: child!,
        ),
        home: Material(child: Center(child: around?.call(field) ?? field)),
      ),
    );
    await tester.pumpAndSettle();
    return text;
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    LogicalKeyboardKey? held,
  }) async {
    final apple = const {
      TargetPlatform.macOS,
      TargetPlatform.iOS,
    }.contains(defaultTargetPlatform);
    final hold =
        held ?? (apple ? LogicalKeyboardKey.meta : LogicalKeyboardKey.control);
    await tester.sendKeyDownEvent(hold);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(hold);
    await tester.pumpAndSettle();
  }

  void select(TextEditingController text, int start, int end) =>
      text.selection = TextSelection(baseOffset: start, extentOffset: end);

  Future<void> rightClick(WidgetTester tester, [Finder? on]) async {
    await tester.tap(
      on ?? find.byType(EditableText),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
  }

  // [text] is there marked private, by no other way, and goes as its time is up.
  Future<void> expectSecret(WidgetTester tester, String text) async {
    expect(plain, isEmpty);
    expect([there(), files.written?.isPrivate], [text, true]);
    await tester.pump(const Duration(seconds: 28));
    expect(there(), text);
    await tester.pump(const Duration(seconds: 2));
    expect(files.written, isNull);
    await tester.pumpAndSettle();
  }

  group('by keys', () {
    testWidgets('all of it or a part is copied as a secret', (tester) async {
      use();
      final text = await show(tester);
      await press(tester, LogicalKeyboardKey.keyA);
      await press(tester, LogicalKeyboardKey.keyC);
      await expectSecret(tester, _secret);
      select(text, 0, 7);
      await tester.pump();
      await press(tester, LogicalKeyboardKey.keyC);
      await expectSecret(tester, 'hunter2');
      expect(text.text, _secret);
    }, variant: const TargetPlatformVariant(_desktops));

    testWidgets('a cut takes it out of the field', (tester) async {
      use();
      final text = await show(tester);
      select(text, 7, 0);
      await tester.pump();
      await press(tester, LogicalKeyboardKey.keyX);
      expect(text.text, ' zebra');
      expect(text.selection, const TextSelection.collapsed(offset: 0));
      await expectSecret(tester, 'hunter2');
    }, variant: const TargetPlatformVariant(_desktops));

    testWidgets(
      'Ctrl+Insert copies and Shift+Delete cuts',
      (tester) async {
        use();
        final text = await show(tester);
        await press(tester, LogicalKeyboardKey.keyA);
        await press(tester, LogicalKeyboardKey.insert);
        await expectSecret(tester, _secret);
        await press(
          tester,
          LogicalKeyboardKey.delete,
          held: LogicalKeyboardKey.shift,
        );
        expect(text.text, isEmpty);
        await expectSecret(tester, _secret);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.linux,
      }),
    );
  });

  testWidgets('with no time it stays', (tester) async {
    use();
    await show(tester, clearAfter: null);
    await press(tester, LogicalKeyboardKey.keyA);
    await press(tester, LogicalKeyboardKey.keyC);
    await tester.pump(const Duration(hours: 1));
    expect([there(), files.written?.isPrivate], [_secret, true]);
    expect(plain, isEmpty);
  }, variant: _windows);

  testWidgets('a cut the clipboard refuses leaves the text', (tester) async {
    use();
    final text = await show(tester);
    files.clipboardHeld = true;
    await press(tester, LogicalKeyboardKey.keyA);
    await press(tester, LogicalKeyboardKey.keyX);
    expect(text.text, _secret);
    expect(plain, isEmpty);
  }, variant: _windows);

  testWidgets('a cut takes nothing before the copy is there, nor from a text '
      'that is another by then', (tester) async {
    use();
    final text = await show(tester);
    select(text, 0, 7);
    await tester.pump();
    Actions.invoke(
      tester.element(find.byType(EditableText)),
      const CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
    );
    expect(text.text, _secret);
    text.text = 'another';
    await tester.pumpAndSettle();
    expect(text.text, 'another');
    await expectSecret(tester, 'hunter2');
  }, variant: _windows);

  testWidgets('a field that is only read is copied and not cut', (
    tester,
  ) async {
    use();
    final text = await show(tester, readOnly: true);
    await press(tester, LogicalKeyboardKey.keyA);
    await press(tester, LogicalKeyboardKey.keyX);
    expect([text.text, there()], [_secret, null]);
    await press(tester, LogicalKeyboardKey.keyC);
    await expectSecret(tester, _secret);
  }, variant: _windows);

  testWidgets('dots are not copied, nor is nothing', (tester) async {
    use();
    var text = await show(tester, obscured: true);
    await press(tester, LogicalKeyboardKey.keyA);
    await press(tester, LogicalKeyboardKey.keyC);
    await press(tester, LogicalKeyboardKey.keyX);
    await rightClick(tester);
    expect(find.text('Copy'), findsNothing);
    expect(find.text('Cut'), findsNothing);
    expect([text.text, there()], [_secret, null]);
    text = await show(tester);
    select(text, 3, 3);
    await tester.pump();
    await press(tester, LogicalKeyboardKey.keyC);
    await press(tester, LogicalKeyboardKey.keyX);
    expect([text.text, there()], [_secret, null]);
    expect(plain, isEmpty);
  }, variant: _windows);

  group('the menu', () {
    for (final hidden in [false, true]) {
      testWidgets('keeps the iOS system menu when hidden is $hidden', (
        tester,
      ) async {
        final text = await show(tester, obscured: hidden, systemMenu: true);
        final field = tester.state<EditableTextState>(
          find.byType(EditableText),
        );
        expect(SystemContextMenu.isSupportedByField(field), isTrue);
        // The system offers "Select all" with nothing selected alone, and copy and cut with something.
        for (final (end, items) in [
          (
            0,
            [
              isA<IOSSystemContextMenuItemPaste>(),
              isA<IOSSystemContextMenuItemSelectAll>(),
            ],
          ),
          (7, [isA<IOSSystemContextMenuItemPaste>()]),
        ]) {
          select(text, 0, end);
          await tester.pumpAndSettle();
          field.showToolbar();
          await tester.pumpAndSettle();
          final menu = tester.widget<SystemContextMenu>(
            find.byType(SystemContextMenu),
          );
          expect(menu.items, items);
          field.hideToolbar();
          await tester.pumpAndSettle();
        }
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }

    testWidgets('an app\'s own menu may wrap the supplied one', (tester) async {
      use();
      final text = await show(
        tester,
        menuOf: (ours) =>
            (context, field) => Stack(
              children: [
                Builder(builder: (context) => ours(context, field)),
                const Text('Generate'),
              ],
            ),
      );
      select(text, 0, _secret.length);
      await tester.pump();
      await rightClick(tester);
      expect(find.text('Generate'), findsOne);
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      await expectSecret(tester, there()!);
      expect(tester.takeException(), isNull);
    }, variant: _windows);

    testWidgets('one that never asks for the supplied one is reported as it '
        'opens', (tester) async {
      use();
      var supplied = true;
      final text = await show(
        tester,
        menuOf: (ours) =>
            (context, field) => supplied
            ? ours(context, field)
            : AdaptiveTextSelectionToolbar.editableText(
                editableTextState: field,
              ),
      );
      expect(tester.takeException(), isNull);
      select(text, 0, _secret.length);
      await tester.pump();
      final field = tester.state<EditableTextState>(find.byType(EditableText));
      expect(field.showToolbar(), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOne);
      field.hideToolbar();
      await tester.pumpAndSettle();
      supplied = false;
      expect(field.showToolbar(), isTrue);
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isA<FlutterError>().having(
          (it) => it.message,
          'message',
          contains('contextMenuBuilder: menu'),
        ),
      );
      expect(find.text('Copy'), findsNothing);
    }, variant: _windows);

    testWidgets('copies and cuts it as a secret', (tester) async {
      use();
      final text = await show(tester);
      select(text, 0, _secret.length);
      await tester.pump();
      await rightClick(tester);
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsNothing);
      expect(text.text, _secret);
      final copied = there()!;
      await expectSecret(tester, copied);
      select(text, 0, _secret.length);
      await tester.pump();
      await rightClick(tester);
      await tester.tap(find.text('Cut'));
      await tester.pumpAndSettle();
      expect(find.text('Cut'), findsNothing);
      final cut = there()!;
      expect(text.text, _secret.replaceFirst(cut, ''));
      await expectSecret(tester, cut);
    }, variant: const TargetPlatformVariant(_desktops));

    testWidgets('of a held finger has what stays in the field alone', (
      tester,
    ) async {
      // No stand-in: a phone's clipboard takes no private mark.
      final text = await show(tester);
      await tester.longPress(find.byType(EditableText));
      await tester.pumpAndSettle();
      select(text, 0, 7);
      tester.state<EditableTextState>(find.byType(EditableText)).showToolbar();
      await tester.pumpAndSettle();
      expect(find.text('Paste'), findsOne);
      for (final other in [
        'Copy',
        'Cut',
        'Share',
        'Share...',
        'Look Up',
        'Search Web',
      ]) {
        expect(find.text(other), findsNothing, reason: other);
      }
    }, variant: const TargetPlatformVariant(_phones));

    testWidgets('the stock one is refused before the field takes the focus', (
      tester,
    ) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(child: _around((_) => TextField(focusNode: focus))),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isA<FlutterError>().having(
          (it) => it.message,
          'message',
          contains('contextMenuBuilder: menu'),
        ),
      );
      expect(find.byType(EditableText), findsNothing);
    }, variant: _windows);

    testWidgets('legacy controls are refused as the field takes focus', (
      tester,
    ) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: _around(
              (menu) => TextField(
                focusNode: focus,
                selectionControls: materialTextSelectionControls,
                contextMenuBuilder: menu,
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      focus.requestFocus();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isA<FlutterError>());
      expect(focus.hasFocus, isFalse);
      expect(plain, isEmpty);
    }, variant: _windows);
  });

  testWidgets('on a phone keys put it nowhere, and a cut leaves it', (
    tester,
  ) async {
    final text = await show(tester);
    select(text, 0, _secret.length);
    await tester.pump();
    await press(tester, LogicalKeyboardKey.keyC);
    await press(tester, LogicalKeyboardKey.keyX);
    expect([text.text, plain], [_secret, <String>[]]);
  }, variant: const TargetPlatformVariant(_phones));

  group('a screen reader', () {
    for (final (name, between)
        in <(String, Widget Function(Widget, EditableTextContextMenuBuilder))>[
          ('a container', (it, _) => Semantics(container: true, child: it)),
          (
            'two fields',
            (it, menu) => Column(
              children: [
                it,
                TextField(contextMenuBuilder: menu),
              ],
            ),
          ),
          (
            'actions',
            (it, _) => Actions(
              actions: {CopySelectionTextIntent: _PassCopy()},
              child: it,
            ),
          ),
        ]) {
      testWidgets('is refused with $name for its field', (tester) async {
        final semantics = tester.ensureSemantics();
        await show(tester, inside: between);
        expect(
          tester.takeException(),
          isA<FlutterError>().having(
            (it) => it.message,
            'message',
            contains('the field itself'),
          ),
        );
        expect(find.byType(EditableText), findsNothing);
        expect(plain, isEmpty);
        semantics.dispose();
      }, variant: _windows);
    }

    testWidgets('copies it as a secret from a field with every decoration', (
      tester,
    ) async {
      use();
      final semantics = tester.ensureSemantics();
      final text = TextEditingController(text: _secret);
      addTearDown(text.dispose);
      for (final lines in [1, 3]) {
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            home: Material(
              child: _around(
                (menu) => TextField(
                  controller: text,
                  autofocus: true,
                  maxLength: 40,
                  maxLines: lines,
                  contextMenuBuilder: menu,
                  decoration: const InputDecoration(
                    labelText: 'Password',
                    helperText: 'help',
                    errorText: 'wrong',
                    prefixText: 'a',
                    suffixText: 'b',
                    icon: Icon(Icons.key),
                    prefixIcon: Icon(Icons.lock),
                    suffixIcon: Icon(Icons.visibility),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        select(text, 0, 7);
        await tester.pumpAndSettle();
        tester.semantics.performAction(
          find.semantics.byAction(SemanticsAction.copy),
          SemanticsAction.copy,
        );
        await tester.pumpAndSettle();
        await expectSecret(tester, 'hunter2');
      }
      semantics.dispose();
    }, variant: _windows);

    testWidgets('copies it as a secret from a form field with an error', (
      tester,
    ) async {
      use();
      final semantics = tester.ensureSemantics();
      final text = TextEditingController(text: _secret);
      addTearDown(text.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Form(
              child: _around(
                (menu) => TextFormField(
                  controller: text,
                  autofocus: true,
                  autovalidateMode: AutovalidateMode.always,
                  validator: (_) => 'wrong',
                  contextMenuBuilder: menu,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      select(text, 0, 7);
      await tester.pumpAndSettle();
      tester.semantics.performAction(
        find.semantics.byAction(SemanticsAction.copy),
        SemanticsAction.copy,
      );
      await tester.pumpAndSettle();
      await expectSecret(tester, 'hunter2');
      semantics.dispose();
    }, variant: _windows);

    testWidgets(
      'on a phone the field keeps its label and refuses copy and cut',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final text = await show(
          tester,
          around: (field) => Semantics(
            label: 'Account secret',
            hint: 'Use your password',
            child: field,
          ),
        );
        select(text, 0, 7);
        await tester.pumpAndSettle();
        final field = tester.getSemantics(find.byType(EditableText));
        expect(field.label, contains('Account secret'));
        expect(field.hint, 'Use your password');
        expect(field.value, _secret);
        expect(
          field,
          isSemantics(
            isTextField: true,
            isFocused: true,
            hasTapAction: true,
            hasPasteAction: true,
            hasCopyAction: true,
            hasCutAction: true,
          ),
        );
        for (final action in [SemanticsAction.copy, SemanticsAction.cut]) {
          tester.semantics.performAction(
            find.semantics.byAction(action),
            action,
          );
          await tester.pumpAndSettle();
          expect(text.text, _secret);
          expect(plain, isEmpty);
        }
        // What else a screen reader does with a text is done still.
        tester.semantics.performAction(
          find.semantics.byAction(SemanticsAction.setSelection),
          SemanticsAction.setSelection,
          args: <String, int>{'base': 8, 'extent': 13},
        );
        await tester.pumpAndSettle();
        expect(text.selection.textInside(text.text), 'zebra');
        tester.semantics.performAction(
          find.semantics.byAction(
            SemanticsAction.moveCursorBackwardByCharacter,
          ),
          SemanticsAction.moveCursorBackwardByCharacter,
          args: false,
        );
        await tester.pumpAndSettle();
        expect(text.selection, const TextSelection.collapsed(offset: 12));
        semantics.dispose();
      },
      variant: const TargetPlatformVariant(_phones),
    );

    for (final (where, around) in <(String, Widget Function(Widget)?)>[
      ('in a page', null),
      (
        'beside others',
        (field) => Semantics(
          explicitChildNodes: true,
          child: Column(children: [const Text('above'), field]),
        ),
      ),
      ('in one node', (field) => MergeSemantics(child: field)),
      ('in a container', (field) => Semantics(container: true, child: field)),
      (
        'under an identifier',
        (field) => Semantics(identifier: 'id', child: field),
      ),
      ('in a form', (field) => Form(child: field)),
      ('in a list', (field) => ListView(children: [field])),
      (
        'beside another secret field',
        (field) => Column(
          children: [
            field,
            _around((menu) => TextField(contextMenuBuilder: menu)),
          ],
        ),
      ),
      (
        'in a padding, a tooltip and an autofill group',
        (field) => AutofillGroup(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Tooltip(message: 'Yours', child: field),
          ),
        ),
      ),
      (
        'under an app\'s own actions',
        (field) => Actions(
          actions: {CopySelectionTextIntent: _PassCopy()},
          child: field,
        ),
      ),
    ]) {
      testWidgets('copies and cuts it as a secret, $where', (tester) async {
        use();
        final semantics = tester.ensureSemantics();
        final text = await show(tester, around: around);
        for (final (action, end, left) in [
          (SemanticsAction.copy, 7, _secret),
          (SemanticsAction.copy, 4, _secret),
          (SemanticsAction.cut, 7, ' zebra'),
        ]) {
          select(text, 0, end);
          await tester.pumpAndSettle();
          tester.semantics.performAction(
            find.semantics.byAction(action),
            action,
          );
          await tester.pumpAndSettle();
          expect(text.text, left);
          await expectSecret(tester, _secret.substring(0, end));
        }
        semantics.dispose();
      }, variant: _windows);
    }

    testWidgets('finds one field and its button', (tester) async {
      final semantics = tester.ensureSemantics();
      await show(tester);
      final field = tester.getSemantics(find.byType(EditableText));
      expect([field.label, field.value], ['Password', _secret]);
      expect(find.semantics.byLabel('Password'), findsOne);
      expect(tester.getSemantics(find.byType(IconButton)).tooltip, 'Show');
      semantics.dispose();
    });
  });

  testWidgets('the stock menu of a form field is reported as it opens', (
    tester,
  ) async {
    final text = TextEditingController(text: _secret);
    addTearDown(text.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: _around(
            (_) => TextFormField(controller: text, autofocus: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    select(text, 0, 7);
    await tester.pump();
    await rightClick(tester);
    expect(tester.takeException(), isA<FlutterError>());
    expect(find.text('Copy'), findsNothing);
  }, variant: _windows);

  group('the sign-in screen', () {
    Future<void> open(WidgetTester tester, SignInMethod method) => pumpSignIn(
      tester,
      methods: [method],
      callbacks: SignInCallbacks(
        password: (_, _) => const SignInRefused('no'),
        totp: (_, _) => const SignInRefused('no'),
        recoveryCode: (_, _) => const SignInRefused('no'),
      ),
    );

    for (final startAgain in [false, true]) {
      testWidgets(
        '${startAgain ? 'start again' : 'a same-frame refusal'} keeps the Android input connection and clears undo',
        (tester) async {
          var restarted = false;
          await pumpSignIn(
            tester,
            methods: [passwordMethod],
            step: const SignInStep.next(account: 'ana'),
            callbacks: SignInCallbacks(
              password: (_, _) => const SignInRefused('no'),
              startAgain: () => restarted = true,
            ),
          );
          final field = secretField(SignInMethodKind.password);
          await type(tester, field, 'hunter2');
          const undoDelay = Duration(milliseconds: 600);
          await tester.pump(undoDelay);
          final editable = find.descendant(
            of: field,
            matching: find.byType(EditableText),
          );
          final before = tester.state<EditableTextState>(editable);
          final id = before.autofillId;
          final input = tester.testTextInput;
          expect(input.hasAnyClients, isTrue);
          expect(input.isVisible, isTrue);
          input.log.clear();
          await tester.tap(
            startAgain
                ? find.byKey(const ValueKey('sign-in-start-again'))
                : submitButton(),
          );
          await tester.pumpAndSettle();
          expect(restarted, startAgain);
          final after = tester.state<EditableTextState>(editable);
          expect(after.widget.focusNode.hasFocus, isTrue);
          expect(input.hasAnyClients, isTrue);
          expect(input.isVisible, isTrue);
          expect(
            input.log.map((call) => call.method),
            isNot(contains('TextInput.clearClient')),
          );
          expect(after.autofillId, id);
          expect(after.textEditingValue.text, isEmpty);
          await tester.pump(undoDelay);
          await press(tester, LogicalKeyboardKey.keyZ);
          expect(after.textEditingValue.text, isEmpty);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.android),
      );
    }

    testWidgets('undo cannot bring a refused password back', (tester) async {
      await open(tester, passwordMethod);
      final field = secretField(SignInMethodKind.password);
      await type(tester, accountField(), 'ana');
      await type(tester, field, 'hunter2');
      final undoDelay = const Duration(milliseconds: 600);
      await tester.pump(undoDelay);
      await tester.tap(submitButton());
      await tester.pumpAndSettle();
      final text = tester.widget<TextField>(field).controller!;
      expect(text.text, isEmpty);
      await tester.pump(undoDelay);
      await press(tester, LogicalKeyboardKey.keyZ);
      expect(text.text, isEmpty);
    }, variant: _windows);

    testWidgets('copies a revealed password as a secret, and no dots', (
      tester,
    ) async {
      use();
      await open(tester, passwordMethod);
      final field = secretField(SignInMethodKind.password);
      await type(tester, field, 'hunter2');
      await press(tester, LogicalKeyboardKey.keyA);
      await press(tester, LogicalKeyboardKey.keyC);
      expect([there(), plain], [null, <String>[]]);
      await tester.tap(find.byKey(const ValueKey('sign-in-show-password')));
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.keyA);
      await press(tester, LogicalKeyboardKey.keyC);
      await expectSecret(tester, 'hunter2');
      await rightClick(tester, field);
      await tester.tap(find.text('Cut'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      await expectSecret(tester, 'hunter2');
    }, variant: _windows);

    for (final method in [totpMethod, recoveryMethod]) {
      testWidgets('copies a ${method.label} as a secret', (tester) async {
        use();
        await open(tester, method);
        await type(tester, secretField(method.kind), '123456');
        await press(tester, LogicalKeyboardKey.keyA);
        await press(tester, LogicalKeyboardKey.keyC);
        await expectSecret(tester, '123456');
      }, variant: _windows);
    }

    testWidgets('copies the account as any text', (tester) async {
      use();
      await open(tester, passwordMethod);
      await type(tester, accountField(), 'ana');
      await press(tester, LogicalKeyboardKey.keyA);
      await press(tester, LogicalKeyboardKey.keyC);
      expect(plain, ['ana']);
      expect(there(), isNull);
    }, variant: _windows);
  });
}

class _PassCopy extends Action<CopySelectionTextIntent> {
  @override
  Object? invoke(CopySelectionTextIntent intent) =>
      callingAction?.invoke(intent);
}
