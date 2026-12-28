// For tests of where the keys go, not of when the focus is marked (focus_mark_test.dart).
import 'package:material_ui/material_ui.dart';

/// As on a computer with a mouse: what has the focus is marked from the start, so the first key of a remote acts
/// rather than only marking it. A touch still takes the mark away.
void keysInUse() => FocusManager.instance.highlightStrategy =
    FocusHighlightStrategy.alwaysTraditional;
