// clipboardText and copyText off the web: what the platform gives, refuses or never answers.
@TestOn('vm')
library;

import 'dart:async';

import 'package:caney/window_files.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<BuildContext> clipboard(
    WidgetTester tester,
    Future<Object?> Function(MethodCall call) answer,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      answer,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(const SizedBox());
    return tester.element(find.byType(SizedBox));
  }

  testWidgets('a copy is there, and is read back', (tester) async {
    Object? held;
    final context = await clipboard(tester, (call) async {
      if (call.method == 'Clipboard.setData') held = call.arguments;
      return call.method == 'Clipboard.getData' ? held : null;
    });
    expect(
      await clipboardText(context),
      isA<PastedText>().having((it) => it.text, 'text', ''),
    );
    expect(await copyText(context, 'some words'), isTrue);
    expect(
      await clipboardText(context),
      isA<PastedText>().having((it) => it.text, 'text', 'some words'),
    );
  });

  testWidgets('a refusal is answered, not thrown', (tester) async {
    final context = await clipboard(
      tester,
      (_) async => throw PlatformException(code: 'held'),
    );
    expect(await clipboardText(context), isA<PasteRefused>());
    expect(await copyText(context, 'x'), isFalse);
  });

  testWidgets('a clipboard that never answers ends, and a late answer is '
      'dropped', (tester) async {
    final late = Completer<Object?>();
    final context = await clipboard(tester, (_) => late.future);
    final read = <PasteAnswer>[];
    final copied = <bool>[];
    unawaited(clipboardText(context).then(read.add));
    unawaited(copyText(context, 'x').then(copied.add));
    await tester.pump(const Duration(milliseconds: 4900));
    expect(read, isEmpty);
    await tester.pump(const Duration(milliseconds: 200));
    expect(read.single, isA<PasteUnanswered>());
    expect(copied, [false]);
    late.complete({'text': 'late'});
    await tester.pump();
    expect(read, hasLength(1));
  });
}
