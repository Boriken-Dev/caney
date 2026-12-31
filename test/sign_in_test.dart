// The sign-in screen: each method's callback and each result, the tabs and the picker, autofill, passkeys, the background's contrast.
import 'dart:async';
import 'dart:io' show Platform;

import 'package:caney/caney.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_support.dart';

bool submitEnabled(WidgetTester tester) =>
    tester.widget<FilledButton>(submitButton()).onPressed != null;

int _finished(WidgetTester tester) => tester.testTextInput.log
    .where((c) => c.method == 'TextInput.finishAutofillContext')
    .length;

void main() {
  group('methods', () {
    testWidgets(
      'password: the account and the password reach the callback, a result of SignedIn finishes autofill',
      (tester) async {
        final calls = <(String, String)>[];
        var signedIn = 0;
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(
            password: (account, password) {
              calls.add((account, password));
              return const SignedIn();
            },
          ),
          onSignedIn: () => signedIn++,
        );
        await type(tester, accountField(), ' alice ');
        await type(tester, secretField(SignInMethodKind.password), 'hunter2');
        await tester.tap(submitButton());
        await tester.pump();
        expect(calls, [('alice', 'hunter2')]);
        expect(signedIn, 1);
        expect(_finished(tester), 1);
        expect(find.text('Signed in.'), findsOneWidget);
        expect(submitEnabled(tester), isFalse);
      },
    );

    testWidgets('the keyboard action submits', (tester) async {
      final calls = <String>[];
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(
          password: (account, password) {
            calls.add(password);
            return const SignedIn();
          },
        ),
      );
      await type(tester, accountField(), 'alice');
      await type(tester, secretField(SignInMethodKind.password), 'pw');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(calls, ['pw']);
    });

    testWidgets(
      'one-time code: the account and the code reach the callback, and the field asks for oneTimeCode',
      (tester) async {
        final calls = <(String, String)>[];
        await pumpSignIn(
          tester,
          methods: const [totpMethod],
          callbacks: SignInCallbacks(
            totp: (account, code) {
              calls.add((account, code));
              return const SignedIn();
            },
          ),
        );
        final field = tester.widget<TextField>(
          secretField(SignInMethodKind.totp),
        );
        expect(field.autofillHints, [AutofillHints.oneTimeCode]);
        await type(tester, accountField(), 'alice');
        await type(tester, secretField(SignInMethodKind.totp), '123456');
        await tester.tap(submitButton());
        await tester.pump();
        expect(calls, [('alice', '123456')]);
      },
    );

    testWidgets('recovery code: the code reaches its own callback', (
      tester,
    ) async {
      final calls = <(String, String)>[];
      await pumpSignIn(
        tester,
        methods: const [recoveryMethod],
        callbacks: SignInCallbacks(
          recoveryCode: (account, code) {
            calls.add((account, code));
            return const SignedIn();
          },
        ),
      );
      await type(tester, accountField(), 'alice');
      await type(
        tester,
        secretField(SignInMethodKind.recoveryCode),
        'abcd-efgh',
      );
      await tester.tap(submitButton());
      await tester.pump();
      expect(calls, [('alice', 'abcd-efgh')]);
    });

    testWidgets(
      'the account and password fields carry the autofill hints a password manager reads',
      (tester) async {
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
        );
        expect(tester.widget<TextField>(accountField()).autofillHints, [
          AutofillHints.username,
        ]);
        expect(
          tester
              .widget<TextField>(secretField(SignInMethodKind.password))
              .autofillHints,
          [AutofillHints.password],
        );
        expect(find.byType(AutofillGroup), findsOneWidget);
      },
    );

    testWidgets('certificate: the tab only reports and retries', (
      tester,
    ) async {
      final calls = <String?>[];
      await pumpSignIn(
        tester,
        methods: const [certificateMethod],
        callbacks: SignInCallbacks(
          certificate: (account) {
            calls.add(account);
            return const SignInRefused('No certificate was sent.');
          },
        ),
      );
      expect(accountField(), findsNothing);
      await tester.tap(submitButton());
      await tester.pump();
      expect(calls, [null]);
      expect(find.text('No certificate was sent.'), findsOneWidget);
    });

    testWidgets(
      'passkey: the callback gets the platform authenticator and a refusal of the person is a message',
      (tester) async {
        final fake = FakePasskeys();
        final seen = <PasskeyAuthenticator>[];
        await pumpSignIn(
          tester,
          methods: const [passkeyMethod],
          passkeys: fake,
          callbacks: SignInCallbacks(
            passkey: (account, authenticator) async {
              seen.add(authenticator);
              await authenticator.get(const PasskeyRequest(challenge: 'c'));
              return const SignedIn();
            },
          ),
        );
        await tester.tap(submitButton());
        await tester.pump();
        expect(seen, [fake]);
        expect(fake.requests.single.challenge, 'c');
        expect(find.text('Signed in.'), findsOneWidget);
      },
    );

    testWidgets(
      'passkey dismissed: a quiet message, and the person may try again',
      (tester) async {
        final fake = FakePasskeys()..failWith = const PasskeyCancelled();
        await pumpSignIn(
          tester,
          methods: const [passkeyMethod],
          passkeys: fake,
          callbacks: SignInCallbacks(
            passkey: (account, authenticator) async {
              await authenticator.get(const PasskeyRequest(challenge: 'c'));
              return const SignedIn();
            },
          ),
        );
        await tester.tap(submitButton());
        await tester.pump();
        expect(find.text('The passkey was not used.'), findsOneWidget);
        expect(submitEnabled(tester), isTrue);
      },
    );

    testWidgets(
      'passkey where it is not available: says so and offers no button press',
      (tester) async {
        var called = false;
        await pumpSignIn(
          tester,
          methods: const [passkeyMethod],
          passkeys: FakePasskeys(available: false),
          callbacks: SignInCallbacks(
            passkey: (_, _) {
              called = true;
              return const SignedIn();
            },
          ),
        );
        expect(
          find.text('Passkeys are not available in this app yet.'),
          findsOneWidget,
        );
        expect(submitEnabled(tester), isFalse);
        expect(called, isFalse);
      },
    );

    testWidgets('the platform authenticator is not available on Linux', (
      tester,
    ) async {
      if (!Platform.isLinux) {
        markTestSkipped('The other platforms have an authenticator.');
        return;
      }
      expect(PasskeyAuthenticator.platform.available, isFalse);
      await expectLater(
        PasskeyAuthenticator.platform.get(const PasskeyRequest(challenge: 'c')),
        throwsUnsupportedError,
      );
    });

    testWidgets(
      'the button is off while a required field is empty, follows typing, and an empty press says nothing',
      (tester) async {
        var called = false;
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(
            password: (_, _) {
              called = true;
              return const SignedIn();
            },
          ),
        );
        expect(submitEnabled(tester), isFalse);
        await type(tester, accountField(), 'alice');
        await tester.pump();
        expect(submitEnabled(tester), isFalse);
        await type(tester, secretField(SignInMethodKind.password), 'pw');
        await tester.pump();
        expect(submitEnabled(tester), isTrue);
        await type(tester, accountField(), '  ');
        await tester.pump();
        expect(submitEnabled(tester), isFalse);
        await tester.tap(submitButton(), warnIfMissed: false);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(called, isFalse);
        expect(find.text('Enter the account.'), findsNothing);
        expect(find.byKey(const ValueKey('sign-in-notice')), findsNothing);
      },
    );

    testWidgets(
      'a fill that sets the controllers without typing, as a password manager does, enables the button',
      (tester) async {
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
        );
        expect(submitEnabled(tester), isFalse);
        tester.widget<TextField>(accountField()).controller!.text = 'alice';
        tester
            .widget<TextField>(secretField(SignInMethodKind.password))
            .controller!
            .value = const TextEditingValue(
          text: 'pw',
        );
        await tester.pump();
        expect(submitEnabled(tester), isTrue);
      },
    );

    testWidgets(
      'a code step needs the code only when the account is named, and certificate and passkey need nothing',
      (tester) async {
        await pumpSignIn(
          tester,
          methods: const [totpMethod, certificateMethod],
          step: const SignInStep.next(account: 'bob'),
          callbacks: SignInCallbacks(
            totp: (_, _) => const SignedIn(),
            certificate: (_) => const SignedIn(),
          ),
        );
        expect(submitEnabled(tester), isFalse);
        await type(tester, secretField(SignInMethodKind.totp), '1');
        await tester.pump();
        expect(submitEnabled(tester), isTrue);
        await tester.tap(tabFor(SignInMethodKind.certificate));
        await tester.pump();
        expect(submitEnabled(tester), isTrue);
        await tester.tap(tabFor(SignInMethodKind.totp));
        await tester.pump();
        expect(submitEnabled(tester), isFalse, reason: 'the secret is cleared');
      },
    );

    testWidgets('the show-password toggle reveals and hides the password', (
      tester,
    ) async {
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
      );
      bool obscured() => tester
          .widget<TextField>(secretField(SignInMethodKind.password))
          .obscureText;
      final toggle = find.byKey(const ValueKey('sign-in-show-password'));
      expect(obscured(), isTrue);
      expect(
        tester
            .widget<Tooltip>(
              find.ancestor(of: toggle, matching: find.byType(Tooltip)),
            )
            .message,
        'Show password',
      );
      await tester.tap(toggle);
      await tester.pump();
      expect(obscured(), isFalse);
      expect(
        tester
            .widget<Tooltip>(
              find.ancestor(of: toggle, matching: find.byType(Tooltip)),
            )
            .message,
        'Hide password',
      );
      await tester.tap(toggle);
      await tester.pump();
      expect(obscured(), isTrue);
    });

    testWidgets('only the password field has the toggle', (tester) async {
      await pumpSignIn(
        tester,
        methods: const [totpMethod],
        callbacks: SignInCallbacks(totp: (_, _) => const SignedIn()),
      );
      expect(find.byKey(const ValueKey('sign-in-show-password')), findsNothing);
    });

    testWidgets('the toggle has a semantics label from the strings', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
      );
      final toggle = find.byKey(const ValueKey('sign-in-show-password'));
      for (final label in ['Show password', 'Hide password']) {
        final data = tester.getSemantics(toggle).getSemanticsData();
        // The name is the label, which every system reads; a desktop takes a tooltip for help text.
        expect((data.label, data.tooltip), (label, ''));
        // Once in the whole tree: a node around it may not say it again.
        expect(
          find.semantics.byPredicate((node) {
            final said = node.getSemanticsData();
            return said.label.contains(label) || said.tooltip.contains(label);
          }).evaluate(),
          hasLength(1),
        );
        await tester.tap(toggle);
        await tester.pumpAndSettle();
      }
      handle.dispose();
    });

    testWidgets('the account field takes the app\'s hints', (tester) async {
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: SignInScreen(
            methods: const [passwordMethod],
            callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
            brand: testBrand,
            accountHints: const [AutofillHints.email, AutofillHints.username],
          ),
        ),
      );
      expect(tester.widget<TextField>(accountField()).autofillHints, [
        AutofillHints.email,
        AutofillHints.username,
      ]);
    });
  });

  group('heading and brand', () {
    testWidgets('the heading is the strings\' and a semantics header', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
      );
      expect(
        find.descendant(
          of: find.byType(AutofillGroup),
          matching: find.text('Sign in'),
        ),
        findsNWidgets(2),
        reason: 'the heading and the button',
      );
      expect(
        tester
            .getSemantics(find.text('Sign in').first)
            .flagsCollection
            .isHeader,
        isTrue,
      );
      expect(find.text('Acme'), findsOneWidget);
      handle.dispose();
    });

    testWidgets(
      'a wordmark takes the place of the visible name and keeps it as its label',
      (tester) async {
        final handle = tester.ensureSemantics();
        tester.view.physicalSize = const Size(800, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            home: SignInScreen(
              methods: const [passwordMethod],
              callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
              brand: const SignInBrand(
                name: 'Acme',
                wordmark: SizedBox(
                  key: ValueKey('wordmark'),
                  width: 120,
                  height: 24,
                ),
              ),
              strings: const SignInStrings(heading: 'Welcome back'),
            ),
          ),
        );
        expect(find.byKey(const ValueKey('wordmark')), findsOneWidget);
        expect(find.text('Acme'), findsNothing);
        expect(find.text('Welcome back'), findsOneWidget);
        expect(find.bySemanticsLabel('Acme'), findsOneWidget);
        handle.dispose();
      },
    );
  });

  group('notice and start again', () {
    testWidgets(
      'a refusal is an inline notice above the button, in a live region',
      (tester) async {
        final handle = tester.ensureSemantics();
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(
            password: (_, _) => const SignInRefused('Wrong password.'),
          ),
        );
        await type(tester, accountField(), 'alice');
        await type(tester, secretField(SignInMethodKind.password), 'pw');
        await tester.tap(submitButton());
        await tester.pump();
        final notice = find.byKey(const ValueKey('sign-in-notice'));
        expect(
          find.descendant(of: notice, matching: find.text('Wrong password.')),
          findsOneWidget,
        );
        expect(
          tester.getBottomLeft(notice).dy,
          lessThan(tester.getTopLeft(submitButton()).dy),
        );
        final node = tester.getSemantics(find.text('Wrong password.'));
        var live = false;
        for (SemanticsNode? n = node; n != null; n = n.parent) {
          if (n.flagsCollection.isLiveRegion) live = true;
        }
        expect(live, isTrue);
        handle.dispose();
      },
    );

    testWidgets(
      'a notice given at the start shows, and a new one replaces it',
      (tester) async {
        Future<void> pump(SignInNotice? notice) => tester.pumpWidget(
          MaterialApp(
            home: SignInScreen(
              methods: const [passwordMethod],
              callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
              brand: testBrand,
              notice: notice,
            ),
          ),
        );
        tester.view.physicalSize = const Size(800, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await pump(const SignInNotice(message: 'The session ended.'));
        expect(find.text('The session ended.'), findsOneWidget);
        await pump(const SignInNotice(message: 'Another reason.'));
        expect(find.text('The session ended.'), findsNothing);
        expect(find.text('Another reason.'), findsOneWidget);
        await pump(null);
        expect(find.byKey(const ValueKey('sign-in-notice')), findsNothing);
      },
    );

    testWidgets('a notice with an action shows a button that is pressed', (
      tester,
    ) async {
      var pressed = 0;
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: SignInScreen(
            methods: const [passwordMethod],
            callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
            brand: testBrand,
            notice: SignInNotice(
              message: 'This account needs a one-time code first.',
              action: SignInNoticeAction(
                label: 'Set up a code',
                onPressed: () => pressed++,
              ),
            ),
          ),
        ),
      );
      final action = find.byKey(const ValueKey('sign-in-notice-action'));
      expect(
        find.descendant(of: action, matching: find.text('Set up a code')),
        findsOneWidget,
      );
      expect(
        find.text('This account needs a one-time code first.'),
        findsOneWidget,
      );
      await tester.tap(action);
      expect(pressed, 1);
      // Reachable by keyboard: it takes focus and Enter presses it.
      final button = tester.widget<TextButton>(action);
      expect(button.onPressed, isNotNull);
      var reached = false;
      for (var i = 0; i < 8 && !reached; i++) {
        final primary = FocusManager.instance.primaryFocus;
        reached =
            primary?.context != null &&
            find
                .descendant(
                  of: action,
                  matching: find.byElementPredicate(
                    (e) => identical(e, primary!.context),
                  ),
                )
                .evaluate()
                .isNotEmpty;
        if (!reached) await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      }
      expect(reached, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(pressed, 2);
    });

    testWidgets('the action is announced as a button', (tester) async {
      final handle = tester.ensureSemantics();
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: SignInScreen(
            methods: const [passwordMethod],
            callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
            brand: testBrand,
            notice: SignInNotice(
              message: 'Needs a code.',
              action: SignInNoticeAction(
                label: 'Set up a code',
                onPressed: () {},
              ),
            ),
          ),
        ),
      );
      expect(
        tester.getSemantics(find.text('Set up a code')),
        matchesSemantics(
          label: 'Set up a code',
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('a notice without an action has no button', (tester) async {
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: SignInScreen(
            methods: const [passwordMethod],
            callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
            brand: testBrand,
            notice: const SignInNotice(message: 'Plain.'),
          ),
        ),
      );
      expect(find.text('Plain.'), findsOneWidget);
      expect(find.byKey(const ValueKey('sign-in-notice-action')), findsNothing);
    });

    testWidgets('a refusal can carry an action, gone on the next attempt', (
      tester,
    ) async {
      var pressed = 0;
      var first = true;
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(
          password: (_, _) {
            if (!first) return const SignInRefused('Wrong password.');
            first = false;
            return SignInRefused(
              'Needs a code.',
              action: SignInNoticeAction(
                label: 'Set up a code',
                onPressed: () => pressed++,
              ),
            );
          },
        ),
      );
      await type(tester, accountField(), 'alice');
      await type(tester, secretField(SignInMethodKind.password), 'pw');
      await tester.tap(submitButton());
      await tester.pump();
      final action = find.byKey(const ValueKey('sign-in-notice-action'));
      expect(find.text('Needs a code.'), findsOneWidget);
      await tester.tap(action);
      expect(pressed, 1);
      await type(tester, secretField(SignInMethodKind.password), 'pw');
      await tester.tap(submitButton());
      await tester.pump();
      expect(find.text('Wrong password.'), findsOneWidget);
      expect(action, findsNothing);
    });

    testWidgets(
      'start again shows on a next step only, calls the app and returns to the first step',
      (tester) async {
        var again = 0;
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(
            password: (_, _) =>
                const SignInNextStep([totpMethod], account: 'alice'),
            totp: (_, _) => const SignedIn(),
            startAgain: () => again++,
          ),
        );
        final again0 = find.byKey(const ValueKey('sign-in-start-again'));
        expect(again0, findsNothing);
        await type(tester, accountField(), 'alice');
        await type(tester, secretField(SignInMethodKind.password), 'pw');
        await tester.tap(submitButton());
        await tester.pump();
        expect(find.text('Signing in as alice'), findsOneWidget);
        expect(find.text('Start again'), findsOneWidget);
        await tester.tap(again0);
        await tester.pump();
        expect(again, 1);
        expect(accountField(), findsOneWidget);
        expect(secretField(SignInMethodKind.password), findsOneWidget);
        expect(find.text('Signing in as alice'), findsNothing);
        expect(again0, findsNothing);
      },
    );

    testWidgets('no startAgain callback, no action', (tester) async {
      await pumpSignIn(
        tester,
        methods: const [totpMethod],
        step: const SignInStep.next(account: 'bob'),
        callbacks: SignInCallbacks(totp: (_, _) => const SignedIn()),
      );
      expect(find.text('Start again'), findsNothing);
    });

    testWidgets(
      'started on a next step, start again calls the app and leaves the step to it',
      (tester) async {
        var again = 0;
        await pumpSignIn(
          tester,
          methods: const [totpMethod],
          step: const SignInStep.next(account: 'bob'),
          callbacks: SignInCallbacks(
            totp: (_, _) => const SignedIn(),
            startAgain: () => again++,
          ),
        );
        await tester.tap(find.byKey(const ValueKey('sign-in-start-again')));
        await tester.pump();
        expect(again, 1);
      },
    );
  });

  group('background label', () {
    const label = Text('Photo by A. Artist', key: ValueKey('credit'));
    const gradient = SignInGradient(
      light: [Color(0xFFEEEEEE), Color(0xFFCCCCCC)],
      dark: [Color(0xFF222222), Color(0xFF000000)],
    );
    final labelBox = find.byKey(const ValueKey('sign-in-label'));

    Future<void> pump(WidgetTester tester, Size size, ThemeMode mode) =>
        pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
          size: size,
          mode: mode,
          background: const SignInBackground(gradient: gradient, label: label),
        );

    testWidgets('sits at the lower start corner clear of the panel', (
      tester,
    ) async {
      await pump(tester, const Size(1000, 800), ThemeMode.light);
      await tester.pump();
      expect(find.text('Photo by A. Artist'), findsOneWidget);
      final box = tester.getRect(labelBox);
      expect(box.left, 16);
      expect(box.bottom, 800 - 16);
      expect(box.overlaps(tester.getRect(find.byType(AutofillGroup))), isFalse);
      expect(
        box.overlaps(
          tester.getRect(find.byKey(const ValueKey('sign-in-submit'))),
        ),
        isFalse,
      );
    });

    testWidgets('is on the end side in a right-to-left language', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: SignInScreen(
              methods: const [passwordMethod],
              callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
              brand: testBrand,
              background: const SignInBackground(
                gradient: gradient,
                label: label,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.getRect(labelBox).right, 1000 - 16);
    });

    testWidgets('is left out when the window is too small to clear the panel', (
      tester,
    ) async {
      await pump(tester, const Size(500, 420), ThemeMode.light);
      await tester.pump();
      expect(find.text('Photo by A. Artist'), findsNothing);
    });

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets(
        'its panel keeps 4.5 contrast over black and white, ${mode.name}',
        (tester) async {
          await pump(tester, const Size(1000, 800), mode);
          await tester.pump();
          final context = tester.element(labelBox);
          final scheme = Theme.of(context).colorScheme;
          final decoration =
              tester
                      .widget<DecoratedBox>(
                        find
                            .descendant(
                              of: labelBox,
                              matching: find.byType(DecoratedBox),
                            )
                            .first,
                      )
                      .decoration
                  as BoxDecoration;
          final fill = decoration.color!;
          for (final below in const [Color(0xFF000000), Color(0xFFFFFFFF)]) {
            expect(
              contrastRatio(scheme.onSurface, Color.alphaBlend(fill, below)),
              greaterThanOrEqualTo(4.5),
            );
          }
        },
      );
    }
  });

  group('results', () {
    testWidgets(
      'refused: the message shows, the secret is cleared and the account kept',
      (tester) async {
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(
            password: (_, _) =>
                const SignInRefused('Wrong account or password.'),
          ),
        );
        await type(tester, accountField(), 'alice');
        await type(tester, secretField(SignInMethodKind.password), 'nope');
        await tester.tap(submitButton());
        await tester.pump();
        expect(find.text('Wrong account or password.'), findsOneWidget);
        expect(
          tester
              .widget<TextField>(secretField(SignInMethodKind.password))
              .controller!
              .text,
          '',
        );
        expect(
          tester.widget<TextField>(accountField()).controller!.text,
          'alice',
        );
        expect(submitEnabled(tester), isFalse, reason: 'the secret is empty');
        await type(tester, secretField(SignInMethodKind.password), 'again');
        await tester.pump();
        expect(submitEnabled(tester), isTrue);
        expect(_finished(tester), 0);
      },
    );

    testWidgets(
      'wait: the count runs down, nothing is sent meanwhile, then the button returns',
      (tester) async {
        var calls = 0;
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(
            password: (_, _) {
              calls++;
              return const SignInWait(3);
            },
          ),
        );
        await type(tester, accountField(), 'alice');
        await type(tester, secretField(SignInMethodKind.password), 'pw');
        await tester.tap(submitButton());
        await tester.pump();
        expect(find.textContaining('Try again in 3 seconds.'), findsOneWidget);
        expect(submitEnabled(tester), isFalse);
        await tester.pump(const Duration(seconds: 1));
        expect(find.textContaining('Try again in 2 seconds.'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        expect(find.textContaining('Try again in 1 second.'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        expect(find.textContaining('Try again'), findsNothing);
        await type(tester, secretField(SignInMethodKind.password), 'pw');
        await tester.pump();
        expect(submitEnabled(tester), isTrue);
        expect(calls, 1);
      },
    );

    testWidgets(
      'next step: the account is named, the methods are the ones given, and the proof reaches that callback',
      (tester) async {
        final totp = <(String, String)>[];
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(
            password: (_, _) =>
                const SignInNextStep([totpMethod, recoveryMethod]),
            totp: (account, code) {
              totp.add((account, code));
              return const SignedIn();
            },
            recoveryCode: (_, _) => const SignedIn(),
          ),
        );
        await type(tester, accountField(), 'alice');
        await type(tester, secretField(SignInMethodKind.password), 'pw');
        await tester.tap(submitButton());
        await tester.pump();
        expect(find.text('Signing in as alice'), findsOneWidget);
        expect(accountField(), findsNothing);
        expect(tabFor(SignInMethodKind.totp), findsOneWidget);
        expect(tabFor(SignInMethodKind.recoveryCode), findsOneWidget);
        expect(tabFor(SignInMethodKind.password), findsNothing);
        await type(tester, secretField(SignInMethodKind.totp), '654321');
        await tester.tap(submitButton());
        await tester.pump();
        expect(totp, [('alice', '654321')]);
      },
    );

    testWidgets('next step names the account the callback gives', (
      tester,
    ) async {
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(
          password: (_, _) =>
              const SignInNextStep([totpMethod], account: 'alice@example.org'),
          totp: (_, _) => const SignedIn(),
        ),
      );
      await type(tester, accountField(), 'alice');
      await type(tester, secretField(SignInMethodKind.password), 'pw');
      await tester.tap(submitButton());
      await tester.pump();
      expect(find.text('Signing in as alice@example.org'), findsOneWidget);
    });

    testWidgets(
      'a screen started at the next step does not ask for the account',
      (tester) async {
        final calls = <(String, String)>[];
        await pumpSignIn(
          tester,
          methods: const [totpMethod],
          step: const SignInStep.next(account: 'bob'),
          callbacks: SignInCallbacks(
            totp: (account, code) {
              calls.add((account, code));
              return const SignedIn();
            },
          ),
        );
        expect(accountField(), findsNothing);
        await type(tester, secretField(SignInMethodKind.totp), '111111');
        await tester.tap(submitButton());
        await tester.pump();
        expect(calls, [('bob', '111111')]);
      },
    );

    testWidgets('a callback that throws is a failure message, not a crash', (
      tester,
    ) async {
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(
          password: (_, _) => throw StateError('network'),
        ),
      );
      await type(tester, accountField(), 'alice');
      await type(tester, secretField(SignInMethodKind.password), 'pw');
      await tester.tap(submitButton());
      await tester.pump();
      expect(find.text('Sign in failed. Try again.'), findsOneWidget);
      await type(tester, secretField(SignInMethodKind.password), 'pw');
      await tester.pump();
      expect(submitEnabled(tester), isTrue);
    });

    testWidgets(
      'a passkey that cannot belong to the server says so, and the console why',
      (tester) async {
        final console = <String>[];
        final before = debugPrint;
        debugPrint = (message, {wrapWidth}) => console.add(message ?? '');
        try {
          for (final (thrown, said) in [
            (
              const PasskeySiteRefused(),
              'A passkey cannot be used with this server\'s address.',
            ),
            (ArgumentError.notNull('origin'), 'Sign in failed. Try again.'),
            (Exception('offline'), 'Sign in failed. Try again.'),
          ]) {
            await tester.pumpWidget(const SizedBox());
            await pumpSignIn(
              tester,
              methods: const [passwordMethod],
              callbacks: SignInCallbacks(password: (_, _) => throw thrown),
            );
            await type(tester, accountField(), 'alice');
            await type(tester, secretField(SignInMethodKind.password), 'pw-1');
            await tester.tap(submitButton());
            await tester.pump();
            expect(find.text(said), findsOneWidget, reason: '$thrown');
          }
        } finally {
          debugPrint = before;
        }
        expect(console, hasLength(2));
        expect(console.first, contains('PasskeySiteRefused'));
        expect(console.last, contains('origin'));
        expect(console.join(), isNot(contains('pw-1')));
      },
    );

    testWidgets(
      'while a callback runs the button is busy and takes no second press',
      (tester) async {
        final done = Completer<SignInResult>();
        var calls = 0;
        await pumpSignIn(
          tester,
          methods: const [passwordMethod],
          callbacks: SignInCallbacks(
            password: (_, _) {
              calls++;
              return done.future;
            },
          ),
        );
        await type(tester, accountField(), 'alice');
        await type(tester, secretField(SignInMethodKind.password), 'pw');
        await tester.tap(submitButton());
        await tester.pump();
        expect(find.text('Signing in'), findsOneWidget);
        expect(submitEnabled(tester), isFalse);
        done.complete(const SignedIn());
        await tester.pump();
        expect(calls, 1);
      },
    );
  });

  group('tabs and picker', () {
    SignInCallbacks all() => SignInCallbacks(
      password: (_, _) => const SignedIn(),
      totp: (_, _) => const SignedIn(),
      recoveryCode: (_, _) => const SignedIn(),
      certificate: (_) => const SignedIn(),
      passkey: (_, _) => const SignedIn(),
    );

    testWidgets(
      'up to four methods on a wide screen are centred tabs, and a tab switches the form',
      (tester) async {
        await pumpSignIn(
          tester,
          methods: const [
            SignInMethod(SignInMethodKind.password, 'Pw'),
            SignInMethod(SignInMethodKind.totp, 'Code'),
            SignInMethod(SignInMethodKind.recoveryCode, 'Rec'),
          ],
          callbacks: all(),
        );
        expect(find.byKey(const ValueKey('sign-in-picker')), findsNothing);
        for (final kind in [
          SignInMethodKind.password,
          SignInMethodKind.totp,
          SignInMethodKind.recoveryCode,
        ]) {
          expect(tabFor(kind), findsOneWidget);
        }
        final mid =
            (tester.getTopLeft(tabFor(SignInMethodKind.password)).dx +
                tester
                    .getBottomRight(tabFor(SignInMethodKind.recoveryCode))
                    .dx) /
            2;
        expect(mid, closeTo(400, 2), reason: 'the row of tabs is centred');
        await tester.tap(tabFor(SignInMethodKind.recoveryCode));
        await tester.pump();
        expect(secretField(SignInMethodKind.recoveryCode), findsOneWidget);
        expect(secretField(SignInMethodKind.password), findsNothing);
      },
    );

    testWidgets('five methods are a picker', (tester) async {
      await pumpSignIn(
        tester,
        methods: const [
          passwordMethod,
          totpMethod,
          recoveryMethod,
          passkeyMethod,
          certificateMethod,
        ],
        callbacks: all(),
      );
      expect(find.byKey(const ValueKey('sign-in-picker')), findsOneWidget);
      expect(tabFor(SignInMethodKind.totp), findsNothing);
      await tester.tap(find.byKey(const ValueKey('sign-in-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('One-time code').last);
      await tester.pumpAndSettle();
      expect(secretField(SignInMethodKind.totp), findsOneWidget);
    });

    testWidgets('a narrow screen is a picker too', (tester) async {
      await pumpSignIn(
        tester,
        methods: const [passwordMethod, totpMethod],
        callbacks: all(),
        size: const Size(360, 800),
      );
      expect(find.byKey(const ValueKey('sign-in-picker')), findsOneWidget);
    });

    testWidgets('one method has no selector', (tester) async {
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: all(),
      );
      expect(find.byKey(const ValueKey('sign-in-picker')), findsNothing);
      expect(tabFor(SignInMethodKind.password), findsNothing);
    });

    testWidgets('a tab is a semantics tab that says whether it is selected', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpSignIn(
        tester,
        methods: const [passwordMethod, totpMethod],
        callbacks: all(),
      );
      final node = tester.getSemantics(tabFor(SignInMethodKind.password));
      expect(node.flagsCollection.isSelected.toBoolOrNull(), isTrue);
      expect(
        tester
            .getSemantics(tabFor(SignInMethodKind.totp))
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isFalse,
      );
      handle.dispose();
    });
  });

  group('background', () {
    test(
      'a panel keeps 4.5 contrast over the lightest and the darkest picture',
      () {
        for (final (surface, text) in [
          (const Color(0xFFFFFFFF), const Color(0xFF1B1B1F)),
          (const Color(0xFF121212), const Color(0xFFE6E1E5)),
        ]) {
          final alpha = panelOpacityFor(
            surface: surface,
            text: text,
            opacity: 0.2,
          );
          for (final below in const [Color(0xFF000000), Color(0xFFFFFFFF)]) {
            final blended = Color.alphaBlend(
              surface.withValues(alpha: alpha),
              below,
            );
            expect(
              contrastRatio(text, blended),
              greaterThanOrEqualTo(4.5),
              reason: '$surface/$text at $alpha over $below',
            );
          }
        }
      },
    );

    test('a panel already opaque enough stays as asked', () {
      expect(
        panelOpacityFor(
          surface: const Color(0xFFFFFFFF),
          text: const Color(0xFF000000),
          opacity: 0.92,
        ),
        0.92,
      );
    });

    test('contrastRatio is the WCAG ratio', () {
      expect(
        contrastRatio(const Color(0xFF000000), const Color(0xFFFFFFFF)),
        closeTo(21, 0.01),
      );
      expect(
        contrastRatio(const Color(0xFF777777), const Color(0xFF777777)),
        1,
      );
    });

    testWidgets(
      'the picture fades in, unless the person asked for reduced motion',
      (tester) async {
        final png = (await tester.runAsync(
          () => bandedPng(const Size(64, 64)),
        ))!;
        final background = SignInBackground(
          image: MemoryImage(png),
          gradient: const SignInGradient(
            light: [Color(0xFFEEEEEE), Color(0xFFCCCCCC)],
            dark: [Color(0xFF222222), Color(0xFF000000)],
          ),
        );
        for (final still in [false, true]) {
          await pumpSignIn(
            tester,
            methods: const [passwordMethod],
            callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
            background: background,
            disableAnimations: still,
          );
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          expect(
            find.byKey(const ValueKey('sign-in-background-fade')),
            still ? findsNothing : findsOneWidget,
          );
        }
      },
    );

    testWidgets('a picture that cannot load leaves the gradient', (
      tester,
    ) async {
      await pumpSignIn(
        tester,
        methods: const [passwordMethod],
        callbacks: SignInCallbacks(password: (_, _) => const SignedIn()),
        background: SignInBackground(
          image: MemoryImage(Uint8List.fromList([1, 2, 3])),
          gradient: const SignInGradient(
            light: [Color(0xFFEEEEEE), Color(0xFFCCCCCC)],
            dark: [Color(0xFF222222), Color(0xFF000000)],
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(submitButton(), findsOneWidget);
    });
  });

  test('method kinds are named by the ids a server uses', () {
    expect(
      SignInMethodKind.fromId('recovery_code'),
      SignInMethodKind.recoveryCode,
    );
    expect(
      SignInMethodKind.fromId('certificate'),
      SignInMethodKind.certificate,
    );
    expect(SignInMethodKind.fromId('sms'), isNull);
    expect(
      [for (final k in SignInMethodKind.values) k.id],
      [
        'password',
        'certificate',
        'totp',
        'recovery_code',
        'passkey',
        'proxy',
        'negotiate',
        'access_key',
        'account',
      ],
    );
  });

  testWidgets(
    'proxy: a note and a button, the callback gets the step\'s account',
    (tester) async {
      final calls = <String?>[];
      await pumpSignIn(
        tester,
        methods: const [SignInMethod(SignInMethodKind.proxy, 'Organisation')],
        step: const SignInStep.next(account: 'alice'),
        callbacks: SignInCallbacks(
          proxy: (account) {
            calls.add(account);
            return const SignedIn();
          },
        ),
      );
      expect(accountField(), findsNothing);
      expect(
        find.text('Continue as the account your organisation says you are.'),
        findsOneWidget,
      );
      expect(submitEnabled(tester), isTrue);
      expect(find.text('Continue with your organisation'), findsOneWidget);
      await tester.tap(submitButton());
      await tester.pump();
      expect(calls, ['alice']);
    },
  );
}
