// The question before a file that is there or is to be made, and the dialog each answer opens. file_selector is stood in for.
@TestOn('vm')
library;

import 'dart:async';

import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:caney/testing.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

const _title = 'Is the file there already?';

final class _Selector extends FileSelectorPlatform
    with MockPlatformInterfaceMixin {
  XFile? one = XFile('/work/there.db');
  FileSaveLocation? location = const FileSaveLocation('/work/new.db');
  bool noSaveDialog = false;
  final asked = <String>[];
  String? suggested, startedAt;
  List<XTypeGroup>? groups;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    asked.add('openFile');
    groups = acceptedTypeGroups;
    startedAt = initialDirectory;
    return one;
  }

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async {
    asked.add('getSaveLocation');
    suggested = options.suggestedName;
    startedAt = options.initialDirectory;
    if (noSaveDialog) throw UnimplementedError();
    return location;
  }
}

void main() {
  late _Selector selector;
  final answers = <NewFileAnswer>[];
  late BuildContext asker;
  final there = ValueNotifier(true);

  setUp(() {
    FileSelectorPlatform.instance = selector = _Selector();
    answers.clear();
    there.value = true;
  });

  Widget app({ShellWords? words, TransitionBuilder? around}) => MaterialApp(
    builder: (context, child) {
      final made = words == null
          ? child!
          : ShellWordsScope(words: words, child: child!);
      return around?.call(context, made) ?? made;
    },
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: ValueListenableBuilder(
          valueListenable: there,
          builder: (_, shown, _) => !shown
              ? const SizedBox()
              : Builder(
                  builder: (context) => TextButton(
                    autofocus: true,
                    onPressed: () async {
                      asker = context;
                      answers.add(
                        await pickExistingOrNewFile(
                          context,
                          name: 'runs.db',
                          start: '/work',
                          accept: ['.db'],
                        ),
                      );
                    },
                    child: const Text('Go'),
                  ),
                ),
        ),
      ),
    ),
  );

  Future<void> ask(WidgetTester tester) async {
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  String? path(NewFileAnswer answer) => (answer as PickedNewFile).path;

  testWidgets('it asks first, and says nothing is written yet', (tester) async {
    await tester.pumpWidget(app());
    await ask(tester);
    expect(find.text(_title), findsOneWidget);
    expect(
      find.text(
        'Choose the file, or the place where a new one will be made. '
        'Nothing is written yet.',
      ),
      findsOneWidget,
    );
    for (final label in ['Cancel', 'A new file', 'It is there']) {
      expect(
        tester.getSemantics(find.text(label)),
        isSemantics(isButton: true, label: label),
      );
    }
    expect(selector.asked, isEmpty);
    expect(answers, isEmpty);
  });

  testWidgets('It is there: the open dialog, for one file, at the start and '
      'of the kinds', (tester) async {
    await tester.pumpWidget(app());
    await ask(tester);
    await choose(tester, 'It is there');
    expect(selector.asked, ['openFile']);
    expect(selector.startedAt, '/work');
    expect(selector.groups!.single.extensions, ['db']);
    expect(path(answers.single), '/work/there.db');
  });

  testWidgets('A new file: the save dialog, with the name and the start', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await ask(tester);
    await choose(tester, 'A new file');
    expect(selector.asked, ['getSaveLocation']);
    expect(selector.suggested, 'runs.db');
    expect(selector.startedAt, '/work');
    expect(path(answers.single), '/work/new.db');
  });

  testWidgets('Cancel, Escape, Back and a press beside it open no dialog', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await ask(tester);
    await choose(tester, 'Cancel');
    await ask(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await ask(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await ask(tester);
    await tester.tapAt(const Offset(5, 590));
    await tester.pumpAndSettle();
    expect(answers, hasLength(4));
    expect(answers, everyElement(isA<NewFileCancelled>()));
    expect(selector.asked, isEmpty);
  });

  testWidgets('the keys are on It is there: Enter chooses it', (tester) async {
    await tester.pumpWidget(app());
    await ask(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(selector.asked, ['openFile']);
    expect(answers, hasLength(1));
  });

  testWidgets('a dialog closed is cancelled, and none to be had is refused', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    selector
      ..one = null
      ..location = null;
    await ask(tester);
    await choose(tester, 'It is there');
    await ask(tester);
    await choose(tester, 'A new file');
    selector.noSaveDialog = true;
    await ask(tester);
    await choose(tester, 'A new file');
    expect(answers[0], isA<NewFileCancelled>());
    expect(answers[1], isA<NewFileCancelled>());
    expect(answers[2], isA<NewFileRefused>());
  });

  testWidgets(
    'where the pickers give no path: refused at once, nothing asked',
    (tester) async {
      final files = TestDesktopFiles(pickersGivePaths: false);
      addTearDown(files.dispose);
      await tester.pumpWidget(app());
      await ask(tester);
      expect(find.byType(ShellDialog), findsNothing);
      expect(answers.single, isA<NewFileRefused>());
      expect(selector.asked, isEmpty);
    },
  );

  testWidgets('a name that is no file name alone throws as it is called', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await ask(tester);
    await choose(tester, 'Cancel');
    expect(
      () => pickExistingOrNewFile(asker, name: 'a/b'),
      throwsArgumentError,
    );
    await tester.pump();
    expect(find.byType(ShellDialog), findsNothing);
  });

  testWidgets('a window asks once at a time: a second ask is refused, and '
      'once the first ends it asks again', (tester) async {
    await tester.pumpWidget(app());
    await ask(tester);
    NewFileAnswer? second;
    unawaited(pickExistingOrNewFile(asker).then((answer) => second = answer));
    await tester.pumpAndSettle();
    expect(second, isA<NewFileRefused>());
    expect(find.byType(ShellDialog), findsOneWidget);
    await choose(tester, 'Cancel');
    await ask(tester);
    expect(find.byType(ShellDialog), findsOneWidget);
  });

  testWidgets('the app goes while the question is open: cancelled', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await ask(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(answers.single, isA<NewFileCancelled>());
    expect(selector.asked, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('what asked is gone and its window is there: the dialog still '
      'comes', (tester) async {
    await tester.pumpWidget(app());
    await ask(tester);
    there.value = false;
    await tester.pumpAndSettle();
    expect(asker.mounted, isFalse);
    await choose(tester, 'It is there');
    expect(selector.asked, ['openFile']);
    expect(path(answers.single), '/work/there.db');
  });

  testWidgets('its words are the app\'s', (tester) async {
    await tester.pumpWidget(app(words: AppWords('es').shell));
    await ask(tester);
    for (final text in [
      '¿El archivo ya existe?',
      'Elige el archivo, o el lugar donde se creará uno nuevo. Todavía no se '
          'escribe nada.',
      'Cancelar',
      'Un archivo nuevo',
      'Ya existe',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('a remote, in a narrow window with text at twice its size from '
      'right to left, begins at It is there and reaches A new file', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      app(
        around: (context, child) => ShellReachScope(
          reach: const ShellReach(steering: Steering.arrows),
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: child!,
            ),
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(selector.asked, ['openFile']);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    final other = tester.getCenter(find.text('A new file'));
    final main = tester.getCenter(find.text('It is there'));
    await tester.sendKeyEvent(
      (other.dy - main.dy).abs() > 1
          ? LogicalKeyboardKey.arrowDown
          : LogicalKeyboardKey.arrowRight,
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(selector.asked, ['openFile', 'getSaveLocation']);
    expect(answers, hasLength(2));
  });
}
