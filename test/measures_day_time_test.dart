import 'package:caney/appearance.dart';
import 'package:caney/measures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _now = DateTime(2026, 3, 10, 18);

/// What `dayTimeOf` says in an app in [language], whose system writes 24 hours where [always].
Future<String> _said(
  WidgetTester tester,
  DateTime at, {
  String language = 'en',
  bool always = false,
  bool localized = true,
}) async {
  late String said;
  await tester.pumpWidget(
    AppWordsScope(
      words: AppWords(language),
      child: MediaQuery(
        data: MediaQueryData(alwaysUse24HourFormat: always),
        child: MaterialApp(
          locale: Locale(localized ? language : 'en'),
          supportedLocales: [Locale(localized ? language : 'en')],
          localizationsDelegates: localized
              ? GlobalMaterialLocalizations.delegates
              : null,
          home: Builder(
            builder: (context) {
              said = dayTimeOf(context, at, now: _now);
              return const SizedBox();
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return said.replaceAll(' ', ' ');
}

void main() {
  final today = DateTime(2026, 3, 10, 17, 5), old = DateTime(2025, 3, 1, 0, 5);

  testWidgets('the clock is the system\'s, else the language\'s', (
    tester,
  ) async {
    expect(await _said(tester, today), 'today at 5:05 PM');
    expect(await _said(tester, today, always: true), 'today at 17:05');
    expect(await _said(tester, today, language: 'es'), 'hoy, 17:05');
  });

  testWidgets('a date is in the language\'s own order', (tester) async {
    expect(await _said(tester, old), 'Mar 1, 2025 at 12:05 AM');
    expect(await _said(tester, old, always: true), 'Mar 1, 2025 at 00:05');
    expect(
      await _said(tester, old, language: 'es'),
      allOf(startsWith('1 mar 2025'), endsWith('0:05')),
    );
  });

  testWidgets('no English date stands in an app of another language', (
    tester,
  ) async {
    expect(
      await _said(tester, old, language: 'es', localized: false),
      AppWords('es').dayTime(old, now: _now),
    );
  });

  testWidgets('an age says the exact time so, and again as the clock changes', (
    tester,
  ) async {
    Widget app({required bool always}) => MediaQuery(
      data: MediaQueryData(alwaysUse24HourFormat: always),
      child: MaterialApp(
        home: Center(child: AgeText(DateTime(2025, 3, 1, 17, 5))),
      ),
    );
    String tip() => tester.widget<Tooltip>(find.byType(Tooltip)).message!;
    await tester.pumpWidget(app(always: false));
    expect(tip(), 'Mar 1, 2025 at 5:05 PM');
    await tester.pumpWidget(app(always: true));
    expect(tip(), 'Mar 1, 2025 at 17:05');
  });
}
