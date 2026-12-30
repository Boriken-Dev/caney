# A file shown, and finding words in it

`package:caney/viewers.dart`, **not** in `caney.dart`: it brings the Markdown reader and the code lexer.

## Finding

```dart
final search = ListFind(length: () => rows.length, text: (row) => rows[row],
    reveal: (row, nth) => scrollTo(row));                          // an app's own list
FindBar(find: search, onClose: () => setState(() => _finding = false));
// each row:
ListenableBuilder(listenable: search, builder: (context, _) => FindMarked(
    query: search.query, current: search.currentIn(row), reveal: search.shows, child: Text(rows[row])));
```

```dart
class FindQuery { const FindQuery(String text, {bool matchCase = false}); Iterable<(int, int)> matches(String within); }
abstract class FindSource extends ChangeNotifier {       // what a FindBar searches
  FindQuery get query;  void search(FindQuery query);    // an empty query takes the marks away
  int get count;  bool get more;  bool get busy;
  int? get current;  void show(int index);               // from 0
}
class ListFind extends FindSource {
  ListFind({required int Function() length, required String Function(int row) text,
      required void Function(int row, int nth) reveal, int most = 10000});
  int? currentIn(int row);                               // for FindMarked
  int get shows;                                         // goes up at each show: FindMarked's reveal
  void changed([int from = 0]);                          // rows from `from` are others: looked in again
}
class FindController extends FindSource {                // given to a viewer of caney's
  bool get attached;  void attach(FindSource source);  void detach(FindSource source);
}
class FindBar extends StatefulWidget {
  const FindBar({required FindSource find, VoidCallback? onClose, FocusNode? focusNode, bool autofocus = true});
}
class FindMarked extends StatelessWidget {
  const FindMarked({required FindQuery query, int? current, Object? reveal, required Widget child});
}
```

- **Matching.** Without `matchCase`: any case and without the marks of Latin letters (`foldForSearch`), so "camion" finds "Camión". With it: only what is written the same.
- **A long list** is looked through by pieces of 128 KiB of text, with a frame between them; the bar shows the count as it grows, with `+`.
- **Bound.** `most` matches are counted (10,000); the bar then says "of 10,000+".
- **The bar.** "2 of 7"; Enter and F3 go on, Shift+Enter and Shift+F3 back; round at the ends. A button for match case. Escape closes and gives the focus back to what had it, and the marks go. With no
  `onClose` there is no close button and Escape empties the field. The first match is gone to as it is found. Under 440 wide the count and buttons are on a second line.
- **`FindMarked`** paints over whatever text its child draws, so a row needs no spans of its own. `current` counts through all the text under it, and is scrolled into view, sideways too, each time
  `reveal` changes. Keep what is not text of the thing searched (a number, a marker) outside it.
- Words: `ShellWords.findHint`, `findNext`, `findPrevious`, `findClose`, `findCase`, `findMatches`, in English and Spanish.
- Tests: `test/viewers_find_test.dart`.
