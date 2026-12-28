// A key alone, a name alone, and further fields of the app's, on the screen and in the flow.

import 'package:caney/appearance.dart';
import 'package:caney/sign_in.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_support.dart';

const _key = SignInMethod(SignInMethodKind.accessKey, 'Access key');
const _name = SignInMethod(SignInMethodKind.account, 'Name only');

Finder _field(String id) => find.byKey(ValueKey('sign-in-field-$id'));

TextField _drawn(WidgetTester tester, Finder finder) =>
    tester.widget<TextField>(finder);

bool _enabled(WidgetTester tester) =>
    tester.widget<FilledButton>(submitButton()).onPressed != null;

Future<void> _pump(
  WidgetTester tester, {
  required List<SignInMethod> methods,
  required SignInCallbacks callbacks,
  List<SignInField> fields = const [],
  SignInStep step = const SignInStep.first(),
  SignInStrings strings = const SignInStrings(),
  Size size = const Size(800, 900),
  double text = 1,
  TextDirection direction = TextDirection.ltr,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => Directionality(
        textDirection: direction,
        child: MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
      ),
      home: SignInScreen(
        methods: methods,
        callbacks: callbacks,
        brand: testBrand,
        strings: strings,
        step: step,
        fields: fields,
      ),
    ),
  );
}

void main() {
  for (final (first, next, show) in [
    (_key, passwordMethod, 'Show key'),
    (passwordMethod, _key, 'Show password'),
  ]) {
    testWidgets('a revealed ${first.kind.id} does not reveal the next step', (
      tester,
    ) async {
      await _pump(
        tester,
        methods: [first],
        callbacks: SignInCallbacks(
          accessKey: (_, _) => SignInNextStep([next]),
          password: (_, _) => SignInNextStep([next]),
        ),
      );
      if (first == passwordMethod) {
        await type(tester, accountField(), 'ana');
      }
      await type(tester, secretField(first.kind), 'secret');
      await tester.tap(find.byTooltip(show));
      await tester.tap(submitButton());
      await tester.pumpAndSettle();
      expect(_drawn(tester, secretField(next.kind)).obscureText, isTrue);
    });
  }

  testWidgets('start again hides the freshly cleared key', (tester) async {
    var again = 0;
    await _pump(
      tester,
      methods: const [_key],
      step: const SignInStep.next(account: 'ana'),
      callbacks: SignInCallbacks(
        accessKey: (_, _) => const SignedIn(),
        startAgain: () => again++,
      ),
    );
    await type(tester, secretField(_key.kind), 'secret');
    await tester.tap(find.byTooltip('Show key'));
    await tester.tap(find.text(const SignInStrings().startAgain));
    await tester.pumpAndSettle();
    expect(again, 1);
    final field = _drawn(tester, secretField(_key.kind));
    expect(field.controller!.text, isEmpty);
    expect(field.obscureText, isTrue);
  });

  testWidgets('replacing methods hides the new secret', (tester) async {
    final callbacks = SignInCallbacks(
      accessKey: (_, _) => const SignedIn(),
      password: (_, _) => const SignedIn(),
    );
    await _pump(tester, methods: const [_key], callbacks: callbacks);
    await tester.tap(find.byTooltip('Show key'));
    await tester.pump();
    await _pump(tester, methods: const [passwordMethod], callbacks: callbacks);
    expect(
      _drawn(tester, secretField(passwordMethod.kind)).obscureText,
      isTrue,
    );
  });

  testWidgets('a further offer in the flow hides the new password', (
    tester,
  ) async {
    final backend = _Keys(const SignInOffer(methods: ['access_key']))
      ..next = const SignInOffer(methods: ['password'], next: true);
    await tester.pumpWidget(
      MaterialApp(
        home: SignInFlow(backend: backend, brand: testBrand, onSignedIn: () {}),
      ),
    );
    await tester.pumpAndSettle();
    await type(tester, secretField(_key.kind), 'secret');
    await tester.tap(find.byTooltip('Show key'));
    await tester.tap(submitButton());
    await tester.pumpAndSettle();
    expect(
      _drawn(tester, secretField(passwordMethod.kind)).obscureText,
      isTrue,
    );
  });

  testWidgets(
    'Enter in a further field goes to the missing account or secret',
    (tester) async {
      await _pump(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
        fields: [SignInField(id: 'device', label: 'Device', onChanged: (_) {})],
      );
      final secret = secretField(passwordMethod.kind);
      for (final missing in [accountField(), secret]) {
        await type(tester, _field('device'), 'Kitchen');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(_drawn(tester, missing).focusNode!.hasPrimaryFocus, isTrue);
        await type(tester, missing, 'entered');
      }
    },
  );

  testWidgets('a key alone is one secret field, revealed by its button', (
    tester,
  ) async {
    final sent = <(String?, String)>[];
    await _pump(
      tester,
      methods: const [_key],
      callbacks: SignInCallbacks(
        accessKey: (account, key) {
          sent.add((account, key));
          return const SignInRefused('no');
        },
      ),
    );
    expect(accountField(), findsNothing);
    final field = secretField(SignInMethodKind.accessKey);
    expect(_drawn(tester, field).obscureText, isTrue);
    expect(_drawn(tester, field).autocorrect, isFalse);
    expect(_drawn(tester, field).enableSuggestions, isFalse);
    expect(_drawn(tester, field).decoration!.labelText, 'Access key');
    expect(_drawn(tester, field).autofillHints, [AutofillHints.password]);
    expect(_enabled(tester), isFalse);
    await type(tester, field, ' k 1 ');
    expect(_enabled(tester), isTrue);
    expect(find.bySemanticsLabel('Show key'), findsWidgets);
    await tester.tap(find.byTooltip('Show key'));
    await tester.pump();
    expect(_drawn(tester, field).obscureText, isFalse);
    expect(find.byTooltip('Hide key'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(sent, [(null, ' k 1 ')]);
    // Refused: the key is gone and the focus is back in its field.
    expect(_drawn(tester, field).controller!.text, isEmpty);
    expect(_drawn(tester, field).obscureText, isTrue);
    expect(_drawn(tester, field).focusNode!.hasFocus, isTrue);
    expect(find.text('no'), findsOneWidget);
  });

  testWidgets('a key revealed is hidden again for another method', (
    tester,
  ) async {
    await _pump(
      tester,
      methods: const [passwordMethod, _key],
      callbacks: SignInCallbacks(
        password: (_, _) => const SignedIn(),
        accessKey: (_, _) => const SignedIn(),
      ),
    );
    await tester.tap(find.byTooltip('Show password'));
    await tester.tap(tabFor(SignInMethodKind.accessKey));
    await tester.pump();
    expect(
      _drawn(tester, secretField(SignInMethodKind.accessKey)).obscureText,
      isTrue,
    );
  });

  testWidgets('a name alone is the account field alone', (tester) async {
    final sent = <String>[];
    await _pump(
      tester,
      methods: const [_name],
      callbacks: SignInCallbacks(
        account: (account) {
          sent.add(account);
          return const SignInRefused('no');
        },
      ),
    );
    expect(accountField(), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(_enabled(tester), isFalse);
    await type(tester, accountField(), ' ana ');
    expect(_enabled(tester), isTrue);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(sent, ['ana']);
    expect(_drawn(tester, accountField()).controller!.text, ' ana ');
    expect(_drawn(tester, accountField()).focusNode!.hasFocus, isTrue);
  });

  testWidgets('a name alone can lead to a further step', (tester) async {
    final sent = <(String, String)>[];
    await _pump(
      tester,
      methods: const [_name],
      callbacks: SignInCallbacks(
        account: (account) => const SignInNextStep([passwordMethod]),
        password: (account, secret) {
          sent.add((account, secret));
          return const SignedIn();
        },
      ),
    );
    await type(tester, accountField(), 'ana');
    await tester.tap(submitButton());
    await tester.pumpAndSettle();
    expect(find.text('Signing in as ana'), findsOneWidget);
    await type(tester, secretField(SignInMethodKind.password), 'pw');
    await tester.tap(submitButton());
    await tester.pumpAndSettle();
    expect(sent, [('ana', 'pw')]);
  });

  testWidgets('further fields have a first value, tell what was typed, and '
      'hold the button while one that may not be empty is', (tester) async {
    var device = 'Kitchen';
    var note = '';
    final sent = <String>[];
    await _pump(
      tester,
      methods: const [_key],
      fields: [
        SignInField(
          id: 'device',
          label: 'Device name',
          value: device,
          onChanged: (value) => device = value,
        ),
        SignInField(
          id: 'note',
          label: 'Note',
          optional: true,
          autofillHints: const [AutofillHints.nickname],
          onChanged: (value) => note = value,
        ),
      ],
      callbacks: SignInCallbacks(
        accessKey: (_, key) {
          sent.add('$key $device $note');
          return const SignInRefused('no');
        },
      ),
    );
    expect(_drawn(tester, _field('device')).controller!.text, 'Kitchen');
    expect(
      _drawn(tester, _field('device')).decoration!.labelText,
      'Device name',
    );
    // Nothing is told to a password manager of a field that says none.
    expect(_drawn(tester, _field('device')).autofillHints, isNull);
    expect(_drawn(tester, _field('note')).autofillHints, [
      AutofillHints.nickname,
    ]);
    // Below the key, above the button.
    expect(
      tester.getTopLeft(_field('device')).dy,
      greaterThan(
        tester.getTopLeft(secretField(SignInMethodKind.accessKey)).dy,
      ),
    );
    expect(
      tester.getTopLeft(submitButton()).dy,
      greaterThan(tester.getTopLeft(_field('note')).dy),
    );
    await type(tester, secretField(SignInMethodKind.accessKey), 'k');
    expect(_enabled(tester), isTrue);
    await type(tester, _field('device'), '  ');
    expect(_enabled(tester), isFalse);
    // Enter in the key, with a field still empty, goes to that field and sends nothing.
    await tester.showKeyboard(secretField(SignInMethodKind.accessKey));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    expect(_drawn(tester, _field('device')).focusNode!.hasFocus, isTrue);
    await type(tester, _field('device'), 'Hall');
    expect(device, 'Hall');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(sent, ['k Hall ']);
    // Refused: the key is cleared and the others stay.
    expect(_drawn(tester, _field('device')).controller!.text, 'Hall');
  });

  testWidgets('further fields are the first step\'s', (tester) async {
    await _pump(
      tester,
      methods: const [passwordMethod],
      step: const SignInStep.next(account: 'ana'),
      fields: [SignInField(id: 'device', label: 'Device', onChanged: (_) {})],
      callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
    );
    expect(_field('device'), findsNothing);
    await type(tester, secretField(SignInMethodKind.password), 'pw');
    expect(_enabled(tester), isTrue);
  });

  testWidgets('a first value that comes later takes the place of an untouched '
      'one, and of no other', (tester) async {
    Future<void> show(String first, String second) => _pump(
      tester,
      methods: const [_name],
      fields: [
        SignInField(id: 'a', label: 'A', value: first, onChanged: (_) {}),
        SignInField(id: 'b', label: 'B', value: second, onChanged: (_) {}),
      ],
      callbacks: SignInCallbacks(account: (_) => const SignedIn()),
    );
    await show('', 'one');
    await type(tester, _field('b'), 'typed');
    await show('Laptop', 'two');
    expect(_drawn(tester, _field('a')).controller!.text, 'Laptop');
    expect(_drawn(tester, _field('b')).controller!.text, 'typed');
  });

  testWidgets('Tab goes through the fields in order, and they are read with '
      'their names', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      methods: const [_key],
      fields: [
        SignInField(
          id: 'device',
          label: 'Device name',
          value: 'x',
          onChanged: (_) {},
        ),
      ],
      callbacks: SignInCallbacks(accessKey: (_, _) => const SignedIn()),
    );
    await type(tester, secretField(SignInMethodKind.accessKey), 'k');
    await tester.showKeyboard(secretField(SignInMethodKind.accessKey));
    await tester.pump();
    for (final _ in [0, 1]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(_drawn(tester, _field('device')).focusNode!.hasFocus, isTrue);
    expect(
      tester.getSemantics(
        find.descendant(
          of: _field('device'),
          matching: find.byType(EditableText),
        ),
      ),
      isSemantics(isTextField: true, label: 'Device name', value: 'x'),
    );
    expect(
      tester.getSemantics(
        find.descendant(
          of: secretField(SignInMethodKind.accessKey),
          matching: find.byType(EditableText),
        ),
      ),
      isSemantics(isTextField: true, isObscured: true),
    );
    semantics.dispose();
  });

  for (final (name, size, scale, direction) in [
    ('narrow', const Size(320, 640), 1.0, TextDirection.ltr),
    ('large text, right to left', const Size(360, 640), 2.0, TextDirection.rtl),
  ]) {
    testWidgets('fits ($name)', (tester) async {
      await _pump(
        tester,
        size: size,
        text: scale,
        direction: direction,
        methods: const [passwordMethod, _key, _name],
        fields: [
          SignInField(
            id: 'device',
            label: 'What this device is called among your others',
            onChanged: (_) {},
          ),
        ],
        callbacks: SignInCallbacks(
          password: (_, _) => const SignedIn(),
          accessKey: (_, _) => const SignedIn(),
          account: (_) => const SignedIn(),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(submitButton());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  test('the new words are caney\'s, in English and Spanish', () {
    final english = AppWords('en').signInStrings;
    const own = SignInStrings();
    for (final (words, mine) in [
      (english.accessKey, own.accessKey),
      (english.accountMethod, own.accountMethod),
      (english.showAccessKey, own.showAccessKey),
      (english.hideAccessKey, own.hideAccessKey),
      (
        english.refusal('failed', SignInMethodKind.accessKey),
        own.refusal('failed', SignInMethodKind.accessKey),
      ),
      (
        english.refusal('failed', SignInMethodKind.account),
        own.refusal('failed', SignInMethodKind.account),
      ),
    ]) {
      expect(words, mine);
    }
    final spanish = AppWords('es').signInStrings;
    expect(spanish.accessKey, 'Clave de acceso');
    expect(spanish.accountMethod, 'Solo el nombre');
    expect(spanish.showAccessKey, 'Mostrar clave');
    expect(spanish.hideAccessKey, 'Ocultar clave');
    expect(
      spanish.refusal('failed', SignInMethodKind.accessKey),
      'No se aceptó esa clave.',
    );
    expect(
      spanish.refusal('failed', SignInMethodKind.account),
      'No se aceptó esa cuenta.',
    );
  });

  testWidgets('the flow asks the backend for a key and a name, with the '
      'app\'s fields, and keeps what was typed in them', (tester) async {
    var device = '';
    final backend = _Keys(
      const SignInOffer(methods: ['access_key', 'account']),
    );
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: SignInFlow(
          backend: backend,
          brand: testBrand,
          onSignedIn: () {},
          labels: const {SignInMethodKind.accessKey: 'Token'},
          fields: [
            SignInField(
              id: 'device',
              label: 'Device',
              value: 'Hall',
              onChanged: (value) => device = value,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Token'), findsWidgets);
    expect(
      _drawn(
        tester,
        secretField(SignInMethodKind.accessKey),
      ).decoration!.labelText,
      'Token',
    );
    await type(tester, _field('device'), 'Attic');
    await type(tester, secretField(SignInMethodKind.accessKey), 'k');
    await tester.tap(submitButton());
    await tester.pumpAndSettle();
    expect(backend.calls, ['access_key']);
    expect(device, 'Attic');
    expect(find.text('That key was not accepted.'), findsOneWidget);
    await tester.tap(tabFor(SignInMethodKind.account));
    await tester.pumpAndSettle();
    await type(tester, accountField(), 'ana');
    await tester.tap(submitButton());
    await tester.pumpAndSettle();
    expect(backend.calls, ['access_key', 'account:ana']);
    expect(
      find.text('This way of signing in is not offered here.'),
      findsOneWidget,
    );
    // A screen that begins again has what was typed in the app's fields.
    await tester.tap(tabFor(SignInMethodKind.accessKey));
    await tester.pumpAndSettle();
    backend.more = true;
    await type(tester, secretField(SignInMethodKind.accessKey), 'k');
    await tester.tap(submitButton());
    await tester.pumpAndSettle();
    expect(_drawn(tester, _field('device')).controller!.text, 'Attic');
  });
}

/// Refuses a key, and then begins the sign-in again with one.
final class _Keys extends SignInBackend {
  _Keys(this.first);

  final SignInOffer first;
  final calls = <String>[];
  bool more = false;
  SignInOffer? next;

  @override
  Future<SignInOffer?> offer() async => first;

  @override
  Future<SignInAnswer> accessKey(String key) async {
    calls.add('access_key');
    if (next case final offer?) return SignInMore(offer);
    return more ? SignInMore(first) : const SignInDenied('failed');
  }

  @override
  Future<SignInAnswer> account(String account) async {
    calls.add('account:$account');
    return super.account(account);
  }
}
