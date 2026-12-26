# The tree

`ItemTree` (`package:caney/shell.dart`): items one inside the other, to open, close and choose from: folders and hosts in a side pane, or a document of tens of thousands of rows.
The app gives the items and what each row shows; opening, the keys, the scroll and what a screen reader is told are the tree's.

```dart
class ItemTree<T> extends StatefulWidget {
  const ItemTree({
    required List<T> roots,
    required List<T> Function(T item) children,           // nothing in it: no arrow
    required String Function(T item) itemId,              // no two in the tree have the same
    required String Function(T item) name,                // read to a screen reader, found by typing, and the title without a row
    TreeRow Function(BuildContext context, T item)? row,
    String? label,                                        // the tree's name for a screen reader
    String? selected, ValueChanged<T>? onSelect,          // without onSelect a press opens and closes
    TreeController? controller, bool Function(T item)? startsOpen,
    FutureOr<List<ShellMenuItem>> Function(T item)? menu,
    Object? Function(T item)? drag, bool selectableText = false,
    EdgeInsets padding = EdgeInsets.zero, bool scrolls = true,
  });
}
class TreeRow { const TreeRow({Widget? leading, Widget? title, String? subtitle, List<Widget> trailing = const []}); }
class TreeController extends ChangeNotifier {
  TreeController([Map<String, bool> turned]);
  Map<String, bool> get turned;                           // what was opened and what was closed, by id: to keep
  void open(String id); void close(String id);
  void show(String id, {Iterable<String> within});        // opens what it is in and scrolls to it
}
```

- **Choosing and opening are two things.** A press on a row, Enter and Space choose it; the arrow at its start opens it. Without `onSelect` there is nothing to choose, and a press opens and closes.
- **By id.** What is open, `selected`, the keyboard's place and the scroll stay with an item's id when the app gives new data. When the row the keyboard is at goes, its place is the nearest
  row it was in. An item is open as `startsOpen` says until the person or the controller turns it; `turned` has only those, so a new folder opens as the others do.
- **The items are read whenever the tree is built**: `children` is called for each row that shows. Keep the lists (`late final`) where making them costs. `row` is called for the rows in view.
- **A row** is the look of a `SideRow`: an icon, a title and a second line. `title` may be any widget, of any height: a `Text` with `maxLines: 6` and spans of several colours. Icons and text of
  the row are not read to a screen reader: it hears `name` and `subtitle`, so what else matters belongs in `name`. The buttons in `trailing` are nodes of their own.
- **Keys.** One Tab stop; Tab goes on to the buttons of the row the keyboard is at. Up, Down, Home, End, Page Up and Page Down go through the rows. Right opens, then goes to the first inside;
  Left closes, then goes to what the row is in; right to left they are turned. `*` opens all beside the row. Typing goes to the next row that begins so, and one letter again to the next of those.
- **The menu** (`menu`) opens by the right button, a held finger, the menu key and Shift+F10, and by an action of a screen reader (`ShellWords.openMenu`).
- **Dragging a row out.** What `drag` gives is the data for a `DragTarget` in the same window, by a mouse or a pen. A finger scrolls: have an entry in the menu for the same.
  Rows are not moved inside the tree by a drag.
- **`selectableText`**: a mouse drawn over the rows selects their text and Ctrl+C (Cmd+C) copies it, a line for each row; a press is still the row's. Not together with `drag`.
- `controller.show(id)` looks for the item in what `children` gives; with `within`, the ids of what it is in, it does not look. It moves the keyboard's place and not the focus.
- `scrolls: false` is for a short tree in a page that scrolls: all its rows are built.
- `children` that are empty for all roots, or no roots, draw nothing: show an `EmptyState` in its place.

## What a screen reader is told

Flutter's semantics has no role for a tree or its items, and no level, count or place in a set (`SemanticsRole`, at Flutter c0205700). So the tree is a list of buttons, and says the rest in words an app
translates: `ShellWords.treeRow`, by default "Atlas, level 2, 1 of 2, closed". It counts the items beside each other, not the rows that are built.

| | Web | Windows | macOS | Linux | Android | iOS |
| --- | --- | --- | --- | --- | --- | --- |
| A list and its items | `role="list"`, `listitem` | no | no | no | no | no |
| Name, level, place, open or closed, in words | yes | yes | yes | yes | yes | yes |
| The row chosen | `aria-current` | yes | yes | yes | yes | yes |
| The arrow's state besides its name ("Open Atlas") | `aria-expanded` | yes | no | no | yes | no |

This is what the engine's sources pass on, not a trial with a screen reader.
