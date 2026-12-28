// ShellNotices and NoticeView: one queue, one notice at a time, announced, held while the pointer or the focus is on it, longer
// with an action, and drawn from the look at twice the text size and right to left.
import 'package:caney/look.dart';
import 'package:caney/shell.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(
  ShellNotices notices, {
  TextDirection? direction,
  double scale = 1,
  ThemeData? theme,
  Widget? above,
}) => MaterialApp(
  theme: theme,
  builder: (context, home) => Directionality(
    textDirection: direction ?? TextDirection.ltr,
    child: MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: home!,
    ),
  ),
  home: Scaffold(
    body: Column(
      children: [
        Expanded(child: above ?? const SizedBox()),
        NoticeView(notices: notices),
      ],
    ),
  ),
);

Future<ShellNotices> _show(
  WidgetTester tester, {
  ThemeData? theme,
  TextDirection? direction,
  double scale = 1,
  Widget? above,
}) async {
  final notices = ShellNotices();
  addTearDown(notices.dispose);
  await tester.pumpWidget(
    _host(
      notices,
      theme: theme,
      direction: direction,
      scale: scale,
      above: above,
    ),
  );
  return notices;
}

class _Spanish extends ShellWords {
  const _Spanish();
  @override
  String get dismissNotice => 'Cerrar';
  @override
  String noticeKind(NoticeKind kind) => kind == NoticeKind.error ? 'Fallo' : '';
}

void main() {
  group('the queue', () {
    testWidgets('draws nothing until there is a notice', (tester) async {
      final notices = await _show(tester);
      expect(
        find.descendant(
          of: find.byType(NoticeView),
          matching: find.byType(Material),
        ),
        findsNothing,
      );
      expect(notices.current, isNull);
      expect(notices.waiting, 0);
    });

    testWidgets('shows one at a time, in the order they came', (tester) async {
      final notices = await _show(tester);
      notices
        ..show('First')
        ..show('Second')
        ..show('Third');
      await tester.pump();
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Second'), findsNothing);
      expect(notices.waiting, 2);
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('First'), findsNothing);
      expect(find.text('Second'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Third'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Third'), findsNothing);
      expect(notices.current, isNull);
    });

    testWidgets('stays 5 seconds, and 10 with an action', (tester) async {
      final notices = await _show(tester);
      notices.show('Plain');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 4900));
      expect(find.text('Plain'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Plain'), findsNothing);

      notices.show(
        'With action',
        action: NoticeAction(label: 'Undo', onPressed: () {}),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 9900));
      expect(find.text('With action'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('With action'), findsNothing);
    });

    testWidgets('the times go by kind and are the app\'s to set', (
      tester,
    ) async {
      final notices = ShellNotices(
        durations: const {
          NoticeKind.info: Duration(seconds: 1),
          NoticeKind.warning: Duration(seconds: 3),
        },
        actionDuration: const Duration(seconds: 2),
      );
      addTearDown(notices.dispose);
      await tester.pumpWidget(_host(notices));
      notices.show('Quick');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1100));
      expect(find.text('Quick'), findsNothing);
      notices.show('Careful', kind: NoticeKind.warning);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 2900));
      expect(find.text('Careful'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Careful'), findsNothing);
      notices.show(
        'Quick, with an action',
        action: NoticeAction(label: 'Undo', onPressed: () {}),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1900));
      expect(find.text('Quick, with an action'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Quick, with an action'), findsNothing);
      notices.show('Done', kind: NoticeKind.success);
      await tester.pump();
      await tester.pump(const Duration(minutes: 10));
      expect(
        find.text('Done'),
        findsOneWidget,
        reason: 'a kind left out stays until it is dismissed',
      );
    });

    testWidgets('an error stays until it is dismissed, by default', (
      tester,
    ) async {
      final notices = await _show(tester);
      notices.show('Disk full', kind: NoticeKind.error);
      await tester.pump();
      await tester.pump(const Duration(hours: 1));
      expect(find.text('Disk full'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(find.text('Disk full'), findsNothing);
    });

    testWidgets(
      'one that stays shows how many wait behind it, and the next comes when it is dismissed',
      (tester) async {
        final handle = tester.ensureSemantics();
        final notices = await _show(tester);
        notices.show('Disk full', kind: NoticeKind.error);
        await tester.pump();
        expect(find.text(const ShellWords().noticesWaiting(1)), findsNothing);
        notices
          ..show('Saved')
          ..show('Copied');
        await tester.pump();
        await tester.pump(const Duration(minutes: 5));
        expect(find.text('Disk full'), findsOneWidget);
        expect(find.text('2 more'), findsOneWidget);
        expect(
          tester.getSemantics(find.text('2 more')),
          isSemantics(label: '2 more', isLiveRegion: true),
        );
        notices.dismiss();
        await tester.pump();
        expect(find.text('Saved'), findsOneWidget);
        expect(find.text('1 more'), findsOneWidget);
        await tester.pump(const Duration(seconds: 6));
        expect(find.text('Copied'), findsOneWidget);
        expect(find.textContaining('more'), findsNothing);
        handle.dispose();
      },
    );

    testWidgets(
      'the same notice again right behind itself is not queued twice',
      (tester) async {
        final notices = await _show(tester);
        notices
          ..show('Saved')
          ..show('Saved')
          ..show('Saved');
        expect(notices.waiting, 0);
        notices.show('Other');
        notices.show('Other');
        expect(notices.waiting, 1);
      },
    );

    testWidgets('the close button dismisses it and the next one comes', (
      tester,
    ) async {
      final notices = await _show(tester);
      notices
        ..show('First')
        ..show('Second');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(find.text('First'), findsNothing);
      expect(find.text('Second'), findsOneWidget);
    });

    testWidgets('an action runs and dismisses the notice', (tester) async {
      final notices = await _show(tester);
      var undone = 0;
      notices.show(
        'Deleted',
        action: NoticeAction(label: 'Undo', onPressed: () => undone++),
      );
      await tester.pump();
      await tester.tap(find.text('Undo'));
      await tester.pump();
      expect(undone, 1);
      expect(find.text('Deleted'), findsNothing);
    });

    testWidgets(
      'dismiss with nothing shown does nothing, and a disposed queue is quiet',
      (tester) async {
        final notices = ShellNotices();
        notices.dismiss();
        notices.show('x');
        notices.dispose();
        await tester.pump(const Duration(seconds: 20));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('the queue of a window', () {
    testWidgets('ShellNotices.of finds the queue of the scope above', (
      tester,
    ) async {
      final notices = ShellNotices();
      addTearDown(notices.dispose);
      ShellNotices? found, missing;
      await tester.pumpWidget(
        Column(
          children: [
            ShellNoticesScope(
              notices: notices,
              child: Builder(
                builder: (context) {
                  found = ShellNotices.of(context);
                  return const SizedBox();
                },
              ),
            ),
            Builder(
              builder: (context) {
                missing = ShellNotices.maybeOf(context);
                return const SizedBox();
              },
            ),
          ],
        ),
      );
      expect(found, same(notices));
      expect(missing, isNull);
    });

    testWidgets('two views over one queue is an assertion', (tester) async {
      final notices = ShellNotices();
      addTearDown(notices.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              NoticeView(notices: notices),
              NoticeView(notices: notices),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isAssertionError);
    });

    testWidgets('a view that takes the place of another is not a second one', (
      tester,
    ) async {
      final notices = ShellNotices();
      addTearDown(notices.dispose);
      Widget app(bool first) => MaterialApp(
        home: Column(
          children: [
            if (first)
              NoticeView(key: const ValueKey('a'), notices: notices)
            else
              const SizedBox(),
            if (!first) NoticeView(key: const ValueKey('b'), notices: notices),
          ],
        ),
      );
      await tester.pumpWidget(app(true));
      await tester.pumpWidget(app(false));
      expect(tester.takeException(), isNull);
      notices.show('Shown once');
      await tester.pump();
      expect(find.text('Shown once'), findsOneWidget);
    });
  });

  group('held', () {
    testWidgets('while the pointer is on it, then the full time again after', (
      tester,
    ) async {
      final notices = await _show(tester);
      notices.show('Hold me');
      await tester.pump();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(1, 1));
      await mouse.moveTo(tester.getCenter(find.text('Hold me')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('Hold me'), findsOneWidget);
      await mouse.moveTo(const Offset(5, 5));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(
        find.text('Hold me'),
        findsOneWidget,
        reason: 'the time starts again',
      );
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Hold me'), findsNothing);
    });

    testWidgets('the next one too, under a pointer that did not move', (
      tester,
    ) async {
      final notices = await _show(tester);
      notices
        ..show('First')
        ..show('Second');
      await tester.pump();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(1, 1));
      await mouse.moveTo(tester.getCenter(find.text('First')));
      await tester.pump();
      notices.dismiss();
      await tester.pump();
      expect(find.text('Second'), findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('Second'), findsOneWidget);
      await mouse.moveTo(const Offset(5, 5));
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('Second'), findsNothing);
      // One that comes later, with the pointer elsewhere, runs out by itself.
      notices.show('Third');
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('Third'), findsNothing);
    });

    testWidgets('while the focus is in it, then the full time again after', (
      tester,
    ) async {
      final notices = await _show(
        tester,
        above: const TextField(key: Key('field')),
      );
      notices.show(
        'Focus me',
        action: NoticeAction(label: 'Do it', onPressed: () {}),
      );
      await tester.pump();
      Focus.of(tester.element(find.text('Do it'))).requestFocus();
      await tester.pump();
      await tester.pump(const Duration(seconds: 60));
      expect(find.text('Focus me'), findsOneWidget);
      await tester.tap(find.byKey(const Key('field')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 9));
      expect(find.text('Focus me'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Focus me'), findsNothing);
    });

    testWidgets('a new notice is not held by the one before', (tester) async {
      final notices = await _show(tester);
      notices
        ..show('One')
        ..show('Two');
      await tester.pump();
      notices.held = true;
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('One'), findsOneWidget);
      notices.dismiss();
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('Two'), findsNothing);
    });
  });

  group('announced', () {
    testWidgets('as a live region that names the kind', (tester) async {
      final handle = tester.ensureSemantics();
      final notices = await _show(tester);
      notices.show('Disk full', kind: NoticeKind.error);
      await tester.pump();
      final node = tester.getSemantics(find.text('Disk full'));
      expect(node.label, 'Error: Disk full');
      expect(node.flagsCollection.isLiveRegion, isTrue);
      notices.dismiss();
      await tester.pump();
      notices.show('Saved', kind: NoticeKind.success);
      await tester.pump();
      expect(find.semantics.byLabel('Success: Saved'), findsOneWidget);
      notices.dismiss();
      await tester.pump();
      notices.show('Heads up', kind: NoticeKind.warning);
      await tester.pump();
      expect(find.semantics.byLabel('Warning: Heads up'), findsOneWidget);
      notices.dismiss();
      await tester.pump();
      notices.show('Plain');
      await tester.pump();
      expect(find.semantics.byLabel('Plain'), findsOneWidget);
      handle.dispose();
    });

    testWidgets(
      'the action and the close button are buttons a screen reader finds',
      (tester) async {
        final handle = tester.ensureSemantics();
        final notices = await _show(tester);
        notices.show(
          'Deleted',
          action: NoticeAction(label: 'Undo', onPressed: () {}),
        );
        await tester.pump();
        expect(
          tester.getSemantics(find.text('Undo')),
          isSemantics(label: 'Undo', isButton: true, hasTapAction: true),
        );
        expect(find.semantics.byLabel('Dismiss'), findsOneWidget);
        handle.dispose();
      },
    );
  });

  group('the look, the words, the direction and the text size', () {
    testWidgets('the kind\'s colour is the look\'s, on the raised ground', (
      tester,
    ) async {
      final base = ColorScheme.fromSeed(seedColor: Colors.blue);
      final tokens = LookTokens.fromScheme(base).copyWith(
        danger: const Color(0xFFCC0000),
        success: const Color(0xFF00AA00),
        raised: const Color(0xFF223344),
      );
      final notices = await _show(
        tester,
        theme: ThemeData(colorScheme: base, extensions: [tokens]),
      );
      notices.show('Bad', kind: NoticeKind.error);
      await tester.pump();
      Icon kindIcon() => tester.widget<Icon>(
        find
            .descendant(
              of: find.byType(NoticeView),
              matching: find.byType(Icon),
            )
            .first,
      );
      expect(kindIcon().color, const Color(0xFFCC0000));
      final card = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(NoticeView),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(card.color, const Color(0xFF223344));
      notices.dismiss();
      await tester.pump();
      notices.show('Good', kind: NoticeKind.success);
      await tester.pump();
      expect(kindIcon().color, const Color(0xFF00AA00));
    });

    testWidgets('the app\'s words replace the English ones', (tester) async {
      final handle = tester.ensureSemantics();
      final notices = ShellNotices();
      addTearDown(notices.dispose);
      await tester.pumpWidget(
        ShellWordsScope(words: const _Spanish(), child: _host(notices)),
      );
      notices.show('Sin espacio', kind: NoticeKind.error);
      await tester.pump();
      expect(find.semantics.byLabel('Fallo: Sin espacio'), findsOneWidget);
      expect(find.semantics.byLabel('Cerrar'), findsOneWidget);
      handle.dispose();
    });

    testWidgets(
      'right to left: the kind\'s icon is on the right, the close button on the left',
      (tester) async {
        final notices = await _show(tester, direction: TextDirection.rtl);
        notices.show('Texto');
        await tester.pump();
        final text = tester.getCenter(find.text('Texto')).dx;
        expect(
          tester.getCenter(find.byIcon(Icons.info_outline)).dx,
          greaterThan(text),
        );
        expect(tester.getCenter(find.byIcon(Icons.close)).dx, lessThan(text));
      },
    );

    for (final width in [320.0, 800.0]) {
      testWidgets(
        'does not overflow at twice the text size, ${width.round()} wide',
        (tester) async {
          tester.view.physicalSize = Size(width, 700);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final notices = await _show(tester, scale: 2);
          notices.show(
            'A notice with quite a lot to say, enough to wrap over several lines at this size',
            kind: NoticeKind.warning,
            action: NoticeAction(
              label: 'An action with a long label',
              onPressed: () {},
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(
            tester.getRect(find.byType(NoticeView)).right,
            lessThanOrEqualTo(width),
          );
        },
      );
    }
  });

  group('in place of the one shown', () {
    testWidgets('at once, and what waits goes on waiting', (tester) async {
      final notices = await _show(tester);
      notices
        ..show('Channel 4')
        ..show('Recording saved')
        ..show('Channel 5', replace: true);
      await tester.pump();
      expect(find.text('Channel 4'), findsNothing);
      expect(find.text('Channel 5'), findsOneWidget);
      expect(notices.waiting, 1);
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('Recording saved'), findsOneWidget);
    });

    testWidgets('with its time begun again, for the same words too', (
      tester,
    ) async {
      final notices = await _show(tester);
      notices.show('Volume 8');
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      notices.show('Volume 8', replace: true);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Volume 8'), findsOneWidget);
      expect(notices.waiting, 0);
      await tester.pump(const Duration(milliseconds: 1100));
      expect(find.text('Volume 8'), findsNothing);
    });

    testWidgets('with nothing shown it is shown', (tester) async {
      final notices = await _show(tester);
      notices.show('Channel 4', replace: true);
      await tester.pump();
      expect(find.text('Channel 4'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('Channel 4'), findsNothing);
    });

    testWidgets('one that stays gives its place, and is next again', (
      tester,
    ) async {
      final notices = await _show(tester);
      notices
        ..show('Recording failed', kind: NoticeKind.error)
        ..show('Saved')
        ..show('Channel 5', replace: true);
      await tester.pump();
      expect(find.text('Channel 5'), findsOneWidget);
      expect(notices.waiting, 2);
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('Recording failed'), findsOneWidget);
      expect(notices.waiting, 1, reason: 'in front of what waited');
      await tester.pump(const Duration(minutes: 1));
      expect(find.text('Recording failed'), findsOneWidget);
      notices.dismiss();
      await tester.pump();
      expect(find.text('Saved'), findsOneWidget);
    });

    testWidgets('one with an action comes back with its full time', (
      tester,
    ) async {
      final notices = await _show(tester);
      notices.show(
        'Deleted',
        action: NoticeAction(label: 'Undo', onPressed: () {}),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 8));
      notices.show('Channel 5', replace: true);
      await tester.pump(const Duration(milliseconds: 5100));
      expect(find.text('Undo'), findsOneWidget);
      await tester.pump(const Duration(seconds: 9));
      expect(find.text('Deleted'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1100));
      expect(notices.current, isNull);
    });

    testWidgets('several in a row keep it once', (tester) async {
      final notices = await _show(tester);
      notices
        ..show('Recording failed', kind: NoticeKind.error)
        ..show('Channel 4', replace: true)
        ..show('Channel 5', replace: true)
        ..show('Channel 6', replace: true);
      expect(notices.waiting, 1);
      await tester.pump(const Duration(seconds: 6));
      expect(notices.current?.text, 'Recording failed');
      notices.dismiss();
      expect(notices.current, isNull);
    });

    testWidgets('one that replaced and is replaced is gone, whatever it is', (
      tester,
    ) async {
      final notices = await _show(tester);
      notices
        ..show('No tuner', kind: NoticeKind.error, replace: true)
        ..show('Channel 4', replace: true);
      expect(notices.waiting, 0);
      notices.dismiss();
      notices
        ..show('Recording failed', kind: NoticeKind.error)
        ..show('No signal', duration: ShellNotices.stays, replace: true)
        ..show('Channel 5', replace: true);
      expect(notices.waiting, 1);
      notices.dismiss();
      expect(notices.current?.text, 'Recording failed');
      notices.dismiss();
      expect(notices.current, isNull);
    });

    testWidgets('dismiss takes away what is shown', (tester) async {
      final notices = await _show(tester);
      notices
        ..show('Recording failed', kind: NoticeKind.error)
        ..show('Channel 4', replace: true)
        ..dismiss();
      expect(notices.current?.text, 'Recording failed');
      expect(notices.waiting, 0);
      notices.dismiss();
      expect(notices.current, isNull);
    });

    testWidgets('the same words again are the same notice, once', (
      tester,
    ) async {
      final notices = await _show(tester);
      void failed({bool replace = false}) => notices.show(
        'Recording failed',
        kind: NoticeKind.error,
        replace: replace,
      );
      // Over itself, and over another while it waits.
      failed();
      failed(replace: true);
      expect(notices.waiting, 0);
      notices.show('Channel 4', replace: true);
      expect(notices.waiting, 1);
      failed(replace: true);
      expect(notices.current?.text, 'Recording failed');
      expect(notices.waiting, 0);
      // And it is still one that is not lost.
      notices.show('Channel 5', replace: true);
      expect(notices.waiting, 1);
      notices.dismiss();
      expect(notices.current?.text, 'Recording failed');
    });

    testWidgets('an action that replaces its own notice takes it along', (
      tester,
    ) async {
      final notices = await _show(tester);
      notices.show(
        'Deleted',
        action: NoticeAction(
          label: 'Undo',
          onPressed: () => notices.show('Restored', replace: true),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Undo'));
      await tester.pump();
      expect(find.text('Restored'), findsOneWidget);
      expect(notices.waiting, 0);
      await tester.pump(const Duration(seconds: 6));
      expect(notices.current, isNull);
    });

    testWidgets('the keyboard on a button that went holds nothing', (
      tester,
    ) async {
      final notices = await _show(tester);
      for (final replace in [true, false]) {
        notices.show(
          'Deleted',
          action: NoticeAction(label: 'Undo', onPressed: () {}),
        );
        if (!replace) notices.show('Saved');
        await tester.pump();
        Focus.of(tester.element(find.text('Undo'))).requestFocus();
        await tester.pump();
        replace
            ? notices.show('Channel 6', replace: true)
            : notices.dismiss();
        await tester.pump();
        await tester.pump();
        expect(notices.held, isFalse, reason: 'replace: $replace');
        await tester.pump(const Duration(minutes: 5));
        expect(notices.current, isNull, reason: 'replace: $replace');
      }
    });

    testWidgets('under the pointer it stays held', (tester) async {
      final notices = await _show(tester);
      notices.show('Channel 4');
      await tester.pump();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(1, 1));
      await mouse.moveTo(tester.getCenter(find.text('Channel 4')));
      await tester.pump();
      notices.show('Channel 5', replace: true);
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('Channel 5'), findsOneWidget);
      await mouse.moveTo(const Offset(5, 5));
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('Channel 5'), findsNothing);
    });

    testWidgets(
      'is read out again for other words, and not anew for the same, right to left and large',
      (tester) async {
        final handle = tester.ensureSemantics();
        final notices = await _show(
          tester,
          direction: TextDirection.rtl,
          scale: 3,
        );
        notices.show('Channel 4');
        await tester.pump();
        final node = tester.getSemantics(find.text('Channel 4'));
        final id = node.id;
        notices.show('Channel 4', replace: true);
        await tester.pump();
        final same = tester.getSemantics(find.text('Channel 4'));
        expect((same.id, same.label), (id, 'Channel 4'));
        notices.show('Channel 5', replace: true);
        await tester.pump();
        final other = tester.getSemantics(find.text('Channel 5'));
        expect(other.id, id, reason: 'one live region, whose words change');
        expect(other.label, 'Channel 5');
        expect(other.flagsCollection.isLiveRegion, isTrue);
        expect(tester.takeException(), isNull);
        handle.dispose();
      },
    );

    testWidgets('by a remote the focus on the close button stays there', (
      tester,
    ) async {
      final notices = ShellNotices();
      addTearDown(notices.dispose);
      await tester.pumpWidget(
        ShellReachScope(
          reach: const ShellReach.television(),
          child: _host(notices),
        ),
      );
      notices.show('Channel 4');
      await tester.pump();
      Focus.of(tester.element(find.byIcon(Icons.close))).requestFocus();
      await tester.pump();
      final at = FocusManager.instance.primaryFocus;
      notices.show('Channel 5', replace: true);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, same(at));
      // Held by the focus, as the one before was.
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('Channel 5'), findsOneWidget);
    });
  });
}
