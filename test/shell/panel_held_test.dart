// A panel that was not opened on a narrow window does not cover it: one remembered as open waits, one beside the main view goes away as the
// window narrows unless the person is in it, and both are back where there is room, with what was typed.
import 'dart:async';

import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_support.dart';

const _open = '{"panels":{"right":{"open":true,"size":320}}}';

class _Kept implements SyncLayoutStore {
  _Kept([this.kept = _open]);

  String? kept;
  int writes = 0;

  @override
  String? readNow() => kept;

  @override
  Future<String?> read() async => kept;

  @override
  Future<void> write(String text) async {
    writes++;
    kept = text;
  }
}

class _Late implements LayoutStore {
  final text = Completer<String?>();

  @override
  Future<String?> read() => text.future;

  @override
  Future<void> write(String text) async {}
}

ShellLayout _layout(LayoutStore store) {
  final layout = ShellLayout(store: store);
  addTearDown(layout.dispose);
  return layout;
}

const _main = ValueKey('main field'), _panel = ValueKey('panel field');

class _Field extends StatefulWidget {
  const _Field(this.name);

  final Key name;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  final text = TextEditingController();

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: TextField(key: widget.name, controller: text),
  );
}

final _frameController = ShellFrameController();

Widget _app(ShellLayout layout, {bool keep = true}) => host(
  ShellFrame(
    layout: layout,
    controller: _frameController,
    sections: [
      AppSection(
        id: 'a',
        label: 'A',
        icon: Icons.circle,
        main: (_) => const _Field(_main),
      ),
      section('b'),
    ],
    // The button an app has for its panel.
    topBar: SizedBox(
      height: 40,
      child: ListenableBuilder(
        listenable: layout,
        builder: (_, _) => ToolButton(
          icon: Icons.view_sidebar,
          tooltip: 'Details',
          selected: layout.panelOpen(PanelSlot.right),
          onPressed: () => layout.togglePanel(PanelSlot.right),
        ),
      ),
    ),
    right: ShellPanel(
      title: 'Panel',
      keep: keep,
      body: (_) => const _Field(_panel),
    ),
  ),
);

PanelPlacement? _where() => _frameController.frame!.placement(PanelSlot.right);

String _textOf(WidgetTester tester, Key field) => tester
    .widget<TextField>(find.byKey(field, skipOffstage: false))
    .controller!
    .text;

bool _isIn(WidgetTester tester, Key field) => find
    .ancestor(
      of: find.byElementPredicate(
        (each) => each == FocusManager.instance.primaryFocus?.context,
      ),
      matching: find.byKey(field),
    )
    .evaluate()
    .isNotEmpty;

Future<void> _at(WidgetTester tester, double width) async {
  setSize(tester, width);
  await tester.pumpAndSettle();
}

void main() {
  for (final width in <double>[390, 800]) {
    testWidgets(
      'one remembered as open does not cover a window $width wide at start, and is there in a wide one',
      (tester) async {
        setSize(tester, width);
        final store = _Kept();
        final layout = _layout(store);
        await tester.pumpWidget(_app(layout));
        expect(_where(), isNull, reason: 'the first frame');
        await tester.pumpAndSettle();
        expect(find.byKey(_main).hitTestable(), findsOneWidget);
        expect(layout.panelOpen(PanelSlot.right), isFalse);
        expect(
          tester.widget<ToolButton>(find.byType(ToolButton).first).selected,
          isFalse,
        );
        expect((store.kept, store.writes), (_open, 0));

        await _at(tester, 1300);
        expect(_where(), PanelPlacement.side);
        expect(layout.panelOpen(PanelSlot.right), isTrue);
        expect(find.byKey(_main).hitTestable(), findsOneWidget);
        expect(store.writes, 0);
      },
    );
  }

  testWidgets('the first press of its button opens it there', (tester) async {
    setSize(tester, 390);
    final store = _Kept();
    final layout = _layout(store);
    await tester.pumpWidget(_app(layout));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Details'));
    await tester.pumpAndSettle();
    expect(_where(), PanelPlacement.fullScreen);
    expect(find.byKey(_panel).hitTestable(), findsOneWidget);

    // It stays as a phone is turned.
    setSize(tester, 844, 390);
    await tester.pumpAndSettle();
    expect(_where(), PanelPlacement.fullScreen);

    await tester.tap(find.byTooltip(const ShellWords().panelClose));
    await tester.pumpAndSettle();
    expect(_where(), isNull);
    await layout.flush();
    expect(store.kept, isNot(contains('open')));
    await _at(tester, 1300);
    expect(_where(), isNull, reason: 'closed by the person');
  });

  testWidgets('closed by the app while it waits, it is closed for good', (
    tester,
  ) async {
    setSize(tester, 390);
    final layout = _layout(_Kept());
    await tester.pumpWidget(_app(layout));
    await tester.pumpAndSettle();
    layout.setPanelOpen(PanelSlot.right, false);
    await _at(tester, 1300);
    expect(_where(), isNull);
  });

  testWidgets(
    'one read after the first frame waits too, and one opened before that does not',
    (tester) async {
      for (final asked in [false, true]) {
        setSize(tester, 390);
        final store = _Late();
        final layout = _layout(store);
        await tester.pumpWidget(_app(layout));
        final reading = layout.load();
        if (asked) layout.togglePanel(PanelSlot.right);
        store.text.complete(_open);
        await reading;
        await tester.pumpAndSettle();
        expect(_where(), asked ? PanelPlacement.fullScreen : isNull);
        await _at(tester, 1300);
        expect(_where(), PanelPlacement.side);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets(
    'one remembered with a placement waits where that covers the window',
    (tester) async {
      for (final (pinned, there) in [
        ('sheet', null),
        ('fullScreen', null),
        ('window', null),
        ('side', PanelPlacement.side),
      ]) {
        setSize(tester, 390);
        final layout = _layout(
          _Kept('{"panels":{"right":{"open":true,"placement":"$pinned"}}}'),
        );
        await tester.pumpWidget(_app(layout));
        await tester.pumpAndSettle();
        expect(_where(), there, reason: pinned);
        expect(tester.takeException(), isNull);
        await _at(tester, 1300);
        expect(_where(), isNotNull, reason: pinned);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets(
    'as the window narrows, the person writes on in the main view, and the panel is back as it was',
    (tester) async {
      setSize(tester, 1300);
      final store = _Kept();
      final layout = _layout(store);
      await tester.pumpWidget(_app(layout));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(_panel), 'in the panel');
      await tester.enterText(find.byKey(_main), 'in the main view');
      await _at(tester, 700);
      expect(_where(), isNull);
      expect(_isIn(tester, _main), isTrue);
      expect(find.byKey(_main).hitTestable(), findsOneWidget);
      tester.testTextInput.enterText('in the main view, and more');
      await tester.pump();
      expect(_textOf(tester, _main), 'in the main view, and more');

      await tester.tap(find.byTooltip('Details'));
      await tester.pumpAndSettle();
      expect(_textOf(tester, _panel), 'in the panel');
      await _at(tester, 1300);
      expect(_where(), PanelPlacement.side);

      await _at(tester, 390);
      expect(_where(), isNull, reason: 'it was beside the main view again');
      await _at(tester, 1300);
      expect(_where(), PanelPlacement.side);
      expect(_textOf(tester, _panel), 'in the panel');
      expect(_textOf(tester, _main), 'in the main view, and more');
      expect(store.kept, contains('"open":true'));
    },
  );

  testWidgets('as the window narrows, the person writes on in the panel', (
    tester,
  ) async {
    setSize(tester, 1300);
    final layout = _layout(_Kept());
    await tester.pumpWidget(_app(layout));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(_main), 'before');
    await tester.enterText(find.byKey(_panel), 'one');
    for (final (width, there) in [
      (390.0, PanelPlacement.fullScreen),
      (1000.0, PanelPlacement.sheet),
      (700.0, PanelPlacement.fullScreen),
      (1300.0, PanelPlacement.side),
    ]) {
      await _at(tester, width);
      expect(_where(), there);
      expect(_isIn(tester, _panel), isTrue, reason: '$width');
      final more = '${_textOf(tester, _panel)} $width';
      tester.testTextInput.enterText(more);
      await tester.pump();
      expect(_textOf(tester, _panel), more);
    }
    expect(_textOf(tester, _main), 'before');
  });

  testWidgets(
    'one that keeps nothing while it is closed stays as the window narrows',
    (tester) async {
      setSize(tester, 1300);
      await tester.pumpWidget(_app(_layout(_Kept()), keep: false));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(_panel), 'not saved');
      await tester.tap(find.byKey(_main));
      await _at(tester, 700);
      expect(_where(), PanelPlacement.fullScreen);
      expect(_textOf(tester, _panel), 'not saved');
    },
  );

  testWidgets('what has the whole work area keeps it as the window narrows', (
    tester,
  ) async {
    setSize(tester, 1300);
    await tester.pumpWidget(_app(_layout(_Kept())));
    await tester.pumpAndSettle();
    _frameController.frame!.setFocus(PanelFocus.right);
    await tester.pumpAndSettle();
    await _at(tester, 700);
    expect(_where(), PanelPlacement.fullScreen);
  });

  testWidgets(
    'a frame that goes leaves the panel to the next one, which has room for it',
    (tester) async {
      setSize(tester, 390);
      final layout = _layout(_Kept());
      await tester.pumpWidget(_app(layout));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await _at(tester, 1300);
      await tester.pumpWidget(_app(layout));
      expect(_where(), PanelPlacement.side);
    },
  );

  testWidgets('back is not taken by one that waits', (tester) async {
    setSize(tester, 390);
    await tester.pumpWidget(_app(_layout(_Kept())));
    await tester.pumpAndSettle();
    final popped = <bool>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') popped.add(true);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.binding.handlePopRoute();
    expect(popped, [true]);
  });
}
