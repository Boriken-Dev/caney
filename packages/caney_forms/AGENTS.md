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
  dispose the draft then. Save first commits unfinished add boxes and checks the form.
  With stored secret placeholders, pass the placeholder to the host and also
  when reading the model in your save function.
- A save reads the draft and returns an empty map on success or paths to
  messages on refusal.
  The form goes to the first field it can show, in the map's order.
  Use the empty path for a whole-form message; a path that names a hidden or
  unknown field is shown at the top of the form too. Use paths in guatiao's
  syntax. If a reason names a field in prose, `model.fieldNamedIn(reason)` can
  identify the path.
- Back and Escape ask once before leaving a draft that has been edited, with
  focus on keeping and the discard button held back in the look's danger colour.
  A dialog also asks on Close, outside press and sheet dismissal. A save
  in progress keeps the editor open. The app owns any navigation that
  replaces the editor without asking its route to pop.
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
  caney choosers. Android with pointer steering offers file and folder
  choosers. iOS offers a file chooser. The browser and Android with remote
  steering offer no system path chooser. An app can give `folders` to show
  a list of paths in a shell dialog, including on those systems. Set
  `localPathPickers: false` for paths on another computer. Typing stays
  available. A refusal says so at the field. Cancellation stays quiet.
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
