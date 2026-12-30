import 'dart:async';

import 'package:caney/appearance.dart';
import 'package:caney/secret.dart' as secrets;
import 'package:caney/shell.dart';
import 'package:caney/windows.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:guatiao_flutter/guatiao_flutter.dart';
import 'package:material_ui/material_ui.dart';

import 'paths.dart';
import 'words.dart';

/// Saves a checked draft. Return an empty map on success, field paths for
/// refusals, and the empty path for a message about the whole form.
typedef FormSave = FutureOr<Map<String, String>> Function(FormModel model);

// The drafts with changes nobody saved, kept with the model: a form built
// again still knows.
final _unsaved = Expando<bool>();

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
}) async {
  final form = GlobalKey<_CaneyFormState>();
  Future<Object?>? left;
  final saved = await showShellDialog<bool>(
    context,
    selectableText: false,
    dismissible: (_) {
      unawaited(form.currentState?._leave());
      return false;
    },
    builder: (context) {
      left ??= ModalRoute.of(context)?.completed;
      return CaneyForm._dialog(
        title,
        key: form,
        model: model,
        onSave: onSave,
        placeholder: placeholder,
        folders: folders,
        localPathPickers: localPathPickers,
        choicesFor: choicesFor,
      );
    },
  );
  // The caller may dispose its draft as soon as this returns.
  await left;
  return saved;
}

class _CaneyFormState extends State<CaneyForm>
    with AutomaticKeepAliveClientMixin
    implements PopEntry<Object?> {
  static final _built = <_CaneyFormState>{};

  final _focus = FormFocusController();
  final _message = FocusNode(debugLabel: 'form message', skipTraversal: true);
  late final _canPop = _CanPop(() => _blocksLeaving);
  ModalRoute<Object?>? _route;
  AppWords? _spoken;
  bool _worded = false;
  bool _wordsQueued = false;
  bool _settingWords = false;
  bool _saving = false;
  bool _asking = false;
  bool _letGo = false;
  bool _picking = false;
  Map<String, String> _problems = const {};

  /// Changes nobody saved, or a save not answered yet.
  bool get _toLose =>
      widget.onSave != null && (_saving || (_unsaved[widget.model] ?? false));

  // The first route has nothing to go back to: Back is the system's there.
  bool get _blocksLeaving => _route?.isFirst == false && _toLose && !_letGo;

  @override
  bool get wantKeepAlive => _toLose;

  @override
  ValueListenable<bool> get canPopNotifier => _canPop;

  @override
  void onPopInvoked(bool didPop) {}

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (!didPop && _blocksLeaving) unawaited(_leave());
  }

  @override
  void initState() {
    super.initState();
    _built.add(this);
    widget.model.addListener(_edited);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A dialog's route asks `showCaneyFormDialog` about each dismissal itself.
    final route = widget._title == null ? ModalRoute.of(context) : null;
    if (route != _route) {
      _route?.unregisterPopEntry(this);
      _route = route?..registerPopEntry(this);
    }
    _queueWords();
  }

  @override
  void didUpdateWidget(CaneyForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.model, widget.model)) {
      oldWidget.model.removeListener(_edited);
      widget.model.addListener(_edited);
      _saving = false;
      _problems = const {};
      _worded = false;
      _queueWords();
    }
    _stateChanged();
  }

  @override
  void dispose() {
    widget.model.removeListener(_edited);
    _built.remove(this);
    _route?.unregisterPopEntry(this);
    _canPop.dispose();
    _message.dispose();
    super.dispose();
  }

  bool get _hosted {
    final words = widget.model.words;
    return words is HostedWords && identical(words.app, _spoken);
  }

  // The model tells its listeners of new words, so not while one is building.
  void _queueWords() {
    _spoken = context.words;
    _worded = _worded || _hosted;
    if (_wordsQueued) return;
    _wordsQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _wordsQueued = false;
      if (!mounted) return;
      if (!_hosted) {
        final current = widget.model.words;
        _settingWords = true;
        try {
          widget.model.words = HostedWords(
            _spoken!,
            current is HostedWords ? current.schemaWords : current,
          );
        } finally {
          _settingWords = false;
        }
      }
      if (!_worded) setState(() => _worded = true);
    });
  }

  void _stateChanged() {
    updateKeepAlive();
    _canPop.changed();
  }

  void _edited() {
    if (_settingWords) return;
    _unsaved[widget.model] = true;
    _stateChanged();
    if (_problems.isNotEmpty) setState(() => _problems = const {});
  }

  Future<bool> _ask(BuildContext context) async {
    final words = formWords(context);
    _asking = true;
    try {
      return await confirmRemoval(
        context,
        title: words('form.discardTitle'),
        body: words('form.discardBody'),
        action: words('form.discard'),
        keep: words('form.keepEditing'),
      );
    } finally {
      _asking = false;
    }
  }

  /// The person's way out, which asks before changes are lost.
  Future<void> _leave() async {
    final route = ModalRoute.of(context);
    if (_asking || _saving || route == null || !route.isCurrent) return;
    final model = widget.model;
    final navigator = Navigator.of(context);
    if (_toLose) {
      final discard = await _ask(context);
      if (!discard || !mounted || !route.isCurrent) return;
      if (!identical(model, widget.model)) return;
    }
    if (widget._title != null) return navigator.pop();
    // One answer is for every form of the page. Whatever else guards the page
    // is still asked.
    final answered = [
      for (final form in _built)
        if (form._route == route && !form._saving) form,
    ];
    for (final form in answered) {
      form._letGo = true;
    }
    await navigator.maybePop();
    for (final form in answered) {
      form._letGo = false;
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
      await _show([...shown.keys, ...pending.keys]);
      return;
    }

    setState(() {
      _saving = true;
      _problems = const {};
    });
    _stateChanged();
    Map<String, String> problems;
    try {
      problems = Map.of(await widget.onSave!(model));
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'caney_forms',
          context: ErrorDescription('while saving a form'),
        ),
      );
      problems = {'': mounted ? formWords(context)('form.saveRefused') : ''};
    }
    if (problems.isEmpty) _unsaved[model] = null;
    if (!mounted || !identical(model, widget.model)) return;
    setState(() {
      _saving = false;
      _problems = problems;
    });
    _stateChanged();
    if (problems.isNotEmpty) return _show(problems.keys);
    if (widget._title == null) return _saySaved();
    final route = ModalRoute.of(context)!;
    // The app may have put a page over the dialog while saving.
    if (route.isCurrent) {
      Navigator.of(context).pop(true);
    } else if (route.isActive) {
      Navigator.of(context).removeRoute(route, true);
    }
  }

  /// Goes to a refusal: the message above the fields when it is about the
  /// whole form, else the first field there is.
  Future<void> _show(Iterable<String> paths) async {
    final shown = _problems;
    if (!paths.contains('')) {
      for (final path in paths) {
        if (await _focus.focusField(path)) return;
        if (!mounted || !identical(_problems, shown)) return;
      }
    }
    await WidgetsBinding.instance.endOfFrame;
    final message = _message.context;
    if (message == null || !message.mounted) return;
    _message.requestFocus();
    await Scrollable.ensureVisible(message, alignment: .5);
  }

  void _saySaved() {
    final said = formWords(context)('form.saved');
    if (ShellNotices.maybeOf(context) case final notices?) {
      notices.show(said, kind: NoticeKind.success, replace: true);
    } else {
      unawaited(
        SemanticsService.sendAnnouncement(
          View.of(context),
          said,
          Directionality.of(context),
        ),
      );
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
          showShellDialog<void>(
            field,
            selectableText: false,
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
    super.build(context);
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
    final above = [
      for (final MapEntry(:key, :value) in _problems.entries)
        if (key.isEmpty || !_isShown(model, key)) value,
    ];
    final view = Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (above.isNotEmpty) _Messages(above, _message),
          IntakeFormView(
            key: ObjectKey(model),
            model: model,
            enabled: !_saving,
            choicesFor: widget.choicesFor,
            copySecret: _copySecret,
            problems: _problems,
            focusController: _focus,
            onSubmitted: widget._title == null
                ? null
                : (_) => unawaited(_save()),
            onPickPath: paths.allNative
                ? (path, field, kind) async {
                    if (_picking) return null;
                    _picking = true;
                    final text = model.text(path);
                    try {
                      final chosen = await paths.pick(context, path, kind);
                      return mounted &&
                              identical(model, widget.model) &&
                              model.text(path) == text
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
    Widget content;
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
      if (widget.onSave != null) content = EscapeLeaves(child: content);
    }
    return CloseGuard(
      holds: () => _toLose,
      ask: (context) async => !_saving && !_asking && await _ask(context),
      // Not seen until the model has the person's words, a frame after the first.
      child: Visibility(
        visible: _worded,
        maintainState: true,
        maintainAnimation: true,
        maintainSize: true,
        maintainFocusability: true,
        child: content,
      ),
    );
  }
}

/// Whether one form lets its route be popped, worked out when asked.
class _CanPop extends ChangeNotifier implements ValueListenable<bool> {
  _CanPop(this._blocks);

  final bool Function() _blocks;

  @override
  bool get value => !_blocks();

  void changed() => notifyListeners();
}

/// What is said above the fields: read out as it comes, and gone to after a
/// save.
class _Messages extends StatelessWidget {
  const _Messages(this.texts, this.node);

  final List<String> texts;
  final FocusNode node;

  @override
  Widget build(BuildContext context) {
    final look = LookTokens.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: look.gap),
      child: Focus(
        focusNode: node,
        includeSemantics: false,
        child: Builder(
          builder: (context) {
            final focused = Focus.of(context).hasFocus;
            return Semantics(
              container: true,
              liveRegion: true,
              focusable: true,
              focused: focused,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  border: Border.all(
                    color: focused ? look.focus : Colors.transparent,
                    width: ShellReach.of(context).ring,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final text in texts)
                        Text(text, style: TextStyle(color: look.danger)),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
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

