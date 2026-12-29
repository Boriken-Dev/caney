import 'package:flutter/foundation.dart' show listEquals;
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import '../shell/selectable_text_area.dart';
import 'blocks.dart';
import 'calls.dart';
import 'paced.dart';
import 'prepare.dart';
import 'scope.dart';
import 'style.dart';

/// Draws a Markdown [text] (GitHub's). Nothing in it is fetched, and nothing opens without a person's press.
///
/// A text that begins with the one before it keeps its blocks: only the last one, and what it could change, is read and
/// built again. While there is much to read at each change, not every change is read; the last one is.
class MarkdownView extends StatefulWidget {
  const MarkdownView(
    this.text, {
    super.key,
    this.onLink,
    this.followsAlso,
    this.picture,
    this.code,
    this.words = const [],
    this.lineBreaks = false,
    this.showHidden = true,
    this.copyCode = true,
    this.selectableText = true,
    this.scrolls = false,
    this.controller,
    this.padding = EdgeInsets.zero,
    this.style,
  });

  final String text;

  /// Called in the click or key that presses a link whose address is `http`, `https`, `mailto`, one [followsAlso] takes,
  /// or one of [words]. Null, and for every other address: the whole address is shown, to be copied, and to be opened
  /// where it is `http`, `https` or `mailto`.
  final MarkdownLinkPress? onLink;

  /// What else than `http`, `https` and `mailto` [onLink] is called for. Never `javascript:`, `vbscript:`, `data:`,
  /// `file:` or an address with a user name, whatever it answers.
  final bool Function(String address)? followsAlso;

  /// Draws a picture, by the app's leave. Null, or null answered: the picture's words.
  final MarkdownPicture? picture;

  /// Colours a code block, `codeColours()` of `package:caney/code.dart` for one. The same function, not one made at each
  /// build: a change of it builds every block again.
  final MarkdownCode? code;

  /// The app's words that become links. The same objects at each build, as [code].
  final List<MarkdownWords> words;

  /// A line break inside a paragraph stays one, rather than a space.
  final bool lineBreaks;

  /// Characters that are not seen, or turn what is around them, are written `<U+XXXX>`.
  final bool showHidden;

  /// A code block has a button that copies it.
  final bool copyCode;

  /// False: no text of it is selected.
  final bool selectableText;

  /// A list of its own, which builds only what is in view.
  final bool scrolls;

  /// With [scrolls].
  final ScrollController? controller;
  final EdgeInsetsGeometry padding;

  /// Over the theme's [MarkdownStyle].
  final MarkdownStyle? style;

  @override
  State<MarkdownView> createState() => _MarkdownViewState();
}

class _MarkdownViewState extends State<MarkdownView> {
  late final _reading = _Reading(() {
    if (mounted) setState(() {});
  })..read(widget.text);

  /// The blocks of one repaint boundary, as a change in one block paints all that are painted with it.
  static const _together = 32;

  @override
  void didUpdateWidget(MarkdownView old) {
    super.didUpdateWidget(old);
    _reading.read(widget.text);
  }

  @override
  void dispose() {
    _reading.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final blocks = _reading.entries(widget.words, widget.lineBreaks);
    final gap = Sheet.of(context, widget.style).gap;
    Widget spaced(int i) => Padding(
      key: blocks[i].block.key,
      padding: EdgeInsets.only(top: i == 0 ? 0 : blocks[i].space(gap)),
      child: blocks[i].block,
    );
    final content = widget.scrolls
        ? ListView.builder(
            controller: widget.controller,
            padding: widget.padding,
            itemCount: blocks.length,
            itemBuilder: (_, i) => spaced(i),
          )
        : Padding(
            padding: widget.padding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var at = 0; at < blocks.length; at += _together)
                  RepaintBoundary(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (
                          var i = at;
                          i < blocks.length && i < at + _together;
                          i++
                        )
                          spaced(i),
                      ],
                    ),
                  ),
              ],
            ),
          );
    return ReaderScope(
      style: widget.style,
      words: widget.words,
      lineBreaks: widget.lineBreaks,
      showHidden: widget.showHidden,
      copyCode: widget.copyCode,
      picture: widget.picture,
      code: widget.code,
      onLink: widget.onLink,
      followsAlso: widget.followsAlso,
      place: _reading,
      child: PartText(selectable: widget.selectableText, child: content),
    );
  }
}

/// [MarkdownView] as a sliver, inside an app's `CustomScrollView`: only the blocks in view are built.
///
/// Its text is selected by an area above the scroll view: a caney page has one, and elsewhere it is a
/// `SelectableTextArea`.
class SliverMarkdown extends StatefulWidget {
  const SliverMarkdown(
    this.text, {
    super.key,
    this.onLink,
    this.followsAlso,
    this.picture,
    this.code,
    this.words = const [],
    this.lineBreaks = false,
    this.showHidden = true,
    this.copyCode = true,
    this.selectableText = true,
    this.style,
  });

  final String text;
  final MarkdownLinkPress? onLink;
  final bool Function(String address)? followsAlso;
  final MarkdownPicture? picture;
  final MarkdownCode? code;
  final List<MarkdownWords> words;
  final bool lineBreaks, showHidden, copyCode, selectableText;
  final MarkdownStyle? style;

  @override
  State<SliverMarkdown> createState() => _SliverMarkdownState();
}

class _SliverMarkdownState extends State<SliverMarkdown> {
  late final _reading = _Reading(() {
    if (mounted) setState(() {});
  })..read(widget.text);

  @override
  void didUpdateWidget(SliverMarkdown old) {
    super.didUpdateWidget(old);
    _reading.read(widget.text);
  }

  @override
  void dispose() {
    _reading.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final blocks = _reading.entries(widget.words, widget.lineBreaks);
    final gap = Sheet.of(context, widget.style).gap;
    return ReaderScope(
      style: widget.style,
      words: widget.words,
      lineBreaks: widget.lineBreaks,
      showHidden: widget.showHidden,
      copyCode: widget.copyCode,
      picture: widget.picture,
      code: widget.code,
      onLink: widget.onLink,
      followsAlso: widget.followsAlso,
      place: _reading,
      child: SliverList.builder(
        itemCount: blocks.length,
        itemBuilder: (_, i) {
          final Widget block = Padding(
            key: blocks[i].block.key,
            padding: EdgeInsets.only(top: i == 0 ? 0 : blocks[i].space(gap)),
            child: blocks[i].block,
          );
          return widget.selectableText
              ? block
              : SelectionContainer.disabled(key: block.key, child: block);
        },
      ),
    );
  }
}

/// A block of the view, or a stretch of a long one, as a widget.
class _Entry {
  _Entry(this.key, this.slice)
    : block = MarkdownBlock(slice.node, key: ValueKey(key), path: key);

  /// Where it is among all of them, the same as the text grows.
  final String key;
  final Slice slice;
  final MarkdownBlock block;

  double space(double gap) => switch (slice.above) {
    Above.block || Above.loose => gap,
    Above.tight => gap / 4,
    Above.none => 0,
  };
}

/// The text read, and its blocks as widgets, the same ones while what they draw is the same.
class _Reading {
  _Reading(VoidCallback onRead) : _paced = PacedDocument(onRead);

  final PacedDocument _paced;
  var _built = Expando<List<_Entry>>();

  /// The entries last made for the part that starts at each place, and those of the footnotes.
  final _last = <int, List<_Entry>>{};
  md.Element? _notes;
  List<_Entry> _footnotes = const [];

  /// What the entries were made with.
  List<MarkdownWords> _words = const [];
  bool _lineBreaks = false;

  void read(String text) => _paced.update(text);

  void dispose() => _paced.dispose();

  List<_Entry> entries(List<MarkdownWords> words, bool lineBreaks) {
    if (lineBreaks != _lineBreaks || !listEquals(words, _words)) {
      _words = [...words];
      _lineBreaks = lineBreaks;
      _built = Expando();
      _last.clear();
      _notes = null;
      _footnotes = const [];
    }
    final document = _paced.document;
    final notes = document.footnotes;
    if (!identical(notes, _notes)) {
      _notes = notes;
      _footnotes = notes == null
          ? const []
          : _make('notes', [notes], _footnotes);
    }
    return [
      for (final part in document.parts)
        ..._built[part] ??= _last[part.start] = _make(
          '${part.start}',
          part.blocks,
          _last[part.start] ?? const [],
        ),
      ..._footnotes,
    ];
  }

  /// The entries of [nodes]; one of [before] stays where it draws the same.
  List<_Entry> _make(String place, List<md.Node> nodes, List<_Entry> before) {
    final kept = {for (final entry in before) entry.key: entry};
    _Entry entry(String key, Slice slice) {
      final last = kept[key];
      return last != null &&
              last.slice.above == slice.above &&
              sameNode(last.slice.node, slice.node)
          ? last
          : _Entry(key, slice);
    }

    return [
      for (final (i, node) in nodes.indexed)
        if (node is md.Element || node.textContent.trim().isNotEmpty)
          for (final (k, slice) in prepare(
            node,
            words: _words,
            lineBreaks: _lineBreaks,
          ).indexed)
            entry(k == 0 ? '$place.$i' : '$place.$i~$k', slice),
    ];
  }
}
