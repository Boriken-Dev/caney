// A secret copied for a while: `copySecret` and the copy button of a `SecretText`, over the stand-in for a desktop's clipboard.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:caney/secret.dart';
import 'package:caney/src/files/clipboard_system.dart';
import 'package:caney/src/files/secret_copy.dart' show SecretCopying;
import 'package:caney/src/timers/clock_timer.dart' show timeOfDay;
import 'package:caney/testing.dart';
import 'package:caney/window_files.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _secret = 'hunter2 zebra';

Future<String?> _fetch() async => _secret;

// What [coming] gives by now: a test that waited for one that never comes would hang.
Future<T> _soon<T>(WidgetTester tester, Future<T> coming) async {
  final came = <T>[];
  unawaited(coming.then(came.add));
  for (var turn = 0; turn < 5 && came.isEmpty; turn++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
  expect(came, isNotEmpty, reason: 'it never came');
  return came.single;
}

// A clipboard whose write is there before its call is over.
final class _Slow extends ClipboardSystem {
  final over = Completer<void>();
  bool takes = true;
  int writes = 0;

  /// What a write waits for before it is made.
  Completer<bool>? comes;

  @override
  Future<bool>? get ready => comes?.future;

  @override
  ClipboardOffer? held;
  @override
  bool get tells => false;
  @override
  set onChange(void Function(ClipboardNews? news)? told) {}
  @override
  Set<ClipKind> get neverTaken => const {};
  @override
  LaterContents get later => LaterContents.never;
  @override
  Future<ClipboardAnswer> read(ClipboardQuery query) async =>
      const ClipboardRefused();
  @override
  Future<bool> write(ClipboardOffer offer) async {
    writes++;
    if (takes) held = offer;
    await over.future;
    return takes;
  }

  @override
  SecretClearing Function({required bool written}) follow(
    void Function(SecretPlace place) onPlace,
  ) =>
      ({required written}) => SecretClearing.onTime;
  @override
  Future<bool> takeBack(ClipboardOffer? written, {bool asked = false}) async {
    if (identical(held, written)) held = null;
    return true;
  }
}

Future<BuildContext> _context(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  return tester.element(find.byType(SizedBox));
}

Future<String?> _read(WidgetTester tester) =>
    _readAt(tester, find.byType(SizedBox));

Future<String?> _readAt(WidgetTester tester, [Finder? at]) async {
  final context = tester.element(at ?? find.byType(Scaffold));
  final answer = await readClipboard(context, alsoPrivate: true);
  return (answer as ClipboardRead).contents.text;
}

void main() {
  late TestDesktopFiles files;

  void use([TestClipboard like = TestClipboard.windowsOrLinux]) {
    files = TestDesktopFiles(clipboardLike: like);
    addTearDown(files.dispose);
  }

  String? there() => files.written?.text?.value;

  for (final like in TestClipboard.values) {
    testWidgets('a secret is private, and goes as its time is up: $like', (
      tester,
    ) async {
      use(like);
      final context = await _context(tester);
      final answer = await copySecret(context, _fetch) as SecretCopied;
      expect(
        answer.clearing,
        like == TestClipboard.browser
            ? SecretClearing.ifFocused
            : SecretClearing.onTime,
      );
      expect(answer.after, const Duration(seconds: 30));
      expect([there(), files.written!.isPrivate], [_secret, true]);
      await tester.pump(const Duration(seconds: 29));
      expect(there(), _secret);
      await tester.pump(const Duration(seconds: 1));
      expect(files.written, isNull);
      expect(await _read(tester), isNull);
    });
  }

  testWidgets('without a time it stays, until the app says so', (tester) async {
    use();
    final context = await _context(tester);
    final answer =
        await copySecret(context, _fetch, clearAfter: null) as SecretCopied;
    expect([answer.clearing, answer.after], [SecretClearing.never, null]);
    await tester.pump(const Duration(hours: 1));
    await _soon(tester, tester.binding.handleRequestAppExit());
    expect(there(), _secret);
    expect(await _soon(tester, clearSecretCopy()), isTrue);
    expect(files.written, isNull);
    expect(
      await _soon(tester, clearSecretCopy()),
      isTrue,
      reason: 'there is none',
    );
  });

  testWidgets('what another program copied since stays', (tester) async {
    use();
    await copySecret(await _context(tester), _fetch);
    files.copy(text: 'theirs');
    await tester.pump(const Duration(minutes: 5));
    await _soon(tester, clearSecretCopy());
    expect(await _read(tester), 'theirs');
  });

  testWidgets('what the app copied since stays, a secret for its own time', (
    tester,
  ) async {
    use();
    final context = await _context(tester);
    await copySecret(context, _fetch);
    await writeClipboard(context, const ClipboardOffer(text: ClipValue('b')));
    await tester.pump(const Duration(minutes: 5));
    expect(there(), 'b');

    await copySecret(context, _fetch);
    await tester.pump(const Duration(seconds: 20));
    // The same words again: another copy all the same.
    await copySecret(context, _fetch);
    await tester.pump(const Duration(seconds: 20));
    expect(there(), _secret);
    await tester.pump(const Duration(seconds: 10));
    expect(files.written, isNull);
  });

  group('one that is still fetched', () {
    late Completer<String?> late;
    late Future<SecretCopyAnswer> copied;
    Future<void> copy(WidgetTester tester) async {
      use();
      files.copy(text: 'theirs');
      late = Completer();
      copied = copySecret(await _context(tester), () => late.future);
      await tester.pump();
    }

    Future<void> isDropped(WidgetTester tester) async {
      expect(await _soon(tester, copied), isA<SecretNotGiven>());
      late.complete(_secret);
      await tester.pump(const Duration(seconds: 1));
      expect(await _read(tester), 'theirs');
    }

    testWidgets('is called off by clearSecretCopy', (tester) async {
      await copy(tester);
      expect(await _soon(tester, clearSecretCopy()), isTrue);
      await isDropped(tester);
    });

    testWidgets('and by the button that clears', (tester) async {
      await copy(tester);
      expect(await _soon(tester, clearSecretCopy(asked: true)), isTrue);
      await isDropped(tester);
    });

    testWidgets('is called off as the app closes', (tester) async {
      await copy(tester);
      expect(
        await _soon(tester, tester.binding.handleRequestAppExit()),
        AppExitResponse.exit,
      );
      await isDropped(tester);
    });

    testWidgets('and one before it is cleared with it', (tester) async {
      use();
      final context = await _context(tester);
      await copySecret(context, _fetch);
      late = Completer();
      copied = copySecret(context, () => late.future);
      await tester.pump();
      expect(await _soon(tester, clearSecretCopy()), isTrue);
      expect(files.written, isNull);
      expect(await _soon(tester, copied), isA<SecretNotGiven>());
    });

    testWidgets('and while its write waits for the system', (tester) async {
      final slow = _Slow()
        ..comes = Completer()
        ..over.complete();
      final copying = SecretCopying(WholeClipboard(slow), _fetch, null);
      await tester.pump();
      final cleared = clearSecretCopy();
      await tester.pump();
      slow.comes!.complete(true);
      expect(await _soon(tester, cleared), isTrue);
      expect(await _soon(tester, copying.answer), isA<SecretNotGiven>());
      expect(slow.writes, 0);
    });

    testWidgets('and is taken off again when it was there already', (
      tester,
    ) async {
      final slow = _Slow();
      final copying = SecretCopying(
        WholeClipboard(slow),
        _fetch,
        const Duration(seconds: 30),
      );
      await tester.pump();
      expect(slow.held, isNotNull, reason: 'on its way, and not over');
      final cleared = clearSecretCopy();
      await tester.pump();
      slow.over.complete();
      expect(await _soon(tester, cleared), isTrue);
      expect(slow.held, isNull);
      final answer = await _soon(tester, copying.answer) as SecretCopied;
      expect(answer.place.value, SecretPlace.gone);
    });

    testWidgets('and as the app closes while it is written', (tester) async {
      final slow = _Slow();
      final copying = SecretCopying(WholeClipboard(slow), _fetch, null);
      await tester.pump();
      final closed = tester.binding.handleRequestAppExit();
      await tester.pump();
      slow.over.complete();
      await _soon(tester, closed);
      expect(slow.held, isNull);
      expect(await _soon(tester, copying.answer), isA<SecretCopied>());
    });

    testWidgets('by a system that answers late, a newer secret is left', (
      tester,
    ) async {
      final slow = _Slow()..takes = false;
      SecretCopying(WholeClipboard(slow), _fetch, const Duration(seconds: 30));
      await tester.pump();
      final cleared = clearSecretCopy();
      await tester.pump(const Duration(seconds: 5));
      expect(await _soon(tester, cleared), isFalse);
      use();
      await copySecret(await _context(tester), () async => 'newer');
      slow.over.complete();
      await tester.pump(const Duration(seconds: 1));
      expect(there(), 'newer');
      expect(await _soon(tester, clearSecretCopy()), isTrue);
    });

    testWidgets('by a system that never answers, it is not said to be gone, '
        'and goes when it does', (tester) async {
      final slow = _Slow();
      SecretCopying(WholeClipboard(slow), _fetch, const Duration(seconds: 30));
      await tester.pump();
      final cleared = clearSecretCopy();
      await tester.pump(const Duration(seconds: 5));
      expect(await _soon(tester, cleared), isFalse);
      slow.over.complete();
      await tester.pump();
      expect(slow.held, isNull);
    });
  });

  testWidgets('what others copied is not taken for the secret, and stays with '
      'the button that clears too', (tester) async {
    use();
    await copySecret(await _context(tester), _fetch);
    files.copy(text: 'theirs');
    expect(await _soon(tester, clearSecretCopy(asked: true)), isTrue);
    expect(await _read(tester), 'theirs');
  });

  testWidgets('it goes soon after a sleep that was longer', (tester) async {
    var clock = DateTime(2026);
    timeOfDay = () => clock;
    addTearDown(() => timeOfDay = DateTime.now);
    use();
    await copySecret(await _context(tester), _fetch);
    clock = clock.add(const Duration(hours: 8));
    await tester.pump(const Duration(seconds: 2));
    expect(files.written, isNull);
  });

  testWidgets('a clipboard not to be had is tried again as the app is in use', (
    tester,
  ) async {
    use();
    addTearDown(tester.binding.resetInternalState);
    await copySecret(await _context(tester), _fetch);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    files.clipboardHeld = true;
    await tester.pump(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 20));
    files.clipboardHeld = false;
    expect(there(), _secret);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(files.written, isNull);
  });

  testWidgets('a clipboard that is held is tried again', (tester) async {
    use();
    await copySecret(await _context(tester), _fetch);
    files.clipboardHeld = true;
    await tester.pump(const Duration(seconds: 30));
    expect(await _soon(tester, clearSecretCopy()), isFalse);
    files.clipboardHeld = false;
    expect(there(), _secret);
    await tester.pump(const Duration(seconds: 4));
    expect(files.written, isNull);
  });

  // Windows refuses every call for the clipboard while its screen is locked.
  group('as the screen is locked', () {
    for (final later in ['nothing', 'something']) {
      testWidgets(
        'a clearing asked for is done after it, $later copied since',
        (tester) async {
          use();
          final context = await _context(tester);
          final answer = await copySecret(
            context,
            _fetch,
            clearAfter: null,
          ) as SecretCopied;
          expect(answer.place.value, SecretPlace.stays);
          files.clipboardHeld = true;
          expect(await _soon(tester, clearSecretCopy()), isFalse);
          expect(answer.place.value, SecretPlace.going);
          await tester.pump(const Duration(minutes: 1));
          expect(there(), _secret);
          if (later == 'something') files.copy(text: 'theirs');
          files.clipboardHeld = false;
          await tester.pump(const Duration(seconds: 2));
          expect(answer.place.value, SecretPlace.gone);
          expect(await _read(tester), later == 'something' ? 'theirs' : isNull);
          await tester.pump(const Duration(minutes: 1));
          expect(await _read(tester), later == 'something' ? 'theirs' : isNull);
        },
      );
    }

    testWidgets('one asked for goes as the app closes', (tester) async {
      use();
      await copySecret(await _context(tester), _fetch, clearAfter: null);
      files.clipboardHeld = true;
      expect(await _soon(tester, clearSecretCopy()), isFalse);
      files.clipboardHeld = false;
      await _soon(tester, tester.binding.handleRequestAppExit());
      expect(files.written, isNull);
    });

    for (final cleared in [false, true]) {
      testWidgets('the time is up: gone soon after it, '
          'clearSecretCopy at the lock: $cleared', (tester) async {
        use();
        final answer =
            await copySecret(await _context(tester), _fetch) as SecretCopied;
        await tester.pump(const Duration(seconds: 10));
        files.clipboardHeld = true;
        if (cleared) {
          expect(await _soon(tester, clearSecretCopy()), isFalse);
        }
        await tester.pump(const Duration(seconds: 20));
        await tester.pump(const Duration(hours: 1));
        expect([there(), answer.place.value], [_secret, SecretPlace.going]);
        files.clipboardHeld = false;
        await tester.pump(const Duration(seconds: 2));
        expect([there(), answer.place.value], [null, SecretPlace.gone]);
      });
    }
  });

  group('in a browser whose window was left', () {
    // Left for a moment, and in use again.
    Future<void> leave(WidgetTester tester) async {
      addTearDown(tester.binding.resetInternalState);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    }

    testWidgets('it stays, as does what was copied elsewhere meanwhile', (
      tester,
    ) async {
      use(TestClipboard.browser);
      final context = await _context(tester);
      final answer = await copySecret(context, _fetch) as SecretCopied;
      final places = <SecretPlace>[];
      answer.place.addListener(() => places.add(answer.place.value));
      expect(answer.place.value, SecretPlace.going);
      await leave(tester);
      expect(places, [SecretPlace.stays]);
      await tester.pump(const Duration(hours: 1));
      expect(await _soon(tester, clearSecretCopy()), isFalse);
      expect(there(), _secret);

      final second = await copySecret(context, _fetch) as SecretCopied;
      expect(places.last, SecretPlace.gone);
      await leave(tester);
      files.copy(text: 'theirs');
      await tester.pump(const Duration(hours: 1));
      expect(await _soon(tester, clearSecretCopy()), isFalse);
      await tester.pump(const Duration(hours: 1));
      expect(second.place.value, SecretPlace.stays);
      expect(await _read(tester), 'theirs');
      expect(await _soon(tester, clearSecretCopy(asked: true)), isTrue);
      expect(await _read(tester), isNull);
    });

    testWidgets('while it was fetched, it goes all the same', (tester) async {
      use(TestClipboard.browser);
      final context = await _context(tester);
      final late = Completer<String?>();
      final copied = copySecret(context, () => late.future);
      await leave(tester);
      late.complete(_secret);
      final answer = await copied as SecretCopied;
      expect(answer.clearing, SecretClearing.ifFocused);
      await tester.pump(const Duration(seconds: 30));
      expect(files.written, isNull);
    });

    testWidgets('as it came, it is said to stay', (tester) async {
      use(TestClipboard.browser);
      addTearDown(tester.binding.resetInternalState);
      final answer = await copySecret(await _context(tester), () async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        return _secret;
      }) as SecretCopied;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect([answer.clearing, answer.after], [SecretClearing.never, null]);
      expect(answer.place.value, SecretPlace.stays);
      await tester.pump(const Duration(hours: 1));
      expect(there(), _secret);
    });

    testWidgets('a clearing says nothing over a copy pressed after it', (
      tester,
    ) async {
      use(TestClipboard.browser);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SecretText(id: 'a', name: 'Password', fetch: _fetch),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Copy Password'));
      await tester.pumpAndSettle();
      await leave(tester);
      final slow = _Slow()..takes = false;
      SecretCopying(WholeClipboard(slow), _fetch, null);
      await tester.pump();
      // Waits for the write of the other one.
      await tester.tap(find.text('Clear the clipboard'));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byTooltip('Copy Password'));
      await tester.pumpAndSettle();
      final said = find.textContaining('Copied, cleared in 30 s');
      expect(said, findsOneWidget);
      slow.over.complete();
      await tester.pumpAndSettle();
      expect(said, findsOneWidget);
      expect(find.text('Cleared'), findsNothing);
      expect(await _soon(tester, clearSecretCopy()), isTrue);
    });

    testWidgets('a row says so, with a button that clears it', (tester) async {
      use(TestClipboard.browser);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                for (final name in ['Password', 'Key'])
                  SecretText(id: name, name: name, fetch: _fetch),
              ],
            ),
          ),
        ),
      );
      Future<void> copy(String name) async {
        await tester.tap(find.byTooltip('Copy $name'));
        await tester.pumpAndSettle();
      }

      final stays = find.textContaining('It stays on the clipboard');
      final clear = find.text('Clear the clipboard');
      await copy('Password');
      expect(
        find.text('Copied, cleared in 30 s if you stay on this page'),
        findsOneWidget,
      );
      expect(clear, findsNothing);
      await leave(tester);
      expect([stays, clear], everyElement(findsOneWidget));
      await tester.pump(const Duration(hours: 1));
      expect([stays, clear], everyElement(findsOneWidget));

      await copy('Key');
      expect(stays, findsNothing, reason: 'the other one took its place');
      await leave(tester);
      files.clipboardHeld = true;
      await tester.tap(clear);
      await tester.pump();
      expect(find.text('This did not work. Try again.'), findsOneWidget);
      files.clipboardHeld = false;
      await tester.tap(clear);
      await tester.pump();
      expect(await _readAt(tester), isNull);
      expect(find.text('Cleared'), findsOneWidget);
      expect(clear, findsNothing);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Cleared'), findsNothing);
    });
  });

  testWidgets(
    'it goes as the app ends, which waits for no more than a second',
    (tester) async {
      use();
      final context = await _context(tester);
      await copySecret(context, _fetch);
      expect(
        await _soon(tester, tester.binding.handleRequestAppExit()),
        AppExitResponse.exit,
      );
      expect(files.written, isNull);
      await writeClipboard(context, const ClipboardOffer(text: ClipValue('b')));
      await _soon(tester, tester.binding.handleRequestAppExit());
      expect(there(), 'b');
    },
  );

  testWidgets('a secret that is not to be had leaves the clipboard', (
    tester,
  ) async {
    use();
    final context = await _context(tester);
    files.copy(text: 'theirs');
    expect(await copySecret(context, () async => null), isA<SecretNotGiven>());
    expect(await copySecret(context, () async => ''), isA<SecretNotGiven>());
    files.clipboardHeld = true;
    expect(await copySecret(context, _fetch), isA<SecretCopyRefused>());
    files.clipboardHeld = false;
    expect(await _read(tester), 'theirs');
  });

  for (final (how, fetch) in <(String, Future<String?> Function())>[
    ('later', () async => throw StateError('no $_secret')),
    ('at once', () => throw StateError('no $_secret')),
  ]) {
    testWidgets('an error thrown $how is told without its words', (
      tester,
    ) async {
      use();
      final context = await _context(tester);
      final told = <FlutterErrorDetails>[];
      final before = FlutterError.onError;
      FlutterError.onError = told.add;
      final answer = await copySecret(context, fetch);
      FlutterError.onError = before;
      expect(answer, isA<SecretFetchFailed>());
      expect('${told.single}', contains('StateError'));
      expect('${told.single}', isNot(contains('hunter2')));
      expect('${told.single.exception}', isNot(contains('hunter2')));
    });
  }

  testWidgets('no answer says the secret', (tester) async {
    use();
    final answer = await copySecret(await _context(tester), _fetch);
    expect('$answer ${files.written}', isNot(contains('hunter2')));
    await _soon(tester, clearSecretCopy());
  });

  testWidgets('without a clipboard it is refused', (tester) async {
    expect(
      await copySecret(await _context(tester), _fetch),
      isA<SecretCopyRefused>(),
    );
  });

  group('the copy button', () {
    Widget row(
      Future<String?> Function() fetch, {
      String id = 'a',
      Duration? clearAfter = const Duration(seconds: 30),
    }) => MaterialApp(
      home: Scaffold(
        body: SecretText(
          id: id,
          name: 'Password',
          fetch: fetch,
          clearAfter: clearAfter,
        ),
      ),
    );

    testWidgets('copies what is not seen, and says when it goes', (
      tester,
    ) async {
      use();
      await tester.pumpWidget(row(_fetch));
      await tester.tap(find.byTooltip('Copy Password'));
      await tester.pumpAndSettle();
      expect(there(), _secret);
      expect(find.text('Copied, cleared in 30 s'), findsOneWidget);
      expect(
        tester.binding.rootElement!.toStringDeep(),
        isNot(contains('hunter2')),
      );
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Copied, cleared in 30 s'), findsNothing);
      expect(find.text('•' * 10), findsOneWidget);
      await tester.pump(const Duration(seconds: 25));
      expect(files.written, isNull);
    });

    testWidgets('says so where it stays', (tester) async {
      use();
      await tester.pumpWidget(row(_fetch, clearAfter: null));
      await tester.tap(find.byTooltip('Copy Password'));
      await tester.pumpAndSettle();
      final stays = find.textContaining('It stays on the clipboard');
      expect(stays, findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(stays, findsNothing, reason: 'the app chose it');
    });

    testWidgets('copies what is seen without asking again', (tester) async {
      use();
      var asked = 0;
      await tester.pumpWidget(
        row(() async {
          asked++;
          return _secret;
        }),
      );
      await tester.tap(find.byTooltip('Show Password'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Copy Password'));
      await tester.pumpAndSettle();
      expect([asked, there()], [1, _secret]);
      expect(find.text('Copied, cleared in 30 s'), findsOneWidget);
      expect(find.byTooltip('Hide Password'), findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
    });

    testWidgets('says what went wrong, until the next press', (tester) async {
      use();
      String? secret;
      await tester.pumpWidget(row(() async => secret));
      Future<void> copy() async {
        await tester.tap(find.byTooltip('Copy Password'));
        await tester.pumpAndSettle();
      }

      await copy();
      expect(find.text('Not available now'), findsOneWidget);
      secret = _secret;
      files.clipboardHeld = true;
      await copy();
      await tester.pump(const Duration(minutes: 1));
      expect(find.text('It could not be copied. Try again.'), findsOneWidget);
      files.clipboardHeld = false;
      await copy();
      expect(find.text('Copied, cleared in 30 s'), findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
    });

    testWidgets('of another secret says nothing of the one before', (
      tester,
    ) async {
      use();
      final late = Completer<String?>();
      await tester.pumpWidget(row(() => late.future));
      await tester.tap(find.byTooltip('Copy Password'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('One moment…'), findsOneWidget);
      await tester.pumpWidget(row(_fetch, id: 'b'));
      expect(find.text('One moment…'), findsNothing);
      late.complete(_secret);
      await tester.pumpAndSettle();
      expect(find.textContaining('Copied'), findsNothing);
      expect(files.written, isNull, reason: 'it was called off');
    });

    testWidgets('starts again after the other button said its own', (
      tester,
    ) async {
      use();
      var copies = 0;
      final never = Completer<String?>();
      Future<String?>? next;
      await tester.pumpWidget(
        row(() {
          copies++;
          return next ?? never.future;
        }),
      );
      await tester.tap(find.byTooltip('Copy Password'));
      await tester.pump(const Duration(seconds: 1));
      next = Future.value();
      await tester.tap(find.byTooltip('Show Password'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Not available now'), findsOneWidget);
      next = Future.value(_secret);
      await tester.tap(find.byTooltip('Copy Password'));
      await tester.pumpAndSettle();
      expect([copies, there()], [3, _secret]);
      expect(await _soon(tester, clearSecretCopy()), isTrue);
    });

    testWidgets('of a row that went copies nothing', (tester) async {
      use();
      final late = Completer<String?>();
      await tester.pumpWidget(row(() => late.future));
      await tester.tap(find.byTooltip('Copy Password'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      late.complete(_secret);
      await tester.pump(const Duration(minutes: 5));
      expect(files.written, isNull);
    });

    testWidgets('starts again when nothing ever came, and says that it waits', (
      tester,
    ) async {
      use();
      final asked = <Completer<String?>>[];
      await tester.pumpWidget(
        row(() {
          asked.add(Completer());
          return asked.last.future;
        }),
      );
      await tester.tap(find.byTooltip('Copy Password'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('Copy Password'));
      expect(asked, hasLength(1), reason: 'a double click');
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('One moment…'), findsOneWidget);
      // Shown and hidden beside it.
      await tester.tap(find.byTooltip('Show Password'));
      await tester.pump();
      asked.last.complete('seen');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Hide Password'));
      await tester.pumpAndSettle();
      expect(find.text('One moment…'), findsOneWidget);

      await tester.tap(find.byTooltip('Copy Password'));
      await tester.pump();
      expect(asked, hasLength(3));
      asked.first.complete('late');
      await tester.pumpAndSettle();
      expect(files.written, isNull);
      asked.last.complete(_secret);
      await tester.pumpAndSettle();
      expect(there(), _secret);
      expect(find.text('Copied, cleared in 30 s'), findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
    });
  });
}
