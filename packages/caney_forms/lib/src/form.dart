import 'dart:async';

import 'package:caney/appearance.dart';
import 'package:caney/secret.dart' as secrets;
import 'package:caney/shell.dart';
import 'package:guatiao_flutter/guatiao_flutter.dart';
import 'package:material_ui/material_ui.dart';

import 'dialog.dart';
import 'paths.dart';
import 'words.dart';

/// Saves a checked draft. Return an empty map on success, field paths for
/// refusals, and the empty path for a message about the whole form.
typedef FormSave = FutureOr<Map<String, String>> Function(FormModel model);

/// A form in the app's theme and language. Place it in a scrollable, on the
/// route that should handle Back and Escape.
class CaneyForm extends StatefulWidget {
  const CaneyForm({
    super.key,
    required this.model,
    this.onSave,
    this.placeholder,
    this.folders = const [],
    this.localPathPickers = true,
    this.choicesFor,
  }) : _title = null;

  const CaneyForm._dialog(
    String this._title, {
    required super.key,
    required this.model,
    required this.onSave,
    required this.placeholder,
    required this.folders,
    required this.localPathPickers,
    required this.choicesFor,
  });

  /// The caller owns this draft and disposes it after the view leaves.
  final FormModel model;

  /// Show Save and guard route dismissal. Omit for an app that keeps edits
  /// as they are made.
  final FormSave? onSave;

  /// A stored value that stands for a held secret, if the server uses one.
  final String? placeholder;

  /// Folders the app offers instead of a system folder chooser.
  final List<String> folders;

  /// Turn off system path choosers for forms about another computer.
  final bool localPathPickers;

  /// Choices supplied by the app for a field.
  final ChoicesFor? choicesFor;

  final String? _title;

  @override
  State<CaneyForm> createState() => _CaneyFormState();
}

/// Edits [model] in a shell dialog. Completes with true after saving and null
/// on dismissal. The caller owns the draft. Use a fresh draft for each opening.
Future<bool?> showCaneyFormDialog(
  BuildContext context, {
  required String title,
  required FormModel model,
  required FormSave onSave,
  String? placeholder,
  List<String> folders = const [],
  bool localPathPickers = true,
  ChoicesFor? choicesFor,
}) {
  final form = GlobalKey<_CaneyFormState>();
  // ShellDialog handles Escape and the sheet handle as well as Back.
  return formDialog<bool>(
    context,
    dismissible: (_) {
      unawaited(form.currentState?._leave());
      return false;
    },
    builder: (_) => CaneyForm._dialog(
      title,
      key: form,
      model: model,
      onSave: onSave,
      placeholder: placeholder,
      folders: folders,
      localPathPickers: localPathPickers,
      choicesFor: choicesFor,
    ),
  );
}

class _CaneyFormState extends State<CaneyForm> {
  final _focus = FormFocusController();
  AppWords? _spoken;
  bool _wordsQueued = false;
  bool _settingWords = false;
  int _changes = 0;
  int _saved = 0;
  bool _saving = false;
  bool _asking = false;
  bool _picking = false;
  Map<String, String> _problems = const {};

  @override
  void initState() {
    super.initState();
    widget.model.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _queueWords();
  }

  @override
  void didUpdateWidget(CaneyForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.model, widget.model)) {
      oldWidget.model.removeListener(_changed);
      widget.model.addListener(_changed);
      _changes = _saved = 0;
      _saving = false;
      _problems = const {};
      _queueWords();
    }
  }

  void _queueWords() {
    _spoken = context.words;
    if (_wordsQueued) return;
    _wordsQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _wordsQueued = false;
      if (!mounted) return;
      final current = widget.model.words;
      if (current is HostedWords && identical(current.app, _spoken)) return;
      _settingWords = true;
      try {
        widget.model.words = HostedWords(
          _spoken!,
          current is HostedWords ? current.schemaWords : current,
        );
      } finally {
        _settingWords = false;
      }
    });
  }

  void _changed() {
    if (_settingWords) return;
    _changes++;
    if (_problems.isNotEmpty) setState(() => _problems = const {});
  }

  @override
  void dispose() {
    widget.model.removeListener(_changed);
    super.dispose();
  }

  Future<void> _leave() async {
    if (_asking || _saving || ModalRoute.of(context)?.isCurrent != true) return;
    final model = widget.model;
    final words = formWords(context);
    final navigator = Navigator.of(context);
    if (!navigator.canPop()) return;
    // An add box can hold a draft while its text is still outside the value.
    final pending = model.commitPendingEntries();
    if (_changes == _saved && pending.isEmpty) {
      navigator.pop();
      return;
    }
    _asking = true;
    final discard = await formDialog<bool>(
      context,
      builder: (context) {
        final look = LookTokens.of(context);
        return ShellDialog(
          title: words('form.discardTitle'),
          body: Text(words('form.discardBody')),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(words('form.keepEditing')),
            ),
            HeldBack(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: look.danger,
                  foregroundColor: look.bg,
                ),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(words('form.discard')),
              ),
            ),
          ],
        );
      },
    );
    _asking = false;
    if (discard == true &&
        mounted &&
        identical(model, widget.model) &&
        ModalRoute.of(context)?.isCurrent == true) {
      navigator.pop();
    }
  }

  Future<void> _save() async {
    if (_saving || _asking) return;
    final model = widget.model;
    final pending = model.commitPendingEntries();
    final checked = model.check(placeholder: widget.placeholder);
    if (checked.isNotEmpty || pending.isNotEmpty) {
      final shown = {
        for (final MapEntry(:key, :value) in checked.entries)
          if (!pending.containsKey(key)) key: value,
      };
      setState(() => _problems = shown);
      await _focusFirst([...shown.keys, ...pending.keys]);
      return;
    }

    final revision = _changes;
    setState(() {
      _saving = true;
      _problems = const {};
    });
    Map<String, String> problems;
    try {
      problems = Map.of(await widget.onSave!(model));
    } on Exception {
      if (!mounted || !identical(model, widget.model)) return;
      problems = {'': formWords(context)('form.saveRefused')};
    }
    if (!mounted || !identical(model, widget.model)) return;
    setState(() {
      _saving = false;
      if (_changes == revision) {
        _problems = problems;
        if (problems.isEmpty) _saved = revision;
      }
    });
    if (_changes != revision) return;
    if (problems.isEmpty &&
        widget._title != null &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(true);
    } else {
      await _focusFirst(problems.keys);
    }
  }

  Future<void> _focusFirst(Iterable<String> paths) async {
    final shown = _problems;
    for (final path in paths.where((path) => path.isNotEmpty)) {
      if (await _focus.focusField(path)) return;
      if (!mounted || !identical(_problems, shown)) return;
    }
  }

  Future<bool> _copySecret(BuildContext field, String text) async {
    final answer = await secrets.copySecret(field, () async => text);
    if (answer is secrets.SecretCopied) return true;
    if (field.mounted) {
      final words = formWords(field);
      if (ShellNotices.maybeOf(field) case final notices?) {
        notices.show(words('form.copyRefused'), kind: NoticeKind.error);
      } else {
        unawaited(
          formDialog<void>(
            field,
            builder: (context) => ShellDialog(
              title: words('form.copyRefused'),
              body: const SizedBox.shrink(),
              actions: [
                TextButton(
                  autofocus: true,
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(words('form.close')),
                ),
              ],
            ),
          ),
        );
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final words = formWords(context);
    final model = widget.model;
    final paths = PathPickers(
      folders: widget.folders,
      local: widget.localPathPickers,
      choicesFor: widget.choicesFor,
      refused: (path) {
        if (!mounted || !identical(model, widget.model)) return;
        setState(
          () => _problems = {
            ..._problems,
            path: formWords(context)('form.pickRefused'),
          },
        );
      },
    );
    final view = Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final problem in _problems.entries)
            if (problem.key.isEmpty || !_isShown(widget.model, problem.key))
              Padding(
                padding: EdgeInsets.only(bottom: LookTokens.of(context).gap),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    problem.value,
                    style: TextStyle(color: LookTokens.of(context).danger),
                  ),
                ),
              ),
          IntakeFormView(
            key: ObjectKey(widget.model),
            model: widget.model,
            enabled: !_saving,
            choicesFor: widget.choicesFor,
            copySecret: _copySecret,
            problems: _problems,
            focusController: _focus,
            onPickPath: paths.allNative
                ? (path, field, kind) async {
                    if (_picking) return null;
                    _picking = true;
                    final revision = _changes;
                    try {
                      final chosen = await paths.pick(context, path, kind);
                      return mounted &&
                              identical(model, widget.model) &&
                              revision == _changes
                          ? chosen
                          : null;
                    } finally {
                      _picking = false;
                    }
                  }
                : null,
            fieldBuilder: paths.allNative ? null : paths.field,
          ),
        ],
      ),
    );
    final save = FilledButton(
      onPressed: _saving ? null : _save,
      child: Text(words(_saving ? 'form.saving' : 'form.save')),
    );
    final Widget content;
    if (widget._title case final title?) {
      content = ShellDialog(
        title: title,
        body: view,
        actions: [
          TextButton(
            onPressed: _saving ? null : _leave,
            child: Text(words('form.close')),
          ),
          save,
        ],
      );
    } else {
      content = FirstFocus(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            view,
            if (widget.onSave != null)
              Padding(
                padding: EdgeInsets.only(top: LookTokens.of(context).gap),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: save,
                ),
              ),
          ],
        ),
      );
    }

    final themed = Theme(data: _formTheme(context), child: content);
    if (widget._title != null || widget.onSave == null) return themed;
    final canPopRoute = Navigator.maybeOf(context)?.canPop() ?? false;
    return PopScope<Object?>(
      canPop: !canPopRoute,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_leave());
      },
      child: EscapeLeaves(child: themed),
    );
  }
}

bool _isShown(FormModel model, String path) {
  if (path.isEmpty || model.field(path) == null) return false;
  var owner = '';
  var i = 0;
  while (i < path.length) {
    if (path[i] == '.') {
      i++;
      continue;
    }
    if (path[i] == '[') {
      final end = _closingBracket(path, i);
      if (end < 0) return false;
      final segment = path.substring(i, end + 1);
      final inner = path.substring(i + 1, end);
      final ownerSchema = owner.isEmpty ? model.schema : model.field(owner);
      if (ownerSchema != null && ownerSchema.hasMembers) {
        final key =
            inner.length >= 2 && inner.startsWith('"') && inner.endsWith('"')
            ? inner
                  .substring(1, inner.length - 1)
                  .replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!)
            : inner;
        if (!model.isVisible(owner, key)) return false;
      }
      owner = '$owner$segment';
      i = end + 1;
    } else {
      var end = i;
      while (end < path.length && path[end] != '.' && path[end] != '[') {
        end++;
      }
      final key = path.substring(i, end);
      if (!model.isVisible(owner, key)) return false;
      owner = owner.isEmpty ? key : '$owner.$key';
      i = end;
    }
  }
  return true;
}

int _closingBracket(String path, int start) {
  var quoted = false;
  for (var i = start + 1; i < path.length; i++) {
    final c = path[i];
    if (c == r'\' && quoted) {
      i++;
      continue;
    }
    if (c == '"') {
      quoted = !quoted;
    } else if (c == ']' && !quoted) {
      return i;
    }
  }
  return -1;
}

ThemeData _formTheme(BuildContext context) {
  final theme = Theme.of(context);
  final look = LookTokens.of(context);
  final input = theme.inputDecorationTheme;
  OutlineInputBorder edge(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(look.controlRadius),
        borderSide: BorderSide(color: color, width: width),
      );
  return theme.copyWith(
    visualDensity: look.density,
    textTheme: theme.textTheme.apply(
      bodyColor: look.text,
      displayColor: look.text,
    ),
    colorScheme: theme.colorScheme.copyWith(
      primary: look.accent,
      onPrimary: look.onAccent,
      onSurface: look.text,
      onSurfaceVariant: look.muted,
      error: look.danger,
      outline: look.border,
      outlineVariant: look.border,
      surface: look.surface,
      surfaceContainerHigh: look.raised,
      surfaceContainerHighest: look.raised,
    ),
    inputDecorationTheme: input.copyWith(
      filled: true,
      fillColor: look.raised,
      isDense: look.density.vertical < 0,
      border: edge(look.border),
      enabledBorder: edge(look.border),
      disabledBorder: edge(look.border),
      focusedBorder: edge(look.focus, ShellReach.of(context).ring),
      errorBorder: edge(look.danger),
      focusedErrorBorder: edge(look.danger, ShellReach.of(context).ring),
    ),
  );
}
