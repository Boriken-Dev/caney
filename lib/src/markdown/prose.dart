// A paragraph of words that flows, with its links: pressed where they stand, and a focus stop each, with caney's ring around
// every line of it.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import '../shell/focus_mark.dart';
import '../shell/reach.dart';
import '../shell/shell_words.dart';
import 'address.dart';
import 'hidden.dart';
import 'inline.dart';
import 'scope.dart';

/// The inline [nodes] of a block, in [style].
class Prose extends StatefulWidget implements ShowsFocusMark {
  const Prose(
    this.nodes, {
    super.key,
    required this.style,
    this.literal = false,
    this.align,
  });

  final List<md.Node> nodes;
  final TextStyle style;

  /// Whether its line breaks stay whatever the reader says: HTML, shown as the text it is.
  final bool literal;
  final TextAlign? align;

  @override
  State<Prose> createState() => _ProseState();
}

/// A link as itself: its address, its words, and which of those alike it is. Where the text changes under a press or
/// the focus, they stay with this link or with none.
typedef _LinkId = (String, String, int);

class _ProseState extends State<Prose> {
  final _taps = <_LinkId, _LinkTap>{};
  final _nodes = <_LinkId, FocusNode>{};

  /// The link under the pointer, and the one with the focus.
  _LinkId? _hovered, _focused;

  Map<_LinkId, Run> _links = const {};

  @override
  void dispose() {
    for (final tap in _taps.values) {
      tap.dispose();
    }
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  /// Follows the link [id], in the press itself; with [show], only shows where it leads.
  void _press(_LinkId id, {bool show = false}) {
    final link = _links[id];
    if (!mounted || link == null) return;
    final address = link.address!;
    final scope = context.getInheritedWidgetOfExactType<ReaderScope>()!;
    final follow = scope.onLink;
    final taken =
        link.own ||
        !barred(address) &&
            (offered(address) || (scope.followsAlso?.call(address) ?? false));
    if (!show && follow != null && taken) {
      follow(context, address, link.label);
    } else {
      showAddress(context, address);
    }
  }

  void _hover(_LinkId id, bool over) {
    if (!mounted) return;
    final hovered = over ? id : (_hovered == id ? null : _hovered);
    if (hovered != _hovered) setState(() => _hovered = hovered);
  }

  void _focus(_LinkId id, bool focused) {
    if (!mounted) return;
    final now = focused ? id : (_focused == id ? null : _focused);
    if (now != _focused) setState(() => _focused = now);
  }

  _LinkTap _tap(_LinkId id) =>
      _taps[id] ??= _LinkTap(() => _press(id, show: true))
        ..onTap = () => _press(id);

  /// Ends what is kept for links that are no longer among [links].
  void _forget(Map<_LinkId, Run> links) {
    _taps.removeWhere((id, tap) {
      if (links.containsKey(id)) return false;
      tap.dispose();
      return true;
    });
    final gone = <FocusNode>[];
    _nodes.removeWhere((id, node) {
      if (links.containsKey(id)) return false;
      if (node.hasFocus) {
        node.unfocus(disposition: UnfocusDisposition.scope);
      }
      gone.add(node);
      return true;
    });
    if (gone.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final node in gone) {
          node.dispose();
        }
      });
    }
    if (!links.containsKey(_focused)) _focused = null;
    if (!links.containsKey(_hovered)) _hovered = null;
  }

  @override
  Widget build(BuildContext context) {
    final scope = ReaderScope.of(context),
        sheet = Sheet.of(context, scope.style);
    final words = ShellWords.of(context);
    final inline = Inline.of(
      context,
      scope,
      sheet,
      literal: widget.literal,
      pictureWord: words.markdownPicture,
      footnoteWord: words.markdownFootnote,
    )..read(widget.nodes, widget.style);

    final spans = <InlineSpan>[];
    final links = <_LinkId, Run>{};
    final alike = <(String, String), int>{};
    final ranges = <TextSelection>[];
    var at = 0;
    for (final run in inline.runs) {
      final start = at;
      for (final piece in run.pieces) {
        at += piece.text.length;
      }
      if (run.address == null) {
        for (final piece in run.pieces) {
          spans.add(_span(piece));
        }
        continue;
      }
      final label = run.label;
      final nth = alike.update(
        (run.address!, label),
        (found) => found + 1,
        ifAbsent: () => 0,
      );
      final id = (run.address!, label, nth);
      links[id] = run;
      ranges.add(TextSelection(baseOffset: start, extentOffset: at));
      final tap = _tap(id);
      final children = [
        for (final piece in run.pieces) _span(piece, id: id, tap: tap),
      ];
      // A link with a picture in it is told piece by piece, as the picture has nodes of its own.
      spans.add(
        run.pieces.any((piece) => piece.picture != null)
            ? TextSpan(children: children)
            : _LinkSpan(children, tap),
      );
    }
    _links = links;
    _forget(links);
    final ids = links.keys.toList();
    final focused = _focused == null ? null : ids.indexOf(_focused!);
    final shown = _hovered ?? _focused;
    final anchor = shown == null ? null : ids.indexOf(shown);

    final ambient = Directionality.of(context);
    final direction = _directionOf(inline.written.toString()) ?? ambient;
    final registrar = SelectionContainer.maybeOf(context);
    final selection = DefaultSelectionStyle.of(context);
    Widget result = RichText(
      text: TextSpan(style: widget.style, children: spans),
      textDirection: direction,
      textAlign: widget.align ?? TextAlign.start,
      textScaler: MediaQuery.textScalerOf(context),
      selectionRegistrar: registrar,
      selectionColor:
          selection.selectionColor ?? sheet.look.accent.withValues(alpha: .35),
    );
    if (links.isNotEmpty) {
      final ring = focused == null
          ? null
          : focusSide(
              {WidgetState.focused},
              sheet.look.focus,
              ShellReach.of(context).ring,
            );
      result = _LinkStops(
        ranges: ranges,
        focused: focused,
        ring: ring,
        radius: Radius.circular(sheet.look.controlRadius / 2),
        anchor: anchor,
        children: [
          result,
          for (final id in ids)
            _Stop(
              key: ValueKey(id),
              node: _nodes[id] ??= FocusNode(debugLabel: 'markdown link'),
              label: _focused == id ? links[id]!.label : '',
              focused: _focused == id,
              onFocus: (focused) => _focus(id, focused),
              onPress: () => _press(id),
            ),
          if (shown != null && Overlay.maybeOf(context) != null)
            _Bubble(
              key: const ValueKey('address'),
              address: reveal(links[shown]!.address!),
              style: sheet.body.copyWith(
                fontSize: sheet.size * .85,
                decoration: TextDecoration.none,
              ),
              ground: sheet.look.raised,
              border: sheet.look.border,
            ),
        ],
      );
    }
    if (registrar != null) {
      result = MouseRegion(
        cursor: selection.mouseCursor ?? SystemMouseCursors.text,
        child: result,
      );
    }
    // A paragraph that runs the other way stands at its own start.
    if (direction != ambient) {
      result = Align(
        alignment: direction == TextDirection.rtl
            ? Alignment.centerRight
            : Alignment.centerLeft,
        heightFactor: 1,
        child: result,
      );
    }
    return result;
  }

  InlineSpan _span(Piece piece, {_LinkId? id, _LinkTap? tap}) {
    if (piece.picture case final Widget picture) {
      return WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        style: piece.style,
        child: Semantics(
          image: true,
          label: piece.spoken,
          child: id == null
              ? picture
              : GestureDetector(
                  key: ValueKey(id),
                  onTap: () => _press(id),
                  child: GestureDetector(
                    supportedDevices: const {PointerDeviceKind.touch},
                    onLongPress: () => _press(id, show: true),
                    child: picture,
                  ),
                ),
        ),
      );
    }
    return TextSpan(
      text: piece.text,
      style: piece.style,
      semanticsLabel: piece.spoken,
      recognizer: tap,
      mouseCursor: tap == null ? MouseCursor.defer : SystemMouseCursors.click,
      onEnter: id == null ? null : (_) => _hover(id, true),
      onExit: id == null ? null : (_) => _hover(id, false),
    );
  }
}

final _letter = RegExp(r'\p{L}', unicode: true);
final _rightToLeft = RegExp(
  r'[\p{Script=Arabic}\p{Script=Hebrew}\p{Script=Syriac}\p{Script=Thaana}\p{Script=Nko}\p{Script=Adlam}]',
  unicode: true,
);

/// The way [text] runs, by its first letter; null with none.
TextDirection? _directionOf(String text) {
  final first = _letter.firstMatch(text)?[0];
  if (first == null) return null;
  return _rightToLeft.hasMatch(first) ? TextDirection.rtl : TextDirection.ltr;
}

/// A press on a link: a tap follows it, and a touch that is held shows where it leads, where no pointer can.
class _LinkTap extends TapGestureRecognizer {
  _LinkTap(VoidCallback onHeld) {
    _held.onLongPress = onHeld;
  }

  final _held = LongPressGestureRecognizer(
    supportedDevices: const {PointerDeviceKind.touch},
  );

  @override
  void addPointer(PointerDownEvent event) {
    super.addPointer(event);
    _held.addPointer(event);
  }

  @override
  void dispose() {
    _held.dispose();
    super.dispose();
  }
}

/// A link of several pieces, which a screen reader is told as one.
class _LinkSpan extends TextSpan {
  const _LinkSpan(List<InlineSpan> children, this.tap)
    : super(children: children);

  final TapGestureRecognizer tap;

  @override
  void computeSemanticsInformation(
    List<InlineSpanSemanticsInformation> collector, {
    ui.Locale? inheritedLocale,
    bool inheritedSpellOut = false,
  }) {
    final text = StringBuffer();
    computeToPlainText(text, includeSemanticsLabels: false);
    collector.add(
      InlineSpanSemanticsInformation(text.toString(), recognizer: tap),
    );
  }
}

/// The paragraph, a focus stop over each link of it, and the place of the address that is shown.
class _LinkStops extends MultiChildRenderObjectWidget {
  const _LinkStops({
    required this.ranges,
    required this.focused,
    required this.ring,
    required this.radius,
    required this.anchor,
    required super.children,
  });

  final List<TextSelection> ranges;
  final int? focused, anchor;
  final BorderSide? ring;
  final Radius radius;

  @override
  RenderLinkStops createRenderObject(BuildContext context) =>
      RenderLinkStops(ranges, focused, ring, radius, anchor);

  @override
  void updateRenderObject(BuildContext context, RenderLinkStops object) {
    object
      ..ranges = ranges
      ..focused = focused
      ..ring = ring
      ..radius = radius
      ..anchor = anchor
      ..markNeedsLayout();
  }
}

class _StopData extends ContainerBoxParentData<RenderBox> {}

/// Lays its stops over the lines of the links of the paragraph, its first child.
class RenderLinkStops extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _StopData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _StopData> {
  RenderLinkStops(
    this.ranges,
    this.focused,
    this.ring,
    this.radius,
    this.anchor,
  );

  List<TextSelection> ranges;
  int? focused, anchor;
  BorderSide? ring;
  Radius radius;

  /// The boxes of each link, one for each line it is on.
  List<List<Rect>> _lines = const [];

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _StopData) child.parentData = _StopData();
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      firstChild!.getMinIntrinsicWidth(height);
  @override
  double computeMaxIntrinsicWidth(double height) =>
      firstChild!.getMaxIntrinsicWidth(height);
  @override
  double computeMinIntrinsicHeight(double width) =>
      firstChild!.getMinIntrinsicHeight(width);
  @override
  double computeMaxIntrinsicHeight(double width) =>
      firstChild!.getMaxIntrinsicHeight(width);
  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      firstChild!.getDryLayout(constraints);
  @override
  double? computeDryBaseline(
    BoxConstraints constraints,
    TextBaseline baseline,
  ) => firstChild!.getDryBaseline(constraints, baseline);
  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      firstChild!.getDistanceToActualBaseline(baseline);

  @override
  void performLayout() {
    final paragraph = firstChild! as RenderParagraph;
    paragraph.layout(constraints, parentUsesSize: true);
    size = paragraph.size;
    _lines = [
      for (final range in ranges)
        _merged(paragraph.getBoxesForSelection(range)),
    ];
    var child = childAfter(paragraph);
    for (var i = 0; child != null; i++) {
      final data = child.parentData! as _StopData;
      final Rect rect;
      if (i < _lines.length) {
        rect = _lines[i].firstOrNull ?? Rect.zero;
      } else {
        final all = _lines[anchor!];
        rect = all.isEmpty
            ? Rect.zero
            : all.reduce((a, b) => a.expandToInclude(b));
      }
      child.layout(BoxConstraints.tight(rect.size));
      data.offset = rect.topLeft;
      child = data.nextSibling;
    }
  }

  /// The boxes, those of one line as one.
  static List<Rect> _merged(List<TextBox> boxes) {
    final lines = <Rect>[];
    for (final box in boxes) {
      final rect = box.toRect();
      final last = lines.lastOrNull;
      if (last != null &&
          math.min(last.bottom, rect.bottom) - math.max(last.top, rect.top) >
              rect.height / 2) {
        lines.last = last.expandToInclude(rect);
      } else {
        lines.add(rect);
      }
    }
    return lines;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) {
    defaultPaint(context, offset);
    paintRings(context.canvas, offset);
  }

  /// Draws the ring of the link with the focus, where one is marked.
  void paintRings(Canvas canvas, Offset offset) {
    final side = ring, index = focused;
    if (side == null || index == null || index >= _lines.length) return;
    for (final line in _lines[index]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(line.shift(offset).inflate(1), radius),
        side.toPaint(),
      );
    }
  }
}

/// Where the keys stop on a link. A pointer goes past it to the words themselves.
class _Stop extends StatelessWidget {
  const _Stop({
    super.key,
    required this.node,
    required this.label,
    required this.focused,
    required this.onFocus,
    required this.onPress,
  });

  final FocusNode node;
  final String label;
  final bool focused;
  final ValueChanged<bool> onFocus;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      ActivateIntent: CallbackAction<ActivateIntent>(
        onInvoke: (_) => onPress(),
      ),
      ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
        onInvoke: (_) => onPress(),
      ),
    },
    child: Focus(
      focusNode: node,
      includeSemantics: false,
      onFocusChange: onFocus,
      // A screen reader is told of the link among the words; here only while the focus is on it.
      child: focused
          ? Semantics(
              container: true,
              link: true,
              label: label,
              focusable: true,
              focused: true,
              onTap: onPress,
              child: const SizedBox.expand(),
            )
          : const SizedBox.expand(),
    ),
  );
}

/// The whole address by its link, while the pointer or the focus is on it.
class _Bubble extends StatefulWidget {
  const _Bubble({
    super.key,
    required this.address,
    required this.style,
    required this.ground,
    required this.border,
  });

  final String address;
  final TextStyle style;
  final Color ground, border;

  @override
  State<_Bubble> createState() => _BubbleState();
}

class _BubbleState extends State<_Bubble> {
  final _portal = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
    controller: _portal,
    overlayChildBuilder: (context, info) => IgnorePointer(
      child: CustomSingleChildLayout(
        delegate: _Beside(
          MatrixUtils.transformRect(
            info.childPaintTransform,
            Offset.zero & info.childSize,
          ),
        ),
        child: ExcludeSemantics(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: widget.ground,
              border: Border.all(color: widget.border),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: SelectionContainer.disabled(
                child: Text(
                  widget.address,
                  textDirection: TextDirection.ltr,
                  maxLines: 12,
                  overflow: TextOverflow.ellipsis,
                  style: widget.style,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    child: const SizedBox.expand(),
  );
}

/// Below [by], or above where there is no room, within the window.
class _Beside extends SingleChildLayoutDelegate {
  _Beside(this.by);

  final Rect by;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: math.min(480, constraints.maxWidth - 16));

  @override
  Offset getPositionForChild(Size size, Size childSize) => positionDependentBox(
    size: size,
    childSize: childSize,
    target: by.center,
    preferBelow: true,
    verticalOffset: by.height / 2 + 4,
    margin: 8,
  );

  @override
  bool shouldRelayout(_Beside old) => old.by != by;
}
