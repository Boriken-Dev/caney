// ShortcutTable and ShortcutSpec: the chord text, Cmd on a Mac and Ctrl elsewhere, overrides with the bad ones named and skipped,
// and a letter shortcut that stays out of a field.
import 'package:caney/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _specs = [
  ShortcutSpec(id: 'palette', what: 'Open the palette', keys: 'Mod+K'),
  ShortcutSpec(id: 'index', what: 'Hide the index', keys: 'Mod+B'),
  ShortcutSpec(id: 'bottom', what: 'Hide the panel', keys: 'Mod+Alt+B'),
  ShortcutSpec(id: 'find', what: 'Find', keys: 'Mod+Shift+F'),
  ShortcutSpec(id: 'stop', what: 'Stop', keys: 'Esc'),
  ShortcutSpec(id: 'next', what: 'Next', keys: 'J'),
  ShortcutSpec(id: 'zoom', what: 'Larger', keys: 'Mod+='),
  ShortcutSpec.note(
    id: 'paste',
    what: 'Paste a file',
    shown: 'Mod+V in a message',
  ),
];

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('chord text', () {
    SingleActivator? parse(String text) => ShortcutTable.parse(text);

    test('names modifiers in any case and order, then a key', () {
      expect(
        parse('Ctrl+Shift+K'),
        isA<SingleActivator>()
            .having((a) => a.trigger, 'trigger', LogicalKeyboardKey.keyK)
            .having((a) => a.control, 'control', isTrue)
            .having((a) => a.shift, 'shift', isTrue)
            .having((a) => a.alt, 'alt', isFalse)
            .having((a) => a.meta, 'meta', isFalse),
      );
      expect(parse('shift + ctrl + k')!.trigger, LogicalKeyboardKey.keyK);
      expect(parse('shift + ctrl + k')!.control, isTrue);
      expect(parse('Alt+B')!.alt, isTrue);
      expect(parse('Option+B')!.alt, isTrue);
      expect(parse('Cmd+B')!.meta, isTrue);
      expect(parse('⌘+B')!.meta, isTrue);
      expect(parse('Command+⇧+B')!.shift, isTrue);
      expect(parse('Control+B')!.control, isTrue);
    });

    test('names the keys that are not letters', () {
      expect(parse('Esc')!.trigger, LogicalKeyboardKey.escape);
      expect(parse('Escape')!.trigger, LogicalKeyboardKey.escape);
      expect(parse('Ctrl+,')!.trigger, LogicalKeyboardKey.comma);
      expect(parse('Ctrl+.')!.trigger, LogicalKeyboardKey.period);
      expect(parse('Ctrl+/')!.trigger, LogicalKeyboardKey.slash);
      expect(parse('Ctrl+`')!.trigger, LogicalKeyboardKey.backquote);
      expect(parse('Ctrl+=')!.trigger, LogicalKeyboardKey.equal);
      expect(parse('Ctrl+-')!.trigger, LogicalKeyboardKey.minus);
      expect(parse('Ctrl+0')!.trigger, LogicalKeyboardKey.digit0);
      expect(parse('Ctrl+9')!.trigger, LogicalKeyboardKey.digit9);
      expect(parse('Ctrl+Tab')!.trigger, LogicalKeyboardKey.tab);
      expect(parse('Space')!.trigger, LogicalKeyboardKey.space);
      expect(parse('Enter')!.trigger, LogicalKeyboardKey.enter);
      expect(parse('F5')!.trigger, LogicalKeyboardKey.f5);
      expect(parse('Alt+Left')!.trigger, LogicalKeyboardKey.arrowLeft);
      expect(parse('Down')!.trigger, LogicalKeyboardKey.arrowDown);
      expect(parse('PageUp')!.trigger, LogicalKeyboardKey.pageUp);
      expect(parse('Home')!.trigger, LogicalKeyboardKey.home);
      expect(parse('a')!.trigger, LogicalKeyboardKey.keyA);
      expect(parse('Z')!.trigger, LogicalKeyboardKey.keyZ);
    });

    test('Mod is Ctrl except on a Mac, where it is Cmd', () {
      expect(parse('Mod+K')!.control, isTrue);
      expect(parse('Mod+K')!.meta, isFalse);
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      expect(parse('Mod+K')!.control, isFalse);
      expect(parse('Mod+K')!.meta, isTrue);
    });

    test('is null for what is not a chord', () {
      for (final bad in const [
        '',
        '   ',
        '+',
        'Ctrl+',
        'Ctrl',
        'Ctrl+Shift',
        'Foo+K',
        'K+Ctrl',
        'Ctrl+KK',
        'Ctrl+F13x',
        'Ctrl++',
        'Hyper+K',
      ]) {
        expect(parse(bad), isNull, reason: '"$bad"');
      }
    });
  });

  group('chord', () {
    test('is Ctrl, and Cmd on a Mac', () {
      final plain = chord(LogicalKeyboardKey.keyK);
      expect(plain.control, isTrue);
      expect(plain.meta, isFalse);
      final shifted = chord(LogicalKeyboardKey.keyK, shift: true, alt: true);
      expect(shifted.shift, isTrue);
      expect(shifted.alt, isTrue);
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final mac = chord(LogicalKeyboardKey.keyK);
      expect(mac.control, isFalse);
      expect(mac.meta, isTrue);
    });
  });

  group('the table', () {
    test('gives each shortcut its activator and the keys to show, Mod written for the platform', () {
      final table = ShortcutTable(_specs);
      expect(table.activator('palette')!.control, isTrue);
      expect(table.keys('palette'), 'Ctrl+K');
      expect(table.keys('bottom'), 'Ctrl+Alt+B');
      expect(table.keys('stop'), 'Esc');
      expect(table.keys('next'), 'J');
      expect(table.activator('paste'), isNull);
      expect(table.keys('paste'), 'Ctrl+V in a message');
      expect(table.activator('nothing'), isNull);
      expect(table.keys('nothing'), isNull);
      expect(table.rejected, isEmpty);
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final mac = ShortcutTable(_specs);
      expect(mac.keys('palette'), '⌘K');
      expect(mac.keys('paste'), '⌘V in a message');
      expect(mac.activator('palette')!.meta, isTrue);
    });

    test(
      'an override replaces the default, and shows as the person wrote it',
      () {
        final table = ShortcutTable(
          _specs,
          overrides: const {'palette': ' ctrl+shift+p ', 'find': 'Alt+F'},
        );
        expect(table.activator('palette')!.trigger, LogicalKeyboardKey.keyP);
        expect(table.activator('palette')!.shift, isTrue);
        expect(table.keys('palette'), 'ctrl+shift+p');
        expect(table.activator('find')!.alt, isTrue);
        expect(table.activator('index')!.trigger, LogicalKeyboardKey.keyB);
        expect(table.rejected, isEmpty);
      },
    );

    test('on a Mac a chord is in Apple\'s symbols, in Apple\'s order', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      for (final (text, shown) in const [
        ('Ctrl+Mod+I', '⌃⌘I'),
        ('Mod+Shift+Alt+Ctrl+P', '⌃⌥⇧⌘P'),
        ('cmd + option + f', '⌥⌘F'),
        ('⌘+⇧+Enter', '⇧⌘Enter'),
        ('Mod+/', '⌘/'),
        ('Esc', 'Esc'),
        ('J', 'J'),
        ('Mod+Up or Mod+Down in the list', '⌘Up or ⌘Down in the list'),
      ]) {
        expect(ShortcutTable.shown(text), shown);
      }
      final table = ShortcutTable(
        _specs,
        overrides: const {'palette': 'ctrl+cmd+k'},
      );
      expect(table.keys('palette'), '⌃⌘K');
      expect(table.activator('palette')!.meta, isTrue);
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(ShortcutTable.shown('Mod+Shift+P'), 'Ctrl+Shift+P');
    });

    test('a bad override is named and skipped, the default stays', () {
      final table = ShortcutTable(
        _specs,
        overrides: const {
          'palette': 'Ctrl+Hyper+P',
          'index': 'Ctrl+',
          'ghost': 'Ctrl+G',
          'paste': 'Ctrl+P',
          'find': 'Ctrl+Shift+G',
        },
      );
      expect([...table.rejected]..sort(), [
        'ghost',
        'index',
        'palette',
        'paste',
      ]);
      expect(table.activator('palette')!.trigger, LogicalKeyboardKey.keyK);
      expect(table.keys('palette'), 'Ctrl+K');
      expect(table.activator('index')!.trigger, LogicalKeyboardKey.keyB);
      expect(table.activator('find')!.trigger, LogicalKeyboardKey.keyG);
      expect(table.activator('paste'), isNull);
    });

    test('a blank override is the default, not a rejection', () {
      final table = ShortcutTable(_specs, overrides: const {'palette': '  '});
      expect(table.keys('palette'), 'Ctrl+K');
      expect(table.rejected, isEmpty);
    });

    test('an override can take the keys away', () {
      const taken = {'palette': ' none ', 'paste': ShortcutTable.none};
      final table = ShortcutTable(_specs, overrides: taken);
      expect(table.activator('palette'), isNull);
      expect(table.keys('palette'), isEmpty);
      expect(table.overrides, {'palette': ShortcutTable.none});
      expect(table.rejected, ['paste']);
      expect(table.bindings({'palette': () {}}), isEmpty);
      expect(table.takenBy('Ctrl+K'), isNull);
      expect(
        table.help.map((line) => line.what),
        isNot(contains('Open the palette')),
      );
      expect(ShortcutTable.parse(ShortcutTable.none), isNull);
    });

    test('lists every shortcut with its keys for a help sheet', () {
      final table = ShortcutTable(_specs, overrides: const {'find': 'Alt+F'});
      final help = table.help;
      expect(help, hasLength(_specs.length));
      expect(help.first, (keys: 'Ctrl+K', what: 'Open the palette'));
      expect(help.firstWhere((line) => line.what == 'Find').keys, 'Alt+F');
      expect(help.last, (keys: 'Ctrl+V in a message', what: 'Paste a file'));
    });

    test('an id twice, or a default that is not a chord, is an assertion', () {
      expect(
        () => ShortcutTable(const [
          ShortcutSpec(id: 'a', what: 'A', keys: 'Mod+A'),
          ShortcutSpec(id: 'a', what: 'B', keys: 'Mod+B'),
        ]),
        throwsAssertionError,
      );
      expect(
        () => ShortcutTable(const [
          ShortcutSpec(id: 'a', what: 'A', keys: 'Mod+'),
        ]),
        throwsAssertionError,
      );
    });
  });

  group('bindings', () {
    Widget app(Map<ShortcutActivator, VoidCallback> bindings) => MaterialApp(
      home: Scaffold(
        body: CallbackShortcuts(
          bindings: bindings,
          child: const Focus(
            autofocus: true,
            child: Column(
              children: [
                TextField(key: Key('field'), autofocus: false),
                Text('outside'),
              ],
            ),
          ),
        ),
      ),
    );

    Future<void> key(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool ctrl = false,
    }) async {
      if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    testWidgets(
      'bind the actions that exist, and leave out the shortcuts that have none',
      (tester) async {
        final log = <String>[];
        final table = ShortcutTable(_specs);
        final bindings = table.bindings({
          'palette': () => log.add('palette'),
          'stop': () => log.add('stop'),
        });
        expect(bindings, hasLength(2));
        await tester.pumpWidget(app(bindings));
        await key(tester, LogicalKeyboardKey.keyK, ctrl: true);
        await key(tester, LogicalKeyboardKey.escape);
        await key(tester, LogicalKeyboardKey.keyB, ctrl: true);
        expect(log, ['palette', 'stop']);
      },
    );

    testWidgets('an override moves the binding', (tester) async {
      final log = <String>[];
      final table = ShortcutTable(
        _specs,
        overrides: const {'palette': 'Ctrl+P'},
      );
      await tester.pumpWidget(
        app(table.bindings({'palette': () => log.add('palette')})),
      );
      await key(tester, LogicalKeyboardKey.keyK, ctrl: true);
      expect(log, isEmpty);
      await key(tester, LogicalKeyboardKey.keyP, ctrl: true);
      expect(log, ['palette']);
    });

    testWidgets(
      'a letter shortcut fires outside a field and does not while a field has the focus',
      (tester) async {
        final log = <String>[];
        final table = ShortcutTable(_specs);
        await tester.pumpWidget(
          app(table.bindings({'next': () => log.add('next')})),
        );
        await key(tester, LogicalKeyboardKey.keyJ);
        expect(log, ['next']);

        await tester.tap(find.byKey(const Key('field')));
        await tester.pump();
        await tester.enterText(find.byKey(const Key('field')), '');
        await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
        await tester.pump();
        expect(log, ['next'], reason: 'the key went to the field');
      },
    );

    testWidgets('keys a field edits with are not taken from it', (
      tester,
    ) async {
      final log = <String>[];
      const keys = ['Enter', 'Tab', 'Backspace', 'Left', 'Home', 'F2'];
      final table = ShortcutTable([
        for (final each in keys) ShortcutSpec(id: each, what: each, keys: each),
      ]);
      await tester.pumpWidget(
        app(
          table.bindings({for (final each in keys) each: () => log.add(each)}),
        ),
      );
      await key(tester, LogicalKeyboardKey.home);
      expect(log, ['Home'], reason: 'outside a field');
      log.clear();
      for (final each in [
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.backspace,
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.home,
        LogicalKeyboardKey.f2,
      ]) {
        await tester.tap(find.byKey(const Key('field')));
        await tester.pump();
        await key(tester, each);
      }
      expect(log, ['F2']);
    });

    testWidgets('a chord and Escape still fire while a field has the focus', (
      tester,
    ) async {
      final log = <String>[];
      final table = ShortcutTable(_specs);
      await tester.pumpWidget(
        app(
          table.bindings({
            'palette': () => log.add('palette'),
            'stop': () => log.add('stop'),
          }),
        ),
      );
      await tester.tap(find.byKey(const Key('field')));
      await tester.pump();
      await key(tester, LogicalKeyboardKey.keyK, ctrl: true);
      await key(tester, LogicalKeyboardKey.escape);
      expect(log, ['palette', 'stop']);
    });

    testWidgets(
      'leaveTo, told the focused widget, keeps every shortcut of the table out of it and the key reaches it',
      (tester) async {
        final log = <String>[];
        final heard = <String>[];
        final terminal = FocusNode(debugLabel: 'terminal');
        addTearDown(terminal.dispose);
        final outside = FocusNode(debugLabel: 'outside');
        addTearDown(outside.dispose);
        final told = <BuildContext>[];
        final bindings = ShortcutTable(_specs).bindings(
          {
            'palette': () => log.add('palette'),
            'stop': () => log.add('stop'),
            'next': () => log.add('next'),
          },
          leaveTo: (focused) {
            told.add(focused);
            return focused.findAncestorWidgetOfExactType<KeyedSubtree>()?.key ==
                const Key('terminal');
          },
        );
        await tester.pumpWidget(
          MaterialApp(
            home: CallbackShortcuts(
              bindings: bindings,
              child: Column(
                children: [
                  KeyedSubtree(
                    key: const Key('terminal'),
                    child: Focus(
                      focusNode: terminal,
                      onKeyEvent: (_, event) {
                        if (event is KeyDownEvent) {
                          heard.add(event.logicalKey.keyLabel);
                        }
                        return KeyEventResult.ignored;
                      },
                      child: const SizedBox(height: 40),
                    ),
                  ),
                  Focus(focusNode: outside, child: const SizedBox(height: 40)),
                ],
              ),
            ),
          ),
        );
        terminal.requestFocus();
        await tester.pump();
        await key(tester, LogicalKeyboardKey.keyK, ctrl: true);
        await key(tester, LogicalKeyboardKey.escape);
        await key(tester, LogicalKeyboardKey.keyJ);
        expect(log, isEmpty);
        expect(heard, ['Control Left', 'K', 'Escape', 'J']);
        expect(told, isNotEmpty);
        expect(told.last.widget, isA<Focus>());

        outside.requestFocus();
        await tester.pump();
        await key(tester, LogicalKeyboardKey.keyK, ctrl: true);
        await key(tester, LogicalKeyboardKey.escape);
        await key(tester, LogicalKeyboardKey.keyJ);
        expect(log, ['palette', 'stop', 'next']);
      },
    );

    testWidgets(
      'the same activator in two specs is bound once, to the later action',
      (tester) async {
        final log = <String>[];
        final table = ShortcutTable(const [
          ShortcutSpec(id: 'a', what: 'A', keys: 'Mod+J'),
          ShortcutSpec(id: 'b', what: 'B', keys: 'Mod+J'),
        ]);
        final bindings = table.bindings({
          'a': () => log.add('a'),
          'b': () => log.add('b'),
        });
        expect(bindings, hasLength(1));
        await tester.pumpWidget(app(bindings));
        await key(tester, LogicalKeyboardKey.keyJ, ctrl: true);
        expect(log, ['b']);
      },
    );
  });
}
