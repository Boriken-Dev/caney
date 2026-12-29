# Markdown and code in colours

`package:caney/markdown.dart` reads a Markdown text (GitHub's), one from anywhere. `package:caney/code.dart` colours code. Neither is in `caney.dart`: an app that
does not import one carries none of it. The parser is `package:markdown`.

```dart
MarkdownView(text)                                        // in a column: as tall as its words
MarkdownView(text, scrolls: true, code: codeColours())    // a list of its own, code in colours
CustomScrollView(slivers: [SliverMarkdown(text)])         // inside a scroll view of the app's
```

## The widgets

```dart
class MarkdownView extends StatefulWidget {
  const MarkdownView(String text, {
    MarkdownLinkPress? onLink, bool Function(String address)? followsAlso,
    MarkdownPicture? picture, MarkdownCode? code, List<MarkdownWords> words = const [],
    bool lineBreaks = false, bool showHidden = true, bool copyCode = true, bool selectableText = true,
    bool scrolls = false, ScrollController? controller, EdgeInsetsGeometry padding = EdgeInsets.zero,
    MarkdownStyle? style,
  });
}
class SliverMarkdown extends StatefulWidget {             // the same, but no scrolls, controller or padding
  const SliverMarkdown(String text, {onLink, followsAlso, picture, code, words, lineBreaks, showHidden, copyCode, selectableText, style});
}
```

| Argument | What it does |
| --- | --- |
| `onLink` | Called for a pressed link that is offered (below). Null: the reader shows the address itself. |
| `followsAlso` | What else than `http`, `https` and `mailto` `onLink` is called for. |
| `picture` | Draws a picture. Null, or null answered: the picture's words, `Picture` where it has none. |
| `code` | Colours a code block: `codeColours()`, or the app's own. |
| `words` | The app's words that become links. |
| `lineBreaks` | A line break inside a paragraph stays one, rather than a space. |
| `showHidden` | Characters that are not seen are written `<U+XXXX>`. |
| `copyCode` | A code block has a button that copies it. |
| `selectableText` | False: no text of it is selected. |
| `scrolls` | `MarkdownView` is a list and builds only the blocks in view. |

`code`, `picture` and the `words` are kept from one build to the next: a new function or object at each build builds every block again.

`SliverMarkdown` is selected by an area above the scroll view: a caney page has one, elsewhere it is a `SelectableTextArea` (`lib/src/shell/TEXT.md`).

```dart
typedef MarkdownPicture = Widget? Function(BuildContext context, String address, String alt);
typedef MarkdownCode = TextSpan? Function(BuildContext context, String code, String? info, TextStyle style);   // null: plain
typedef MarkdownLinkPress = void Function(BuildContext context, String address, String label);

class MarkdownWords {
  const MarkdownWords({required RegExp pattern, required String? Function(Match match) address, bool asCode = false});
}

String plainMarkdown(String text, {bool showHidden = true});
```

`MarkdownWords`: with `asCode` the whole of an inline code span has to match, else any stretch of the text outside code and links; `address` answering null makes no
link. The address is the app's own: it goes to `onLink` as it is.

`plainMarkdown` gives the words a text shows, a block to a line and a table's cells by tab, with no marks of Markdown: for a notice, a copy, a reading aloud.

## A text from a stranger

- **Nothing is fetched.** A picture is its words unless `picture` draws it, and what that loads is the app's to judge.
- **Nothing opens without a person's press.** `onLink` is called in the click or key itself, with nothing awaited, so it may open a window or a link.
- `onLink` gets `http` and `https` with a host, `mailto`, what `followsAlso` takes, and the addresses of `words`. An address with a space, a backslash, a control or a hidden
  character in it is not among them.
- **Never to `onLink`**, whatever `followsAlso` answers: `javascript:`, `vbscript:`, `data:`, `file:` (percent-coded or not), an address with a user name, one that is no address.
- Every other press, and every press with no `onLink`, shows the whole address in a dialog, its host in bold: Copy, which has the focus, and Open for `http`, `https` and `mailto`
  with no user name. Escape and Back close it. Nothing is copied without the press on Copy, and what is copied is what is shown.
- The whole address is shown by a link while the pointer or the focus is on it. A link with no words shows its address.
- HTML is the text it is, never drawn.
- With `showHidden`, direction marks, characters of no width and controls are written `<U+XXXX>`, in words, code and addresses. Left as they are: tabs and line ends,
  joiners within an emoji and within Arabic, Indic and the like words, the selectors after an emoji, a Han or a Mongolian character, the three flags of tags, and the
  Arabic number marks.
- **Bounds**: quotes and lists are indented 8 deep and read 128 deep; a table of more than 2,000 cells is lines of words with ` | ` between them; a block has 500 links to
  press (a paragraph, a list, a quote), those after are their words and `<address>`; `codeColours` leaves code over `maxChars` plain. A text the parser cannot read is shown as it is.

## What is drawn

Headings, paragraphs, emphasis, struck text, code in a line, fenced and indented code, lists nested and loose, task lists (the boxes are not pressed), quotes, rules, tables,
footnotes (numbered in the order of their use and drawn at the end; a number is no link), autolinks, pictures.

- A code block and a table wider than their place scroll sideways; while one does it is a stop for Tab, and left and right scroll it. A cell's words wrap at 360.
- Code is never wrapped, and runs left to right. The copy button copies the block as it is shown.
- A paragraph, a heading and a cell run the way of their first letter; bars, markers and padding are at the start of the direction around the reader.

## Keys, screen readers, selection

- Every link is a stop for Tab and for a remote's arrows, with caney's ring on each of its lines; Enter and OK press it. A long text with no link scrolls by the arrows where
  its scroll view does (`lib/src/shell/ARROWS.md`).
- A screen reader hears headings with their level, links, lists and their items, checked or not, and tables as rows and cells.
- Selected and copied as caney's text is (`lib/src/shell/TEXT.md`): a block a line, a table's cells by tab, list marks left out, code exactly as it is.

## A text that grows

Give the same widget a longer text: what is before the last block is neither read nor built again, and a selection or a sideways scroll in it stays. The result is that of the
whole text read at once, a link reference that comes late included. A text with a footnote is read from its start at each change. A text that does not begin with the one
before it is read anew.

## Looks and words

```dart
class MarkdownStyle extends ThemeExtension<MarkdownStyle> {
  const MarkdownStyle({TextStyle? body, TextStyle? code, List<TextStyle>? headings, double? blockGap});
  MarkdownStyle copyWith({...}); MarkdownStyle lerp(MarkdownStyle? other, double t);
}
```

In a theme's `extensions`, or as `style:`, which is over the theme's. What is null is made from the theme's `bodyMedium`; `headings` is from level 1 on; `blockGap` is 8.
Colours are `LookTokens`'s: `text`, `muted` (quotes, the sixth heading), `accent` (links), `raised` (code in a line, a table's head), `surface` (a code block), `border`, `focus`.

Words are `ShellWords`'s: `markdownAddress` ('Link address'), `markdownPicture` ('Picture'), `markdownCopyCode` ('Copy the code'), `markdownFootnote(int)` ('Footnote 1'),
and `linkCopy`, `linkOpen`, `copied`, `copyRefused`. caney's own pack has them in English and Spanish.

## `code.dart`

```dart
MarkdownCode codeColours({Map<CodeKind, Color>? colors, int maxChars = 128 * 1024});
```

The language is the fence's, else what the code begins as; an unknown one is plain, and so is code over `maxChars`. Equal arguments give the same function. Colours:
`keyword` accent, `type` text and bold, `literal` and `number` warning, `string` and `inserted` success, `comment` muted and slanted, `meta` between muted and accent,
`deleted` danger; `colors` replaces one by its kind.

The lexer is exported for an app that draws code itself, a line at a time:

```dart
enum CodeKind { plain, keyword, type, literal, string, number, comment, meta, inserted, deleted }
final class CodeSpan { const CodeSpan(int start, int end, CodeKind kind); }        // [start, end) of a line
typedef LexState = int;                                                            // what a line left open; 0 for nothing
(List<CodeSpan>, LexState) lexLine(CodeLanguage language, String line, [LexState state = 0]);   // the spans that are not plain

CodeLanguage? languageForInfo(String? info);    // a fence's info string: 'rust', '{.py}', 'language-ts title="x"'
CodeLanguage? languageForPath(String? path);    // by the file's name or last extension
CodeLanguage? sniffLanguage(String text);       // a `#!` line, XML, HTML, JSON, a unified diff
final List<CodeLanguage> codeLanguages;         // the table

final class CodeLanguage {
  const CodeLanguage(String id, {List<String> names, List<String> extensions, List<String> lineComments, (String, String)? blockComment,
      List<StringRule> strings, Set<String> keywords, Set<String> literals, Set<String> types, bool capitalIsType = false,
      String? metaStart, bool ignoreCase = false, bool markup = false, bool jsonKeys = false, KeyStyle keys = KeyStyle.none, bool diff = false});
}
final class StringRule { const StringRule(String open, {String? close, bool escape = true, bool multiline = false}); }
enum KeyStyle { none, colon, equals }
```
