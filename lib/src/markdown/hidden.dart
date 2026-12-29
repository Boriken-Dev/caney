// What a text holds and a screen does not show, or shows as something else: direction marks, characters of no width, controls.
// One rule, [reveal], decides which they are.

/// [text] with each character that cannot be seen written as `<U+XXXX>`. A joiner within an emoji or within a word of a
/// script that is written with joiners stays, as do the tabs and line ends.
String reveal(String text) {
  if (!_hidden.hasMatch(text)) return text;
  return text.replaceAllMapped(_hidden, (match) {
    final found = match[0]!;
    // A flag of tags, the three there are.
    if (match[1] != null || _plain(found) || _joins(text, match)) return found;
    final code = found.runes.first.toRadixString(16).toUpperCase();
    return '<U+${code.padLeft(4, '0')}>';
  });
}

/// [text] with what cannot be drawn at all, half of a character, replaced.
String drawable(String text) => text.replaceAll(_half, '\uFFFD');

final _half = RegExp(r'\p{Cs}', unicode: true);

final _hidden = RegExp(
  r'(\u{1F3F4}\u{E0067}\u{E0062}(?:\u{E0065}\u{E006E}\u{E0067}|\u{E0073}\u{E0063}\u{E0074}|\u{E0077}\u{E006C}\u{E0073})\u{E007F})'
  r'|[\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}\p{Default_Ignorable_Code_Point}]',
  unicode: true,
);

/// Line ends, the tab, and the number marks of Arabic and others, which are format characters that are seen.
bool _plain(String found) {
  final code = found.runes.first;
  return code == 0x09 ||
      code == 0x0A ||
      code == 0x0D ||
      (code >= 0x0600 && code <= 0x0605) ||
      const {
        0x06DD,
        0x070F,
        0x0890,
        0x0891,
        0x08E2,
        0x110BD,
        0x110CD,
      }.contains(code);
}

final _pictograph = RegExp(
  // The analyzer does not know the property; the VM and the browsers do.
  // ignore: valid_regexps
  r'^(?:\p{Extended_Pictographic}|\p{Emoji_Modifier})$',
  unicode: true,
);
final _keycap = RegExp(r'^[0-9#*]$');
final _han = RegExp(r'^\p{Script=Han}$', unicode: true);
final _mongolian = RegExp(r'^\p{Script=Mongolian}$', unicode: true);
final _mark = RegExp(r'^\p{M}$', unicode: true);
final _letter = RegExp(r'^\p{L}$', unicode: true);

/// The scripts in which a joiner or a non-joiner changes how a word is written.
final _joined = RegExp(
  r'^[\p{Script=Arabic}\p{Script=Syriac}\p{Script=Nko}\p{Script=Devanagari}\p{Script=Bengali}\p{Script=Gurmukhi}'
  r'\p{Script=Gujarati}\p{Script=Oriya}\p{Script=Tamil}\p{Script=Telugu}\p{Script=Kannada}\p{Script=Malayalam}'
  r'\p{Script=Sinhala}]$',
  unicode: true,
);

/// Whether the character found is doing its work where it stands.
bool _joins(String text, Match match) {
  final code = match[0]!.runes.first;
  final before = _before(text, match.start);
  if (before == null) return false;
  if (code == 0x200C || code == 0x200D) {
    final after = _after(text, match.end);
    if (code == 0x200D &&
        after != null &&
        _pictograph.hasMatch(after) &&
        (_pictograph.hasMatch(before) || before == '\uFE0F')) {
      return true;
    }
    if (after == '\u200C' || after == '\u200D') return false;
    return _wordOfJoiners(text, match.start);
  }
  if (code == 0xFE0E || code == 0xFE0F) {
    return _keycap.hasMatch(before) || _pictograph.hasMatch(before);
  }
  if ((code >= 0xFE00 && code <= 0xFE0D) ||
      (code >= 0xE0100 && code <= 0xE01EF)) {
    return _han.hasMatch(before);
  }
  if (code >= 0x180B && code <= 0x180F) return _mongolian.hasMatch(before);
  return false;
}

/// Whether what ends at [at] is a letter of such a script, with its marks.
bool _wordOfJoiners(String text, int at) {
  var end = at;
  for (var marks = 0; marks < 8; marks++) {
    final before = _before(text, end);
    if (before == null) return false;
    if (_joined.hasMatch(before)) {
      return _letter.hasMatch(before) || _mark.hasMatch(before);
    }
    if (!_mark.hasMatch(before)) return false;
    end -= before.length;
  }
  return false;
}

/// The character that ends at [at].
String? _before(String text, int at) {
  if (at <= 0) return null;
  final pair =
      at >= 2 &&
      (text.codeUnitAt(at - 1) & 0xFC00) == 0xDC00 &&
      (text.codeUnitAt(at - 2) & 0xFC00) == 0xD800;
  return text.substring(pair ? at - 2 : at - 1, at);
}

/// The character that starts at [at].
String? _after(String text, int at) {
  if (at >= text.length) return null;
  final pair =
      at + 1 < text.length &&
      (text.codeUnitAt(at) & 0xFC00) == 0xD800 &&
      (text.codeUnitAt(at + 1) & 0xFC00) == 0xDC00;
  return text.substring(at, pair ? at + 2 : at + 1);
}
