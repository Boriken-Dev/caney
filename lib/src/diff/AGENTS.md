# Differences

`package:caney/diff.dart`, **not** in `caney.dart`: it brings the code lexer. It exports `package:caney_core/diff.dart`
(`compareTexts`, `readDiff`, `changedParts`, `TextDiff`, `DiffLine`, `DiffLimits`: [the page](../../../packages/caney_core/AGENTS.md))
and `DiffView`. A program without Flutter depends on `caney_core` alone.

```dart
class DiffView extends StatefulWidget {
  const DiffView({required TextDiff diff, String? path, String? label, bool wrap = true, int? contextLines = 3,
      TextStyle? style});                                          // a page: scrolls itself, needs a bounded height
  const DiffView.inline({..., int maxRows = 20});                  // a chat, a card: as high as its lines
}
```

```dart
DiffView(diff: compareTexts(before, after), path: 'lib/a.dart')    // path: the language of the colours
DiffView.inline(diff: readDiff(output))                            // the diff names its files itself
```

- **Keep the `TextDiff`.** Compare or read where the texts change, not in a `build`: a new object is a new difference, and what
  was opened and gone to is forgotten.
- **One column.** A change is its removed lines and then its added ones. There is no side by side view.
- **What is drawn.** The old and the new number, `+` or `-`, the line with what hides in it shown (`showHidden`), the changed
  words of a paired line on a stronger ground and underlined, code colours by the file's name (of the diff, else `path`; none
  for a language nobody knows), and under a line `only spaces differ`, `only the line ending differs: CRLF to LF` or
  `no newline at the end`. A tab is four wide.
- **Unchanged runs** are folded to `contextLines` at each side of a change, as `12 lines the same`, a button that opens them.
  A run of one line stays. `null` folds nothing. A `gap` of a unified diff says how many lines are not in it: those cannot be
  opened.
- **Said in words**, not drawn: `No differences`; a text too large to compare (`DiffLimit.tooLarge`); `rough` and `cut` above
  the lines. A line over 4,000 code units is drawn up to there, with how many are left out.
- **As a page** only the rows in view are built. The bar says how many changes there are and which one is shown, with buttons
  for the previous and the next.
- **Inline** it has no scroll of its own up and down. Past `maxRows` rows (a folded run is one) a button shows all, or 1,000
  more at a press, and then less. Those rows are all built.
- **Long lines** wrap. With `wrap: false` they scroll sideways and the numbers and signs stay in sight.
- **Copying** a selection gives the lines, without numbers, signs or notes, one per line. In a page a selection holds what is
  built: a select all of a long one is not the whole text. Offer the whole text by a button of the app's (`CopyButton`).
- **Keys** (a page, the focus in the lines): `n` and `p`, `F7` and `Shift+F7`, `Alt+Down` and `Alt+Up` for the next and the
  previous change; arrows, page keys, `Home` and `End` scroll; left and right are the previous and next change, or scroll
  sideways with `wrap: false`; `Enter`, `Space` or a remote's `OK` is the next change, round again after the last.
- **With `Steering.arrows`** the lines have the focus where nothing else has. An arrow with nowhere left to go in them goes on
  to the controls around.
- **Right to left**: code and its numbers stay left to right; the words around them are in the app's direction.
- **A screen reader** hears `Added, line 3: ...`, `Removed, line 2: ...` or `Line 4: ...` with the line's notes.
- **Colours** are `LookTokens`'s: a wash of `success` and `danger` over `surface`, and every foreground moved as far as it takes
  to read on it, 4.5:1, or 7:1 in a look whose `muted` reads so on `surface`.
- **Words** are `ShellWords`' `diff` members, in English and Spanish.
- Tests: `test/diff_view_test.dart`; the comparing and the reading in `packages/caney_core/test/diff_test.dart`.
