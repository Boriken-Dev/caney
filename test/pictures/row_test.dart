import 'package:caney/appearance.dart';
import 'package:caney/pictures.dart';
import 'package:caney/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'made_pictures.dart';

final _pictures = <NamedPicture>[
  (name: 'one.jpg', bytes: greyJpeg()),
  (name: 'two.jpg', bytes: greyJpeg(orientation: 6)),
];

final Finder _zoom = find.byTooltip('Zoom in');

Finder _show(String name) => find.bySemanticsLabel('Show $name larger');
Finder _remove(String name) => find.byTooltip('Remove $name');

/// Whether what has the keyboard focus is in [finder]'s widget, or is its own.
bool _focused(WidgetTester tester, Finder finder) {
  final focus = FocusManager.instance.primaryFocus?.context;
  if (focus == null) return false;
  final rect = tester.getRect(finder);
  return rect.contains(
    (focus.findRenderObject()! as RenderBox).localToGlobal(
      (focus.findRenderObject()! as RenderBox).size.center(Offset.zero),
    ),
  );
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// The row under a button, with its pictures taken away as it asks.
class _Composer extends StatefulWidget {
  const _Composer({this.pictures, this.removes = true});

  final List<NamedPicture>? pictures;
  final bool removes;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  late final _held = [...widget.pictures ?? _pictures];

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.end,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      PictureRow(
        pictures: _held,
        // The app's own list, changed in place.
        onRemove: widget.removes
            ? (at) => setState(() => _held.removeAt(at))
            : null,
      ),
      TextButton(autofocus: true, onPressed: () {}, child: const Text('below')),
    ],
  );
}

Future<void> _pump(
  WidgetTester tester, {
  Widget child = const _Composer(),
  Steering steering = Steering.pointer,
  TextDirection direction = TextDirection.ltr,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, page) => ShellReachScope(
        reach: ShellReach(steering: steering),
        child: Directionality(textDirection: direction, child: page!),
      ),
      home: Scaffold(body: child),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('each picture is named, and is taken away by its control', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    expect(_show('one.jpg'), findsOneWidget);
    expect(
      tester.getSemantics(_show('one.jpg')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    expect(find.byType(AppPicture), findsNWidgets(2));
    await tester.tap(_remove('one.jpg'));
    await tester.pumpAndSettle();
    expect(_show('one.jpg'), findsNothing);
    expect(_show('two.jpg'), findsOneWidget);
    await tester.tap(_remove('two.jpg'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(PictureRow)), Size.zero);
    handle.dispose();
  });

  testWidgets('a press shows it large; Escape, Back and the button close it', (
    tester,
  ) async {
    await _pump(tester);
    for (final close in <Future<void> Function()>[
      () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
      () async => tester.binding.handlePopRoute(),
      () => tester.tap(find.byTooltip('Close')),
    ]) {
      expect(_zoom, findsNothing);
      await tester.tap(_show('one.jpg'));
      await tester.pumpAndSettle();
      expect(_zoom, findsOneWidget);
      expect(find.text('one.jpg'), findsWidgets);
      // Over the page, not in the row's room.
      expect(
        tester.getSize(find.byType(AppPicture).last),
        const Size(16, 8) / tester.view.devicePixelRatio,
      );
      await close();
      await tester.pumpAndSettle();
      expect(_zoom, findsNothing);
    }
  });

  testWidgets('by the keyboard: open, come back, take away, go on', (
    tester,
  ) async {
    await _pump(tester);
    // From the button under the row, back through it.
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
    }
    expect(_focused(tester, _show('one.jpg')), isTrue);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_zoom, findsOneWidget);
    // The picture has the keys at once.
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'picture');
    await _key(tester, LogicalKeyboardKey.digit1);
    await _key(tester, LogicalKeyboardKey.escape);
    expect(_zoom, findsNothing);
    expect(_focused(tester, _show('one.jpg')), isTrue);

    await _key(tester, LogicalKeyboardKey.tab);
    expect(_focused(tester, _remove('one.jpg')), isTrue);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_show('one.jpg'), findsNothing);
    expect(_focused(tester, _show('two.jpg')), isTrue);
  });

  testWidgets(
    'a pointer that takes one away leaves the keyboard where it was',
    (tester) async {
      final pictures = <NamedPicture>[
        for (var i = 0; i < 3; i++) (name: 'p$i', bytes: greyJpeg()),
      ];
      await _pump(tester, child: _Composer(pictures: pictures));
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
      }
      expect(_focused(tester, _show('p1')), isTrue);
      await tester.tap(_remove('p0'));
      await tester.pumpAndSettle();
      expect(_focused(tester, _show('p1')), isTrue);
    },
  );

  for (final direction in TextDirection.values) {
    testWidgets('by a remote, $direction', (tester) async {
      await _pump(tester, steering: Steering.arrows, direction: direction);
      final (ahead, back) = direction == TextDirection.ltr
          ? (LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowLeft)
          : (LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowRight);
      // Up from the field under the row comes to a picture, not to what takes it away.
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focused(tester, _show('one.jpg')), isTrue);
      await _key(tester, ahead);
      expect(_focused(tester, _remove('one.jpg')), isTrue);
      await _key(tester, ahead);
      expect(_focused(tester, _show('two.jpg')), isTrue);
      await _key(tester, back);
      await _key(tester, back);
      expect(_focused(tester, _show('one.jpg')), isTrue);

      await _key(tester, LogicalKeyboardKey.select);
      expect(_zoom, findsOneWidget);
      // Fitted, the picture lets the arrows go on to the bar.
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<ToolButton>(),
        isNotNull,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_zoom, findsNothing);
      expect(_focused(tester, _show('one.jpg')), isTrue);
    });
  }

  testWidgets('without a way to take away there are thumbnails alone', (
    tester,
  ) async {
    await _pump(tester, child: const _Composer(removes: false));
    expect(_remove('one.jpg'), findsNothing);
    expect(tester.getSize(find.byType(PictureRow)).height, 64);
  });

  testWidgets('wraps in a narrow composer, the same picture twice too', (
    tester,
  ) async {
    final bytes = greyJpeg();
    await _pump(
      tester,
      child: SizedBox(
        width: 180,
        child: _Composer(
          pictures: [for (var i = 0; i < 5; i++) (name: 'p$i', bytes: bytes)],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(PictureRow)).height, greaterThan(150));
    expect(
      tester.getSize(find.byType(PictureRow)).width,
      lessThanOrEqualTo(180),
    );
  });

  testWidgets('the control stands at the end corner', (tester) async {
    for (final direction in TextDirection.values) {
      await _pump(tester, direction: direction);
      final picture = tester.getRect(find.byType(AppPicture).first);
      final control = tester.getCenter(_remove('one.jpg'));
      expect(control.dy, picture.top);
      expect(
        control.dx,
        direction == TextDirection.ltr ? picture.right : picture.left,
      );
    }
  });

  test('its words in Spanish', () {
    final words = AppWords('es').shell;
    expect(words.pictureShow('a.png'), 'Ampliar a.png');
    expect(words.pictureRemove('a.png'), 'Quitar a.png');
    expect(const ShellWords().pictureShow('a.png'), 'Show a.png larger');
  });
}
