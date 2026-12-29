import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import '../shell/selectable_text_area.dart';
import 'blocks.dart';
import 'calls.dart';
import 'growing.dart';
import 'scope.dart';
import 'style.dart';

/// Draws a Markdown [text] (GitHub's). Nothing in it is fetched, and nothing opens without a person's press.
///
/// A text that begins with the one before it keeps its blocks: only the last one, and what it could change, is read and
/// built again.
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
  late final _reading = _Reading()..read(widget.text);

  /// The blocks of one repaint boundary, as a change in one block paints all that are painted with it.
  static const _together = 32;

  @override
  void didUpdateWidget(MarkdownView old) {
    super.didUpdateWidget(old);
    _reading.read(widget.text);
  }

  @override
  Widget build(BuildContext context) {
    final blocks = _reading.blocks();
    final gap = Sheet.of(context, widget.style).gap;
    Widget spaced(int i) => Padding(
      key: blocks[i].key,
      padding: EdgeInsets.only(top: i == 0 ? 0 : gap),
      child: blocks[i],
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
  late final _reading = _Reading()..read(widget.text);

  @override
  void didUpdateWidget(SliverMarkdown old) {
    super.didUpdateWidget(old);
    _reading.read(widget.text);
  }

  @override
  Widget build(BuildContext context) {
    final blocks = _reading.blocks();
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
            key: blocks[i].key,
            padding: EdgeInsets.only(top: i == 0 ? 0 : gap),
            child: blocks[i],
          );
          return widget.selectableText
              ? block
              : SelectionContainer.disabled(key: block.key, child: block);
        },
      ),
    );
  }
}

/// The text read, and its blocks as widgets, the same ones while the parser's blocks are.
class _Reading {
  final _document = GrowingDocument();
  final _built = Expando<List<Widget>>();

  void read(String text) {
    // A text that grows can stop in the middle of a character: its first half waits for the second.
    if (text.isNotEmpty &&
        (text.codeUnitAt(text.length - 1) & 0xFC00) == 0xD800) {
      text = text.substring(0, text.length - 1);
    }
    _document.update(text);
  }

  List<Widget> blocks() => [
    for (final part in _document.parts)
      ..._built[part] ??= [
        for (final (i, node) in part.blocks.indexed)
          if (node is md.Element || node.textContent.trim().isNotEmpty)
            MarkdownBlock(
              node,
              key: ValueKey('${part.start}.$i'),
              path: '${part.start}.$i',
            ),
      ],
  ];
}
