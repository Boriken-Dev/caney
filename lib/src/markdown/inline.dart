// The words of a block: the parser's inline nodes as pieces, each with its style and the link it is part of.
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import 'calls.dart';
import 'hidden.dart';
import 'scope.dart';

/// The most links one block has to press. Those after are words with their address: each link is a stop for the keys
/// and a node for a screen reader, and thousands take seconds to lay out.
const mostLinks = 500;

/// [block] with no more than [mostLinks] links in it, the ones after written as their words and address. The same object
/// where it has no more.
md.Node fewLinks(md.Node block) {
  var links = 0;
  List<md.Node> within(md.Node node) {
    if (node is! md.Element) return [node];
    final children = node.children;
    // A footnote's number is no link to press.
    if (children == null || node.attributes['class'] == 'footnote-ref') {
      return [node];
    }
    final over = node.tag == 'a' && ++links > mostLinks;
    var changed = false;
    final read = <md.Node>[];
    for (final child in children) {
      final found = within(child);
      changed = changed || found.length != 1 || !identical(found.single, child);
      read.addAll(found);
    }
    if (over) {
      return [...read, md.Text(' <${node.attributes['href'] ?? ''}>')];
    }
    if (!changed) return [node];
    return [md.Element(node.tag, read)..attributes.addAll(node.attributes)];
  }

  return within(block).firstOrNull ?? block;
}

/// A stretch of the words in one style, or a picture of the app's in their line.
class Piece {
  Piece(this.text, this.style, {this.spoken, this.picture});

  /// As it is shown.
  final String text;
  final TextStyle style;

  /// What a screen reader is told instead of the text.
  final String? spoken;
  final Widget? picture;
}

/// Pieces that are one link, or none.
class Run {
  Run({this.address, this.own = false});

  /// Where the link leads, null for no link.
  final String? address;

  /// Whether the address is the app's own, from its words.
  final bool own;
  final List<Piece> pieces = [];

  /// The words of the link.
  String get label => pieces
      .map((piece) => piece.picture == null ? piece.text : piece.spoken ?? '')
      .join();
}

/// Reads inline nodes into [runs].
class Inline {
  Inline({
    required this.words,
    required this.lineBreaks,
    required this.showHidden,
    required this.inlineCode,
    required this.link,
    required this.pictureWord,
    required this.footnoteWord,
    this.picture,
    this.pressed = true,
  });

  /// The words as the reader of [scope] shows them.
  factory Inline.of(
    BuildContext context,
    ReaderScope scope,
    Sheet sheet, {
    required bool literal,
    required String pictureWord,
    required String Function(int number) footnoteWord,
  }) => Inline(
    words: scope.words,
    lineBreaks: literal || scope.lineBreaks,
    showHidden: scope.showHidden,
    inlineCode: sheet.inlineCode,
    link: sheet.link,
    pictureWord: pictureWord,
    footnoteWord: footnoteWord,
    picture: scope.picture == null
        ? null
        : (address, alt) => scope.picture!(context, address, alt),
  );

  final List<MarkdownWords> words;
  final bool lineBreaks, showHidden;
  final TextStyle Function(TextStyle around) inlineCode, link;
  final String pictureWord;
  final String Function(int number) footnoteWord;
  final Widget? Function(String address, String alt)? picture;

  /// Whether its links are pressed: then the app's words make at most [mostLinks] of them.
  final bool pressed;

  final List<Run> runs = [];
  int _links = 0;

  bool get _full => pressed && _links >= mostLinks;

  /// The text as it was written, which says which way it runs.
  final StringBuffer written = StringBuffer();

  Run? _link;

  String _shown(String text) => showHidden ? reveal(text) : drawable(text);

  void _add(Piece piece) {
    var run = _link;
    if (run == null) {
      if (runs.isEmpty || runs.last.address != null) runs.add(Run());
      run = runs.last;
    }
    run.pieces.add(piece);
  }

  void _write(String text, TextStyle style) {
    if (text.isEmpty) return;
    written.write(text);
    _add(Piece(_shown(text), style));
  }

  /// The words of [nodes] in [style].
  void read(List<md.Node> nodes, TextStyle style) {
    final text = StringBuffer();
    void flush({bool trim = false}) {
      if (text.isEmpty) return;
      final found = text.toString();
      text.clear();
      _text(trim ? found.trimRight() : found, style);
    }

    for (final node in nodes) {
      // The parser splits words here and there: what is looked for in them is looked for in all of them.
      if (node is! md.Element) {
        text.write(node.textContent);
        continue;
      }
      final backref = node.attributes['class'] == 'footnote-backref';
      flush(trim: backref);
      if (!backref) _element(node, style);
    }
    flush();
  }

  void _text(String text, TextStyle style) {
    if (!lineBreaks) text = text.replaceAll(_softBreak, ' ');
    var at = 0;
    if (_link == null) {
      while (at < text.length && !_full) {
        final found = _firstWords(text, at);
        if (found == null) break;
        final (match, address) = found;
        _write(text.substring(at, match.start), style);
        _open(Run(address: address, own: true), () {
          _write(match[0]!, link(style));
        });
        at = match.end;
      }
    }
    _write(text.substring(at), _link == null ? style : link(style));
  }

  static final _softBreak = RegExp(r'[ \t]*\n[ \t]*');

  /// The first of the app's words at or after [from], and where they lead.
  (Match, String)? _firstWords(String text, int from) {
    (Match, String)? first;
    for (final each in words) {
      if (each.asCode) continue;
      for (final match in each.pattern.allMatches(text, from)) {
        if (first != null && match.start >= first.$1.start) break;
        if (match.end == match.start) continue;
        final address = each.address(match);
        if (address == null) continue;
        first = (match, address);
        break;
      }
    }
    return first;
  }

  void _open(Run run, void Function() read) {
    _links++;
    runs.add(run);
    _link = run;
    read();
    _link = null;
    // A link with no words to press shows where it leads.
    if (run.label.trim().isEmpty) {
      run.pieces.add(Piece(_shown(run.address!), link(const TextStyle())));
    }
  }

  void _element(md.Element element, TextStyle style) {
    final children = element.children ?? const <md.Node>[];
    switch (element.tag) {
      case 'em':
        read(children, style.copyWith(fontStyle: FontStyle.italic));
      case 'strong':
        read(children, style.copyWith(fontWeight: FontWeight.bold));
      case 'del':
        read(
          children,
          style.copyWith(
            decoration: TextDecoration.combine([
              TextDecoration.lineThrough,
              ?style.decoration,
            ]),
          ),
        );
      case 'code':
        _code(element.textContent, style);
      case 'a':
        final address = element.attributes['href'] ?? '';
        if (_link != null) {
          read(children, style);
        } else {
          _open(Run(address: address), () => read(children, style));
        }
      case 'img':
        _image(element, style);
      case 'br':
        written.write('\n');
        _add(Piece('\n', style));
      case 'sup' when element.attributes['class'] == 'footnote-ref':
        final number = element.textContent;
        _add(
          Piece(
            number,
            style.copyWith(
              fontSize: (style.fontSize ?? 14) * .75,
              fontFeatures: const [FontFeature.superscripts()],
            ),
            spoken: footnoteWord(int.tryParse(number) ?? 0),
          ),
        );
      case 'input':
        break;
      default:
        read(children, style);
    }
  }

  void _code(String text, TextStyle style) {
    final written = inlineCode(_link == null ? style : link(style));
    if (_link == null && !_full) {
      for (final each in words) {
        if (!each.asCode) continue;
        final match = each.pattern.matchAsPrefix(text);
        if (match == null || match.end != text.length || text.isEmpty) continue;
        final address = each.address(match);
        if (address == null) continue;
        _open(
          Run(address: address, own: true),
          () => _write(text, inlineCode(link(style))),
        );
        return;
      }
    }
    _write(text, written);
  }

  void _image(md.Element element, TextStyle style) {
    final alt = element.attributes['alt'] ?? '';
    final shown = _shown(alt);
    final drawn = picture?.call(element.attributes['src'] ?? '', shown);
    final around = _link == null ? style : link(style);
    written.write(alt);
    _add(
      drawn != null
          ? Piece('\uFFFC', around, spoken: shown, picture: drawn)
          : Piece(shown.isEmpty ? pictureWord : shown, around),
    );
  }
}
