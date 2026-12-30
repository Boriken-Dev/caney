import 'dart:async';

import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:caney/src/shell/punycode.dart';
import 'package:caney/src/shell/web_host.dart';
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

  /// An answer the test gives when it likes.
  Completer<bool>? waits;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    asked.add(url);
    return waits?.future ?? !refuses;
  }
}

/// The address as it is shown: all of it, and the part set off from the rest.
(String, String) _shown(WidgetTester tester) {
  final address = tester.widget<Text>(find.byKey(const Key('address')));
  final whole = address.textSpan!.toPlainText(includeSemanticsLabels: false);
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
      ..refuses = false
      ..waits = null;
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

  // Here as well as in the dialog's tests, which a browser does not run: its integers are not the machine's.
  test('a host is read the same everywhere', () {
    expect(
      [
        for (final host in [
          '2130706433',
          '4294967295',
          '4294967296',
          '99999999999999999999',
          '1.16777215',
          '1.1.65535',
          '1.1.1.256',
          'a\uac00.example',
          '\u1100\u1161.example',
          '\u03b5\u0301.example',
          '\u03ad.example',
          '.',
          'a..b',
        ])
          webHost(host),
      ],
      [
        '127.0.0.1',
        '255.255.255.255',
        null,
        null,
        '1.255.255.255',
        '1.1.255.255',
        null,
        'xn--a-3x5e.example',
        null,
        null,
        'xn--ixa.example',
        '.',
        'a..b',
      ],
    );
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
    expect(find.text('Its host reads as'), findsOneWidget);
    expect(find.text('bücher.example'), findsOneWidget);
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
    expect(find.text('Its host reads as'), findsOneWidget);
    expect(find.text('a<U+202E>b.example'), findsOneWidget);
    // A browser refuses such a name, and so does this.
    expect(find.text('This address is not opened'), findsOneWidget);
    expect(find.text('Open'), findsNothing);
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
    expect(find.text('El nombre del sitio se lee'), findsOneWidget);
    expect(find.text('bücher.example'), findsOneWidget);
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

  testWidgets('a numeric host is shown, and opened, as the address a browser '
      'goes to', (tester) async {
    for (final MapEntry(key: written, value: host) in {
      'https://2130706433/': '127.0.0.1',
      'https://0x7f.1/': '127.0.0.1',
      'https://127.1/': '127.0.0.1',
      'https://017700000001/': '127.0.0.1',
      'https://127.0.0.1./': '127.0.0.1',
      'https://0xc0.0250.1/': '192.168.0.1',
      'https://0x/': '0.0.0.0',
      'https://[0:0:0:0:0:0:0:1]/': '::1',
      'https://[::FFFF:127.0.0.1]/': '::ffff:7f00:1',
      'https://[1:0:0:2:0:0:0:3]/': '1:0:0:2::3',
    }.entries) {
      system.asked.clear();
      await tester.pumpWidget(app(written));
      await go(tester);
      final whole = host.contains(':') ? 'https://[$host]/' : 'https://$host/';
      expect(_shown(tester), (whole, host), reason: written);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(system.asked, [whole], reason: written);
    }
  }, skip: kIsWeb);

  testWidgets('a host a browser would refuse, or read as another, is not '
      'opened', (tester) async {
    for (final address in [
      'https://256.1.1.1.1/',
      'https://1.2.3.4.5/',
      'https://09.1/',
      'https://4294967296/',
      'https://foo.09/',
      'https://a.1./',
      // A browser goes to xn--i-9bb.com, not to i.com.
      'https://\u0130.com/',
      // Mapped to other letters: full width, a unit, a sharp S in capitals.
      'https://\uff21.example/',
      'https://\uff11\uff12\uff17.0.0.1/',
      'https://\u3392.example/',
      'https://\u1e9e.example/',
      // A browser composes the u and its dots.
      'https://bu\u0308cher.example/',
      // It drops a soft hyphen and a zero width space.
      'https://b\u00adc.example/',
      'https://a\u200bb.example/',
      'https://a%2Fb/',
      'https://a%20b/',
      'https://xn--zz!!.example/',
      'https://xn--bcher-.example/',
      'https://[fe80::1%25en0]/',
    ]) {
      await tester.pumpWidget(app(address));
      await go(tester);
      expect(find.text('Open'), findsNothing, reason: address);
      expect(
        find.text('It is not written as an address that can be opened.'),
        findsOneWidget,
        reason: address,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    }
    expect(system.asked, isEmpty);
  }, skip: kIsWeb);

  testWidgets('a capital is a small letter to a browser, and the letters it '
      'keeps are kept', (tester) async {
    for (final MapEntry(key: written, value: host) in {
      'https://B\u00dcCHER.example/': 'xn--bcher-kva.example',
      'https://\u03a3.example/': 'xn--4xa.example',
      'https://fa\u00df.example/': 'xn--fa-hia.example',
      'https://\u0915\u093c\u093f.example/': 'xn--11b2fj.example',
      'https://\ud55c\uad6d.example/': 'xn--3e0b707e.example',
      'https://ex%41mple.org/': 'example.org',
    }.entries) {
      await tester.pumpWidget(app(written));
      await go(tester);
      expect(_shown(tester).$2, host, reason: written);
      expect(find.text('Open'), findsOneWidget, reason: written);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a name longer than a name can be is refused before it is '
      'written in ASCII', (tester) async {
    for (final host in [
      '${'\u4e2d' * 64}.example',
      '${'a' * 64}.example',
      List.filled(4, 'a' * 63).join('.'),
      // 8000 letters took a second and a half to encode.
      String.fromCharCodes(List.generate(8000, (i) => 0x4E00 + i)),
    ]) {
      await tester.pumpWidget(app('https://$host/'));
      await go(tester);
      expect(find.text('Open'), findsNothing, reason: '${host.length}');
      expect(_shown(tester).$1, isNot(contains('xn--')));
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(app('https://${'a' * 63}.example/'));
    await go(tester);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('the host has a ground of its own and a name for a screen '
      'reader', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(app('https://docs.example.org/a'));
    await go(tester);
    final address = find.byKey(const Key('address'));
    final look = LookTokens.of(tester.element(address));
    final grounds = <Color?>[];
    tester.widget<Text>(address).textSpan!.visitChildren((span) {
      if (span is TextSpan && span.style?.fontWeight == FontWeight.bold) {
        grounds.add(span.style!.backgroundColor);
      }
      return true;
    });
    expect(grounds, [isNot(anyOf(isNull, look.raised))]);
    expect(find.semantics.byLabel(RegExp('host: docs.example.org')), findsOne);
    semantics.dispose();
  });

  testWidgets('the host as it reads is from left to right in an app that is '
      'not', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: app('https://b\u00fccher.example/'),
      ),
    );
    await go(tester);
    expect(
      tester.widget<Text>(find.text('b\u00fccher.example')).textDirection,
      TextDirection.ltr,
    );
  });

  testWidgets('the end of a long host is in view beside Open, in a narrow '
      'window with text at twice its size', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final long =
        'accounts.bank.example.${'a' * 60}.${'b' * 60}.'
        '${'c' * 60}.evil.test';
    for (final (host, end) in [
      (long, 'evil.test'),
      ('login.bank.example.${'a' * 30}.co.uk', '${'a' * 30}.co.uk'),
    ]) {
      await tester.pumpWidget(app('https://$host/'));
      await go(tester);
      expect(tester.takeException(), isNull);
      final said = find.text('Its host ends in $end');
      expect(said.hitTestable(), findsOneWidget, reason: end);
      expect(
        tester.getRect(said).bottom,
        lessThan(tester.getRect(find.text('Open')).top),
        reason: end,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(app('https://docs.example.org/'));
    await go(tester);
    expect(find.textContaining('ends in'), findsNothing);
  });

  testWidgets('left while the system is opening it, it answers what the '
      'system did', (tester) async {
    for (final opened in [true, false]) {
      answers.clear();
      system.waits = Completer<bool>();
      await tester.pumpWidget(app('https://example.org/'));
      await go(tester);
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      system.waits!.complete(opened);
      await tester.pumpAndSettle();
      expect(answers, [opened]);
      expect(find.byType(ShellDialog), findsNothing);
    }
  }, skip: kIsWeb);

  testWidgets('a named host is opened unasked over https alone', (
    tester,
  ) async {
    await tester.pumpWidget(
      app('http://docs.example.org/', trusted: {'docs.example.org'}),
    );
    await go(tester);
    expect(find.text('Open this address?'), findsOneWidget);
    expect(system.asked, isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    // A named number is that number however either is written.
    await tester.pumpWidget(app('https://127.1/', trusted: {'0x7f.0.0.1'}));
    await go(tester);
    expect(find.byType(ShellDialog), findsNothing);
    expect(system.asked, ['https://127.0.0.1/']);
  }, skip: kIsWeb);

  testWidgets('the address can be copied before it is opened', (tester) async {
    await tester.pumpWidget(app('https://b\u00fccher.example/a?b=1'));
    await go(tester);
    await tester.tap(find.text('Copy the address'));
    await tester.pump();
    expect(copied, ['https://xn--bcher-kva.example/a?b=1']);
    expect(find.text('Open'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    // A browser's clipboard is its own, not the one stood in for here.
  }, skip: kIsWeb);

  group('an address that is still a text', () {
    Widget text(String address, {bool mail = false}) => MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answers.add(
              await openAddressText(context, address, mail: mail),
            ),
            child: const Text('Go'),
          ),
        ),
      ),
    );

    testWidgets('one that is an address is asked about as one', (tester) async {
      await tester.pumpWidget(text('https://Docs.example.org/a%20b'));
      await go(tester);
      expect(_shown(tester), (
        'https://docs.example.org/a%20b',
        'docs.example.org',
      ));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(system.asked, ['https://docs.example.org/a%20b']);
      expect(answers, [true]);
    }, skip: kIsWeb);

    testWidgets('one that is none is shown as written, what hides in it '
        'shown, with a copy of that', (tester) async {
      for (final MapEntry(key: written, value: seen) in {
        'https://example.org/a b': 'https://example.org/a b',
        'https://exam\u202eple.org/': 'https://exam<U+202E>ple.org/',
        'https://example.org\\@elsewhere.test/':
            'https://example.org\\@elsewhere.test/',
        'https://[': 'https://[',
        'https://example.org/\n/x': 'https://example.org/<U+000A>/x',
      }.entries) {
        copied.clear();
        await tester.pumpWidget(text(written));
        await go(tester);
        expect(find.text('This address is not opened'), findsOneWidget);
        expect(find.text('Open'), findsNothing, reason: seen);
        expect(_shown(tester).$1, seen);
        // A browser's clipboard is its own, not the one stood in for here.
        if (!kIsWeb) {
          await tester.tap(find.text('Copy the address'));
          await tester.pump();
          expect(copied, [seen]);
        }
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 3));
      }
      expect(system.asked, isEmpty);
    });

    testWidgets('a link inside a text is no web address', (tester) async {
      await tester.pumpWidget(text('docs/page.md'));
      await go(tester);
      expect(
        find.text('Only http and https addresses are opened.'),
        findsOneWidget,
      );
      expect(_shown(tester).$1, 'docs/page.md');
    });

    testWidgets('mail is written where the app takes it, its hosts set off', (
      tester,
    ) async {
      await tester.pumpWidget(text('mailto:ana@example.org'));
      await go(tester);
      expect(find.text('Open'), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      const two = 'mailto:ana@example.org,bo@elsewhere.test?subject=a@b';
      await tester.pumpWidget(text(two, mail: true));
      await go(tester);
      expect(_shown(tester), (two, 'example.orgelsewhere.test'));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(system.asked, [two]);
    }, skip: kIsWeb);

    testWidgets('a mail host in other letters is read under it', (
      tester,
    ) async {
      await tester.pumpWidget(text('mailto:a@b\u00fccher.example', mail: true));
      await go(tester);
      expect(_shown(tester), (
        'mailto:a@b%C3%BCcher.example',
        'b%C3%BCcher.example',
      ));
      expect(find.text('b\u00fccher.example'), findsOneWidget);
    });

    testWidgets('mail with a text of several lines is offered', (tester) async {
      const lines = 'mailto:a@example.org?subject=hi&body=one%0D%0A%09two';
      await tester.pumpWidget(text(lines, mail: true));
      await go(tester);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('mail to nobody, from a user at a server, or with one more '
        'header hidden in it is not opened', (tester) async {
      for (final address in [
        'mailto:',
        'mailto://user@example.org',
        // One more header, coded: a recipient nobody sees named as one.
        'mailto:a@example.org%0D%0ABcc:b@elsewhere.test',
        'mailto:a@example.org?subject=hi%0d%0aBcc:b@elsewhere.test',
        'mailto:a@example.org?body=hi&subject=x%0ABcc:b@elsewhere.test',
        'mailto:a@example.org?body=a%00b',
      ]) {
        await tester.pumpWidget(text(address, mail: true));
        await go(tester);
        expect(find.text('Open'), findsNothing, reason: address);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
      }
    });
  });
}
