# Pull request for flutter/flutter

Not sent. Title and body below; the patch is `flutter-web-views.patch` in this folder.

## Title

`[web] Read keys, input types, selection and focus from the window a view's host element is in`

## Body

Relates to #197503.

A view can be added from JavaScript with `app.addView({hostElement})` to an element of another window's document, such as a
pop-up opened with `window.open`. It draws and takes the pointer there, but typing does not work as it does in the page's own
window, because several parts of the web engine read the window and document the engine started in instead of the view's own.

Measured with a view in a `window.open` pop-up in Chromium 156, driven through the DevTools protocol, with none of the page scripts that stand
in for the changes below. Typing, pasting and an IME composition work. What fails:

- Enter in a text field does not submit it (`maybeSendAction`): an `isA<T>()` check, which is `instanceof` against this window's
  constructor, and a `KeyboardEvent` made by the pop-up is not an instance of it.
- No `HardwareKeyboard` event, `Shortcuts` activation or Tab traversal: `KeyboardBinding` listens for `keydown` and `keyup` on
  `domWindow` only, and keys pressed in the pop-up never reach it.
- The caret does not follow the arrow keys: `selectionchange` is heard on `domDocument` only.

Read from the source, not measured: a browser that re-homes an adopted node's JavaScript wrapper into the pop-up's realm (Gecko is
believed to) makes `EditingState.fromDomElement` throw on every `input`, and `handleBlur` closes the text connection when the
opener's document lacks the focus, which it does while the pop-up has it.

### What changes

- `isDomObjectOf(value, interfaceName)` in `dom.dart`, which asks the browser's `toStringTag` and so holds for an object any
  window made. The `isA<DomKeyboardEvent>()`, `isA<DomCompositionEvent>()`, `isA<DomPointerEvent>()`,
  `isA<DomHTMLInputElement>()` and `isA<DomHTMLTextAreaElement>()` checks the text editing, keyboard, pointer and semantics code
  makes on values that can come from a pop-up use it.
- `KeyboardBinding.addWindow` / `removeWindow`: the engine listens for keys on the window of every registered view's host
  element, and `FlutterViewManager` registers each view's window and releases it with the view. One window shared by several
  views is released by the last.
- The text editing strategies hear `selectionchange` on, and ask `hasFocus`, `visibilityState` and `activeElement` of, the
  document of their editing element, which is the pop-up's when the view is.

### What does not change

- Frames still come from `domWindow.requestAnimationFrame`, which a hidden page stops, and the lifecycle state still follows
  `domDocument.visibilityState`. A pop-up over a minimised opener stops drawing.
- `ViewFocusBinding` still reads the opener's `document.activeElement`.
- The device pixel ratio of a view is still the opener's (`display.dart`).

These need a design for which window drives the engine and are not part of this change.

### Tests

`test/engine/dom_realm_test.dart` checks `isDomObjectOf` against an `iframe`, which has its own constructors as a pop-up does.

The change was written against the engine at 33d7f282aae (Flutter 3.51.0-1.0.pre-291). It applies to that tree
(`git apply --check`). It has not been compiled or run: building the web engine needs the engine toolchain, which the author did
not have. The test above has not been run either. The same behaviour runs as page-side scripts in a package with a browser test
(typing, composition, Enter, arrows, shortcuts, Tab and focus switching in a pop-up view, in Chromium), but the engine change
itself has no such run yet.

## Before sending

1. Apply to a flutter/flutter checkout at a recent `main`: `git apply --3way docs/upstream/flutter-web-views.patch`. The file
   paths are the engine's.
2. Build the web engine and run `felt test` for `dom_realm_test.dart`, `text_editing_test.dart`, `keyboard_converter_test.dart`
   and `view_focus_binding_test.dart`.
3. Run a page with a view in a pop-up (the package's browser test) against that engine with the key, selection and type shims
   switched off, and check the same items pass.
4. Open the pull request and link it from #197503.
