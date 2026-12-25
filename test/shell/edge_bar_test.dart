// EdgeBar: above the content until it hides, then over it and gone after a pause; back by the top edge, a finger or the keyboard.
import 'package:caney/shell.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final hides = ValueNotifier(false);
  late List<Offset> taps;
  late FocusNode button;
  setUp(() {
    hides.value = false;
    taps = [];
    button = FocusNode();
  });
  tearDown(() => button.dispose());

  Future<void> pump(WidgetTester tester, {bool reader = false}) =>
      tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(accessibleNavigation: reader),
              child: Material(
                child: ValueListenableBuilder(
                  valueListenable: hides,
                  builder: (context, hides, _) => EdgeBar(
                    hides: hides,
                    bar: SizedBox(
                      height: 40,
                      child: TextButton(
                        focusNode: button,
                        onPressed: () {},
                        child: const Text('Leave'),
                      ),
                    ),
                    child: Listener(
                      key: const Key('content'),
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (event) => taps.add(event.localPosition),
                      child: const TextField(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
  Rect content(WidgetTester tester) =>
      tester.getRect(find.byKey(const Key('content')));
  double top(WidgetTester tester) =>
      tester.getRect(find.byType(TextButton)).top;
  bool shown(WidgetTester tester) => top(tester) >= -10;
  Future<void> settle(WidgetTester tester, [int seconds = 0]) async {
    await tester.pump(Duration(seconds: seconds));
    await tester.pumpAndSettle();
  }

  testWidgets('it stands above the content, which has all once it hides', (
    tester,
  ) async {
    await pump(tester);
    expect(content(tester), const Rect.fromLTRB(0, 40, 800, 600));
    await tester.enterText(find.byType(TextField), 'kept');
    hides.value = true;
    await tester.pump();
    expect(content(tester), const Rect.fromLTRB(0, 0, 800, 600));
    expect(shown(tester), isTrue, reason: 'seen before it goes');
    await settle(tester, 2);
    expect(shown(tester), isFalse);
    expect(find.text('kept'), findsOneWidget);
    await tester.tapAt(const Offset(400, 10));
    expect(taps.last, const Offset(400, 10), reason: 'nothing lies over it');

    hides.value = false;
    await settle(tester);
    expect(content(tester).top, 40);
    await settle(tester, 5);
    expect(shown(tester), isTrue);
  });

  testWidgets('the pointer at the top edge brings it, and it stays under it', (
    tester,
  ) async {
    hides.value = true;
    await pump(tester);
    await settle(tester, 2);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(400, 300));
    await mouse.moveTo(const Offset(400, 20));
    await settle(tester);
    expect(shown(tester), isFalse);
    await mouse.moveTo(const Offset(400, 1));
    await settle(tester);
    expect(shown(tester), isTrue);
    await settle(tester, 5);
    expect(shown(tester), isTrue);
    await mouse.moveTo(const Offset(400, 300));
    await settle(tester, 1);
    expect(shown(tester), isTrue);
    await settle(tester, 2);
    expect(shown(tester), isFalse);
  });

  testWidgets('a finger pulled down from the edge brings it, a tap does not', (
    tester,
  ) async {
    hides.value = true;
    await pump(tester);
    await settle(tester, 2);
    await tester.tapAt(const Offset(400, 5));
    await settle(tester);
    expect(shown(tester), isFalse);
    await tester.dragFrom(const Offset(400, 5), const Offset(0, 80));
    await settle(tester);
    expect(shown(tester), isTrue);
    await settle(tester, 2);
    expect(shown(tester), isFalse);
  });

  testWidgets('it stays while the keyboard is in it, and for a screen reader', (
    tester,
  ) async {
    hides.value = true;
    await pump(tester);
    await settle(tester, 2);
    button.requestFocus();
    await settle(tester);
    expect(shown(tester), isTrue);
    await settle(tester, 5);
    expect(shown(tester), isTrue);
    button.unfocus();
    await settle(tester, 3);
    expect(shown(tester), isFalse);

    await pump(tester, reader: true);
    await settle(tester, 5);
    expect(shown(tester), isTrue);
  });
}
