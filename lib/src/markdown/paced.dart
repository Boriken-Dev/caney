// A growing text is read at once while that is quick, and less often the more there is to read each time, so that what
// reading it costs in all stays in step with its length.
import 'dart:async';
import 'dart:math' as math;

import 'growing.dart';

/// Where a read took more characters than this, the next one of a text that goes on waits.
const _quick = 4096;

/// A [document] given each form of a text as it comes, which it reads in its own time: the last one always.
class PacedDocument {
  PacedDocument(this.onRead);

  /// Called when [document] has read a text after the [update] that gave it.
  final void Function() onRead;

  final document = GrowingDocument();
  String _latest = '';

  /// How long the last read makes the next one wait, the wait, and what reads a held link reference when no more comes.
  Duration _wait = Duration.zero;
  Timer? _cooling, _quiet;

  /// Takes the next form of the text. One that does not begin with the one before is read at once.
  void update(String text) {
    // A text that grows can stop in the middle of a character: its first half waits for the second.
    if (text.isNotEmpty &&
        (text.codeUnitAt(text.length - 1) & 0xFC00) == 0xD800) {
      text = text.substring(0, text.length - 1);
    }
    if (text == _latest) return;
    final appended = _latest.isNotEmpty && text.startsWith(_latest);
    _latest = text;
    _quiet?.cancel();
    if (!appended) {
      _cooling?.cancel();
      _cooling = null;
      _read(growing: false);
    } else if (_cooling == null) {
      _read(growing: true);
    }
  }

  void _read({required bool growing}) {
    document.update(_latest, growing: growing);
    // Some work of each read is for the whole text, however little of it is new.
    final read = math.max(document.lastRead, document.text.length ~/ 8);
    _wait = Duration(milliseconds: read > _quick ? read ~/ 100 : 0);
    if (_wait > Duration.zero) _cooling = Timer(_wait, _cooled);
    _quiet?.cancel();
    if (document.holding) {
      final pause = _wait * 2;
      _quiet = Timer(
        pause > const Duration(milliseconds: 500)
            ? pause
            : const Duration(milliseconds: 500),
        () {
          _cooling?.cancel();
          _cooling = null;
          _read(growing: false);
          onRead();
        },
      );
    }
  }

  void _cooled() {
    _cooling = null;
    if (document.text == _latest) return;
    _read(growing: true);
    onRead();
  }

  void dispose() {
    _cooling?.cancel();
    _quiet?.cancel();
  }
}
