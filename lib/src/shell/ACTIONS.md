# What a person does with one press

`package:caney/shell.dart` (also in `caney.dart`). Words are `ShellWords`' (`copy`, `copied`, `notCopied`, `copyRefused`,
`closeDialog`).

## Copy and say so

```dart
CopyButton(String text, {String? tooltip, String? label, IconData icon = Icons.copy, FocusNode? focusNode,
    bool autofocus = false, ValueChanged<bool>? onCopied});
CopyableText(String text, {String? tooltip, TextStyle? style});
Future<bool> copyAndSay(BuildContext context, String text, {String? done});   // true: it is on the clipboard
```

```dart
CopyButton(code, tooltip: 'Copy the code')             // over a block of code: the icon alone, the size of a ToolButton
CopyButton(report, label: 'Copy the report')           // with words, which are `Copied` for a moment
CopyableText(invitation, tooltip: 'Copy the invitation')                     // the value and its button
ShellMenuItem(label: 'Copy the address', onPressed: () => copyAndSay(context, address, done: 'Address copied'))
```

- **Nothing is awaited before the copy**, so it works in a browser, from the window that was pressed in. Call `copyAndSay` from
  the click or key itself.
- **It says so** where it was pressed: the button is a check for two seconds and a screen reader is told; `copyAndSay` shows a
  notice (`ShellNotices` above `context`, none without one) in the place of the one shown.
- **Refused**, the text stays on screen, selected, with the keys on it: in its place for `CopyableText`, with `copyRefused` under
  it; in a dialog for the other two, although the button or the menu has gone meanwhile. They need a `Navigator` above them.
  `onCopied` and the answer of `copyAndSay` say which it was.
- **Not for a secret.** A password, a key or a code goes by `copySecret` and `SecretText` ([SECRETS.md](../files/SECRETS.md)):
  marked private, cleared again, never shown by a refusal. What is copied here is in no notice and no log, and `done` names what
  was copied, never holds it.
