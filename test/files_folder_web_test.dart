@TestOn('browser')
library;

import 'package:caney/window_files.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

void main() {
  testWidgets('a browser gives no path of a folder: refused at once, with '
      'nothing shown', (tester) async {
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
    expect(web.document.querySelectorAll('input').length, before);
  });
}
