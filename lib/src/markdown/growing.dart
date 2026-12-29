// A text that grows is read from its last block on: the blocks that nothing written after them can change are read once.
import 'dart:collection';
import 'dart:convert';

import 'package:markdown/markdown.dart' as md;

/// Blocks of the text, from one that starts after a blank line up to the next such one.
class MarkdownPart {
  MarkdownPart._(this.start, this.end, this.asked, this.blocks);

  /// Where it is in the text.
  final int start, end;

  /// The labels its text looked for among the link references, found or not.
  final Set<String> asked;
  final List<md.Node> blocks;
}

/// The parsed form of a text given to [update] again and again.
class GrowingDocument {
  String _text = '';

  /// The text that was read.
  String get text => _text;

  /// All but the last are closed: what is written after them changes nothing in them but where a link reference leads.
  final List<MarkdownPart> parts = [];

  /// The link references the closed parts define, and all there are.
  Map<String, md.LinkReference> _closedReferences = {}, _references = {};

  /// How many parts were read since the document was made.
  int partsRead = 0;

  /// Reads [text]: from the start of the open part where it begins with the text before it, else from its start.
  void update(String text) {
    if (text == _text) return;
    if (!text.startsWith(_text)) _clear();
    _text = text;
    try {
      _readOn();
    } on Object {
      // A text the parser cannot read is shown as it is.
      _clear();
      _add(0, text.length, {}, [
        md.Element('p', [md.Text(text)]),
      ]);
    }
  }

  void _clear() {
    parts.clear();
    _closedReferences = {};
    _references = {};
  }

  void _add(int start, int end, Set<String> asked, List<md.Node> blocks) {
    partsRead++;
    parts.add(MarkdownPart._(start, end, asked, blocks));
  }

  /// Reads the text from the start of the last part, which is open.
  void _readOn() {
    final text = _text;
    var start = parts.isEmpty ? 0 : parts.removeLast().start;
    final document = _Document(_closedReferences);
    final read = <(int, List<md.Node>)>[];
    var closed = _closedReferences.length;
    for (List<_Line>? lines = _linesOf(text, start); lines != null;) {
      final blocks = document.readPart(lines, text.length);
      final next = document.next;
      read.add((next?.start ?? text.length, blocks));
      if (next != null) closed = document.linkReferences.length;
      lines = next == null
          ? null
          : lines.sublist(next.index - lines.first.index);
    }
    if (document.footnoteReferences.isNotEmpty) return _readWhole();

    final before = _references;
    _references = document.linkReferences.all;
    _closedReferences = Map.fromEntries(_references.entries.take(closed));
    final changed = {
      for (final label in {...before.keys, ..._references.keys})
        if (!_same(before[label], _references[label])) label,
    };
    if (changed.isNotEmpty) {
      for (final (index, part) in parts.indexed) {
        if (!part.asked.any(changed.contains)) continue;
        final again = _Document(_references)..linkReferences.asked = {};
        final blocks = again.readAll(
          _linesOf(text.substring(0, part.end), part.start),
        );
        again.readInline(blocks);
        partsRead++;
        parts[index] = MarkdownPart._(
          part.start,
          part.end,
          again.linkReferences.asked,
          blocks,
        );
      }
    }
    for (final (end, blocks) in read) {
      document.linkReferences.asked = {};
      document.readInline(blocks);
      _add(start, end, document.linkReferences.asked, blocks);
      start = end;
    }
  }

  /// Reads the text as one part: footnotes are numbered through the whole of it and drawn at its end.
  void _readWhole() {
    _clear();
    final document = _Document(const {});
    _add(0, _text.length, {}, document.parseLineList(_linesOf(_text, 0)));
  }
}

bool _same(md.LinkReference? a, md.LinkReference? b) =>
    a?.destination == b?.destination && a?.title == b?.title;

/// A line of the text itself, not one the parser made for what is inside a block.
class _Line extends md.Line {
  _Line(super.content, this.index, this.start);

  final int index;
  final int start;
  int get end => start + content.length;
}

List<_Line> _linesOf(String text, int start) {
  final lines = <_Line>[];
  for (final content in LineSplitter.split(text.substring(start))) {
    final line = _Line(content, lines.length, start);
    lines.add(line);
    start = line.end + (text.startsWith('\r\n', line.end) ? 2 : 1);
  }
  return lines;
}

/// A document that tells where a part of the text ends and which link references its text looks for.
class _Document extends md.Document {
  _Document(Map<String, md.LinkReference> references)
    : this._(_References({...references}), _PartSyntax());

  _Document._(this.linkReferences, this._part)
    : super(
        blockSyntaxes: [_part],
        extensionSet: md.ExtensionSet.gitHubFlavored,
        encodeHtml: false,
      );

  @override
  // ignore: overridden_fields
  final _References linkReferences;
  final _PartSyntax _part;

  /// Where the part after the last one read starts, null at the end of the text.
  _Line? get next => _part.next;

  /// The blocks of the first part of [lines], their text not read yet; [end] is where the text ends.
  List<md.Node> readPart(List<_Line> lines, int end) {
    _part
      ..lines = lines
      ..end = end
      ..next = null;
    return readAll(lines);
  }

  /// The blocks of [lines], their text not read yet.
  List<md.Node> readAll(List<_Line> lines) =>
      md.BlockParser(lines, this).parseLines();

  /// Reads the text in [nodes], which a later definition can be for, so it comes after all the blocks.
  void readInline(List<md.Node> nodes) {
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      if (node is md.UnparsedContent) {
        final inline = parseInline(node.textContent);
        nodes.replaceRange(i, i + 1, inline);
        i += inline.length - 1;
      } else if (node is md.Element && node.children != null) {
        readInline(node.children!);
      }
    }
  }
}

class _References extends MapBase<String, md.LinkReference> {
  _References(this.all);

  final Map<String, md.LinkReference> all;
  Set<String> asked = {};

  @override
  md.LinkReference? operator [](Object? key) {
    if (key is String) asked.add(key);
    return all[key];
  }

  @override
  void operator []=(String key, md.LinkReference value) => all[key] = value;
  @override
  Iterable<String> get keys => all.keys;
  @override
  void clear() => all.clear();
  @override
  md.LinkReference? remove(Object? key) => all.remove(key);
}

/// Ends a part before a block of the text itself (not one inside a list or a quote) that follows a blank line, by taking the
/// rest of the lines. The parser asks about a line that follows a blank one only when what came before has ended there: a
/// block that goes on across blank lines (a list, a fence, an HTML block) takes such a line without asking. So what the
/// parser made of the lines before it depends on them and on this line alone.
class _PartSyntax extends md.BlockSyntax {
  List<_Line>? lines;
  int end = 0;
  _Line? next;

  // A footnote asks the patterns alone whether a line ends it.
  static final _never = RegExp(r'(?!)');

  @override
  RegExp get pattern => _never;

  @override
  bool canParse(md.BlockParser parser) {
    final lines = this.lines;
    if (lines == null || !identical(parser.lines, lines)) return false;
    final line = parser.current as _Line;
    final at = line.index - lines.first.index;
    // The last line of the text can still become another, such as an item that goes on with the list before it.
    return at > 0 &&
        !line.isBlankLine &&
        lines[at - 1].isBlankLine &&
        line.end != end;
  }

  @override
  md.Node? parse(md.BlockParser parser) {
    next = parser.current as _Line;
    while (!parser.isDone) {
      parser.advance();
    }
    return null;
  }
}
