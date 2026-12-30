import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../look.dart';
import 'arrow_scroll.dart';
import 'enters_chosen.dart';
import 'focus_mark.dart';
import 'reach.dart';
import 'segmented_choice.dart';
import 'shell_words.dart';

/// A line of choices that scrolls sideways when it runs out of room.
class ChoiceStrip<T> extends StatefulWidget {
  const ChoiceStrip({
    super.key,
    required this.label,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  /// What is being chosen, for a screen reader.
  final String label;

  /// The choices in reading order, with distinct values.
  final List<SegmentOption<T>> options;

  /// The choice to mark. Null or an absent value marks none.
  final T? selected;

  /// Called for an enabled choice other than [selected]. Null disables the choices.
  final ValueChanged<T>? onChanged;

  @override
  State<ChoiceStrip<T>> createState() => _ChoiceStripState<T>();
}

class _ChoiceStripState<T> extends State<ChoiceStrip<T>> {
  final _scroll = ScrollController();
  final _choices = <T, GlobalKey>{};
  bool _arrows = false, _before = false, _after = false;

  @override
  void initState() {
    super.initState();
    _revealSelected();
  }

  @override
  void didUpdateWidget(ChoiceStrip<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final values = widget.options.map((option) => option.value).toSet();
    _choices.removeWhere((value, _) => !values.contains(value));
    if (oldWidget.selected != widget.selected) _revealSelected();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _revealSelected() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final selected = widget.selected;
      if (!mounted || selected == null || !_scroll.hasClients) return;
      final box = _choices[selected]?.currentContext?.findRenderObject();
      if (box == null) return;
      for (final policy in const [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        unawaited(_scroll.position.ensureVisible(box, alignmentPolicy: policy));
      }
    });
  }

  void _measure(ScrollMetrics metrics, double width) {
    final arrows =
        metrics.viewportDimension + metrics.maxScrollExtent > width + .5;
    final before = metrics.extentBefore > .5, after = metrics.extentAfter > .5;
    if (arrows == _arrows && before == _before && after == _after) return;
    if (arrows && !_arrows) _revealSelected();
    setState(() {
      _arrows = arrows;
      _before = before;
      _after = after;
    });
  }

  void _step(bool forward) {
    final at = _scroll.position;
    final delta = at.viewportDimension * (forward ? .8 : -.8);
    final to = (at.pixels + delta).clamp(
      at.minScrollExtent,
      at.maxScrollExtent,
    );
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      at.jumpTo(to);
    } else {
      unawaited(
        at.animateTo(
          to,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.kind != PointerDeviceKind.mouse ||
        event.scrollDelta.dx != 0 ||
        !_scroll.hasClients) {
      return;
    }
    final at = _scroll.position, dy = event.scrollDelta.dy;
    if (dy > 0 ? at.extentAfter <= 0 : at.extentBefore <= 0) return;
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => at.pointerScroll(dy),
    );
  }

  KeyEventResult _move(int from, KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final isEnd = key == LogicalKeyboardKey.end;
    final isHome = key == LogicalKeyboardKey.home;
    if (!isHome &&
        !isEnd &&
        key != LogicalKeyboardKey.arrowLeft &&
        key != LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    if (keys.isShiftPressed ||
        keys.isControlPressed ||
        keys.isAltPressed ||
        keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final int start, step;
    if (isHome) {
      start = 0;
      step = 1;
    } else if (isEnd) {
      start = widget.options.length - 1;
      step = -1;
    } else {
      final rtl = Directionality.of(context) == TextDirection.rtl;
      step = (key == LogicalKeyboardKey.arrowRight) != rtl ? 1 : -1;
      start = from + step;
    }
    for (var i = start; i >= 0 && i < widget.options.length; i += step) {
      final at = _choices[widget.options[i].value]?.currentContext;
      final focus = at == null
          ? null
          : Focus.maybeOf(at, createDependency: false);
      if (focus == null || !focus.canRequestFocus || focus.skipTraversal) {
        continue;
      }
      if (i == from) return KeyEventResult.handled;
      focus.requestFocus();
      reveal(focus);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _arrow(
    BuildContext context, {
    required bool forward,
    required double width,
  }) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final words = ShellWords.of(context);
    final look = LookTokens.of(context);
    return SizedBox(
      key: ValueKey(forward),
      width: width,
      child: ExcludeFocusTraversal(
        child: IconButton(
          tooltip: forward ? words.choiceScrollForward : words.choiceScrollBack,
          style: IconButton.styleFrom(
            foregroundColor: look.text,
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 48),
            visualDensity: VisualDensity.standard,
          ),
          onPressed: (forward ? _after : _before) ? () => _step(forward) : null,
          icon: Icon(forward != rtl ? Icons.chevron_right : Icons.chevron_left),
        ),
      ),
    );
  }

  Widget _option(BuildContext context, int index) {
    final option = widget.options[index];
    final chosen = widget.selected != null && option.value == widget.selected;
    final change = widget.onChanged;
    final look = LookTokens.of(context);
    final ring = ShellReach.of(context).ring;
    final node = Semantics(
      selected: chosen,
      value: ShellWords.of(
        context,
      ).choicePosition(index + 1, widget.options.length),
      child: TextButton(
        style:
            TextButton.styleFrom(
              foregroundColor: chosen ? look.onAccent : look.text,
              backgroundColor: chosen ? look.accent : look.raised,
              disabledForegroundColor: chosen ? look.onAccent : look.muted,
              disabledBackgroundColor: chosen ? look.accent : look.surface,
              minimumSize: const Size(48, 48),
              visualDensity: VisualDensity.standard,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(look.controlRadius),
              ),
            ).copyWith(
              side: WidgetStateProperty.resolveWith(
                (states) => chosen
                    ? focusSide(states, look.onAccent, ring)
                    : focusSide(states, look.focus, ring) ??
                          BorderSide(color: look.border),
              ),
            ),
        onPressed: !option.enabled || change == null
            ? null
            : () {
                if (!chosen) change(option.value);
              },
        child: Chosen(
          chosen,
          child: Row(
            key: _choices.putIfAbsent(option.value, GlobalKey.new),
            mainAxisSize: MainAxisSize.min,
            children: [
              if (option.icon case final icon?) ...[
                Icon(icon, size: 18),
                const SizedBox(width: 8),
              ],
              Text(option.label, maxLines: 1, softWrap: false),
            ],
          ),
        ),
      ),
    );
    return Focus(
      key: ValueKey(option.value),
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: (_, event) => _move(index, event),
      child: MergeSemantics(
        child: option.tooltip == null
            ? node
            : Tooltip(message: option.tooltip!, child: node),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    assert(
      widget.options.map((option) => option.value).toSet().length ==
          widget.options.length,
      'ChoiceStrip options must have distinct values',
    );
    return SelectionContainer.disabled(
      child: Semantics(
        label: widget.label,
        container: true,
        explicitChildNodes: true,
        child: LayoutBuilder(
          builder: (context, bounds) {
            final width = bounds.maxWidth;
            final edge = math.min(48.0, width / 4);
            final line = NotificationListener<ScrollMetricsNotification>(
              onNotification: (notice) {
                if (notice.depth == 0) _measure(notice.metrics, width);
                return false;
              },
              child: NotificationListener<ScrollNotification>(
                onNotification: (notice) {
                  if (notice.depth == 0) _measure(notice.metrics, width);
                  return false;
                },
                child: Listener(
                  onPointerSignal: _wheel,
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context).copyWith(
                      scrollbars: false,
                      dragDevices: {
                        ...ScrollConfiguration.of(context).dragDevices,
                        PointerDeviceKind.mouse,
                      },
                    ),
                    child: SingleChildScrollView(
                      controller: _scroll,
                      scrollDirection: Axis.horizontal,
                      child: EntersChosen(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 8,
                          children: [
                            for (var i = 0; i < widget.options.length; i++)
                              _option(context, i),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_arrows) _arrow(context, forward: false, width: edge),
                Flexible(
                  key: const ValueKey('choices'),
                  flex: width.isFinite ? 1 : 0,
                  child: line,
                ),
                if (_arrows) _arrow(context, forward: true, width: edge),
              ],
            );
          },
        ),
      ),
    );
  }
}
