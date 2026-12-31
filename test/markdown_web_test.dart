// The reader's and the colours' tests in a browser: `flutter test --platform chrome test/markdown_web_test.dart`. Gathered here as
// `shell_web_test.dart` gathers the shell's: on Windows a test file in a folder under `test/` never starts in Chrome.
@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';

import 'markdown/code_test.dart' as code;
import 'markdown/copy_test.dart' as copy;
import 'markdown/footnote_link_test.dart' as footnote_link;
import 'markdown/growing_test.dart' as growing;
import 'markdown/hostile_test.dart' as hostile;
import 'markdown/links_test.dart' as links;
import 'markdown/reader_test.dart' as reader;

void main() {
  group('code', code.main);
  group('copy', copy.main);
  group('footnote_link', footnote_link.main);
  group('growing', growing.main);
  group('hostile', hostile.main);
  group('links', links.main);
  group('reader', reader.main);
}
