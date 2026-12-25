@TestOn('vm')
library;

import 'dart:io';

import 'package:caney/shell.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('caney_store_'));
  tearDown(() => folder.deleteSync(recursive: true));

  test(
    'keeps a layout in a folder it makes, read before the first frame',
    () async {
      final path = '${folder.path}/deep/er/layout.json';
      final layout = ShellLayout(store: fileLayoutStore(path))..select('runs');
      await layout.flush();
      layout.dispose();
      final next = ShellLayout(store: fileLayoutStore(path));
      expect(next.section, 'runs');
      next.dispose();
    },
  );

  test('writes at once end in the last text, with no part left', () async {
    final store = fileLayoutStore('${folder.path}/a.json');
    expect(store.readNow(), isNull);
    await Future.wait([for (var i = 0; i < 20; i++) store.write('text $i ñ')]);
    expect(store.readNow(), 'text 19 ñ');
    expect(folder.listSync(), hasLength(1));
  });

  test('a write that fails says so and the next is made', () async {
    // A folder where the file belongs.
    final block = Directory('${folder.path}/a.json')..createSync();
    final store = fileLayoutStore(block.path);
    await expectLater(store.write('no'), throwsA(isA<FileSystemException>()));
    block.deleteSync();
    await store.write('yes');
    expect(store.readNow(), 'yes');
  });
}
