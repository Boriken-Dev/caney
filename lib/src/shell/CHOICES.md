# A line of choices that scrolls sideways

`package:caney/shell.dart` (also in `caney.dart`).

```dart
class ChoiceStrip<T> extends StatefulWidget {
  const ChoiceStrip({required String label, required List<SegmentOption<T>> options,
      required T? selected, required ValueChanged<T>? onChanged});
}
```

- Give the strip a width to scroll within. It takes the width it needs when the choices fit.
- Give each `SegmentOption` a distinct value. Its `label` is shown. Its `icon` and `tooltip` are optional.
- The chosen button uses the accent colour. Null or a value outside the list leaves none chosen.
  Pressing the chosen button calls nothing. An option with `enabled: false` stays in the line but cannot be pressed.
  Null `onChanged` disables every choice. The line can still scroll.
- Drag with a finger or mouse, turn the mouse wheel, or press a chevron at the end of the line.
  A wheel at the end can scroll the surrounding page. The chevrons show only where the line overflows.
- Tab or an arrow can enter on the chosen option. Left, Right, Home and End move through the enabled choices and bring them into view.
  OK or Enter chooses the focused one. Right to left mirrors the line and its chevrons.
- A screen reader hears the strip's `label`, the choice's label and position, and which one is chosen.
  `ShellWords.choicePosition`, `choiceScrollBack` and `choiceScrollForward` supply the strip's words.
