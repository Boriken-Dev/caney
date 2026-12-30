# caney_forms

Use `package:caney_forms/caney_forms.dart`. It draws a guatiao `FormModel` in
a caney app. The model owns the schema, the draft, the rules and the secrets.

```dart
CaneyForm(model: draft, onSave: save)
```

Put the widget in a scrollable. Give `onSave` to show Save and guard Back
and Escape on an editor route pushed over another page. Omit it for an app
that keeps edits as they happen.
The app owns the draft and disposes it after editing.

```dart
Future<bool?> showCaneyFormDialog(
  BuildContext context, {
  required String title,
  required FormModel model,
  required FormSave onSave,
  String? placeholder,
  List<String> folders = const [],
  bool localPathPickers = true,
  ChoicesFor? choicesFor,
});

typedef FormSave = FutureOr<Map<String, String>> Function(FormModel model);
```

- Start a dialog with a fresh draft. Its result is true after a save or null
  when closed. The result comes when the route has left, so the caller can
  dispose the draft then. Save first commits unfinished add boxes and checks
  the form. With stored secret placeholders, pass the placeholder to the host
  and also when reading the model in your save function. In a dialog, Enter in
  a one-line field saves; in a page it does not.
- A save reads the draft and returns an empty map on success or paths to
  messages on refusal. Use paths in guatiao's syntax, and the empty path for a
  message about the whole form. If a reason names a field in prose,
  `model.fieldNamedIn(reason)` can identify the path. Refusals are shown
  whatever happened to the draft meanwhile; what `onSave` itself changes in
  the draft counts as saved.
- The form goes to the first field it can show, in the map's order. A message
  about the whole form, or one that names a hidden or unknown field, is written
  above the fields, and is scrolled to, focused and read out.
- Whatever `onSave` throws, an `Error` too, ends the saving, shows
  `form.saveRefused` and goes to `FlutterError.reportError`.
- After a save a dialog closes. A page says `form.saved` once: as a notice of
  the `ShellNotices` in scope, else to a screen reader alone.
- A draft with edits nobody saved asks before it is left, by caney's
  `confirmRemoval`: on Back and Escape, and on closing its window
  (`CloseGuard`, in any window). A dialog also asks on Close, outside press
  and sheet dismissal. While a save is not answered, the editor and the window
  stay. The app owns any navigation that replaces the editor without asking
  its route to pop.
- One answer serves every form of a page, and any other `PopScope` of the
  route is still asked. On the app's first route Back is the system's and is
  not held.
- The edits are remembered with the model: a form built again still asks, and
  a changed form in a lazy list is kept alive while it is changed.
- Text left in an add box, not added yet, is not an edit: leaving drops it
  without a question.
- Fields follow `LookTokens`, including density and the control radius.
  They use guatiao's layout, controls, and screen reader labels.
  With `Steering.arrows`, focus starts on a control and text waits for OK.
  A dialog keeps its actions in view. In a page the actions follow the fields.
- Form words come from `AppWords`, with English and Spanish under the app's
  own `form.*` keys. Schema titles and help can be given through the model's
  `FormWords` metadata methods. The host sets the model's words after a
  frame. It keeps the draft, opened sections and focus across a language
  change. Use a model with one view at a time.
- On desktop, `file-path`, `new-file-path` and `folder-path` use the window's
  caney choosers. Android, iOS and the browser have no button for a system
  chooser: on Android and iOS what such a chooser gives is not a path to keep
  (a file's is a copy in the app's cache, and access to a folder is not kept).
  An app can give `folders` to show a list of folders in a shell dialog, on
  every system. Set `localPathPickers: false` for paths on another computer.
  Typing stays available. A refusal says so at the field. Cancellation stays
  quiet. A path chosen after the field's own text changed is dropped.
- Copy and cut from guatiao's secret controls use caney's `copySecret`,
  the same rule as `SecretField`. A system that refuses a private copy
  keeps the text in the field and says so through `ShellNotices` when one
  is in scope, else in a shell dialog. The platform caveats of guatiao's
  copy hook and caney's secret clipboard apply.
- A record can choose between a literal secret and a reference using
  guatiao's tagged `oneOf` with `x-variant-tag`. Mark the literal arm's
  member `x-sensitive` and describe the reference in its own arm. For
  example, a reference member can have `format: folder-path`. The app
  interprets the reference. A scalar secret string has no way to describe a
  separate provider and reference with the literal masked. That would
  need a schema and renderer contract in guatiao.

Use the same caney git URL and commit for both packages. For the full
dependency example and guatiao's loading requirements, see the README.
The form gallery is in `tool/gallery/forms`.
