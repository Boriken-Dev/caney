@TestOn('vm')
library;

import 'package:caney/src/files/rules.dart';
import 'package:caney/window_files.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

void main() {
  group('the address openLink takes', () {
    test('http, https and mailto, in any case', () {
      for (final text in [
        'http://example.test/a',
        'HTTPS://example.test/',
        'mailto:someone@example.test',
      ]) {
        expect(() => checkLinkAddress(Uri.parse(text)), returnsNormally);
      }
    });

    test(
      'a user name before the host is seen, and an @ after it is not one',
      () {
        for (final text in [
          'https://bank.example@elsewhere.test/',
          'https://bank.example:443@elsewhere.test/',
          r'https://bank.example\@elsewhere.test/',
          'https://bank.example%2F@elsewhere.test/',
        ]) {
          final address = Uri.parse(text);
          // Either the name is seen, or the address goes to the host a person reads first.
          expect(
            namesUser(address) || address.host == 'bank.example',
            isTrue,
            reason: text,
          );
        }
        for (final text in [
          'https://example.test/@someone',
          'https://example.test/?to=a@example.test',
          'mailto:someone@example.test',
        ]) {
          expect(namesUser(Uri.parse(text)), isFalse, reason: text);
        }
      },
    );

    test('nothing else, and no address without a scheme', () {
      for (final text in [
        'javascript:alert(1)',
        'file:///c:/secret.txt',
        'data:text/html,hi',
        'blob:http://example.test/x',
        'ftp://example.test/',
        '/relative/path',
        '',
      ]) {
        expect(
          () => checkLinkAddress(Uri.parse(text)),
          throwsArgumentError,
          reason: text,
        );
      }
    });
  });

  group('the name saveFile takes', () {
    test('a file name and nothing with a place in it', () {
      for (final name in ['report.txt', 'a b (2).csv', '.hidden', 'ñ.txt']) {
        expect(() => checkFileName(name), returnsNormally, reason: name);
      }
      for (final name in [
        '',
        '.',
        '..',
        'a/b.txt',
        r'a\b.txt',
        '../x.txt',
        'C:x.txt',
        'x.txt:stream',
        'a\u0000b',
        'a\nb',
      ]) {
        expect(() => checkFileName(name), throwsArgumentError, reason: name);
      }
    });
  });

  group('a paste', () {
    test('of files alone is given and puts nothing in the field', () {
      final verdict = pasteVerdict(
        hasFiles: true,
        hasText: false,
        alsoWithText: false,
      );
      expect(verdict.give, isTrue);
      expect(verdict.keepsFromField, isTrue);
    });

    test('of text alone is the field\'s', () {
      final verdict = pasteVerdict(
        hasFiles: false,
        hasText: true,
        alsoWithText: true,
      );
      expect(verdict.give, isFalse);
      expect(verdict.keepsFromField, isFalse);
    });

    test('of text and files gives the files only with alsoWithText', () {
      final without = pasteVerdict(
        hasFiles: true,
        hasText: true,
        alsoWithText: false,
      );
      expect(without.give, isFalse);
      expect(without.keepsFromField, isFalse);
      final also = pasteVerdict(
        hasFiles: true,
        hasText: true,
        alsoWithText: true,
      );
      expect(also.give, isTrue);
      expect(also.keepsFromField, isFalse, reason: 'the text still goes in');
    });
  });

  group('the place that takes a file', () {
    test('is the innermost one on the path', () {
      expect(innermostPlace([null, 4, 2, 7]), 2);
      expect(innermostPlace([3]), 0);
    });

    test('is none when no place is on the path', () {
      expect(innermostPlace([null, null]), isNull);
      expect(innermostPlace(const []), isNull);
    });
  });

  group('off the web', () {
    testWidgets('a drop area and a paste area draw their child', (
      tester,
    ) async {
      var over = true;
      await tester.pumpWidget(
        _app(
          FileDropArea(
            onFiles: (_) {},
            builder: (context, isOver, child) {
              over = isOver;
              return child;
            },
            child: FilePasteArea(onFiles: (_) {}, child: const Text('inside')),
          ),
        ),
      );
      expect(find.text('inside'), findsOneWidget);
      expect(over, isFalse);
    });

    testWidgets('an area that is not enabled draws its child too', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          FileDropArea(
            onFiles: (_) {},
            enabled: false,
            child: const Text('off'),
          ),
        ),
      );
      expect(find.text('off'), findsOneWidget);
    });
  });
}
