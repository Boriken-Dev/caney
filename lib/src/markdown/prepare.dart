// What a block's nodes become before they are drawn: the app's words made links, no more links than can be laid out, a huge
// table made lines of words, and a long list, quote or table cut into stretches that are built where they are seen.
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:markdown/markdown.dart' as md;

import 'calls.dart';

/// The most links one block has to press. Those after are words with their address: each link is a stop for the keys
/// and a node for a screen reader, and thousands take seconds to lay out.
const mostLinks = 500;

/// A table of more cells than this is written as lines of text: each cell of a table is measured before any is drawn,
/// which takes seconds in a table of thousands.
const mostCells = 2000;

/// A list, a quote or the lines of a table of more than [_cutOver] items or paragraphs are cut into stretches of [_stretch].
const _cutOver = 75, _stretch = 50;

/// What stands above a stretch: the space between blocks, between the items of a loose or a tight list, or none.
enum Above { block, loose, tight, none }

/// A block as it is drawn, or a stretch of a long one.
class Slice {
  Slice(this.node, this.above);

  final md.Node node;
  final Above above;
}

const blockTags = {
  'p', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'pre', 'blockquote', //
  'ul', 'ol', 'table', 'hr', 'section', 'li', 'lines', 'html',
};

final _leading = RegExp(r'^\n+');

/// [block] as it is drawn: with [words] made links, in stretches where it is long.
List<Slice> prepare(
  md.Node block, {
  required List<MarkdownWords> words,
  required bool lineBreaks,
}) {
  var read = block;
  // Words with no element around them at the top of the text are HTML, shown as it is.
  if (read is! md.Element) {
    final html = md.Text(
      read.textContent.replaceFirst(_leading, '').trimRight(),
    );
    final linker = _Linker(words, lineBreaks: true);
    final linked = linker.within([html]);
    read = linker.made == 0 ? html : md.Element('html', linked);
  } else if (words.isNotEmpty) {
    read = _Linker(words, lineBreaks: lineBreaks).element(read);
  }
  read = fewLinks(_lines(read));
  if (read is! md.Element || _units(read) <= _cutOver) {
    return [Slice(read, Above.block)];
  }
  final pieces = _cut(read);
  return [
    for (final (i, piece) in pieces.indexed)
      Slice(piece, i == 0 ? Above.block : _between(piece)),
  ];
}

Above _between(md.Element piece) => switch (piece.tag) {
  'ul' ||
  'ol' => piece.attributes['data-loose'] == '1' ? Above.loose : Above.tight,
  'section' => Above.tight,
  // A quote's bar goes through the space between its stretches, which is inside it.
  _ => Above.none,
};

md.Element _copy(md.Element of, List<md.Node>? children) =>
    md.Element(of.tag, children)..attributes.addAll(of.attributes);

/// Makes the words of a block that [words] know into links, at most [mostLinks] of them.
class _Linker {
  _Linker(this.words, {required this.lineBreaks});

  final List<MarkdownWords> words;
  final bool lineBreaks;
  int made = 0;

  md.Element element(md.Element node) {
    final children = node.children;
    // Code blocks and footnote numbers are left as they are, and the words of a link are its own.
    if (children == null ||
        node.tag == 'pre' ||
        node.tag == 'a' ||
        node.attributes['class'] == 'footnote-ref') {
      return node;
    }
    if (node.tag == 'code') return _code(node) ?? node;
    final read = within(
      children,
      html: node.tag == 'blockquote' || node.tag == 'section',
    );
    return identical(read, children) ? node : _copy(node, read);
  }

  /// [nodes] with their words linked, the same list where none is. With [html], words that have no element are a block of
  /// HTML, which stays one.
  List<md.Node> within(List<md.Node> nodes, {bool html = false}) {
    final read = <md.Node>[];
    var changed = false;
    final text = <md.Node>[];
    void flush() {
      if (text.isEmpty) return;
      final found = _text(
        text.map((node) => node.textContent).join(),
        keepLines: html || lineBreaks,
      );
      if (found == null) {
        read.addAll(text);
      } else {
        changed = true;
        if (html) {
          read.add(md.Element('html', found));
        } else {
          read.addAll(found);
        }
      }
      text.clear();
    }

    for (final node in nodes) {
      if (node is! md.Element) {
        text.add(node);
        continue;
      }
      flush();
      final element = this.element(node);
      changed = changed || !identical(element, node);
      read.add(element);
    }
    flush();
    return changed ? read : nodes;
  }

  /// [text] as words and links, null where nothing in it is linked.
  List<md.Node>? _text(String text, {required bool keepLines}) {
    if (!keepLines) text = joinedLines(text);
    final next = List<Iterator<Match>?>.filled(words.length, null);
    final done = List.filled(words.length, false);
    final read = <md.Node>[];
    var at = 0;
    while (made < mostLinks) {
      (Match, String)? first;
      for (final (i, each) in words.indexed) {
        if (each.asCode || done[i]) continue;
        var found = next[i];
        // A search goes on from where it was, unless what was linked since reaches past its match.
        if (found == null || found.current.start < at) {
          found = each.pattern.allMatches(text, at).iterator;
          if (!found.moveNext()) {
            done[i] = true;
            continue;
          }
          next[i] = found;
        }
        String? address;
        while (true) {
          final match = found.current;
          if (match.end > match.start) address = each.address(match);
          if (address != null) break;
          if (!found.moveNext()) {
            done[i] = true;
            break;
          }
        }
        if (address == null) continue;
        if (first == null || found.current.start < first.$1.start) {
          first = (found.current, address);
        }
      }
      if (first == null) break;
      final (match, address) = first;
      if (match.start > at) read.add(md.Text(text.substring(at, match.start)));
      read.add(_own(address, [md.Text(match[0]!)]));
      at = match.end;
    }
    if (read.isEmpty) return null;
    if (at < text.length) read.add(md.Text(text.substring(at)));
    return read;
  }

  md.Element? _code(md.Element code) {
    if (made >= mostLinks) return null;
    final text = code.textContent;
    for (final each in words) {
      if (!each.asCode) continue;
      final match = each.pattern.matchAsPrefix(text);
      if (match == null || match.end != text.length || text.isEmpty) continue;
      final address = each.address(match);
      if (address != null) return _own(address, [code]);
    }
    return null;
  }

  /// A link of the app's own, which its address is trusted for.
  md.Element _own(String address, List<md.Node> children) {
    made++;
    return md.Element('a', children)
      ..attributes['href'] = address
      ..attributes['data-own'] = '';
  }
}

/// [text] with each line break, and the spaces and tabs around it, one space. Not by a pattern, which takes quadratic time
/// over a long run of spaces.
String joinedLines(String text) {
  if (!text.contains('\n')) return text;
  final lines = text.split('\n');
  bool blank(String line, int at) => line[at] == ' ' || line[at] == '\t';
  for (final (i, line) in lines.indexed) {
    var from = 0, to = line.length;
    while (i > 0 && from < to && blank(line, from)) {
      from++;
    }
    while (i < lines.length - 1 && to > from && blank(line, to - 1)) {
      to--;
    }
    lines[i] = line.substring(from, to);
  }
  return lines.join(' ');
}

/// [block] with no more than [mostLinks] links in it, the ones after written as their words, and their address where it is
/// not the app's. The same object where it has no more.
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
      return [
        ...read,
        if (node.attributes['data-own'] == null)
          md.Text(' <${node.attributes['href'] ?? ''}>'),
      ];
    }
    if (!changed) return [node];
    return [_copy(node, read)];
  }

  return within(block).firstOrNull ?? md.Text('');
}

/// The rows of the table [node]: whether each is of its head, and its cells.
List<(bool, List<md.Element>)> tableRows(md.Element node) => [
  for (final section in node.children ?? const <md.Node>[])
    if (section is md.Element)
      for (final row in section.children ?? const <md.Node>[])
        if (row is md.Element)
          (
            section.tag == 'thead',
            [
              for (final cell in row.children ?? const <md.Node>[])
                if (cell is md.Element) cell,
            ],
          ),
];

/// [node] with each table of more than [mostCells] cells in it written as lines: the words of a row with ` | ` between
/// its cells, an address after the words of each link.
md.Node _lines(md.Node node) {
  if (node is! md.Element) return node;
  final children = node.children;
  if (children == null) return node;
  if (node.tag == 'table') {
    final rows = tableRows(node);
    final columns = rows.fold(
      0,
      (most, row) => row.$2.length > most ? row.$2.length : most,
    );
    if (rows.length * columns <= mostCells) return node;
    return md.Element('lines', [
      for (final (_, cells) in rows)
        md.Element('line', [
          for (final (i, cell) in cells.indexed) ...[
            if (i > 0) md.Text(' | '),
            ..._plain(cell),
          ],
        ]),
    ]);
  }
  var changed = false;
  final read = <md.Node>[];
  for (final child in children) {
    final found = _lines(child);
    changed = changed || !identical(found, child);
    read.add(found);
  }
  return changed ? _copy(node, read) : node;
}

/// What [node] says as words, the app's own links kept.
List<md.Node> _plain(md.Node node) {
  if (node is! md.Element) return [md.Text(node.textContent)];
  if (node.tag == 'br') return [md.Text(' ')];
  if (node.tag == 'img') return [md.Text(node.attributes['alt'] ?? '')];
  if (node.tag == 'a' && node.attributes['data-own'] != null) return [node];
  return [
    for (final child in node.children ?? const <md.Node>[]) ..._plain(child),
    if (node.tag == 'a') md.Text(' <${node.attributes['href'] ?? ''}>'),
  ];
}

/// How much there is to build in [node]: its paragraphs, items and lines.
int _units(md.Node node) {
  if (node is! md.Element) return 1;
  final children = node.children ?? const <md.Node>[];
  switch (node.tag) {
    case 'lines':
      return children.length;
    case 'li':
      var units = 0, words = false;
      for (final child in children) {
        if (child is md.Element && blockTags.contains(child.tag)) {
          units += _units(child);
        } else {
          words = true;
        }
      }
      return units + (words || units == 0 ? 1 : 0);
    case 'ul' || 'ol' || 'blockquote' || 'section':
      return children.fold(0, (sum, child) => sum + _units(child));
    default:
      return 1;
  }
}

/// [items] in runs of no more than [_stretch] units, one that has more alone.
List<List<md.Node>> _runs(List<md.Node> items) {
  final runs = <List<md.Node>>[];
  var units = _stretch;
  for (final item in items) {
    final more = _units(item);
    if (units + more > _stretch) {
      runs.add([]);
      units = 0;
    }
    runs.last.add(item);
    units += more;
  }
  return runs;
}

/// [node] in stretches, each an element like it.
List<md.Element> _cut(md.Element node) {
  final children = node.children ?? const <md.Node>[];
  List<md.Node> within(md.Node child) =>
      child is md.Element && _units(child) > _stretch ? _cut(child) : [child];

  switch (node.tag) {
    case 'ul' || 'ol':
      return _list(node);
    case 'blockquote':
      final runs = _runs([for (final child in children) ...within(child)]);
      return [
        for (final (i, run) in runs.indexed)
          _copy(node, run)..attributes.addAll({if (i > 0) 'data-joined': '1'}),
      ];
    case 'lines':
      return [for (final run in _runs(children)) _copy(node, run)];
    case 'section':
      final list = children.firstOrNull;
      if (list is! md.Element) return [node];
      return [
        for (final (i, piece) in _list(list).indexed)
          _copy(node, [piece])
            ..attributes.addAll({if (i > 0) 'data-joined': '1'}),
      ];
    default:
      return [node];
  }
}

/// A list in stretches. Each item of one carries its number, and each stretch what the whole list's items are drawn by:
/// the digits of its widest number and whether it is loose.
List<md.Element> _list(md.Element node) {
  final items = [
    for (final child in node.children ?? const <md.Node>[])
      if (child is md.Element) child,
  ];
  final start = int.tryParse(node.attributes['start'] ?? '') ?? 1;
  final loose = items.any(isLoose);
  final numbered = <md.Node>[];
  for (final (i, item) in items.indexed) {
    final attributes = {...item.attributes, 'data-number': '${start + i}'};
    if (_units(item) <= _stretch) {
      numbered.add(
        md.Element('li', item.children)..attributes.addAll(attributes),
      );
      continue;
    }
    // An item with much in it goes on in items with no marker.
    final parts = <md.Node>[];
    for (final child in item.children ?? const <md.Node>[]) {
      if (child is md.Element && _units(child) > _stretch) {
        parts.addAll(_cut(child));
      } else {
        parts.add(child);
      }
    }
    // Words with no element of their own stay together.
    final grouped = <List<md.Node>>[];
    var units = _stretch;
    var worded = false;
    for (final part in parts) {
      final block = part is md.Element && blockTags.contains(part.tag);
      final more = block ? _units(part) : (worded ? 0 : 1);
      if (grouped.isEmpty || units + more > _stretch && !(worded && !block)) {
        grouped.add([]);
        units = 0;
      }
      grouped.last.add(part);
      units += more;
      worded = !block;
    }
    for (final (k, group) in grouped.indexed) {
      numbered.add(
        md.Element('li', group)
          ..attributes.addAll(
            k == 0
                ? attributes
                : {'data-number': '${start + i}', 'data-continued': '1'},
          ),
      );
    }
  }
  return [
    for (final run in _runs(numbered))
      _copy(node, run)
        ..attributes.addAll({
          'data-digits': '${'${start + items.length - 1}'.length}',
          'data-loose': loose ? '1' : '0',
        }),
  ];
}

/// Whether an item of a list has paragraphs, which sets the whole list apart.
bool isLoose(md.Element item) =>
    item.children?.any((c) => c is md.Element && c.tag == 'p') ?? false;

/// Whether [a] and [b] are drawn alike.
bool sameNode(md.Node a, md.Node b) {
  if (identical(a, b)) return true;
  if (a is md.Element) {
    if (b is! md.Element ||
        a.tag != b.tag ||
        !mapEquals(a.attributes, b.attributes)) {
      return false;
    }
    final first = a.children, second = b.children;
    if (first == null || second == null) return first == second;
    if (first.length != second.length) return false;
    for (var i = 0; i < first.length; i++) {
      if (!sameNode(first[i], second[i])) return false;
    }
    return true;
  }
  return b is! md.Element && a.textContent == b.textContent;
}
