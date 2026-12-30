// What a link does, which addresses may be opened and by whose press, how the keys and a screen reader reach one, and how what
// cannot be seen in a text is shown.
import 'package:caney/caney.dart';
import 'package:caney/markdown.dart';
import 'package:caney/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../shell/text_support.dart';
import 'support.dart';

final class _Launcher extends UrlLauncherPlatform
    with MockPlatformInterfaceMixin {
  final launched = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add(url);
    return true;
  }
}

final _followed = <(String, String)>[];

void _follow(BuildContext context, String address, String label) =>
    _followed.add((address, label));

final _files = <(String, String)>[];

void _file(BuildContext context, String path, String label) =>
    _files.add((path, label));

Future<void> _show(
  WidgetTester tester,
  String text, {
  MarkdownLinkPress? onLink,
  MarkdownFilePress? onFile,
  MarkdownFilePress? onNetworkFile,
  bool Function(String)? opens,
  List<MarkdownWords> words = const [],
  Steering? steering,
  bool scrolls = false,
  bool opensLinks = true,
}) => tester.pumpWidget(
  page(
    MarkdownView(
      text,
      onLink: onLink,
      onFile: onFile,
      onNetworkFile: onNetworkFile,
      followsAlso: opens,
      words: words,
      scrolls: scrolls,
      opensLinks: opensLinks,
    ),
    steering: steering,
    bare: scrolls,
  ),
);

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// The words of the link that has the focus, as a screen reader is told of them.
String? _focused(WidgetTester tester) {
  String? found;
  void visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    if (data.flagsCollection.isFocused.toBoolOrNull() == true &&
        data.flagsCollection.isLink) {
      found = data.label;
    }
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return found;
}

List<SemanticsData> _links(WidgetTester tester) => [
  for (final node in _linkNodes(tester)) node.getSemanticsData(),
];

List<SemanticsNode> _linkNodes(WidgetTester tester) {
  final links = <SemanticsNode>[];
  void visit(SemanticsNode node) {
    if (node.getSemanticsData().flagsCollection.isLink) links.add(node);
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return links;
}

void _act(WidgetTester tester, int node, SemanticsAction action) => tester
    .binding
    .renderViews
    .first
    .owner!
    .semanticsOwner!
    .performAction(node, action);

/// The rings drawn around links.
List<Rect> _rings(WidgetTester tester) {
  final rings = <Rect>[];
  final canvas = _Rings(rings);
  for (final render in tester.allRenderObjects) {
    if ('${render.runtimeType}' != 'RenderLinkStops') continue;
    final at = (render as RenderBox).localToGlobal(Offset.zero);
    (render as dynamic).paintRings(canvas, at);
  }
  return rings;
}

class _Rings extends Fake implements Canvas {
  _Rings(this.rings);

  final List<Rect> rings;

  @override
  void drawRect(Rect rect, Paint paint) => rings.add(rect);

  @override
  void drawRRect(RRect rrect, Paint paint) => rings.add(rrect.outerRect);
}

/// Presses the dialog's Open, which takes a press only after a moment.
Future<void> _open(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 500));
  await tester.tap(find.widgetWithText(FilledButton, 'Open'));
  await tester.pumpAndSettle();
}

const _three =
    'see [one](https://example.org/1), [two](https://example.org/2) and\n\n- [three](https://example.org/3)';

void main() {
  late _Launcher launcher;
  setUp(() {
    _followed.clear();
    _files.clear();
    UrlLauncherPlatform.instance = launcher = _Launcher();
  });

  group('a press:', () {
    testWidgets('gives the app the address and the words, in the click', (
      tester,
    ) async {
      await _show(
        tester,
        '[the *page*](https://example.org/a%20b?x=1#y) <https://example.org/auto> www.example.org a@example.org',
        onLink: _follow,
      );
      for (final words in [
        'the page',
        'https://example.org/auto',
        'www.example.org',
        'a@example.org',
      ]) {
        // Nothing is pumped between the press and the look at what it did.
        await tester.tapAt(placeOfWords(tester, words).center);
      }
      expect(_followed, [
        ('https://example.org/a%20b?x=1#y', 'the page'),
        ('https://example.org/auto', 'https://example.org/auto'),
        ('http://www.example.org', 'www.example.org'),
        ('mailto:a@example.org', 'a@example.org'),
      ]);
      expect(launcher.launched, isEmpty);
    });

    testWidgets('with no callback asks about the address, and opens nothing', (
      tester,
    ) async {
      final copies = Copies(tester);
      const address =
          'https://docs.example.org:8443/a/very/long/path?and=query';
      await _show(tester, '[safe words]($address)');
      await tapWords(tester, 'safe words');
      await tester.pumpAndSettle();
      // The question every address of an app's is asked by.
      final dialog = find.byType(ShellDialog);
      expect(find.text('Open this address?'), findsOneWidget);
      expect(shown(tester, dialog), contains(address));
      // The host stands out of the rest.
      expect(styleOf(tester, 'docs.example.org').fontWeight, FontWeight.bold);
      expect(
        find.ancestor(of: find.text('Open'), matching: find.byType(HeldBack)),
        findsOneWidget,
      );
      expect(copies.all, isEmpty);
      expect(launcher.launched, isEmpty);
      await tester.tap(find.byType(CopyButton));
      await tester.pump();
      expect(copies.all, [address]);
      expect(launcher.launched, isEmpty);
      // In a browser the press would leave the test for the address itself.
      if (kIsWeb) return;
      await _open(tester);
      expect(launcher.launched, [address]);
      expect(dialog, findsNothing);
    });

    testWidgets('the dialog is left by Escape', (tester) async {
      await _show(tester, '[a](https://example.org)');
      await tapWords(tester, 'a');
      await tester.pumpAndSettle();
      await _key(tester, LogicalKeyboardKey.escape);
      expect(find.byType(ShellDialog), findsNothing);
      expect(launcher.launched, isEmpty);
    });

    testWidgets('a mail address is offered to open', (tester) async {
      await _show(tester, '[write](mailto:a@example.org)');
      await tapWords(tester, 'write');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Open'), findsOneWidget);
      // In a browser the press could open the mail program.
      if (kIsWeb) return;
      await _open(tester);
      expect(launcher.launched, ['mailto:a@example.org']);
    });

    // What is never opened, even where the app takes every address.
    for (final address in [
      'javascript:alert(1)',
      'JavaScript:alert(1)',
      'javascript&colon;alert(1)',
      'java&#9;script:alert(1)',
      'vbscript:x',
      'data:text/html,<b>',
      'file:///etc/passwd',
      'https://bank.example@elsewhere.test/',
      'https://user:secret@example.org/',
    ]) {
      testWidgets('never opens $address', (tester) async {
        await _show(
          tester,
          '[x]($address)',
          onLink: _follow,
          opens: (_) => true,
        );
        await tapWords(tester, 'x');
        await tester.pumpAndSettle();
        expect(_followed, isEmpty);
        expect(find.byType(ShellDialog), findsOneWidget);
        expect(find.widgetWithText(FilledButton, 'Open'), findsNothing);
        expect(launcher.launched, isEmpty);
      });
    }

    // What is not opened unless the app takes it.
    for (final address in [
      'docs/page.md',
      '/absolute',
      '#part',
      '//example.org/x',
      'ftp://example.org',
      'app://settings',
      'tel:123',
      'mailto://evil.test/me@good.test',
      r'https:\\example.org\@other.test',
    ]) {
      testWidgets('leaves $address to the app', (tester) async {
        await _show(tester, '[x]($address)', onLink: _follow);
        await tapWords(tester, 'x');
        await tester.pumpAndSettle();
        expect(_followed, isEmpty);
        expect(find.widgetWithText(FilledButton, 'Open'), findsNothing);
      });
    }

    testWidgets('gives the app what it says it takes', (tester) async {
      await _show(
        tester,
        '[a](docs/page.md) [b](https://example.org) [c](app:x)',
        onLink: _follow,
        opens: (address) => address.startsWith('docs/'),
      );
      await tapWords(tester, 'a');
      await tapWords(tester, 'c');
      await tester.pumpAndSettle();
      expect(_followed, [('docs/page.md', 'a')]);
    });

    testWidgets('a link with no words shows its address', (tester) async {
      await _show(tester, '[](https://example.org/hidden)', onLink: _follow);
      expect(shown(tester), ['https://example.org/hidden']);
    });

    testWidgets('a linked picture is its words', (tester) async {
      await _show(
        tester,
        '[![logo](https://example.org/i.png)](https://example.org/home)',
        onLink: _follow,
      );
      await tapWords(tester, 'logo');
      expect(_followed, [('https://example.org/home', 'logo')]);
    });
  });

  group('the app\'s own words', () {
    final words = [
      MarkdownWords(
        pattern: RegExp(r'M-(\d+)'),
        address: (match) => match[1] == '0' ? null : 'app:mission/${match[1]}',
      ),
      MarkdownWords(
        pattern: RegExp(r'[\w/]+\.md'),
        address: (match) => match[0],
        asCode: true,
      ),
    ];

    testWidgets('are links where it says so', (tester) async {
      await _show(
        tester,
        'see M-12, M-0 and `M-3`, `notes/a.md` but not b.md or [M-4](https://example.org)',
        onLink: _follow,
        words: words,
      );
      expect(
        shown(tester).single,
        'see M-12, M-0 and M-3, notes/a.md but not b.md or M-4',
      );
      for (final link in ['M-12', 'M-0', 'M-3', 'notes/a.md', 'b.md', 'M-4']) {
        await tester.tapAt(placeOfWords(tester, link).center);
      }
      expect(_followed, [
        ('app:mission/12', 'M-12'),
        ('notes/a.md', 'notes/a.md'),
        ('https://example.org', 'M-4'),
      ]);
      expect(styleOf(tester, 'notes/a.md').fontFamily, 'monospace');
    });

    testWidgets('a pattern that matches nothing ends', (tester) async {
      await _show(
        tester,
        'abc',
        words: [MarkdownWords(pattern: RegExp('x*'), address: (_) => 'app:x')],
      );
      expect(shown(tester), ['abc']);
    });
  });

  group('keys:', () {
    testWidgets('Tab goes to each link, Enter and select press it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _show(tester, _three, onLink: _follow);
      expect(_rings(tester), isEmpty);
      for (final (words, key) in [
        ('one', LogicalKeyboardKey.enter),
        // In a browser the select key presses only where arrows steer.
        ('two', kIsWeb ? LogicalKeyboardKey.enter : LogicalKeyboardKey.select),
        ('three', LogicalKeyboardKey.space),
      ]) {
        await _key(tester, LogicalKeyboardKey.tab);
        expect(_focused(tester), words);
        final ring = _rings(tester).single;
        expect(ring.contains(placeOfWords(tester, words).center), isTrue);
        await _key(tester, key);
        expect(_followed.last.$2, words);
      }
      handle.dispose();
    });

    testWidgets('a link over two lines has a ring around each', (tester) async {
      await tester.pumpWidget(
        page(
          const MarkdownView(
            'words and [a link that goes on and on over the end of a line](https://example.org)',
          ),
          width: 240,
        ),
      );
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_rings(tester).length, greaterThan(1));
    });

    testWidgets('a remote\'s arrows reach every link', (tester) async {
      await _show(tester, _three, onLink: _follow, steering: Steering.arrows);
      final walk = await walkWithArrows((key) => _key(tester, key));
      expect(walk.reached, hasLength(3));
      expect(walk.missed, isEmpty);
      expect(walk.traps, isEmpty);
      expect(walk.lost, isEmpty);
    });

    testWidgets('a long text with no link scrolls by the arrows', (
      tester,
    ) async {
      await _show(
        tester,
        [for (var i = 0; i < 200; i++) 'paragraph $i'].join('\n\n'),
        steering: Steering.arrows,
        scrolls: true,
      );
      final before = tester.getTopLeft(prose('paragraph 3')).dy;
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(prose('paragraph 0'), findsNothing);
      expect(before, greaterThan(0));
    });

    testWidgets('a remote scrolls a long text to the links below', (
      tester,
    ) async {
      await _show(
        tester,
        '[top](https://example.org/1)\n\n${'line\n\n' * 100}[bottom](https://example.org/2)',
        onLink: _follow,
        steering: Steering.arrows,
        scrolls: true,
      );
      for (var i = 0; i < 60 && _followed.lastOrNull?.$2 != 'bottom'; i++) {
        await _key(tester, LogicalKeyboardKey.arrowDown);
        await _key(tester, LogicalKeyboardKey.select);
      }
      expect(_followed.last.$2, 'bottom');
    });

    testWidgets('a wide block is scrolled sideways by the arrows', (
      tester,
    ) async {
      await tester.pumpWidget(
        page(const MarkdownView('```\n${'x '}\n```'), width: 300),
      );
      await _key(tester, LogicalKeyboardKey.tab);
      // Nothing to scroll: the copy button is the only stop.
      final stops = FocusManager.instance.rootScope.traversalDescendants;
      expect(
        stops.where((node) => node.canRequestFocus && node is! FocusScopeNode),
        hasLength(1),
      );
      // Anew: at the last stop a browser's Tab leaves the page, and does not begin again.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        page(MarkdownView('```\n${'wide ' * 100}\n```'), width: 300),
      );
      await tester.pumpAndSettle();
      await _key(tester, LogicalKeyboardKey.tab);
      final before = tester.getTopLeft(prose('wide wide')).dx;
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(tester.getTopLeft(prose('wide wide')).dx, lessThan(before));
    });
  });

  group('a link under the press or the focus as the text changes:', () {
    const before = 'x [one] and [two](https://safe.test/)';
    const grown = '$before\n\n[one]: https://evil.test/\n\nmore';

    testWidgets('a press goes to what was under it', (tester) async {
      await _show(tester, before, onLink: _follow);
      final press = await tester.startGesture(
        placeOfWords(tester, 'two').center,
      );
      await _show(tester, grown, onLink: _follow);
      await press.up();
      await tester.pumpAndSettle();
      expect(
        _followed.map((each) => each.$1),
        isNot(contains('https://evil.test/')),
      );
      expect(_followed, anyOf(isEmpty, [('https://safe.test/', 'two')]));
    });

    testWidgets('a press is dropped when its link goes', (tester) async {
      await _show(tester, '[a](https://a.test/) b', onLink: _follow);
      final press = await tester.startGesture(placeOfWords(tester, 'a').center);
      await _show(tester, '[a](https://other.test/) b', onLink: _follow);
      await press.up();
      await tester.pumpAndSettle();
      expect(_followed, isEmpty);
    });

    testWidgets('the focus stays on its link', (tester) async {
      final handle = tester.ensureSemantics();
      await _show(tester, before, onLink: _follow);
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_focused(tester), 'two');
      await _show(tester, grown, onLink: _follow);
      await tester.pumpAndSettle();
      expect(_focused(tester), 'two');
      await _key(tester, LogicalKeyboardKey.enter);
      expect(_followed, [('https://safe.test/', 'two')]);
      handle.dispose();
    });

    testWidgets('the focus goes to no link when its link goes', (tester) async {
      final handle = tester.ensureSemantics();
      await _show(
        tester,
        '[a](https://a.test/) [b](https://b.test/) [c](https://c.test/)',
        onLink: _follow,
      );
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_focused(tester), 'b');
      await _show(
        tester,
        '[a](https://a.test/) [c](https://c.test/)',
        onLink: _follow,
      );
      await tester.pumpAndSettle();
      expect(_focused(tester), isNull);
      await _key(tester, LogicalKeyboardKey.enter);
      expect(_followed, isEmpty);
      handle.dispose();
    });
  });

  group('never to the app, whatever it takes:', () {
    for (final address in [
      'https:user@evil.test',
      'https:///user@evil.test',
      'https:evil.test',
      'http:/evil.test',
      '%5C%5Cevil.test%5Cshare',
      'docs/a%00b',
      'docs/%E2%80%AEgnp.exe',
      'docs/%e2%80%8bx',
      'docs/a%0Ab%zz',
    ]) {
      testWidgets(address, (tester) async {
        await _show(
          tester,
          '[words]($address)',
          onLink: _follow,
          opens: (_) => true,
        );
        await tapWords(tester, 'words');
        await tester.pumpAndSettle();
        expect(_followed, isEmpty);
        expect(find.widgetWithText(FilledButton, 'Open'), findsNothing);
      });
    }
  });

  // A line end in a mail is its text's alone: elsewhere it can add a recipient.
  group('a line end coded outside a mail\'s text is only shown:', () {
    for (final address in [
      'mailto:me@e.test?subject=hi%0D%0ABcc:evil@x.test',
      'mailto:me@e.test%0D%0ABcc:evil@x.test',
      'mailto:me@e.test?subject=x?body=%0D%0ABcc:evil@x.test',
      'mailto:me@e.test&body=%0Aevil@x.test',
      'mailto:me@e.test?body=a&cc=%0Aevil@x.test',
      'mailto:me@e.test#?body=%0A',
    ]) {
      testWidgets(address, (tester) async {
        await _show(
          tester,
          '[words]($address)',
          onLink: _follow,
          opens: (_) => true,
        );
        await tapWords(tester, 'words');
        await tester.pumpAndSettle();
        expect(_followed, isEmpty);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('address')))
              .textSpan!
              .toPlainText(includeSemanticsLabels: false),
          address,
        );
      });
    }
  });

  testWidgets('a mail\'s text reaches the app with its lines', (tester) async {
    const address =
        'mailto:me@e.test?subject=hi&Body=one%0D%0Atwo%09three&cc=a@e.test';
    await _show(tester, '[write]($address)', onLink: _follow);
    await tapWords(tester, 'write');
    expect(_followed, [(address, 'write')]);
  });

  testWidgets('a mail address has its own host set off', (tester) async {
    await _show(tester, '[x](mailto:me@evil.test?subject=//good.test/hello)');
    await tapWords(tester, 'x');
    await tester.pumpAndSettle();
    final bold = <String>[];
    for (final rich in tester.widgetList<RichText>(
      find.bySubtype<RichText>(),
    )) {
      rich.text.visitChildren((span) {
        if (span is TextSpan && span.style?.fontWeight == FontWeight.bold) {
          bold.add(span.text ?? '');
        }
        return true;
      });
    }
    expect(bold, ['evil.test']);
  });

  for (final onLink in [_follow, null]) {
    testWidgets(
      'on touch a long press shows the address, ${onLink == null ? 'with no onLink' : 'onLink or not'}',
      (tester) async {
        await _show(
          tester,
          '[words](https://example.org/where)',
          onLink: onLink,
        );
        await tester.longPressAt(placeOfWords(tester, 'words').center);
        await tester.pumpAndSettle();
        expect(_followed, isEmpty);
        expect(find.widgetWithText(FilledButton, 'Open'), findsOneWidget);
      },
    );
  }

  testWidgets('the app\'s words count among the links of a block', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _show(
      tester,
      '- M-1\n' * 700,
      onLink: _follow,
      words: [
        MarkdownWords(pattern: RegExp(r'M-\d'), address: (m) => 'app:${m[0]}'),
      ],
    );
    expect(_links(tester), hasLength(500));
    handle.dispose();
  });

  testWidgets('a table written as lines keeps its addresses', (tester) async {
    final text =
        '| a |\n|--|\n| [x](https://example.org/x) |\n${'| c |\n' * 2500}';
    await tester.pumpWidget(
      page(MarkdownView(text, scrolls: true), bare: true),
    );
    expect(shown(tester).join('\n'), contains('x <https://example.org/x>'));
  });

  testWidgets('past 500 links in a block, a link is its words and address', (
    tester,
  ) async {
    for (final text in [
      '[a](https://example.org) ' * 501,
      '- [a](https://example.org)\n' * 501,
    ]) {
      // Without `scrolls`, so that all of a long list is built.
      await tester.pumpWidget(page(MarkdownView(text), key: ValueKey(text)));
      final all = shown(tester).join(' ');
      expect('<https://example.org>'.allMatches(all), hasLength(1));
      expect(all.trimRight(), endsWith('a <https://example.org>'));
    }
  });

  testWidgets('the address is shown on hover and on the keyboard\'s focus', (
    tester,
  ) async {
    await _show(tester, '[words](https://example.org/where)', onLink: _follow);
    final address = find.text('https://example.org/where');
    expect(address, findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(placeOfWords(tester, 'words').center);
    await tester.pumpAndSettle();
    expect(address, findsOneWidget);
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.click,
    );
    await mouse.moveTo(const Offset(700, 500));
    await tester.pumpAndSettle();
    expect(address, findsNothing);
    await _key(tester, LogicalKeyboardKey.tab);
    expect(address, findsOneWidget);
  });

  testWidgets('a screen reader hears links where they stand', (tester) async {
    final handle = tester.ensureSemantics();
    await _show(tester, _three, onLink: _follow);
    final links = _links(tester);
    expect(links.map((data) => data.label), ['one', 'two', 'three']);
    expect(links.every((data) => data.hasAction(SemanticsAction.tap)), isTrue);
    handle.dispose();
  });

  group('where no link is opened,', () {
    const outside = {
      'a link': '[words](https://example.org/x)',
      'a reference': '[words][a]\n\n[a]: https://example.org/x',
      'a cell': '| a |\n|---|\n| [words](https://example.org/x) |',
      'a footnote': 'one[^1]\n\n[^1]: [words](https://example.org/x)',
      'a linked picture':
          '[![words](https://example.org/i.png)](https://example.org/x)',
      'a mail': '[words](mailto:a@example.org)',
      'an address of another scheme': '[words](tel:123)',
    };
    void onlyShown(WidgetTester tester) {
      expect(find.byType(ShellDialog), findsOneWidget);
      expect(find.text('This address is not opened'), findsOneWidget);
      expect(
        find.text('Addresses in this text are only shown, never opened.'),
        findsOneWidget,
      );
      expect(find.text('Open'), findsNothing);
      expect(find.byType(CopyButton), findsOneWidget);
      expect(_followed, isEmpty);
      expect(launcher.launched, isEmpty);
    }

    for (final MapEntry(key: name, value: text) in outside.entries) {
      for (final taken in [true, false]) {
        testWidgets('$name is shown, ${taken ? 'with' : 'without'} an onLink', (
          tester,
        ) async {
          await _show(
            tester,
            text,
            onLink: taken ? _follow : null,
            opensLinks: false,
          );
          await tapWords(tester, 'words');
          await tester.pumpAndSettle();
          onlyShown(tester);
          await _key(tester, LogicalKeyboardKey.escape);
          expect(find.byType(ShellDialog), findsNothing);
          await tester.longPressAt(placeOfWords(tester, 'words').center);
          await tester.pumpAndSettle();
          onlyShown(tester);
        });
      }
    }

    testWidgets('the keys and a screen reader show it, and it is copied', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final copies = Copies(tester);
      await _show(
        tester,
        '[words](https://example.org/x)',
        onLink: _follow,
        opensLinks: false,
      );
      for (final action in [SemanticsAction.tap, SemanticsAction.longPress]) {
        _act(tester, _linkNodes(tester).single.id, action);
        await tester.pumpAndSettle();
        onlyShown(tester);
        await _key(tester, LogicalKeyboardKey.escape);
      }
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.enter);
      onlyShown(tester);
      await tester.tap(find.byType(CopyButton));
      await tester.pump();
      expect(copies.all, ['https://example.org/x']);
      expect(launcher.launched, isEmpty);
      await tester.pumpAndSettle(const Duration(seconds: 3));
      handle.dispose();
    });

    testWidgets('of a sliver too', (tester) async {
      await tester.pumpWidget(
        page(
          const CustomScrollView(
            slivers: [
              SliverMarkdown(
                '[words](https://example.org/x)',
                onLink: _follow,
                opensLinks: false,
              ),
            ],
          ),
          bare: true,
        ),
      );
      await tapWords(tester, 'words');
      await tester.pumpAndSettle();
      onlyShown(tester);
    });

    testWidgets('one that hides its host says that', (tester) async {
      await _show(
        tester,
        '[words](https://bank.example@example.org/)',
        opensLinks: false,
      );
      await tapWords(tester, 'words');
      await tester.pumpAndSettle();
      expect(
        find.text('It has a name before its host, which hides where it goes.'),
        findsOneWidget,
      );
      expect(find.text('Open'), findsNothing);
    });

    testWidgets('the app still gets its words, and what it says it takes', (
      tester,
    ) async {
      final asked = <String>[];
      await _show(
        tester,
        '#12 [ours](app:/3) [host](https://ours.example/) [other](https://example.org/)',
        onLink: _follow,
        opens: (address) {
          asked.add(address);
          return address.startsWith('app:') ||
              address == 'https://ours.example/';
        },
        words: [
          MarkdownWords(
            pattern: RegExp(r'#(\d+)'),
            address: (match) => 'app:/item/${match[1]}',
          ),
        ],
        opensLinks: false,
      );
      for (final words in ['#12', 'ours', 'host']) {
        await tapWords(tester, words);
      }
      expect(_followed, [
        ('app:/item/12', '#12'),
        ('app:/3', 'ours'),
        ('https://ours.example/', 'host'),
      ]);
      _followed.clear();
      await tapWords(tester, 'other');
      await tester.pumpAndSettle();
      onlyShown(tester);
      expect(asked, contains('https://example.org/'));
    });
  });

  group('a screen reader asks where a link goes:', () {
    const text =
        'see [the *one*](https://example.org/1), [two](https://example.org/2) and '
        '[![three](https://example.org/i.png)](https://example.org/3)';
    final asked = isSemantics(
      isLink: true,
      hasTapAction: true,
      hasLongPressAction: true,
      onLongPressHint: 'show the address',
    );

    testWidgets('by the long press of one the app takes', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        page(
          MarkdownView(
            text,
            onLink: _follow,
            picture: (context, address, alt) =>
                const SizedBox(width: 20, height: 20),
          ),
        ),
      );
      final nodes = _linkNodes(tester);
      expect(nodes, hasLength(3));
      for (final node in nodes) {
        expect(node, asked);
      }
      tester.binding.renderViews.first.owner!.semanticsOwner!.performAction(
        nodes[1].id,
        SemanticsAction.longPress,
      );
      await tester.pumpAndSettle();
      expect(_followed, isEmpty);
      expect(
        shown(tester, find.byType(ShellDialog)),
        contains('https://example.org/2'),
      );
      handle.dispose();
    });

    testWidgets('and of one that has the focus', (tester) async {
      final handle = tester.ensureSemantics();
      await _show(tester, _three, onLink: _follow);
      await _key(tester, LogicalKeyboardKey.tab);
      for (final node in _linkNodes(tester)) {
        expect(node, asked);
      }
      handle.dispose();
    });

    testWidgets('with no onLink the tap already asks', (tester) async {
      final handle = tester.ensureSemantics();
      await _show(tester, _three);
      expect(
        _links(tester).map((data) => data.hasAction(SemanticsAction.longPress)),
        everyElement(isFalse),
      );
      handle.dispose();
    });
  });

  group('a screen reader\'s action goes to the link its node stood for:', () {
    const before = 'x [one] and [two](https://safe.test/)';
    const grown = '$before\n\n[one]: https://evil.test/\n\nmore';

    for (final (name, action) in [
      ('a tap', SemanticsAction.tap),
      ('a long press', SemanticsAction.longPress),
    ]) {
      testWidgets('$name, when a link comes before it', (tester) async {
        final handle = tester.ensureSemantics();
        await _show(tester, before, onLink: _follow);
        final two = _linkNodes(tester).single.id;
        await _show(tester, grown, onLink: _follow);
        final after = _linkNodes(tester);
        expect(after.map((node) => node.label), ['one', 'two']);
        expect(after.last.id, two, reason: 'a screen reader keeps its place');
        _act(tester, two, action);
        await tester.pumpAndSettle();
        if (action == SemanticsAction.tap) {
          expect(_followed, [('https://safe.test/', 'two')]);
        } else {
          expect(_followed, isEmpty);
          expect(
            shown(tester, find.byType(ShellDialog)),
            contains('https://safe.test/'),
          );
        }
        handle.dispose();
      });

      testWidgets('$name, to nothing when the link has gone', (tester) async {
        final handle = tester.ensureSemantics();
        await _show(tester, '[a](https://a.test/) b', onLink: _follow);
        final a = _linkNodes(tester).single.id;
        await _show(tester, '[a](https://other.test/) b', onLink: _follow);
        _act(tester, a, action);
        await tester.pumpAndSettle();
        expect(_followed, isEmpty);
        expect(find.byType(ShellDialog), findsNothing);
        handle.dispose();
      });
    }

    testWidgets('one of a linked picture too', (tester) async {
      final handle = tester.ensureSemantics();
      Widget view(String text) => page(
        MarkdownView(
          text,
          onLink: _follow,
          picture: (context, address, alt) =>
              const SizedBox(width: 20, height: 20),
        ),
      );
      const two = '[![two](i.png)](https://safe.test/)';
      await tester.pumpWidget(view('see $two'));
      final node = _linkNodes(tester).single.id;
      await tester.pumpWidget(
        view('see [![one](i.png)](https://evil.test/) $two'),
      );
      _act(tester, node, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(_followed, anyOf(isEmpty, [('https://safe.test/', 'two')]));
      handle.dispose();
    });
  });

  group('what cannot be seen', () {
    testWidgets('a return written as a number, and a blank that is drawn', (
      tester,
    ) async {
      await _show(tester, 'a&#13;b c\u2800d');
      expect(shown(tester), ['a<U+000D>b c<U+2800>d']);
      expect(plainMarkdown('a&#13;b c\u2800d'), 'a<U+000D>b c<U+2800>d');
    });

    Future<String> drawn(WidgetTester tester, String text) async {
      await _show(tester, text);
      return shown(tester).join('|');
    }

    testWidgets('is shown by its number', (tester) async {
      for (final (text, expected) in [
        ('a\u202eb', 'a<U+202E>b'),
        ('a\u200bb\u00adc\ufeffd', 'a<U+200B>b<U+00AD>c<U+FEFF>d'),
        ('a\u2066b\u2069\u200f', 'a<U+2066>b<U+2069><U+200F>'),
        ('a\u200d\u200db', 'a<U+200D><U+200D>b'),
        ('a\u{e0041}b', 'a<U+E0041>b'),
        ('a\u3164b\u0007', 'a<U+3164>b<U+0007>'),
        ('a\ufe0fb', 'a<U+FE0F>b'),
        ('`a\u202eb`', 'a<U+202E>b'),
        ('```\na\u202eb\tc\n```', 'a<U+202E>b\tc'),
        ('<i\u202e>', '<i<U+202E>>'),
        ('![a\u202eb](x)', 'a<U+202E>b'),
        ('a &#x202e; b', 'a <U+202E> b'),
      ]) {
        expect(await drawn(tester, text), expected, reason: text);
      }
    });

    testWidgets('but not a joiner within an emoji or a word', (tester) async {
      for (final text in [
        // A family, a flag of tags, a heart and a keycap.
        '\u{1F468}\u200d\u{1F469}\u200d\u{1F467}',
        '\u{1F3F3}\ufe0f\u200d\u{1F308}',
        '\u{1F3F4}\u{e0067}\u{e0062}\u{e0073}\u{e0063}\u{e0074}\u{e007f}',
        '\u2764\ufe0f 1\ufe0f\u20e3',
        // Persian with a non-joiner, Devanagari and Sinhala with joiners.
        '\u0645\u06cc\u200c\u062e\u0648\u0627\u0647\u0645',
        '\u0915\u094d\u200d\u0937',
        '\u0dc1\u0dca\u200d\u0dbb\u0dd3',
        // Arabic number marks are seen.
        '\u0600\u0661',
      ]) {
        expect(await drawn(tester, text), text, reason: text);
      }
    });

    testWidgets('a link with it shows it, in its words and its address', (
      tester,
    ) async {
      final copies = Copies(tester);
      await _show(tester, '[pa\u202eypal](https://example.org/\u202e\u200bx)');
      expect(shown(tester), ['pa<U+202E>ypal']);
      await tapWords(tester, 'pa');
      await tester.pumpAndSettle();
      // As it is sent.
      expect(
        shown(tester, find.byType(ShellDialog)),
        contains('https://example.org/%E2%80%AE%E2%80%8Bx'),
      );
      await tester.tap(find.byType(CopyButton));
      await tester.pump();
      expect(copies.last, 'https://example.org/%E2%80%AE%E2%80%8Bx');
    });

    testWidgets('is what showHidden shows, stacked marks too', (tester) async {
      const text = 'z\u0301\u0301\u0301\u0301\u0301\u0301\u0301';
      const expected = 'z\u0301\u0301\u0301\u0301\u0301<U+0301><U+0301>';
      expect(showHidden(text), expected);
      expect(await drawn(tester, text), expected);
      expect(plainMarkdown(text), expected);
    });

    testWidgets('is copied as it is shown', (tester) async {
      final copies = Copies(tester);
      await _show(tester, '```\nrm\u202e x\n```');
      await tester.tap(find.byTooltip('Copy the code'));
      await tester.pump();
      expect(copies.last, 'rm<U+202E> x');
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('is left where the app says so', (tester) async {
      final copies = Copies(tester);
      await tester.pumpWidget(
        page(
          const MarkdownView(
            'a\u202eb\n\n```\nc\u202e\n```',
            showHidden: false,
          ),
        ),
      );
      expect(shown(tester), ['a\u202eb', 'c\u202e']);
      await tester.tap(find.byTooltip('Copy the code'));
      await tester.pump();
      expect(copies.last, 'c\u202e');
      await tester.pump(const Duration(seconds: 3));
    });
  });

  testWidgets('a callback that comes later builds no block again', (
    tester,
  ) async {
    var coloured = 0;
    TextSpan? code(
      BuildContext context,
      String code,
      String? info,
      TextStyle style,
    ) {
      coloured++;
      return null;
    }

    const text = '```\na\n```\n\nend';
    await tester.pumpWidget(page(MarkdownView(text, code: code)));
    await tester.pumpWidget(
      page(MarkdownView(text, code: code, onLink: _follow, onFile: _file)),
    );
    expect(coloured, 1);
  });

  group('a link to a file', () {
    for (final (source, given) in [
      ('file:///C:/a/b.txt', 'C:/a/b.txt'),
      ('file:///home/a/b.txt', '/home/a/b.txt'),
      ('file://localhost/C:/a', 'C:/a'),
      ('FILE:/tmp/a', '/tmp/a'),
      // Decoded once: what is coded twice stays coded.
      ('file:///C:/My%20Files/a%2541.txt', 'C:/My Files/a%41.txt'),
      ('file:///src/a.dart#L10-L20', '/src/a.dart#L10-L20'),
      ('file:///C:/%C3%A9t%C3%A9.txt', 'C:/été.txt'),
      (r'C:\x\y.txt', r'C:\x\y.txt'),
      ('c:/x/y.dart:10:2', 'c:/x/y.dart:10:2'),
      (r'C:\x#L3', r'C:\x#L3'),
      (r'<C:\My Files\a.txt>', r'C:\My Files\a.txt'),
      // A backslash before a mark is a backslash of the path, not Markdown's escape.
      (r'C:\p\a\.config\_b', r'C:\p\a\.config\_b'),
      (r'src\main.rs:10', r'src\main.rs:10'),
      (r'..\a\b.txt', r'..\a\b.txt'),
      (r'C:\été', r'C:\été'),
    ]) {
      testWidgets('$source is given as a path', (tester) async {
        await _show(
          tester,
          '[words]($source)',
          onLink: _follow,
          onFile: _file,
          opens: (_) => true,
        );
        await tapWords(tester, 'words');
        await tester.pumpAndSettle();
        expect(_files, [(given, 'words')]);
        expect(_followed, isEmpty);
        expect(find.byType(ShellDialog), findsNothing);
      });
    }

    testWidgets('by a reference, and between angle brackets alone', (
      tester,
    ) async {
      await _show(
        tester,
        '[a][d] and <file:///C:/b.txt>\n\n[d]: C:\\a\\.b',
        onFile: _file,
      );
      await tapWords(tester, 'a');
      await tapWords(tester, 'file:///C:/b.txt');
      expect(_files, [(r'C:\a\.b', 'a'), ('C:/b.txt', 'file:///C:/b.txt')]);
    });

    for (final source in [
      'file://server/share/a',
      'file:////server/share/a',
      'file:///%5C%5Cserver%5Cshare',
      'file:///%2F%2Fserver/share',
      'file:/%2Fserver/share',
      'file://localhost//server/share',
      'file://%6Cocalhost/C:/a',
      'file://localhost:80/C:/a',
      'file://me@localhost/C:/a',
      'file:///??/UNC/server/share',
      'file:C:/a',
      'file:///C:/a%00b',
      'file:///C:/a%0Ab',
      'file:///C:/a%E2%80%AEtxt.exe',
      'file:///C:/a%FFb',
      r'<\\\\server\\share>',
      r'\\\\server\\share',
      '%5C%5Cserver%5Cshare',
      '%2F%2Fserver/share',
      '//server/share',
      '/%5Cserver/share',
      '%5C/server/share',
      '&bsol;&bsol;server&bsol;share',
      r'<\\\\?\\C:\\a>',
      '%5C%5C.%5Cpipe%5Cx',
      '%5C%3F%3F%5CUNC%5Cserver',
      r'\??\UNC\server\share\a.txt',
      r'\\??\UNC\server\share\a.txt',
      r'<\\??\\UNC\\server\\share>',
      '/??/UNC/server/share/a.txt',
      'file:/??/UNC/server/share',
      r'file:\??\UNC\server',
      r'\windows\x',
      '/home/a',
      'src/a.dart',
      'c:a%5Cb',
      r'javascript:alert\1',
      r'https://e.test/a\b',
      r'tel:1\2',
      'C:%5Ca%0Ab',
      'C:%5Ca%E2%80%8Bb',
      'a%5Cb%E2%80%AE',
    ]) {
      testWidgets('$source is not', (tester) async {
        final handle = tester.ensureSemantics();
        await _show(
          tester,
          '[words]($source)',
          onLink: _follow,
          onFile: _file,
          opens: (_) => true,
        );
        expect(_linkNodes(tester), hasLength(1), reason: 'it is a link');
        await tapWords(tester, 'words');
        await tester.pumpAndSettle();
        expect(_files, isEmpty);
        handle.dispose();
      });
    }

    testWidgets('is shown and not opened with no onFile, as before', (
      tester,
    ) async {
      for (final source in ['file:///C:/a', r'C:\a', r'src\a']) {
        await _show(tester, '[words]($source)', onLink: _follow);
        await tapWords(tester, 'words');
        await tester.pumpAndSettle();
        expect(find.byType(ShellDialog), findsOneWidget, reason: source);
        expect(find.widgetWithText(FilledButton, 'Open'), findsNothing);
        await _key(tester, LogicalKeyboardKey.escape);
      }
      expect(_followed, isEmpty);
    });

    testWidgets('is pressed by the keys, and by a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _show(tester, r'[words](C:\a)', onFile: _file);
      // With no onLink, and before the focus, which shows the address too.
      final link = _linkNodes(tester).single;
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.enter);
      expect(_files, [(r'C:\a', 'words')]);
      expect(
        link.getSemanticsData().hasAction(SemanticsAction.longPress),
        isTrue,
      );
      _act(tester, link.id, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(_files, hasLength(2));
      _act(tester, link.id, SemanticsAction.longPress);
      await tester.pumpAndSettle();
      expect(find.byType(ShellDialog), findsOneWidget);
      expect(_files, hasLength(2));
      handle.dispose();
    });

    testWidgets('held by touch shows where it leads', (tester) async {
      await _show(tester, r'[words](C:\a)', onFile: _file);
      await tester.longPressAt(placeOfWords(tester, 'words').center);
      await tester.pumpAndSettle();
      expect(find.byType(ShellDialog), findsOneWidget);
      expect(_files, isEmpty);
    });

    testWidgets('of a sliver too, and of a text that grew', (tester) async {
      Widget view(String text) => page(
        CustomScrollView(slivers: [SliverMarkdown(text, onFile: _file)]),
        bare: true,
      );
      await tester.pumpWidget(view(r'[words](C:\a'));
      await tester.pumpWidget(view(r'[words](C:\a\b.txt) more'));
      await tester.pumpAndSettle();
      await tapWords(tester, 'words');
      expect(_files, [(r'C:\a\b.txt', 'words')]);
    });

    testWidgets('of the app\'s own words stays an address', (tester) async {
      await _show(
        tester,
        'see M-1',
        onLink: _follow,
        onFile: _file,
        words: [
          MarkdownWords(
            pattern: RegExp(r'M-\d'),
            address: (m) => 'file:///C:/notes',
          ),
        ],
      );
      await tapWords(tester, 'M-1');
      expect(_followed, [('file:///C:/notes', 'M-1')]);
      expect(_files, isEmpty);
    });
  });

  group('a link to a file of another computer', () {
    for (final (source, given) in [
      ('file://server/share/a%20b.txt', r'\\server\share\a b.txt'),
      ('file://server.example/share', r'\\server.example\share'),
      ('file://192.0.2.1/c\$/x', r'\\192.0.2.1\c$\x'),
      ('file:////server/share/a', r'\\server\share\a'),
      ('file://localhost//server/share', r'\\server\share'),
      // As people write it, and as Markdown wants it.
      (r'\\server\share\.a\_b', r'\\server\share\.a\_b'),
      (r'<\\server\share\a b>', r'\\server\share\a b'),
      (r'\\\\server\\share', r'\\server\share'),
      ('%5C%5Cserver%5Cshare', r'\\server\share'),
    ]) {
      testWidgets('$source is given as a path', (tester) async {
        await _show(
          tester,
          '[words]($source)',
          onLink: _follow,
          onFile: (_, _, _) => fail('it is not on this computer'),
          onNetworkFile: _file,
          opens: (_) => true,
        );
        await tapWords(tester, 'words');
        await tester.pumpAndSettle();
        expect(_files, [(given, 'words')]);
        expect(_followed, isEmpty);
        expect(find.byType(ShellDialog), findsNothing);
      });
    }

    for (final source in [
      'file:///C:/a',
      r'C:\a',
      'file://server',
      'file://server/',
      'file://server:80/share',
      'file://me@server/share',
      'file://s%C3%A9rver/share',
      'file://server/sh%E2%80%AEare',
      'file://server/share/a%0Ab',
      'file://server/C:/a',
      'file:///??/UNC/server/share',
      r'<\\\\?\\C:\\a>',
      '%5C%5C.%5Cpipe%5Cx',
      r'\??\UNC\server\share\a.txt',
      r'\\??\UNC\server\share\a.txt',
      '/??/UNC/server/share/a.txt',
      '//server/share',
      'https://server/share',
    ]) {
      testWidgets('$source is none', (tester) async {
        await _show(tester, '[words]($source)', onNetworkFile: _file);
        await tapWords(tester, 'words');
        await tester.pumpAndSettle();
        expect(_files, isEmpty);
        expect(find.byType(ShellDialog), findsOneWidget);
      });
    }

    testWidgets('by a reference, and beside a link that is not one', (
      tester,
    ) async {
      await _show(
        tester,
        '[no](\\\\server\\share [b](C:\\a) [c][d]\n\n[d]: \\\\server\\share\\.b',
        onFile: _file,
        onNetworkFile: _file,
      );
      await tapWords(tester, 'b');
      await tapWords(tester, 'c');
      expect(_files, [(r'C:\a', 'b'), (r'\\server\share\.b', 'c')]);
    });

    testWidgets('is only shown when held, with no callback, and where no link '
        'is opened', (tester) async {
      for (final (far, opens, held) in [
        (_file, true, true),
        (null, true, false),
        (_file, false, false),
      ]) {
        await _show(
          tester,
          r'[words](\\server\share)',
          onFile: _file,
          onNetworkFile: far,
          opensLinks: opens,
        );
        if (held) {
          await tester.longPressAt(placeOfWords(tester, 'words').center);
        } else {
          await tapWords(tester, 'words');
        }
        await tester.pumpAndSettle();
        expect(find.byType(ShellDialog), findsOneWidget);
        expect(find.text('Open'), findsNothing);
        expect(_files, isEmpty);
        await _key(tester, LogicalKeyboardKey.escape);
      }
    });
  });
}
