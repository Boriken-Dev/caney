// The gallery of tool/gallery: that it has every widget, and that each is drawn in every look.
@TestOn('vm')
library;

// ignore_for_file: avoid_relative_lib_imports, as the package has no dependency on its gallery
import 'dart:io';

import 'package:caney/caney.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/gallery/lib/entry.dart';
import '../tool/gallery/lib/gallery.dart';

/// The names of the widgets that a program gets from [library], through its exports.
Set<String> widgetsOf(Uri library, [Set<String>? shown]) {
  final text = File.fromUri(library).readAsStringSync();
  final names = <String>{};
  final classes = RegExp(
    r'^(?:(?:abstract|base|final|interface|sealed) )*class (\w+)(?:<[^{]*?>)?\s+extends\s+(\w+)',
    multiLine: true,
  );
  for (final found in classes.allMatches(text)) {
    final name = found.group(1)!, parent = found.group(2)!;
    final drawn = RegExp(
      r'(Widget|InheritedTheme|InheritedModel|InheritedNotifier)$',
    ).hasMatch(parent);
    if (drawn && !name.startsWith('_')) names.add(name);
  }
  final exports = RegExp(
    r"^export\s+'([^']+)'([^;]*);",
    multiLine: true,
    dotAll: true,
  );
  for (final found in exports.allMatches(text)) {
    final target = found.group(1)!;
    if (target.contains(':')) continue;
    final show = RegExp(r'show\s+([\w\s,]+)$')
        .firstMatch(found.group(2)!)
        ?.group(1);
    names.addAll(
      widgetsOf(
        library.resolve(target),
        show?.split(',').map((name) => name.trim()).toSet(),
      ),
    );
  }
  return shown == null ? names : names.intersection(shown);
}

String nameOf(Type type) => '$type'.split('<').first;

void main() {
  final entries = [for (final group in galleryGroups) ...group.entries];

  Future<void> show(
    WidgetTester tester,
    GalleryEntry entry,
    StageLook look,
    Size size,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      WindowsHost.wrap(
        MaterialApp(
          home: Stage(entry: entry, look: look),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('every widget of caney has a place in the gallery', () {
    final all = {
      for (final library in [
        'lib/caney.dart',
        'lib/terminal.dart',
        'lib/markdown.dart',
        'lib/code.dart',
        'lib/diff.dart',
        'lib/viewers.dart',
        'packages/caney_player/lib/elsewhere_widgets.dart',
      ])
        ...widgetsOf(Directory.current.uri.resolve(library)),
    };
    // The search itself, so that a change of form does not leave it empty.
    expect(all, containsAll(['ShellFrame', 'ItemTable', 'AppWindowsScope']));
    expect(all.length, greaterThan(35));
    final shown = {for (final entry in entries) ...entry.widgets};
    expect(
      all.difference(shown),
      isEmpty,
      reason: 'Give each an entry in tool/gallery/lib/entries/.',
    );
  });

  test('its page has the files caney ships', () {
    for (final name in [
      'caney_bootstrap.js',
      'caney_mode.js',
      'caney_splash.css',
      'caney_splash.js',
    ]) {
      expect(
        File('tool/gallery/web/$name').readAsStringSync(),
        File('tool/web/$name').readAsStringSync(),
        reason: 'dart run caney:web --to tool/gallery/web',
      );
    }
  });

  test('every entry has code to show, and no two have one address', () {
    for (final group in galleryGroups) {
      final source = File('tool/gallery/lib/entries/${group.id}.dart')
          .readAsStringSync();
      for (final entry in group.entries) {
        final code = codeOf(entry.id, source);
        expect(code, contains('Widget '), reason: entry.id);
      }
    }
    expect({for (final entry in entries) entry.id}, hasLength(entries.length));
  });

  for (final entry in entries) {
    testWidgets('${entry.id}: drawn as what it says, in every look', (
      tester,
    ) async {
      await show(tester, entry, const StageLook(), entry.size);
      for (final type in entry.widgets) {
        expect(
          find.byWidgetPredicate(
            (widget) => nameOf(widget.runtimeType) == type,
            skipOffstage: false,
          ),
          findsWidgets,
          reason: type,
        );
      }
      expect(tester.takeException(), isNull);
      for (final (look, size) in [
        (const StageLook(dark: true, finger: true), entry.size),
        (const StageLook(rtl: true), entry.size),
        (const StageLook(finger: true, rtl: true), const Size(390, 760)),
        (const StageLook(dark: true), const Size(1400, 900)),
        (const StageLook(), const Size(320, 240)),
      ]) {
        await show(tester, entry, look, size);
        expect(tester.takeException(), isNull, reason: '$size');
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });
  }

  testWidgets('the gallery shows an entry with its code, and finds another', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      WindowsHost.wrap(
        Gallery(
          code: (group) async =>
              File('tool/gallery/lib/entries/$group.dart').readAsStringSync(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Widget frame('), findsOneWidget);
    await tester.tap(find.byTooltip('Find an entry (Ctrl+K)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'segmented');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.textContaining('Widget segments('), findsOneWidget);
    await tester.tap(find.byTooltip('Dark'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Week').first)).brightness,
      Brightness.dark,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
