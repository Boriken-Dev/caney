// NoticeView.plain: the current notice over a picture seen from across a room, with nothing to press or to focus.
import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A picture with a button on it, and the notices plainly over its whole face.
Widget _screen(
  ShellNotices notices, {
  TextStyle? style,
  TextDirection direction = TextDirection.ltr,
  double scale = 1,
  VoidCallback? onPicture,
  bool television = false,
}) {
  final picture = Stack(
    fit: StackFit.expand,
    children: [
      Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton(onPressed: () {}, child: const Text('Before')),
          SizedBox(
            width: double.infinity,
            height: 200,
            child: TextButton(
              onPressed: onPicture ?? () {},
              child: const Text('Picture'),
            ),
          ),
        ],
      ),
      Align(
        alignment: Alignment.bottomCenter,
        child: NoticeView.plain(notices: notices, style: style),
      ),
    ],
  );
  return MaterialApp(
    builder: (context, child) {
      Widget app = Directionality(
        textDirection: direction,
        child: MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
      );
      if (television) {
        app = ShellReachScope(reach: const ShellReach.television(), child: app);
      }
      return app;
    },
    home: Material(child: television ? picture : SelectionArea(child: picture)),
  );
}

ShellNotices _queue() {
  final notices = ShellNotices();
  addTearDown(notices.dispose);
  return notices;
}

void main() {
  testWidgets('draws nothing until there is a notice', (tester) async {
    await tester.pumpWidget(_screen(_queue()));
    expect(
      find.descendant(of: find.byType(NoticeView), matching: find.byType(Text)),
      findsNothing,
    );
  });

  testWidgets('the words alone, in the app\'s style', (tester) async {
    final notices = _queue();
    await tester.pumpWidget(
      _screen(notices, style: const TextStyle(fontSize: 40)),
    );
    notices
      ..show('Channel 5', kind: NoticeKind.warning)
      ..show('Waiting');
    await tester.pump();
    final words = tester.widget<Text>(find.text('Channel 5'));
    expect(words.style!.fontSize, 40);
    expect(find.byType(Icon), findsNothing);
    expect(find.byType(IconButton), findsNothing);
    expect(find.textContaining('more'), findsNothing);
  });

  testWidgets('a colour of the app\'s style stays', (tester) async {
    final notices = _queue();
    await tester.pumpWidget(
      _screen(notices, style: const TextStyle(color: Color(0xFF00FF00))),
    );
    notices.show('Channel 5');
    await tester.pump();
    expect(
      tester.widget<Text>(find.text('Channel 5')).style!.color,
      const Color(0xFF00FF00),
    );
  });

  testWidgets('takes no press: what is under it has it', (tester) async {
    final notices = _queue();
    var pressed = 0;
    await tester.pumpWidget(_screen(notices, onPicture: () => pressed++));
    notices.show('Channel 5');
    await tester.pump();
    await tester.tapAt(tester.getCenter(find.text('Channel 5')));
    expect(pressed, 1);
    expect(notices.held, isFalse);
  });

  testWidgets('leaves with the notice\'s own time', (tester) async {
    final notices = _queue();
    await tester.pumpWidget(_screen(notices));
    notices.show('Channel 5', duration: const Duration(seconds: 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1900));
    expect(find.text('Channel 5'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Channel 5'), findsNothing);
    notices.show('No signal', kind: NoticeKind.error);
    await tester.pump();
    await tester.pump(const Duration(minutes: 5));
    expect(find.text('No signal'), findsOneWidget);
    notices.show('Signal back', replace: true);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Signal back'), findsNothing);
  });

  testWidgets('an action notice is hidden and still runs on its own timer', (
    tester,
  ) async {
    final notices = _queue();
    var undone = 0;
    await tester.pumpWidget(_screen(notices));
    notices.show(
      'Removed',
      action: NoticeAction(label: 'Undo', onPressed: () => undone++),
    );
    await tester.pump();
    expect(find.text('Removed'), findsNothing);
    expect(find.text('Undo'), findsNothing);
    notices.show('Next');
    await tester.pump(const Duration(milliseconds: 9900));
    expect(notices.current?.text, 'Removed');
    expect(find.text('Next'), findsNothing);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Next'), findsOneWidget);
    expect(undone, 0);
  });

  testWidgets('is told to a screen reader, once for the same words', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final notices = _queue();
    await tester.pumpWidget(_screen(notices, direction: TextDirection.rtl));
    notices.show('No signal', kind: NoticeKind.error);
    await tester.pump();
    final node = tester.getSemantics(find.text('No signal'));
    expect(node.label, 'Error: No signal');
    expect(node.flagsCollection.isLiveRegion, isTrue);
    final id = node.id;
    notices.show('No signal', kind: NoticeKind.error, replace: true);
    await tester.pump();
    expect(tester.getSemantics(find.text('No signal')).id, id);
    notices.show('Channel 5', replace: true);
    await tester.pump();
    final other = tester.getSemantics(find.text('Channel 5'));
    expect((other.id, other.label), (id, 'Channel 5'));
    handle.dispose();
  });

  testWidgets('its words are not selected with the rest', (tester) async {
    final notices = _queue();
    await tester.pumpWidget(_screen(notices));
    notices.show('Channel 5');
    await tester.pump();
    expect(
      SelectionContainer.maybeOf(tester.element(find.text('Channel 5'))),
      isNull,
    );
  });

  testWidgets('a remote does not come to it', (tester) async {
    final notices = _queue();
    await tester.pumpWidget(_screen(notices, television: true));
    notices.show('Channel 5', duration: ShellNotices.stays);
    await tester.pumpAndSettle();
    final walk = await walkWithArrows((key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    });
    expect(walk.reached, hasLength(2));
    expect(walk.missed, isEmpty);
    expect(walk.reached.join(), isNot(contains('Channel 5')));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<NoticeView>(),
      isNull,
    );
  });

  for (final direction in TextDirection.values) {
    testWidgets(
      'does not overflow on a narrow screen at three times the text size, ${direction.name}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final notices = _queue();
        await tester.pumpWidget(
          _screen(notices, direction: direction, scale: 3),
        );
        notices.show(
          'The recording of the evening programme could not be kept, as the disk is full',
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        final words = tester.getRect(find.textContaining('The recording of'));
        expect(words.left, greaterThanOrEqualTo(0));
        expect(words.right, lessThanOrEqualTo(320));
      },
    );
  }

  testWidgets('one queue has one view, the plain one among them', (
    tester,
  ) async {
    final notices = _queue();
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            NoticeView(notices: notices),
            NoticeView.plain(notices: notices),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isAssertionError);
  });
}
