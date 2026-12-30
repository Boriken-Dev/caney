import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../look.dart';
import 'dialog.dart';
import 'empty_state.dart';
import 'focus_ring.dart';
import 'search_field.dart';
import 'shell_look.dart';
import 'shell_words.dart';
import 'table_filters.dart';

/// An action on the currently shown, checked rows.
final class TableAction<T> {
  const TableAction(this.label, {required this.onPressed, this.enabled});

  final String label;
  final ValueChanged<List<T>> onPressed;
  final bool Function(List<T> rows)? enabled;
}

/// The bar's view of the same rows and checked IDs passed to `ItemTable`.
final class TableSelection<T> {
  factory TableSelection({
    required Iterable<T> rows,
    required String Function(T row) rowId,
    required Set<String> selected,
    required VoidCallback onClear,
    List<TableAction<T>> actions = const [],
  }) {
    final hidden = selected.toSet();
    final shown = [
      for (final row in rows)
        if (hidden.remove(rowId(row))) row,
    ];
    return TableSelection._(
      List.unmodifiable(shown),
      hidden.length,
      onClear,
      actions,
    );
  }

  const TableSelection._(
    this.rows,
    this.hiddenCount,
    this.onClear,
    this.actions,
  );

  /// The checked rows that are shown, in the table's order.
  final List<T> rows;

  /// How many checked IDs are of no shown row.
  final int hiddenCount;

  final VoidCallback onClear;
  final List<TableAction<T>> actions;
}

/// The search, facets and row count over a table. The app owns the choices.
class TableFilterBar<T> extends StatefulWidget {
  const TableFilterBar({
    super.key,
    required this.filters,
    required this.onChanged,
    required this.shown,
    required this.total,
    this.facets = const [],
    this.searchable = true,
    this.foldBelow = 600,
    this.selection,
  }) : assert(shown >= 0 && total >= shown),
       assert(foldBelow >= 0);

  final TableFilters filters;
  final ValueChanged<TableFilters> onChanged;
  final List<TableFacet> facets;
  final int shown;
  final int total;
  final bool searchable;
  final double foldBelow;
  final TableSelection<T>? selection;

  @override
  State<TableFilterBar<T>> createState() => _TableFilterBarState<T>();
}

class _TableFilterBarState<T> extends State<TableFilterBar<T>> {
  late final _dialogData = ValueNotifier(widget);

  @override
  void didUpdateWidget(TableFilterBar<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The open dialog is in the Navigator's overlay, outside this build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _dialogData.value = widget;
    });
  }

  @override
  void dispose() {
    _dialogData.dispose();
    super.dispose();
  }

  void _change(TableFilters next) {
    if (mounted && widget.filters != next) widget.onChanged(next);
  }

  void _clear() => _change(const TableFilters.empty());

  void _remove(String id, String value) {
    if (!mounted) return;
    _change(
      widget.filters.withValues(
        id,
        {...?widget.filters.chosen[id]}..remove(value),
      ),
    );
  }

  void _pick(TableFacet facet, String value) {
    if (!mounted) return;
    final picks = widget.filters.chosen[facet.id] ?? const <String>{};
    if (picks.contains(value)) {
      _remove(facet.id, value);
    } else {
      _change(
        widget.filters.withValues(facet.id, {
          if (facet.multiple) ...picks,
          value,
        }),
      );
    }
  }

  void _open(BuildContext context, [TableFacet? facet]) {
    _dialogData.value = widget;
    unawaited(
      showShellDialog<void>(
        context,
        selectableText: false,
        builder: (context) => ValueListenableBuilder(
          valueListenable: _dialogData,
          builder: (context, data, _) {
            final words = ShellWords.of(context);
            final field = data.facets
                .where((item) => item.id == facet?.id)
                .firstOrNull;
            return ShellDialog(
              title: facet == null
                  ? words.filters
                  : field?.label ?? facet.label,
              body: facet == null
                  ? _filters(context, data)
                  : _options(
                      context,
                      field ?? TableFacet(facet.id, label: facet.label),
                      data.filters,
                    ),
              actions: [
                _button(
                  context,
                  words.closeDialog,
                  () => Navigator.of(context).pop(),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _options(
    BuildContext context,
    TableFacet facet,
    TableFilters filters,
  ) {
    final chosen = filters.chosen[facet.id] ?? const <String>{};
    final values = {for (final value in facet.values) value.id: value};
    for (final id in chosen) {
      values.putIfAbsent(id, () => TableFacetValue(id));
    }
    final look = LookTokens.of(context);
    final words = ShellWords.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final value in values.values)
          FocusRing(
            key: ValueKey(value.id),
            radius: BorderRadius.circular(look.controlRadius),
            child: CheckboxListTile(
              value: chosen.contains(value.id),
              onChanged: (_) => _pick(facet, value.id),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: look.accent,
              checkColor: look.onAccent,
              title: Text(
                words.facetValueCount(value.label, value.count),
                style: TextStyle(color: look.text),
              ),
            ),
          ),
      ],
    );
  }

  Widget _filters(BuildContext context, TableFilterBar<T> data) {
    final words = ShellWords.of(context);
    final filters = data.filters;
    final facets = {for (final facet in data.facets) facet.id: facet};
    final labels = {
      for (final facet in data.facets)
        facet.id: {for (final value in facet.values) value.id: value.label},
    };
    return _wrap([
      if (data.searchable)
        SizedBox(
          width: 260,
          child: _FilterSearch(
            query: filters.query,
            onChanged: (text) {
              if (mounted) _change(widget.filters.withQuery(text));
            },
          ),
        ),
      for (final facet in data.facets)
        Semantics(
          key: ValueKey(facet.id),
          selected: filters.chosen.containsKey(facet.id),
          child: _chip(
            context,
            facet.label,
            Icons.expand_more,
            facet.values.isEmpty && !filters.chosen.containsKey(facet.id)
                ? null
                : () => _open(context, facet),
            selected: filters.chosen.containsKey(facet.id),
          ),
        ),
      if (!data.searchable && filters.query.trim().isNotEmpty)
        _removal(context, words.filterValue(words.search, filters.query), () {
          if (mounted) _change(widget.filters.withQuery(''));
        }),
      for (final MapEntry(key: id, value: values) in filters.chosen.entries)
        for (final value in values)
          _removal(
            context,
            words.filterValue(
              facets[id]?.label ?? id,
              labels[id]?[value] ?? value,
            ),
            () => _remove(id, value),
            key: ValueKey((id, value)),
          ),
      if (filters.activeCount > 0) _button(context, words.clearFilters, _clear),
    ]);
  }

  Widget _selection(BuildContext context, TableSelection<T> selection) {
    final words = ShellWords.of(context);
    final rows = selection.rows;
    return _wrap([
      if (rows.isNotEmpty)
        _status(context, words.tableSelectedCount(rows.length)),
      if (selection.hiddenCount > 0)
        _status(context, words.tableHiddenSelection(selection.hiddenCount)),
      if (rows.isNotEmpty)
        for (final action in selection.actions)
          _button(
            context,
            action.label,
            action.enabled?.call(rows) == false
                ? null
                : () => action.onPressed(rows),
          ),
      _button(context, words.clearTableSelection, selection.onClear),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final words = ShellWords.of(context);
    final look = LookTokens.of(context);
    final selection = widget.selection;
    return ColoredBox(
      color: look.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: LayoutBuilder(
          builder: (context, room) {
            final folded = room.maxWidth + 24 < widget.foldBelow;
            final selecting = selection != null && selection.rows.isNotEmpty;
            final count = widget.filters.activeCount;
            final rows = _status(
              context,
              words.filteredRows(widget.shown, widget.total),
            );
            final filtering = folded
                ? _wrap([
                    _chip(
                      context,
                      count == 0 ? words.filters : words.filtersCount(count),
                      Icons.filter_list,
                      () => _open(context),
                    ),
                    rows,
                  ])
                : Row(
                    spacing: 12,
                    children: [
                      Expanded(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 144),
                          child: SingleChildScrollView(
                            primary: false,
                            child: _filters(context, widget),
                          ),
                        ),
                      ),
                      rows,
                    ],
                  );
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The filters keep their room under the selection, so that ticking a row moves no row.
                Stack(
                  children: [
                    Visibility(
                      visible: !selecting,
                      maintainSize: true,
                      maintainAnimation: true,
                      maintainState: true,
                      child: filtering,
                    ),
                    if (selecting) _selection(context, selection),
                  ],
                ),
                if (!selecting && (selection?.hiddenCount ?? 0) > 0)
                  _selection(context, selection!),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Goes in the table's `empty` slot. [total] is the count before filtering.
Widget tableFilterEmpty({
  required TableFilters filters,
  required int total,
  required ValueChanged<TableFilters> onChanged,
  Widget? empty,
}) => Builder(
  builder: (context) {
    final words = ShellWords.of(context);
    if (total == 0 || filters.activeCount == 0) {
      return empty ?? EmptyState(title: words.tableNoRows);
    }
    return EmptyState(
      icon: Icons.filter_list_off,
      title: words.tableNoMatches,
      actions: [
        _button(
          context,
          words.clearFilters,
          () => onChanged(const TableFilters.empty()),
        ),
      ],
    );
  },
);

class _FilterSearch extends StatefulWidget {
  const _FilterSearch({required this.query, required this.onChanged});

  final String query;
  final ValueChanged<String> onChanged;

  @override
  State<_FilterSearch> createState() => _FilterSearchState();
}

class _FilterSearchState extends State<_FilterSearch> {
  late final _text = TextEditingController(text: widget.query);

  @override
  void didUpdateWidget(_FilterSearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != oldWidget.query && widget.query != _text.text) {
      _text.value = TextEditingValue(
        text: widget.query,
        selection: TextSelection.collapsed(offset: widget.query.length),
      );
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SearchField(controller: _text, onChanged: widget.onChanged);
}

Wrap _wrap(List<Widget> children) => Wrap(
  spacing: 8,
  runSpacing: 4,
  crossAxisAlignment: WrapCrossAlignment.center,
  children: children,
);

Widget _status(BuildContext context, String label) => Semantics(
  liveRegion: true,
  child: Text(
    label,
    style: Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: LookTokens.of(context).muted),
  ),
);

Widget _button(BuildContext context, String label, VoidCallback? onPressed) =>
    TextButton(
      onPressed: onPressed,
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? null
              : LookTokens.of(context).accent,
        ),
        side: ringSide(context, themed: TextButtonTheme.of(context).style),
      ),
      child: Text(label),
    );

Widget _removal(
  BuildContext context,
  String label,
  VoidCallback remove, {
  Key? key,
}) => Tooltip(
  key: key,
  message: ShellWords.of(context).removeFilterValue(label),
  excludeFromSemantics: true,
  child: _chip(
    context,
    label,
    Icons.close,
    remove,
    selected: true,
    semanticsLabel: ShellWords.of(context).removeFilterValue(label),
  ),
);

Widget _chip(
  BuildContext context,
  String label,
  IconData icon,
  VoidCallback? onPressed, {
  bool selected = false,
  String? semanticsLabel,
}) {
  final look = LookTokens.of(context);
  final shell = ShellLook.of(context);
  final ring = ringSide(context);
  return OutlinedButton.icon(
    onPressed: onPressed,
    icon: Icon(icon, size: 18),
    label: Text(label, semanticsLabel: semanticsLabel),
    iconAlignment: IconAlignment.end,
    style:
        OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          backgroundColor: selected ? shell.selected : look.surface,
          foregroundColor: selected ? shell.onSelected : look.text,
          disabledForegroundColor: look.muted,
          visualDensity: look.density,
          tapTargetSize: MaterialTapTargetSize.padded,
        ).copyWith(
          side: WidgetStateProperty.resolveWith(
            (states) => ring.resolve(states) ?? BorderSide(color: look.border),
          ),
        ),
  );
}
