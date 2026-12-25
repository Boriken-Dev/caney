// ShellLayout over a LayoutStore: what is remembered, when it is written, the order of writes, a text that is not a layout,
// sections that are not known when the text is read, and a write that fails.
import 'dart:async';
import 'dart:convert';

import 'package:caney/shell.dart';
import 'package:flutter_test/flutter_test.dart';

/// A store that counts, can hold a write or a read until told, and can fail.
class _Store implements LayoutStore {
  String? text;
  final writes = <String>[];
  var inFlight = 0, mostInFlight = 0;
  Completer<void>? writeGate, readGate;
  Object? failRead, failWrite;

  @override
  Future<String?> read() async {
    await readGate?.future;
    if (failRead case final error?) throw error;
    return text;
  }

  @override
  Future<void> write(String value) async {
    inFlight++;
    if (inFlight > mostInFlight) mostInFlight = inFlight;
    try {
      await writeGate?.future;
      if (failWrite case final error?) throw error;
      writes.add(value);
      text = value;
    } finally {
      inFlight--;
    }
  }
}

/// Read at once, and busy the first time.
class _Now implements SyncLayoutStore {
  _Now(this.text);

  String text;
  bool _busy = true;

  @override
  String? readNow() {
    if (!_busy) return text;
    _busy = false;
    throw StateError('busy');
  }

  @override
  Future<String?> read() async => readNow();

  @override
  Future<void> write(String text) async => this.text = text;
}

Future<ShellLayout> _loaded(LayoutStore store) async {
  final layout = ShellLayout(store: store);
  await layout.load();
  return layout;
}

void main() {
  group('what it holds', () {
    test('has nothing until told', () {
      final layout = ShellLayout();
      expect(layout.section, isNull);
      expect(layout.sideWidth('a'), isNull);
      expect(layout.sideCollapsed('a'), isFalse);
      expect(layout.item('a'), isNull);
      expect(layout.scroll('a'), 0);
      for (final slot in PanelSlot.values) {
        expect(layout.panelOpen(slot), isFalse);
        expect(layout.panelSize(slot), isNull);
        expect(layout.panelPlacement(slot), isNull);
      }
    });

    test('keeps the section, each section\'s side and each panel', () async {
      final store = MemoryLayoutStore();
      final layout = await _loaded(store);
      layout
        ..select('b')
        ..setSideWidth('a', 300, keep: true)
        ..setSideCollapsed('b', true)
        ..setItem('a', 'item-3')
        ..setScroll('a', 120)
        ..setPanelOpen(PanelSlot.right, true)
        ..setPanelSize(PanelSlot.right, 420, keep: true)
        ..setPanelPlacement(PanelSlot.right, PanelPlacement.window)
        ..setPanelSize(PanelSlot.bottom, 200, keep: true);
      await layout.flush();

      final again = await _loaded(store);
      expect(again.section, 'b');
      expect(again.sideWidth('a'), 300);
      expect(again.sideWidth('b'), isNull);
      expect(again.sideCollapsed('b'), isTrue);
      expect(again.sideCollapsed('a'), isFalse);
      expect(again.item('a'), 'item-3');
      expect(again.scroll('a'), 120);
      expect(again.panelOpen(PanelSlot.right), isTrue);
      expect(again.panelOpen(PanelSlot.bottom), isFalse);
      expect(again.panelSize(PanelSlot.right), 420);
      expect(again.panelSize(PanelSlot.bottom), 200);
      expect(again.panelPlacement(PanelSlot.right), PanelPlacement.window);
      expect(again.panelPlacement(PanelSlot.bottom), isNull);
    });

    test('a value put back to nothing is nothing after a reload', () async {
      final store = MemoryLayoutStore();
      final layout = await _loaded(store);
      layout
        ..setSideWidth('a', 300, keep: true)
        ..setItem('a', 'x')
        ..setPanelPlacement(PanelSlot.right, PanelPlacement.sheet);
      layout
        ..setSideWidth('a', null)
        ..setItem('a', null)
        ..setPanelPlacement(PanelSlot.right, null);
      await layout.flush();
      final again = await _loaded(store);
      expect(again.sideWidth('a'), isNull);
      expect(again.item('a'), isNull);
      expect(again.panelPlacement(PanelSlot.right), isNull);
    });

    test('togglePanel and toggleSide flip what is shown', () async {
      final layout = await _loaded(MemoryLayoutStore());
      layout.togglePanel(PanelSlot.bottom);
      expect(layout.panelOpen(PanelSlot.bottom), isTrue);
      layout.togglePanel(PanelSlot.bottom);
      expect(layout.panelOpen(PanelSlot.bottom), isFalse);
      layout.toggleSide('a');
      expect(layout.sideCollapsed('a'), isTrue);
      layout.toggleSide('a');
      expect(layout.sideCollapsed('a'), isFalse);
    });

    test('a width, size or scroll that is not a size is not kept', () async {
      final layout = await _loaded(MemoryLayoutStore());
      layout
        ..setSideWidth('a', double.nan)
        ..setSideWidth('b', -5)
        ..setPanelSize(PanelSlot.right, double.infinity)
        ..setScroll('a', double.nan);
      expect(layout.sideWidth('a'), isNull);
      expect(layout.sideWidth('b'), isNull);
      expect(layout.panelSize(PanelSlot.right), isNull);
      expect(layout.scroll('a'), 0);
    });

    test(
      'tells its listeners of a change, and not of one that changes nothing',
      () async {
        final layout = await _loaded(MemoryLayoutStore());
        var told = 0;
        layout.addListener(() => told++);
        layout.select('a');
        expect(told, 1);
        layout.select('a');
        layout.setSideCollapsed('a', false);
        layout.setItem('a', null);
        expect(told, 1);
        layout.setSideWidth('a', 250);
        expect(told, 2);
      },
    );
  });

  group('when it is written', () {
    test('a choice is written, a no-op is not', () async {
      final store = _Store();
      final layout = await _loaded(store);
      layout.select('a');
      await layout.flush();
      expect(store.writes, hasLength(1));
      layout.select('a');
      await layout.flush();
      expect(store.writes, hasLength(1));
    });

    test('a drag is written once, at its end, never per frame', () async {
      final store = _Store();
      final layout = await _loaded(store);
      for (var width = 200.0; width < 300; width++) {
        layout.setSideWidth('a', width);
      }
      for (var size = 300.0; size < 400; size++) {
        layout.setPanelSize(PanelSlot.right, size);
      }
      await Future<void>.delayed(Duration.zero);
      expect(store.writes, isEmpty);
      layout
        ..setSideWidth('a', 300, keep: true)
        ..setPanelSize(PanelSlot.right, 400, keep: true);
      await layout.flush();
      expect(store.writes, hasLength(1));
      final again = await _loaded(store);
      expect(again.sideWidth('a'), 300);
      expect(again.panelSize(PanelSlot.right), 400);
    });

    test(
      'a scroll position goes with the next write, or when flushed',
      () async {
        final store = _Store();
        final layout = await _loaded(store);
        layout.setScroll('a', 80);
        await Future<void>.delayed(Duration.zero);
        expect(store.writes, isEmpty);
        await layout.flush();
        expect(store.writes, hasLength(1));
        expect((await _loaded(store)).scroll('a'), 80);
        await layout.flush();
        expect(store.writes, hasLength(1), reason: 'nothing changed since');
      },
    );

    test('writes do not overtake each other, and the last text is the latest state', () async {
      final store = _Store()..writeGate = Completer<void>();
      final layout = await _loaded(store);
      layout.select('a');
      await Future<void>.delayed(Duration.zero);
      expect(store.inFlight, 1);
      for (var i = 0; i < 20; i++) {
        layout.setSideWidth('a', 200.0 + i, keep: true);
      }
      layout.select('last');
      await Future<void>.delayed(Duration.zero);
      expect(store.inFlight, 1, reason: 'one write at a time');
      final done = layout.flush();
      store.writeGate!.complete();
      await done;
      expect(store.mostInFlight, 1);
      expect(store.writes.length, lessThanOrEqualTo(2));
      final again = await _loaded(store);
      expect(again.section, 'last');
      expect(again.sideWidth('a'), 219);
    });

    test(
      'a change made before load is called does not replace what was kept',
      () async {
        final store = _Store();
        (await _loaded(store))
          ..select('kept')
          ..setSideWidth('x', 333, keep: true);
        await pumpEventQueue();
        final layout = ShellLayout(store: store)
          ..setPanelOpen(PanelSlot.right, true);
        await pumpEventQueue();
        await layout.load();
        await layout.flush();
        final again = await _loaded(store);
        expect(again.sideWidth('x'), 333);
        expect(again.section, 'kept');
        expect(again.panelOpen(PanelSlot.right), isTrue);
      },
    );

    test('what is cleared or closed while the text is read stays so', () async {
      final other = _Store();
      final seed = await _loaded(other);
      seed
        ..setSideWidth('x', 333, keep: true)
        ..setSideCollapsed('x', true)
        ..setItem('x', 'one')
        ..setScroll('x', 40)
        ..setPanelOpen(PanelSlot.right, true)
        ..setPanelSize(PanelSlot.right, 500)
        ..setPanelPlacement(PanelSlot.right, PanelPlacement.sheet)
        ..setPanelOpen(PanelSlot.bottom, true);
      await seed.flush();
      final store = _Store()
        ..text = other.text
        ..readGate = Completer<void>();
      final layout = ShellLayout(store: store);
      final reading = layout.load();
      layout
        ..setSideWidth('x', null)
        ..setSideCollapsed('x', false)
        ..setItem('x', null)
        ..setScroll('x', 0)
        ..setPanelOpen(PanelSlot.right, false)
        ..setPanelSize(PanelSlot.right, null)
        ..setPanelPlacement(PanelSlot.right, null);
      store.readGate!.complete();
      await reading;
      await layout.flush();
      for (final each in [layout, await _loaded(store)]) {
        expect(each.sideWidth('x'), isNull);
        expect(each.sideCollapsed('x'), isFalse);
        expect(each.item('x'), isNull);
        expect(each.scroll('x'), 0);
        expect(each.panelOpen(PanelSlot.right), isFalse);
        expect(each.panelSize(PanelSlot.right), isNull);
        expect(each.panelPlacement(PanelSlot.right), isNull);
        expect(each.panelOpen(PanelSlot.bottom), isTrue, reason: 'not touched');
      }
    });

    test('nothing is written until the text has been read, and what was read is not lost', () async {
      final seed = _Store();
      final first = await _loaded(seed);
      first
        ..select('kept')
        ..setSideWidth('x', 333, keep: true);
      await first.flush();
      final store = _Store()
        ..text = seed.text
        ..readGate = Completer<void>();
      final layout = ShellLayout(store: store);
      final reading = layout.load();
      await Future<void>.delayed(Duration.zero);
      expect(store.writes, isEmpty);
      store.readGate!.complete();
      await reading;
      expect(layout.section, 'kept');
      expect(layout.sideWidth('x'), 333);
    });

    test('a change made while the text is being read leaves the rest of the text as it was', () async {
      final store = _Store()..readGate = Completer<void>();
      final other = _Store();
      final seed = await _loaded(other);
      seed
        ..select('files')
        ..setSideWidth('files', 310, keep: true)
        ..setPanelOpen(PanelSlot.right, true);
      await seed.flush();
      store.text = other.text;

      final layout = ShellLayout(store: store);
      final reading = layout.load();
      layout.setScroll('chats', 40);
      layout.setSideWidth('chats', 200, keep: true);
      store.readGate!.complete();
      await reading;
      await layout.flush();
      expect(layout.section, 'files');
      expect(layout.sideWidth('files'), 310);
      expect(layout.panelOpen(PanelSlot.right), isTrue);
      expect(layout.sideWidth('chats'), 200);
      expect(layout.scroll('chats'), 40);
      final again = ShellLayout(store: _Store()..text = store.text);
      await again.load();
      expect(again.sideWidth('files'), 310);
      expect(again.sideWidth('chats'), 200);
    });

    test('a complete list that comes before the text does not replace the remembered section', () async {
      final store = _Store()..readGate = Completer<void>();
      final other = _Store();
      (await _loaded(other)).select('b');
      await Future<void>.delayed(Duration.zero);
      store.text = other.text;

      final layout = ShellLayout(store: store);
      final reading = layout.load();
      layout.knowSections(['a', 'b'], complete: true);
      expect(layout.section, 'a');
      store.readGate!.complete();
      await reading;
      expect(layout.section, 'b');
    });

    test('a complete list that comes before the text still replaces a section that is gone', () async {
      final store = _Store()..readGate = Completer<void>();
      final other = _Store();
      (await _loaded(other)).select('gone');
      await Future<void>.delayed(Duration.zero);
      store.text = other.text;

      final layout = ShellLayout(store: store);
      final reading = layout.load();
      layout.knowSections(['a', 'b'], complete: true);
      store.readGate!.complete();
      await reading;
      await layout.flush();
      expect(layout.section, 'a');
      expect(store.writes.last, contains('"section":"a"'));
    });

    test('a choice made while the text is being read wins, and is written after it', () async {
      final store = _Store()..readGate = Completer<void>();
      final other = _Store();
      final seed = await _loaded(other);
      seed.select('old');
      await seed.flush();
      store.text = other.text;
      final layout = ShellLayout(store: store);
      final reading = layout.load();
      layout.select('new');
      await Future<void>.delayed(Duration.zero);
      expect(store.writes, isEmpty);
      store.readGate!.complete();
      await reading;
      await layout.flush();
      expect(layout.section, 'new');
      expect((await _loaded(store)).section, 'new');
    });
  });

  group('a text that is not a layout', () {
    for (final text in const [
      '',
      '[1, 2',
      'null',
      '[]',
      '"a layout"',
      '42',
      '{',
      '{}',
    ]) {
      test('is ignored: "$text"', () async {
        final store = _Store()..text = text;
        final layout = await _loaded(store);
        expect(layout.section, isNull);
        expect(layout.sideWidth('a'), isNull);
        layout.select('a');
        await layout.flush();
        expect((await _loaded(store)).section, 'a');
      });
    }

    test('with every value of the wrong type leaves the defaults', () async {
      final store = MemoryLayoutStore();
      final layout = await _loaded(store);
      layout
        ..select('b')
        ..setSideWidth('a', 300, keep: true)
        ..setSideCollapsed('a', true)
        ..setItem('a', 'x')
        ..setScroll('a', 9)
        ..setPanelOpen(PanelSlot.right, true)
        ..setPanelSize(PanelSlot.right, 420)
        ..setPanelPlacement(PanelSlot.right, PanelPlacement.sheet);
      await layout.flush();
      Object? corrupt(Object? value) => switch (value) {
        final Map<String, Object?> map => {
          for (final MapEntry(:key, :value) in map.entries) key: corrupt(value),
        },
        final List<Object?> list => [for (final item in list) corrupt(item)],
        final String _ => 7,
        final num _ => 'seven',
        final bool _ => 'yes',
        _ => value,
      };
      final spoiled = _Store()
        ..text = jsonEncode(corrupt(jsonDecode(store.kept!)));
      expect(spoiled.text, isNot(store.kept));
      final again = await _loaded(spoiled);
      expect(again.section, isNull);
      expect(again.sideWidth('a'), isNull);
      expect(again.sideCollapsed('a'), isFalse);
      expect(again.item('a'), isNull);
      expect(again.scroll('a'), 0);
      expect(again.panelOpen(PanelSlot.right), isFalse);
      expect(again.panelSize(PanelSlot.right), isNull);
      expect(again.panelPlacement(PanelSlot.right), isNull);
    });

    test(
      'with a placement that is not one leaves it unset, the rest kept',
      () async {
        final store = MemoryLayoutStore();
        final layout = await _loaded(store);
        layout
          ..select('b')
          ..setPanelPlacement(PanelSlot.right, PanelPlacement.sheet);
        await layout.flush();
        final spoiled = MemoryLayoutStore()
          ..kept = store.kept!.replaceAll('sheet', 'floating');
        expect(spoiled.kept, isNot(store.kept));
        final again = await _loaded(spoiled);
        expect(again.section, 'b');
        expect(again.panelPlacement(PanelSlot.right), isNull);
      },
    );
  });

  group('sections not known when the text is read', () {
    test('the remembered section is kept, and the first shows until the app says the list is complete', () async {
      final store = _Store();
      final first = await _loaded(store);
      first.select('library-7');
      await first.flush();

      final layout = await _loaded(store);
      expect(
        layout.section,
        'library-7',
        reason: 'no list yet: what is remembered',
      );

      var told = 0;
      layout.addListener(() => told++);
      layout.knowSections(['home', 'library-1']);
      expect(layout.section, 'home', reason: 'the first shows');
      expect(told, 1);
      layout
        ..setSideWidth('home', 280, keep: true)
        ..setItem('home', 'x');
      await layout.flush();
      expect(
        (await _loaded(store)).section,
        'library-7',
        reason: 'not overwritten',
      );

      layout.knowSections(['home', 'library-1', 'library-7']);
      expect(layout.section, 'library-7');
    });

    test('a list that is complete decides: a section that is not in it is replaced by the first', () async {
      final store = _Store();
      final first = await _loaded(store);
      first.select('gone');
      await first.flush();
      final layout = await _loaded(store);
      layout.knowSections(['home', 'library-1'], complete: true);
      expect(layout.section, 'home');
      await layout.flush();
      expect((await _loaded(store)).section, 'home');
    });

    test(
      'a complete list that holds the remembered section changes nothing',
      () async {
        final store = _Store();
        final first = await _loaded(store);
        first.select('library-1');
        await first.flush();
        final layout = await _loaded(store);
        final before = store.writes.length;
        layout.knowSections(['home', 'library-1'], complete: true);
        await layout.flush();
        expect(layout.section, 'library-1');
        expect(store.writes.length, before);
      },
    );

    test('choosing while the list is incomplete is kept', () async {
      final store = _Store();
      final layout = await _loaded(store);
      layout.knowSections(['home', 'library-1']);
      layout.select('library-1');
      await layout.flush();
      expect(layout.section, 'library-1');
      expect((await _loaded(store)).section, 'library-1');
    });

    test(
      'with an empty list there is no first to show, and nothing is replaced',
      () async {
        final layout = await _loaded(MemoryLayoutStore());
        layout.select('a');
        layout.knowSections([], complete: true);
        expect(layout.section, 'a');
      },
    );
  });

  group('a store that fails', () {
    test('a write that fails is told to the app, never thrown, and the next change writes', () async {
      final store = _Store()..failWrite = StateError('disk full');
      final errors = <Object>[];
      final layout = ShellLayout(
        store: store,
        onError: (error, stack) => errors.add(error),
      );
      await layout.load();
      layout.select('a');
      await layout.flush();
      expect(errors, hasLength(1));
      expect(errors.single, isA<StateError>());
      store.failWrite = null;
      layout.select('b');
      await layout.flush();
      expect(errors, hasLength(1));
      expect((await _loaded(store)).section, 'b');
    });

    test(
      'a read that fails is told to the app and leaves the defaults',
      () async {
        final store = _Store()..failRead = const FormatException('unreadable');
        final errors = <Object>[];
        final layout = ShellLayout(
          store: store,
          onError: (e, s) => errors.add(e),
        );
        await layout.load();
        expect(errors, hasLength(1));
        expect(layout.section, isNull);
        layout.select('a');
        await layout.flush();
        expect(store.text, isNotNull);
      },
    );

    test('with no callback, a failure is not thrown either', () async {
      final store = _Store()..failWrite = StateError('x');
      final layout = await _loaded(store);
      layout.select('a');
      await layout.flush();
    });

    test('a layout disposed during a write does not fail', () async {
      final store = _Store()..writeGate = Completer<void>();
      final layout = await _loaded(store);
      layout.select('a');
      await Future<void>.delayed(Duration.zero);
      layout.dispose();
      store.writeGate!.complete();
      await Future<void>.delayed(Duration.zero);
    });
  });

  test('MemoryLayoutStore keeps what it is given', () async {
    final store = MemoryLayoutStore();
    expect(await store.read(), isNull);
    await store.write('text');
    expect(await store.read(), 'text');
  });

  test('a layout with no store works and keeps nothing', () async {
    final layout = ShellLayout();
    await layout.load();
    layout.select('a');
    await layout.flush();
    expect(layout.section, 'a');
  });

  group('a text that is there and is not read', () {
    const kept = '{"section":"b","sections":{"b":{"width":300}}}';

    test('is read again before anything is written over it', () async {
      final store = _Store()
        ..text = kept
        ..failRead = StateError('busy');
      final layout = ShellLayout(store: store, onError: (_, _) {});
      await layout.load();
      store.failRead = null;
      layout.setPanelOpen(PanelSlot.right, true);
      await layout.flush();
      expect(layout.section, 'b');
      expect(layout.sideWidth('b'), 300);
      final now = await _loaded(store);
      expect(now.sideWidth('b'), 300);
      expect(now.panelOpen(PanelSlot.right), isTrue);
    });

    test('nor lost when the layout is disposed while it is read', () async {
      final store = _Store()
        ..text = kept
        ..readGate = Completer<void>();
      final layout = ShellLayout(store: store)..select('c');
      await Future<void>.delayed(Duration.zero);
      layout.dispose();
      store.readGate!.complete();
      await Future<void>.delayed(Duration.zero);
      final now = await _loaded(store);
      expect(now.section, 'c');
      expect(now.sideWidth('b'), 300);
    });

    test('nor by a store that is read at once', () async {
      final store = _Now(kept);
      final errors = <Object>[];
      final layout = ShellLayout(
        store: store,
        onError: (e, _) => errors.add(e),
      );
      expect(errors, hasLength(1));
      layout.select('c');
      await layout.flush();
      expect(jsonDecode(store.text), containsPair('section', 'c'));
      expect(store.text, contains('300'));
    });
  });
}
