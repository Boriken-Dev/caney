import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:caney/src/shell/punycode.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// Stands in for the system: keeps what it was asked to open. A browser is not asked this way, so what looks at it is
/// left out there.
final class _System extends UrlLauncherPlatform
    with MockPlatformInterfaceMixin {
  final asked = <String>[];
  bool refuses = false;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    asked.add(url);
    return !refuses;
  }
}

/// The address as it is shown: all of it, and the part set off from the rest.
(String, String) _shown(WidgetTester tester) {
  final address = tester.widget<Text>(find.byKey(const Key('address')));
  final whole = address.textSpan!.toPlainText();
  final off = <String>[];
  address.textSpan!.visitChildren((span) {
    if (span is TextSpan && span.style?.fontWeight == FontWeight.bold) {
      off.add(span.text!);
    }
    return true;
  });
  return (whole, off.join());
}

void main() {
  final system = _System();
  late UrlLauncherPlatform before;
  final copied = <Object?>[];

  setUp(() {
    before = UrlLauncherPlatform.instance;
    UrlLauncherPlatform.instance = system;
    system
      ..asked.clear()
      ..refuses = false;
    copied.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text']);
          }
          return null;
        });
  });
  tearDown(() {
    UrlLauncherPlatform.instance = before;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  final answers = <bool>[];
  setUp(answers.clear);

  Widget app(
    String address, {
    Set<String> trusted = const {},
    ShellWords? words,
  }) => MaterialApp(
    builder: (context, child) =>
        words == null ? child! : ShellWordsScope(words: words, child: child!),
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          autofocus: true,
          onPressed: () async => answers.add(
            await openAddress(context, Uri.parse(address), trusted: trusted),
          ),
          child: const Text('Go'),
        ),
      ),
    ),
  );

  /// Presses, and waits until Open takes a press.
  Future<void> go(WidgetTester tester) async {
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
  }

  group('a host in the letters of its language', () {
    // RFC 3492 and the registered forms of these names.
    const pairs = {
      'bücher': 'xn--bcher-kva',
      'münchen': 'xn--mnchen-3ya',
      '中国': 'xn--fiqs8s',
      'рф': 'xn--p1ai',
      'ليهمابتكلموشعربي؟': 'xn--egbpdaj6bu4bxfgehfvwxn',
      'ひとつ屋根の下2': 'xn--2-u9tlzr9756bt3uc0v',
    };

    test('is written in ASCII and read back', () {
      for (final MapEntry(key: written, value: ascii) in pairs.entries) {
        expect(asciiHost('$written.example'), '$ascii.example');
        expect(unicodeHost('$ascii.example'), '$written.example');
      }
    });

    test('of capitals, of the dots of CJK and of nothing to decode', () {
      expect(asciiHost('Bücher.Example'), 'xn--bcher-kva.example');
      expect(asciiHost('a．b。c'), 'a.b.c');
      expect(asciiHost('example.org'), 'example.org');
      expect(unicodeHost('xn--.example'), 'xn--.example');
      expect(unicodeHost('xn--zz!!.example'), 'xn--zz!!.example');
      expect(unicodeHost('xn--99999999999.example'), 'xn--99999999999.example');
    });
  });

  testWidgets('it shows the whole address with its host set off, and opens it '
      'at the press of Open', (tester) async {
    await tester.pumpWidget(app('https://docs.example.org:8443/a?b=c#d'));
    await go(tester);
    expect(system.asked, isEmpty);
    expect(find.text('Open this address?'), findsOneWidget);
    expect(_shown(tester), (
      'https://docs.example.org:8443/a?b=c#d',
      'docs.example.org',
    ));
    expect(find.textContaining('reads as'), findsNothing);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(system.asked, ['https://docs.example.org:8443/a?b=c#d']);
    expect(answers, [true]);
    expect(find.byType(ShellDialog), findsNothing);
  }, skip: kIsWeb);

  testWidgets('it is not opened when the person leaves it, by Cancel, which '
      'has the keys, or by Escape', (tester) async {
    await tester.pumpWidget(app('https://example.org/'));
    await go(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(ShellDialog), findsNothing);
    await go(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await go(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(answers, [false, false, false]);
    expect(system.asked, isEmpty);
  }, skip: kIsWeb);

  testWidgets('a host in other letters is shown in both forms and opened as '
      'the ASCII one', (tester) async {
    await tester.pumpWidget(app('https://Bücher.example/liste'));
    await go(tester);
    expect(_shown(tester), (
      'https://xn--bcher-kva.example/liste',
      'xn--bcher-kva.example',
    ));
    expect(find.text('Its host reads as bücher.example'), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(system.asked, ['https://xn--bcher-kva.example/liste']);
  }, skip: kIsWeb);

  testWidgets('one written in ASCII is shown as it reads too, with what hides '
      'in it shown', (tester) async {
    // xn--ab-m1t is "a", a right-to-left override, "b".
    final hidden = asciiHost('a\u202Eb');
    await tester.pumpWidget(app('https://$hidden.example/'));
    await go(tester);
    expect(find.text('Its host reads as a<U+202E>b.example'), findsOneWidget);
  });

  testWidgets('a host the app names is opened with no question', (
    tester,
  ) async {
    await tester.pumpWidget(
      app('https://Docs.Example.org./x', trusted: {'docs.example.org'}),
    );
    await go(tester);
    expect(find.byType(ShellDialog), findsNothing);
    expect(system.asked, ['https://docs.example.org./x']);
    expect(answers, [true]);
    // Nobody else's: not one under it, and not one that ends the same.
    for (final other in [
      'https://a.docs.example.org/',
      'https://evildocs.example.org/',
    ]) {
      await tester.pumpWidget(app(other, trusted: {'docs.example.org'}));
      await go(tester);
      expect(find.text('Open this address?'), findsOneWidget, reason: other);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
  }, skip: kIsWeb);

  testWidgets('a named host in other letters is named in either form', (
    tester,
  ) async {
    for (final name in ['bücher.example', 'xn--bcher-kva.example']) {
      await tester.pumpWidget(app('https://bücher.example/', trusted: {name}));
      await go(tester);
      expect(find.byType(ShellDialog), findsNothing, reason: name);
    }
    expect(system.asked.length, 2);
  }, skip: kIsWeb);

  testWidgets('one with a name before its host is not opened, trusted or not, '
      'and says where it goes', (tester) async {
    await tester.pumpWidget(
      app(
        'https://bank.example@elsewhere.test/in',
        trusted: {'elsewhere.test', 'bank.example'},
      ),
    );
    await go(tester);
    expect(find.text('This address is not opened'), findsOneWidget);
    expect(
      find.text('It has a name before its host, which hides where it goes.'),
      findsOneWidget,
    );
    expect(_shown(tester), (
      'https://bank.example@elsewhere.test/in',
      'elsewhere.test',
    ));
    expect(find.text('Open'), findsNothing);
    await tester.tap(find.text('Copy the address'));
    await tester.pump();
    expect(copied, ['https://bank.example@elsewhere.test/in']);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(answers, [false]);
    expect(system.asked, isEmpty);
  }, skip: kIsWeb);

  testWidgets('only http and https are opened', (tester) async {
    for (final address in [
      'mailto:a@example.org',
      'file:///etc/passwd',
      'javascript:alert(1)',
      'https:///path',
      'docs/page',
    ]) {
      await tester.pumpWidget(app(address));
      await go(tester);
      expect(
        find.text('Only http and https addresses are opened.'),
        findsOneWidget,
        reason: address,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    }
    expect(system.asked, isEmpty);
    expect(answers, everyElement(false));
  }, skip: kIsWeb);

  testWidgets('where the system does not open it the address stays, to be '
      'copied', (tester) async {
    system.refuses = true;
    for (final trusted in [
      <String>{},
      {'example.org'},
    ]) {
      await tester.pumpWidget(app('https://example.org/a', trusted: trusted));
      await go(tester);
      if (trusted.isEmpty) {
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
      }
      expect(find.byType(ShellDialog), findsOneWidget);
      expect(
        find.text('The system did not open it. Copy it and open it yourself.'),
        findsOneWidget,
      );
      expect(_shown(tester).$1, 'https://example.org/a');
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    }
    expect(answers, [false, false]);
  }, skip: kIsWeb);

  testWidgets('its words are the app\'s', (tester) async {
    await tester.pumpWidget(
      app('https://bücher.example/', words: AppWords('es').shell),
    );
    await go(tester);
    expect(find.text('¿Abrir esta dirección?'), findsOneWidget);
    expect(
      find.text('El nombre del sitio se lee bücher.example'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
  });

  testWidgets('a remote goes to Open and presses it, in a narrow window with '
      'text at twice its size from right to left', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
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
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              autofocus: true,
              onPressed: () => openAddress(
                context,
                Uri.parse(
                  'https://example.org/a/very/long/path/that/goes/on/and/on',
                ),
              ),
              child: const Text('Go'),
            ),
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 500));
    // Where they do not fit beside each other, Open is above Cancel; beside it, to its left.
    final above =
        tester.getCenter(find.text('Open')).dy <
        tester.getCenter(find.text('Cancel')).dy;
    await tester.sendKeyEvent(
      above ? LogicalKeyboardKey.arrowUp : LogicalKeyboardKey.arrowLeft,
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(system.asked, [
      'https://example.org/a/very/long/path/that/goes/on/and/on',
    ]);
  }, skip: kIsWeb);
}
