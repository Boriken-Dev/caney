@TestOn('vm')
library;

import 'package:caney/web.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('viewDocument is null off the web', (tester) async {
    Object? doc = 'unset';
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          doc = viewDocument(context);
          return const SizedBox();
        },
      ),
    );
    expect(doc, isNull);
  });
}
