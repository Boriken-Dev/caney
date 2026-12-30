@TestOn('browser')
library;

import 'package:caney/shell.dart';
import 'package:caney/window_files.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

void main() {
  testWidgets('a browser gives no path of a folder, nor of a file to be made: '
      'refused at once, with nothing shown', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (built) {
          context = built;
          return const SizedBox();
        },
      ),
    );
    final before = web.document.querySelectorAll('input').length;
    final answer = await tester.runAsync(
      () => pickFolder(context, start: '/home'),
    );
    expect(answer, isA<FolderRefused>());
    final file = await tester.runAsync(
      () => pickNewFile(context, name: 'a.db', start: '/home'),
    );
    expect(file, isA<NewFileRefused>());
    expect(pickersGivePaths, isFalse);
    // Refused before the question: with no Navigator above, asking would fail.
    final either = await tester.runAsync(
      () => pickExistingOrNewFile(context, name: 'a.db'),
    );
    expect(either, isA<NewFileRefused>());
    expect(web.document.querySelectorAll('input').length, before);
  });
}
