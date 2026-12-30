// Whether the pickers give a path, known before the click, and the pickers that refuse where they do not.
@TestOn('vm')
library;

import 'package:caney/src/files/calls_io.dart' show systemGivesPaths;
import 'package:caney/testing.dart';
import 'package:caney/window_files.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

final class _Selector extends FileSelectorPlatform
    with MockPlatformInterfaceMixin {
  final asked = <String>[];

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    asked.add('openFile');
    return null;
  }

  @override
  Future<String?> getDirectoryPath({
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    asked.add('getDirectoryPath');
    return '/somewhere';
  }

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async {
    asked.add('getSaveLocation');
    return const FileSaveLocation('/somewhere/new');
  }
}

void main() {
  late _Selector selector;
  setUp(() => FileSelectorPlatform.instance = selector = _Selector());

  Future<BuildContext> pumpContext(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (built) {
          context = built;
          return const SizedBox();
        },
      ),
    );
    return context;
  }

  test('Windows, macOS and Linux give paths; Android and iOS do not', () {
    for (final system in ['windows', 'macos', 'linux']) {
      expect(systemGivesPaths(system), isTrue, reason: system);
    }
    for (final system in ['android', 'ios', 'fuchsia']) {
      expect(systemGivesPaths(system), isFalse, reason: system);
    }
  });

  test('a desktop gives paths, also in a test that plays Android', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(pickersGivePaths, isTrue);
  });

  testWidgets('a stand-in that gives none: the folder and the new file are '
      'refused with nothing asked, and files are still picked', (tester) async {
    final context = await pumpContext(tester);
    final files = TestDesktopFiles(pickersGivePaths: false);
    addTearDown(files.dispose);
    expect(pickersGivePaths, isFalse);
    expect(await pickFolder(context), isA<FolderRefused>());
    expect(await pickNewFile(context, name: 'a.db'), isA<NewFileRefused>());
    expect(selector.asked, isEmpty);
    expect(await pickFiles(context, multiple: false), isA<PickCancelled>());
    expect(selector.asked, ['openFile']);
    files.dispose();
    expect(pickersGivePaths, isTrue);
    expect(await pickFolder(context), isA<PickedFolder>());
  });

  test('a stand-in gives paths unless it is told not to', () {
    final files = TestDesktopFiles();
    addTearDown(files.dispose);
    expect(pickersGivePaths, isTrue);
  });
}
