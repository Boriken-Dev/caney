# A list page on a phone

What makes a page of rows fit a narrow window: brief rows here, the other pieces below. All of them are in `package:caney/shell.dart` (also in
`caney.dart`). The table itself is in [PIECES.md](PIECES.md), "A table of rows"; the filters over it in [FILTERS.md](FILTERS.md).

## Brief rows

```dart
final class ItemBrief {
  const ItemBrief({required String name, Widget? sign, String? wrong, bool failed = false, List<String?> rest = const [], String? end});
}
// Of ItemTable<T>:
//   ItemBrief Function(T row)? brief,
//   Widget? Function(BuildContext context, T row)? footer,     // with brief
//   EdgeInsetsGeometry? briefPadding,                          // with brief
```

```dart
ItemTable<Host>(
  rows: hosts, rowId: (host) => host.name, columns: columns,   // wide: these columns, as without
  brief: (host) => ItemBrief(
    name: host.name,
    wrong: host.full ? 'Disk almost full' : null,
    rest: [host.system, '${host.memory} GB'],
  ),
  footer: (context, host) => TextButton(onPressed: () => restart(host), child: const Text('Restart')),
)
```

- With `brief`, a row of a table narrower than `cardsBelow` says the name, what is wrong or wanted (`LookTokens.warning`, or `danger` with `failed`), and `rest` on
  one line with dots between, and has an arrow. Without `brief`, the whole cards are as before.
- **What unfolds** in place: `card` if given, else the labelled cells of the columns after the first (the first is the name), then `footer` with the cells of the
  `actions` columns at the end of its line. A table of one column with none of these has no arrow. `below` is a row's still, under the card.
- The table holds which rows are unfolded, by `rowId`, through a change of order and of width.
- **A press** opens the row (`onOpen`); with none it selects where rows can be selected, else it unfolds. The arrow unfolds always. What unfolded is not pressed.
- **Keys.** The arrow to the row's end unfolds the keyboard's row and the one to its start folds it, as in a tree; Enter does it where the row neither opens nor selects.
  The arrow button is one of the row's controls for Tab. With `Steering.arrows` the arrow to the end unfolds first and goes to the controls after.
- A screen reader hears the row by `rowName`, else by the brief's name, and the arrow as a button that is expanded or not (`ShellWords.briefArrow`).
- `briefPadding`, else `ShellLook.briefPadding`, is around what the row holds: 12 at the start, 6 above and below. Its start is also the sides of what unfolds.

## One row of tools

`TableFilterBar` is the row. Below `foldBelow` (600) it is the count of rows, then search, filters, sort and the page's own
`tools`, with the chips of what holds under it. Give it the table's `columns`, `sort` and `onSort`, since cards have no header:

```dart
TableFilterBar<Host>(
  filters: filters, onChanged: changeFilters,
  facets: result.facets, shown: result.rows.length, total: result.total,
  columns: columns, sort: sort, onSort: sortBy,
  tools: [ToolButton(icon: Icons.refresh, tooltip: 'Refresh', onPressed: reload)],
)
```

Don't draw a second line of buttons over it. Every rule: [FILTERS.md](FILTERS.md), "The bar and the empty table".
