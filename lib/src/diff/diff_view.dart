// A TextDiff drawn in one column: numbers, signs, changed words, code colours, folded runs, and the way from change to
// change. As a page it scrolls and builds what is in view; inline it is as high as its lines, up to a bound.
import 'dart:math' as math;

import 'package:caney_core/diff.dart';
import 'package:caney_core/text.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../code/syntax.dart' show CodeKind, CodeSpan;
import '../look/look_tokens.dart';
import '../selected_lines.dart';
import '../shell/focus_ring.dart';
import '../shell/reach.dart';
import '../shell/selectable_text_area.dart';
import '../shell/shell_words.dart';
import '../shell/tool_button.dart';
import '../terminal/terminal_look.dart' show TerminalLook;
import '../text_marks.dart';
import 'diff_colors.dart';
import 'diff_rows.dart';

/// A [TextDiff] drawn: line numbers, a `+` or `-` at each changed line, the changed words marked, code in colours where the
/// language is known, unchanged runs folded, and hidden characters shown. Code is read from left to right in every
/// language.
///
/// This one scrolls itself and builds what is in view, so it needs a bounded height; [DiffView.inline] is for a place that
/// scrolls already.
class DiffView extends StatefulWidget {
  const DiffView({
    super.key,
    required this.diff,
    this.path,
    this.label,
    this.wrap = true,
    this.contextLines = 3,
    this.style,
  }) : maxRows = null,
       assert(contextLines == null || contextLines >= 0);

  /// As high as its lines, for a chat or a card: past [maxRows] rows a button shows the rest, at most 1,000 more at a
  /// press.
  const DiffView.inline({
    super.key,
    required this.diff,
    this.path,
    this.label,
    this.wrap = true,
    this.contextLines = 3,
    this.style,
    int this.maxRows = 20,
  }) : assert(contextLines == null || contextLines >= 0),
       assert(maxRows > 0);

  final TextDiff diff;

  /// Names the language of the code by its ending, where the diff names no file.
  final String? path;

  /// What a screen reader calls it; `ShellWords.diffLabel` when null.
  final String? label;

  /// Long lines wrap; false, they scroll sideways, with the numbers and signs staying in sight.
  final bool wrap;

  /// The unchanged lines left at each side of a change, the rest folded; null folds nothing.
  final int? contextLines;

  /// Over the monospace style of the code.
  final TextStyle? style;

  final int? maxRows;

  @override
  State<DiffView> createState() => _DiffViewState();
}

/// The rows that a press adds in a place that does not scroll them out of the tree.
const _more = 1000;

class _DiffViewState extends State<DiffView> {
  final _node = FocusNode(debugLabel: 'differences');
  final _vertical = ScrollController();
  final _sideways = ScrollController();
  // Where the list and its last row are, to leave no room under the last one.
  final _list = GlobalKey(debugLabel: 'difference lines');
  final _foot = GlobalKey(debugLabel: 'last line of a difference');

  final _opened = <int>{};
  late List<DiffRow> _rows;
  late List<int> _changes;
  late DiffCode _code;
  late int _digits;

  /// The change that was gone to last.
  int? _at;

  /// The row the list is laid out from.
  int _anchor = 0;

  /// The rows asked for beyond [DiffView.maxRows].
  int _extra = 0;

  final _words = <int, List<(int, int)>>{};
  DiffColors? _colors;
  ({TextStyle style, TextScaler scaler, double width})? _widest;

  List<DiffLine> get _lines => widget.diff.lines;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(DiffView old) {
    super.didUpdateWidget(old);
    if (!identical(old.diff, widget.diff) ||
        old.path != widget.path ||
        old.contextLines != widget.contextLines) {
      _opened.clear();
      _at = null;
      _read();
    }
  }

  void _read() {
    _words.clear();
    _widest = null;
    _code = DiffCode(_lines, widget.path);
    var largest = 1;
    for (final line in _lines) {
      largest = math.max(
        largest,
        math.max(line.oldNumber ?? 0, line.newNumber ?? 0),
      );
    }
    _digits = '$largest'.length;
    _fold();
  }

  void _fold() {
    _rows = nothingChanged(widget.diff)
        ? const []
        : diffRows(_lines, widget.contextLines, _opened);
    _changes = diffChangeRows(_lines, _rows);
    _anchor = math.min(_anchor, math.max(0, _rows.length - 1));
  }

  @override
  void dispose() {
    _node.dispose();
    _vertical.dispose();
    _sideways.dispose();
    super.dispose();
  }

  void _open(int row) {
    final (:at, :hidden) = _rows[row];
    setState(() {
      _opened.add(at);
      if (row < _anchor) _anchor += hidden - 1;
      _fold();
    });
  }

  // Getting about.

  void _after(VoidCallback then) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && _vertical.hasClients) then();
      })
      ..ensureVisualUpdate();
  }

  /// Lays the list out from [anchor], [lead] pixels below its top.
  void _jump(int anchor, double lead) {
    if (!_vertical.hasClients) return;
    // In range whatever is laid out, so that nothing springs back.
    _vertical.jumpTo(0);
    setState(() => _anchor = anchor);
    _after(() {
      final position = _vertical.position;
      _vertical.jumpTo(math.max(position.minScrollExtent, -lead));
      _after(_atFoot);
    });
  }

  /// No room is left under the last line while there are lines above to fill it.
  void _atFoot() {
    final last = _foot.currentContext?.findRenderObject();
    final list = _list.currentContext?.findRenderObject();
    if (last is! RenderBox || list is! RenderBox) return;
    final gap =
        list.size.height -
        last.localToGlobal(Offset(0, last.size.height), ancestor: list).dy;
    if (gap < .5) return;
    final position = _vertical.position;
    _vertical.jumpTo(math.max(position.minScrollExtent, position.pixels - gap));
  }

  bool _goTo(int change) {
    if (change < 0 || change >= _changes.length) return false;
    _at = change;
    // Two lines of what is before it stay in sight.
    _jump(_changes[change], _lineHeight * 2);
    return true;
  }

  bool _next() => _goTo(_at == null ? 0 : _at! + 1);
  bool _previous() => _goTo(_at == null ? _changes.length - 1 : _at! - 1);

  bool _scroll(ScrollController controller, double by) {
    if (!controller.hasClients) return false;
    final position = controller.position;
    final to = (position.pixels + by).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((to - position.pixels).abs() < .5) return false;
    controller.jumpTo(to);
    return true;
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (keys.isControlPressed || keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    KeyEventResult did(bool done) =>
        done ? KeyEventResult.handled : KeyEventResult.ignored;
    if (keys.isAltPressed) {
      if (keys.isShiftPressed) return KeyEventResult.ignored;
      return did(
        key == LogicalKeyboardKey.arrowDown && _next() ||
            key == LogicalKeyboardKey.arrowUp && _previous(),
      );
    }
    final shift = keys.isShiftPressed;
    if (key == LogicalKeyboardKey.f7 ||
        !shift &&
            (key == LogicalKeyboardKey.keyN ||
                key == LogicalKeyboardKey.keyP)) {
      if (_changes.isEmpty) return KeyEventResult.ignored;
      (key == LogicalKeyboardKey.keyP || shift) ? _previous() : _next();
      return KeyEventResult.handled;
    }
    // The rest is the list's own, and not a button's in it.
    if (shift || !node.hasPrimaryFocus || !_vertical.hasClients) {
      return KeyEventResult.ignored;
    }
    if (isOk(key) || key == LogicalKeyboardKey.space) {
      if (_changes.isEmpty) return KeyEventResult.ignored;
      if (!_next()) _goTo(0);
      return KeyEventResult.handled;
    }
    final line = _lineHeight;
    final page = _vertical.position.viewportDimension * .9;
    switch (key) {
      case LogicalKeyboardKey.arrowUp:
        return did(_scroll(_vertical, -line * 3));
      case LogicalKeyboardKey.arrowDown:
        return did(_scroll(_vertical, line * 3));
      case LogicalKeyboardKey.pageUp:
        return did(_scroll(_vertical, -page));
      case LogicalKeyboardKey.pageDown:
        return did(_scroll(_vertical, page));
      case LogicalKeyboardKey.home:
        _jump(0, 0);
      case LogicalKeyboardKey.end:
        _jump(_rows.length, _vertical.position.viewportDimension);
      case LogicalKeyboardKey.arrowLeft:
        return did(widget.wrap ? _previous() : _scroll(_sideways, -line * 4));
      case LogicalKeyboardKey.arrowRight:
        return did(widget.wrap ? _next() : _scroll(_sideways, line * 4));
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // Drawing.

  late TextStyle _style;
  late TextScaler _scaler;
  late double _charWidth, _lineHeight;

  void _measure(BuildContext context) {
    final look = LookTokens.of(context);
    if (_colors?.look != look) _colors = DiffColors(look);
    final body = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    _style = body
        .copyWith(
          fontFamily: 'monospace',
          fontFamilyFallback: TerminalLook.systemFonts,
          fontSize: (body.fontSize ?? 14) * .92,
          height: 1.45,
          letterSpacing: 0,
          color: _colors!.text(look.surface),
        )
        .merge(widget.style);
    _scaler = MediaQuery.textScalerOf(context);
    final one = TextPainter(
      text: TextSpan(text: '0', style: _style),
      textDirection: TextDirection.ltr,
      textScaler: _scaler,
    )..layout();
    _charWidth = one.width;
    _lineHeight = one.height;
    one.dispose();
  }

  double get _numberWidth => _digits * _charWidth + 1;
  double get _gutterWidth => 4 + _numberWidth * 2 + 8 + 6 + _charWidth * 2 + 4;

  /// The width of the longest lines, for those that do not wrap.
  double _codeWidth() {
    if (_widest case final held?
        when held.style == _style && held.scaler == _scaler) {
      return held.width;
    }
    // A character past ASCII may be twice as wide.
    int weight(String text) {
      var found = 0;
      final end = math.min(text.length, diffLongest);
      for (var i = 0; i < end; i++) {
        final unit = text.codeUnitAt(i);
        found += unit == 9
            ? 4
            : unit < 128
            ? 1
            : 2;
      }
      return found;
    }

    final longest = <(int, String)>[];
    for (final line in _lines) {
      final found = weight(line.text);
      if (longest.length < 20) {
        longest.add((found, line.text));
        longest.sort((a, b) => a.$1.compareTo(b.$1));
      } else if (found > longest.first.$1) {
        longest[0] = (found, line.text);
        longest.sort((a, b) => a.$1.compareTo(b.$1));
      }
    }
    var width = 0.0;
    for (final (_, text) in longest) {
      final painter = TextPainter(
        text: TextSpan(
          children: _spans(diffShown(text).shown, const [], const [], null),
          style: _style,
        ),
        textDirection: TextDirection.ltr,
        textScaler: _scaler,
      )..layout();
      width = math.max(width, painter.width);
      painter.dispose();
    }
    width += 24;
    _widest = (style: _style, scaler: _scaler, width: width);
    return width;
  }

  /// [shown] in the colours of [code], the parts in [marks] on [mark] and underlined, and each tab four wide while it
  /// stays a tab to copy.
  List<TextSpan> _spans(
    String shown,
    List<CodeSpan> code,
    List<(int, int)> marks,
    Color? mark, [
    Color? ground,
  ]) {
    final colors = _colors!;
    final under = ground ?? colors.look.surface;
    final cuts = <int>{0, shown.length};
    for (final span in code) {
      cuts
        ..add(math.min(span.start, shown.length))
        ..add(math.min(span.end, shown.length));
    }
    for (final (from, to) in marks) {
      cuts
        ..add(from)
        ..add(to);
    }
    for (
      var at = shown.indexOf('\t');
      at >= 0;
      at = shown.indexOf('\t', at + 1)
    ) {
      cuts
        ..add(at)
        ..add(at + 1);
    }
    final ends = cuts.toList()..sort();
    final spans = <TextSpan>[];
    var c = 0, m = 0;
    for (var i = 0; i + 1 < ends.length; i++) {
      final from = ends[i], to = ends[i + 1];
      while (c < code.length && code[c].end <= from) {
        c++;
      }
      while (m < marks.length && marks[m].$2 <= from) {
        m++;
      }
      final kind = c < code.length && code[c].start <= from
          ? code[c].kind
          : CodeKind.plain;
      final marked = m < marks.length && marks[m].$1 <= from;
      var style = colors.code(kind, marked ? mark! : under);
      if (marked) {
        style = style.copyWith(
          backgroundColor: mark,
          decoration: TextDecoration.underline,
          decorationColor: style.color,
        );
      }
      final text = shown.substring(from, to);
      if (text == '\t') style = style.copyWith(letterSpacing: _charWidth * 3);
      spans.add(TextSpan(text: text, style: style));
    }
    return spans;
  }

  /// The changed parts of line [at], which another took the place of or whose place it took.
  List<(int, int)> _marks(int at) {
    final line = _lines[at];
    final other = line.pair;
    if (other == null || line.only == DiffOnly.ending) return const [];
    if (_words[at] case final found?) return found;
    final removed = line.kind == DiffKind.removed ? at : other;
    final added = line.kind == DiffKind.removed ? other : at;
    final parts = changedParts(
      diffShown(_lines[removed].text).shown,
      diffShown(_lines[added].text).shown,
    );
    _words[removed] = parts.before;
    _words[added] = parts.after;
    return _words[at]!;
  }

  List<String> _notes(int at, int cut, ShellWords words) {
    final line = _lines[at];
    String end(DiffEnding ending) => switch (ending) {
      DiffEnding.lf => 'LF',
      DiffEnding.crlf => 'CRLF',
      DiffEnding.none => words.diffNoLineEnd,
    };
    // Said once, at the line that is there now.
    final told = line.kind == DiffKind.added ? line.only : null;
    return [
      if (told == DiffOnly.spaces) words.diffSpaces,
      if (told == DiffOnly.ending)
        words.diffOnlyEnding(end(_lines[line.pair!].ending), end(line.ending))
      else if (line.ending == DiffEnding.none)
        words.diffNoNewline,
      if (cut > 0) words.diffMore(cut),
    ];
  }

  Widget _codeText(String shown, List<TextSpan> spans) => Text.rich(
    // An empty line holds a place, so that a selection has something of it to copy.
    TextSpan(
      style: _style,
      children: shown.isEmpty ? const [TextSpan(text: heldLine)] : spans,
    ),
    textDirection: TextDirection.ltr,
    softWrap: widget.wrap,
  );

  Widget _gutter(DiffLine line, Color ground) {
    final colors = _colors!;
    final numbers = _style.copyWith(color: colors.muted(ground));
    Widget number(int? value) => SizedBox(
      width: _numberWidth,
      child: value == null
          ? null
          : Text(
              '$value',
              style: numbers,
              textAlign: TextAlign.right,
              softWrap: false,
            ),
    );
    final sign = switch (line.kind) {
      DiffKind.added => ('+', colors.success(ground)),
      DiffKind.removed => ('-', colors.danger(ground)),
      _ => null,
    };
    return SelectionContainer.disabled(
      child: ColoredBox(
        color: ground,
        child: SizedBox(
          width: _gutterWidth,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              textDirection: TextDirection.ltr,
              children: [
                number(line.oldNumber),
                const SizedBox(width: 8),
                number(line.newNumber),
                const SizedBox(width: 6),
                if (sign case (final mark, final color))
                  Text(
                    mark,
                    style: _style.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A line of the text or of the diff.
  Widget _line(BuildContext context, int at, ShellWords words) {
    final colors = _colors!;
    final line = _lines[at];
    final (ground, mark) = switch (line.kind) {
      DiffKind.added => (colors.added, colors.addedMark),
      DiffKind.removed => (colors.removed, colors.removedMark),
      _ => (colors.look.surface, null),
    };
    final (:shown, :cut) = diffShown(line.text);
    final notes = _notes(at, cut, words);
    final spans = line.kind == DiffKind.other
        ? [
            TextSpan(
              text: shown,
              style: TextStyle(color: colors.muted(ground)),
            ),
          ]
        : _spans(
            shown,
            _code.spans(at, shown),
            mark == null ? const [] : _marks(at),
            mark,
            ground,
          );
    final said = shown.isEmpty ? words.diffBlank : shown;
    final label = switch (line.kind) {
      DiffKind.added => words.diffAdded(line.newNumber ?? 0, said),
      DiffKind.removed => words.diffRemoved(line.oldNumber ?? 0, said),
      DiffKind.kept => words.diffKept(line.newNumber ?? 0, said),
      _ => said,
    };
    final noted = notes.isEmpty
        ? null
        : SelectionContainer.disabled(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final note in notes)
                  Text(
                    note,
                    style: _style.copyWith(
                      color: colors.muted(ground),
                      fontStyle: FontStyle.italic,
                    ),
                  ),
              ],
            ),
          );
    final body = Padding(
      padding: const EdgeInsets.only(left: 4, right: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [_codeText(shown, spans), ?noted],
      ),
    );
    return Semantics(
      container: true,
      label: [label, ...notes].join(', '),
      excludeSemantics: true,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: ground,
          child: widget.wrap
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _gutter(line, ground),
                    Expanded(child: body),
                  ],
                )
              // The numbers and the sign stay where they are while the code goes by under them.
              : Stack(
                  children: [
                    Padding(
                      padding: EdgeInsets.only(left: _gutterWidth),
                      child: body,
                    ),
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      child: ListenableBuilder(
                        listenable: _sideways,
                        builder: (context, child) => Transform.translate(
                          offset: Offset(
                            _sideways.hasClients ? _sideways.offset : 0,
                            0,
                          ),
                          child: child,
                        ),
                        child: _gutter(line, ground),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  /// A file's name, over its lines.
  Widget _file(DiffLine line, ShellWords words) {
    final colors = _colors!;
    final ground = colors.look.raised;
    String name(String text) =>
        showHidden(text).replaceAll(RegExp(r'[\n\r\t]'), ' ');
    final (old, now) = (line.oldName, line.newName);
    final said = old != null && now != null && old != now
        ? words.diffRenamed(name(old), name(now))
        : name(line.text);
    final state = old == null && now != null
        ? words.diffNewFile
        : now == null && old != null
        ? words.diffDeletedFile
        : null;
    return Semantics(
      container: true,
      header: true,
      child: ColoredBox(
        color: ground,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Wrap(
            spacing: 8,
            children: [
              Text(
                said,
                style: _style.copyWith(
                  color: colors.text(ground),
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (state != null)
                Text(
                  state,
                  style: _style.copyWith(color: colors.muted(ground)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _skipped(DiffLine line, ShellWords words) {
    final colors = _colors!;
    final ground = colors.look.raised;
    final count = line.count ?? 0;
    final said = [
      if (count > 0) words.diffSkipped(count),
      if (line.text.isNotEmpty) diffShown(line.text).shown,
    ].join(' · ');
    return Semantics(
      container: true,
      child: ColoredBox(
        color: ground,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Text(
            said,
            style: _style.copyWith(color: colors.muted(ground)),
          ),
        ),
      ),
    );
  }

  Widget _folded(int row, ShellWords words) {
    final colors = _colors!;
    final ground = colors.look.raised;
    final (:at, :hidden) = _rows[row];
    final radius = BorderRadius.circular(colors.look.controlRadius * .5);
    return SelectionContainer.disabled(
      key: ValueKey(at),
      child: ColoredBox(
        color: ground,
        child: FocusRing(
          radius: radius,
          child: TextButton(
            onPressed: () => _open(row),
            style: TextButton.styleFrom(
              foregroundColor: colors.muted(ground),
              textStyle: _style,
              shape: RoundedRectangleBorder(borderRadius: radius),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size(double.infinity, _lineHeight + 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              alignment: AlignmentDirectional.centerStart,
            ),
            child: Text(words.diffSame(hidden)),
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, int row, ShellWords words) {
    final (:at, :hidden) = _rows[row];
    final line = _lines[at];
    final child = hidden > 0
        ? _folded(row, words)
        : switch (line.kind) {
            DiffKind.file => SelectionContainer.disabled(
              child: _file(line, words),
            ),
            DiffKind.gap => SelectionContainer.disabled(
              child: _skipped(line, words),
            ),
            _ => _line(context, at, words),
          };
    return row == _rows.length - 1 && widget.maxRows == null
        ? KeyedSubtree(key: _foot, child: child)
        : child;
  }

  /// [child] as wide as the longest line, scrolling sideways, where lines do not wrap.
  Widget _wide(Widget child, {bool bounded = true}) {
    if (widget.wrap) return child;
    return LayoutBuilder(
      builder: (context, room) => Scrollbar(
        controller: _sideways,
        notificationPredicate: (note) =>
            note.depth == 0 && note.metrics.axis == Axis.horizontal,
        child: SingleChildScrollView(
          controller: _sideways,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: math.max(room.maxWidth, _gutterWidth + _codeWidth()),
            height: bounded ? room.maxHeight : null,
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _page(BuildContext context, ShellWords words) {
    final list = CustomScrollView(
      key: _list,
      controller: _vertical,
      center: const ValueKey('anchor'),
      slivers: [
        SliverList.builder(
          itemCount: _anchor,
          itemBuilder: (context, i) => _row(context, _anchor - 1 - i, words),
        ),
        SliverList.builder(
          key: const ValueKey('anchor'),
          itemCount: _rows.length - _anchor,
          itemBuilder: (context, i) => _row(context, _anchor + i, words),
        ),
      ],
    );
    final quiet = ScrollConfiguration.of(context).copyWith(scrollbars: false);
    return Semantics(
      container: true,
      label: widget.label ?? words.diffLabel,
      explicitChildNodes: true,
      child: ListenableBuilder(
        listenable: _node,
        builder: (context, child) => FocusRing(
          radius: BorderRadius.zero,
          shown: _node.hasPrimaryFocus,
          child: child!,
        ),
        child: Focus(
          focusNode: _node,
          autofocus: byArrows(context),
          onKeyEvent: _key,
          child: Listener(
            onPointerDown: (_) {
              if (!_node.hasFocus) _node.requestFocus();
            },
            child: MetaData(
              metaData: TakesKeys(_node.requestFocus),
              child: SelectedLines(
                child: Scrollbar(
                  controller: _vertical,
                  notificationPredicate: (note) =>
                      note.metrics.axis == Axis.vertical,
                  child: ScrollConfiguration(
                    behavior: quiet,
                    child: _wide(list),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _inline(BuildContext context, ShellWords words) {
    final limit = widget.maxRows! + _extra;
    final shown = math.min(limit, _rows.length);
    final left = _rows.length - shown;
    Widget button(String label, VoidCallback onPressed) =>
        SelectionContainer.disabled(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(onPressed: onPressed, child: Text(label)),
          ),
        );
    return Semantics(
      container: true,
      label: widget.label ?? words.diffLabel,
      explicitChildNodes: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectedLines(
            child: _wide(
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var row = 0; row < shown; row++)
                    _row(context, row, words),
                ],
              ),
              bounded: false,
            ),
          ),
          if (left > _more)
            button(
              words.diffShowMore(_more),
              () => setState(() => _extra += _more),
            )
          else if (left > 0)
            button(
              words.diffShowAll(_rows.length),
              () => setState(() => _extra += left),
            )
          else if (_extra > 0)
            button(words.diffShowLess, () => setState(() => _extra = 0)),
        ],
      ),
    );
  }

  /// What changed and how much, and in a page the way from change to change.
  Widget _bar(ShellWords words, bool page) {
    final colors = _colors!;
    final style = TextStyle(color: colors.muted(colors.look.surface));
    final (added, removed) = (widget.diff.added, widget.diff.removed);
    final at = _at;
    return SelectionContainer.disabled(
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 8, end: 4),
        child: Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 16,
                children: [
                  Text(
                    '${words.diffAddedCount(added)}, '
                    '${words.diffRemovedCount(removed)}',
                    style: style,
                  ),
                  if (page && _changes.isNotEmpty)
                    Semantics(
                      liveRegion: at != null,
                      child: Text(
                        at == null
                            ? words.diffChanges(_changes.length)
                            : words.diffChange(at + 1, _changes.length),
                        style: style,
                      ),
                    ),
                ],
              ),
            ),
            if (page && _changes.isNotEmpty) ...[
              ToolButton(
                icon: Icons.keyboard_arrow_up,
                tooltip: words.diffPrevious,
                onPressed: at == null || at > 0 ? _previous : null,
              ),
              ToolButton(
                icon: Icons.keyboard_arrow_down,
                tooltip: words.diffNext,
                onPressed: at == null || at < _changes.length - 1
                    ? _next
                    : null,
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _measure(context);
    final words = ShellWords.of(context);
    final colors = _colors!;
    final page = widget.maxRows == null;
    final message = switch (widget.diff.limit) {
      DiffLimit.tooLarge => words.diffTooLarge,
      DiffLimit.rough => words.diffRough,
      DiffLimit.cut => words.diffCut,
      null => nothingChanged(widget.diff) ? words.diffNone : null,
    };
    return SelectableTextArea(
      child: Material(
        color: colors.look.surface,
        child: Column(
          mainAxisSize: page ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_rows.isNotEmpty) _bar(words, page),
            if (message != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  message,
                  style: TextStyle(color: colors.muted(colors.look.surface)),
                ),
              ),
            if (_rows.isNotEmpty)
              page
                  ? Expanded(child: _page(context, words))
                  : _inline(context, words),
          ],
        ),
      ),
    );
  }
}
