import 'dart:async';

import 'package:caney/appearance.dart';
import 'package:caney/measures.dart';
import 'package:caney/shell.dart' show ShellWords;
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Runs [body] and keeps the one-second timers made meanwhile.
Future<List<Timer>> _seconds(Future<void> Function() body) async {
  final made = <Timer>[];
  await runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      createPeriodicTimer: (self, parent, zone, period, run) {
        final timer = parent.createPeriodicTimer(zone, period, run);
        if (period == const Duration(seconds: 1)) made.add(timer);
        return timer;
      },
    ),
  );
  return made;
}

int _running(List<Timer> timers) =>
    timers.where((timer) => timer.isActive).length;

Widget _app(Widget child, {String? language, WordPack? words}) {
  final app = MaterialApp(
    home: Scaffold(body: Center(child: child)),
  );
  if (language == null) return app;
  return AppWordsScope(
    words: AppWords(language, app: words),
    child: app,
  );
}

void _lifecycle(WidgetTester tester, {required bool hidden}) {
  for (final state in [
    AppLifecycleState.inactive,
    hidden ? AppLifecycleState.hidden : AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void main() {
  testWidgets('a text counts on by itself, with one timer for all', (
    tester,
  ) async {
    final start = clock.now();
    String since(DateTime now) => clockText(now.difference(start));
    final timers = await _seconds(() async {
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              CountingText(since),
              CountingText((now) => 'b ${since(now)}'),
              CountingText((now) => 'c ${since(now)}'),
            ],
          ),
        ),
      );
    });
    expect(find.text('0:00'), findsOneWidget);
    expect(_running(timers), 1);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0:01'), findsOneWidget);
    expect(find.text('c 0:01'), findsOneWidget);
    await tester.pump(const Duration(seconds: 62));
    expect(find.text('b 1:03'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(_running(timers), 0, reason: 'nothing counts');
  });

  testWidgets('one that does not count has no timer, and one that starts to '
      'has it', (tester) async {
    final start = clock.now();
    var counting = false;
    Widget build() => _app(
      CountingText(
        (now) => clockText(now.difference(start)),
        counting: counting,
      ),
    );
    final timers = await _seconds(() async {
      await tester.pumpWidget(build());
      await tester.pump(const Duration(seconds: 5));
    });
    expect(timers, isEmpty);
    expect(find.text('0:00'), findsOneWidget);
    counting = true;
    final made = await _seconds(() => tester.pumpWidget(build()));
    expect(_running(made), 1);
    expect(find.text('0:05'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('nothing ticks while the app is hidden, and the time is right '
      'as it is shown again', (tester) async {
    addTearDown(() => _lifecycle(tester, hidden: false));
    final start = clock.now();
    final timers = await _seconds(() async {
      await tester.pumpWidget(
        _app(CountingText((now) => clockText(now.difference(start)))),
      );
      _lifecycle(tester, hidden: true);
      await tester.pump(const Duration(seconds: 10));
      expect(tester.binding.lifecycleState, AppLifecycleState.hidden);
    });
    expect(_running(timers), 0);
    final again = await _seconds(() async {
      _lifecycle(tester, hidden: false);
      await tester.pump();
    });
    expect(find.text('0:10'), findsOneWidget);
    expect(_running(again), 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('one that is not shown does not tick', (tester) async {
    final start = clock.now();
    var shown = false;
    Widget build() => _app(
      TickerMode(
        enabled: shown,
        child: CountingText((now) => clockText(now.difference(start))),
      ),
    );
    final timers = await _seconds(() async {
      await tester.pumpWidget(build());
      await tester.pump(const Duration(seconds: 3));
    });
    expect(_running(timers), 0);
    shown = true;
    final again = await _seconds(() => tester.pumpWidget(build()));
    expect(find.text('0:03'), findsOneWidget);
    expect(_running(again), 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an age counts on, and says when in a tooltip and to a screen '
      'reader', (tester) async {
    final semantics = tester.ensureSemantics();
    final then = clock.now();
    final at =
        'today at ${const DefaultMaterialLocalizations().formatTimeOfDay(TimeOfDay.fromDateTime(then))}';
    await tester.pumpWidget(_app(AgeText(then)));
    expect(find.text('just now'), findsOneWidget);
    await tester.pump(const Duration(seconds: 61));
    expect(find.text('1 min ago'), findsOneWidget);
    // `find.byTooltip` looks for the Tooltip of Flutter's own material, not of `material_ui`.
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Tooltip && widget.message == at,
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('1 min ago, $at'), findsOneWidget);
    await tester.pumpWidget(_app(AgeText(then, exact: false)));
    expect(find.byType(Tooltip), findsNothing);
    expect(find.bySemanticsLabel('1 min ago'), findsOneWidget);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an age has the words of the app', (tester) async {
    final then = clock.now().subtract(const Duration(minutes: 3));
    await tester.pumpWidget(_app(AgeText(then, exact: false), language: 'es'));
    expect(find.text('hace 3 min'), findsOneWidget);
    await tester.pumpWidget(
      _app(
        AgeText(then, exact: false),
        language: 'en',
        words: const WordPack(
          strings: {
            'en': {'measure.ago': '{time} back'},
          },
        ),
      ),
    );
    expect(find.text('3 min back'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a time since counts up, as a span or a clock, and stands still '
      'once it has an end', (tester) async {
    final start = clock.now();
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            ElapsedText(start),
            ElapsedText(start, asClock: true),
            ElapsedText(start.add(const Duration(hours: 1)), asClock: true),
          ],
        ),
      ),
    );
    expect(find.text('0 s'), findsOneWidget);
    expect(find.text('0:00'), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 61));
    expect(find.text('1 min 1 s'), findsOneWidget);
    expect(find.text('1:01'), findsOneWidget);
    expect(find.text('0:00'), findsOneWidget, reason: 'not begun');
    final made = await _seconds(
      () => tester.pumpWidget(
        _app(ElapsedText(start, until: start.add(const Duration(minutes: 80)))),
      ),
    );
    expect(find.text('1 h 20 min'), findsOneWidget);
    expect(made, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('it is drawn right to left with text at twice its size', (
    tester,
  ) async {
    final then = clock.now().subtract(const Duration(days: 3));
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Directionality(
            textDirection: TextDirection.rtl,
            child: MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: SizedBox(width: 120, child: AgeText(then)),
            ),
          ),
        ),
      ),
    );
    expect(find.text('3 days ago'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  test('the shell says a time as the measures do', () {
    const time = Duration(seconds: 90);
    expect(
      const ShellWords().secretCopied(time),
      'Copied, cleared in 1 min 30 s',
    );
    expect(
      AppWords('en').shell.secretCopiedIfFocused(time),
      'Copied, cleared in 1 min 30 s if you stay on this page',
    );
    final app = AppWords(
      'en',
      app: const WordPack(
        strings: {
          'en': {'measure.minutes.other': '{count} minutes'},
        },
      ),
    );
    expect(
      app.shell.secretCopied(const Duration(minutes: 5)),
      'Copied, cleared in 5 minutes',
    );
  });

  testWidgets('one whose words throw does not stop those after it', (
    tester,
  ) async {
    var seconds = 0, broken = false;
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            CountingText((now) {
              if (broken) throw StateError('no words');
              return 'first';
            }),
            CountingText((now) => 'second ${seconds++}'),
          ],
        ),
      ),
    );
    expect(find.text('second 0'), findsOneWidget);
    broken = true;
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isStateError);
    expect(find.textContaining('second 0'), findsNothing);
    broken = false;
    await tester.pumpWidget(const SizedBox());
  });
}
