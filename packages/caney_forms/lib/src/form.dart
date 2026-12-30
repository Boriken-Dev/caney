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
    this.proposePath,
    this.proposeAgain,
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
    required this.proposePath,
    required this.proposeAgain,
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

  /// The path the app proposes for a path field.
  final ProposePath? proposePath;

  /// Tells that what [proposePath] goes by has changed outside the draft.
  final Listenable? proposeAgain;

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
  ProposePath? proposePath,
  Listenable? proposeAgain,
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
        proposePath: proposePath,
        proposeAgain: proposeAgain,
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
  final _top = GlobalKey();
  final _pathFields = <PathFieldState>{};
  // The path fields a system chooser gave nothing for, with what each held.
  final _noPath = <String, String?>{};
  // By path: what the app proposes, and what has to be typed.
  Map<String, String> _offered = const {};
  Set<String> _toType = const {};
  bool _lookQueued = false;
  late final _canPop = _CanPop(() => _blocksLeaving);
  ModalRoute<Object?>? _route;
  AppWords? _spoken;
  bool _worded = false;
  bool _wordsQueued = false;
  bool _saving = false;
  bool _asking = false;
  bool _letGo = false;
  bool _picking = false;
  // The refusals of one judgement: one map until the next, as guatiao's view
  // takes another instance for another judgement. Never written into.
  Map<String, String> _problems = const {};

  /// Changes nobody saved, an entry not added yet, or a save not answered.
  bool get _toLose =>
      widget.onSave != null &&
      (_saving ||
          widget.model.isChanged ||
          widget.model.pendingEntries.isNotEmpty);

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
    widget.model.addListener(_changed);
    widget.proposeAgain?.addListener(_queueLook);
    // Typing in an add box tells nobody, and it has to be kept from the moment
    // the focus moves on.
    FocusManager.instance.addListener(_stateChanged);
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
      oldWidget.model.removeListener(_changed);
      widget.model.addListener(_changed);
      _saving = false;
      _problems = const {};
      _noPath.clear();
      _worded = false;
      _queueWords();
    }
    if (oldWidget.proposeAgain != widget.proposeAgain) {
      oldWidget.proposeAgain?.removeListener(_queueLook);
      widget.proposeAgain?.addListener(_queueLook);
      _queueLook();
    }
    if ((oldWidget.proposePath == null) != (widget.proposePath == null) ||
        oldWidget.localPathPickers != widget.localPathPickers ||
        !listEquals(oldWidget.folders, widget.folders)) {
      _queueLook();
    }
    _stateChanged();
  }

  @override
  void dispose() {
    widget.model.removeListener(_changed);
    widget.proposeAgain?.removeListener(_queueLook);
    FocusManager.instance.removeListener(_stateChanged);
    _built.remove(this);
    _route?.unregisterPopEntry(this);
    _canPop.dispose();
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
        widget.model.words = HostedWords(
          _spoken!,
          current is HostedWords ? current.schemaWords : current,
        );
      }
      if (!_worded) setState(() => _worded = true);
    });
  }

  void _stateChanged() {
    updateKeepAlive();
    _canPop.changed();
  }

  void _changed() {
    _stateChanged();
    _queueLook();
  }

  // After the frame: the app may tell during a build.
  void _queueLook() {
    if (_lookQueued) return;
    _lookQueued = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _lookQueued = false;
        if (mounted) _look();
      })
      ..ensureVisualUpdate();
  }

  PathPickers _pickers(FormModel model) => PathPickers(
    folders: widget.folders,
    local: widget.localPathPickers,
    refused: (path) {
      if (!mounted || !identical(model, widget.model)) return;
      setState(() => _noPath[path] = model.text(path));
      _announce(formWords(context)('form.pickRefused'));
    },
  );

  /// Asks the app for its proposals, writes those of the fields that follow
  /// them, and finds the fields that have to be typed.
  void _look() {
    final model = widget.model;
    final pickers = _pickers(model);
    final ask = _saving ? null : widget.proposePath;
    final offered = <String, String>{};
    final toType = <String>{};
    Object? draft;
    for (final field in _pathFields.toList()) {
      final slot = field.widget.slot;
      final path = slot.path;
      if (ask != null) {
        final follows = followed[model] ??= {};
        final now = model.text(path) ?? '';
        if (follows[path] case final held? when held != now) {
          follows[path] = null;
        } else if (!follows.containsKey(path) &&
            slot.required &&
            !model.holds(path)) {
          follows[path] = now;
        }
        final proposal = ask(
          path,
          draft ??= model.value(placeholder: widget.placeholder),
        );
        if (proposal != null && proposal.isNotEmpty) {
          offered[path] = proposal;
          // Never under the person's hands.
          if (follows[path] != null &&
              proposal != now &&
              !field.node.hasFocus) {
            follows[path] = proposal;
            draft = null;
            // The app's writing, not the person's.
            model
              ..setValue(path, proposal)
              ..settle(path);
          }
        }
      } else if (_offered[path] case final kept?) {
        offered[path] = kept;
      }
      if (!pickers.offers(slot.widget, offered[path])) toType.add(path);
    }
    if (mapEquals(offered, _offered) && setEquals(toType, _toType)) return;
    setState(() {
      _offered = offered;
      _toType = toType;
    });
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
      final paths = [...shown.keys, ...pending.keys];
      setState(() => _problems = shown);
      await _show(paths);
      return;
    }

    setState(() {
      _saving = true;
      _problems = const {};
      _noPath.clear();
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
    // The app may have disposed the draft of a form that is gone.
    if (!mounted || !identical(model, widget.model)) return;
    if (problems.isEmpty) {
      // What is saved no longer follows a name.
      followed[model] = null;
      model.settle();
    }
    setState(() {
      _saving = false;
      _problems = problems;
    });
    _changed();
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

  /// Goes to a refusal: the first field there is, else the top of the form,
  /// where the view says what has no field, the whole form's first.
  Future<void> _show(Iterable<String> paths) async {
    final shown = _problems;
    if (!paths.contains('')) {
      for (final path in paths) {
        if (await _focus.focusField(path)) return;
        if (!mounted || !identical(_problems, shown)) return;
      }
    }
    await WidgetsBinding.instance.endOfFrame;
    final top = _top.currentContext;
    if (top != null && top.mounted) await Scrollable.ensureVisible(top);
  }

  void _saySaved() {
    final said = formWords(context)('form.saved');
    if (ShellNotices.maybeOf(context) case final notices?) {
      notices.show(said, kind: NoticeKind.success, replace: true);
    } else {
      _announce(said);
    }
  }

  void _announce(String said) => unawaited(
    SemanticsService.sendAnnouncement(
      View.of(context),
      said,
      Directionality.of(context),
    ),
  );

  /// The form's own button for a path field, where no system chooser gives a
  /// path; null where the field has to be typed.
  Widget? _button(FormFieldSlot slot, PathPickers pickers) {
    final path = slot.path;
    final proposal = _offered[path];
    final folders = slot.widget == 'folder' && widget.folders.isNotEmpty;
    if (!folders && proposal == null) return null;
    final words = formWords(context);
    return IconButton(
      key: Key('form-pick-$path'),
      tooltip: words(
        folders
            ? 'form.chooseFolder'
            : slot.widget == 'new_file' && widget.folders.isNotEmpty
            ? 'form.chooseNewFile'
            : 'form.useProposed',
      ),
      onPressed: slot.enabled ? () => _take(slot, pickers, proposal) : null,
      icon: Icon(folders ? Icons.folder_open : Icons.auto_fix_high),
    );
  }

  Future<void> _take(
    FormFieldSlot slot,
    PathPickers pickers,
    String? proposal,
  ) async {
    if (_picking) return;
    _picking = true;
    final model = widget.model;
    final path = slot.path;
    final before = model.text(path);
    try {
      final chosen = await pickers.offered(context, slot.widget, proposal);
      if (chosen == null ||
          !mounted ||
          !identical(model, widget.model) ||
          model.text(path) != before) {
        return;
      }
      // The proposal taken again is followed again; a folder chosen is not.
      if (followed[model] case final follows?) {
        follows[path] = chosen == proposal ? chosen : null;
      }
      model.setValue(path, chosen);
    } finally {
      _picking = false;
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
    final pickers = _pickers(model);
    final view = Material(
      key: _top,
      type: MaterialType.transparency,
      child: IntakeFormView(
        key: ObjectKey(model),
        model: model,
        enabled: !_saving,
        choicesFor: widget.choicesFor,
        copySecret: _copySecret,
        problems: _problems,
        notes: {
          for (final path in _toType) path: words('form.typePath'),
          for (final MapEntry(:key, :value) in _noPath.entries)
            if (model.text(key) == value) key: words('form.pickRefused'),
        },
        focusController: _focus,
        onSubmitted: widget._title == null ? null : (_) => unawaited(_save()),
        onPickPath: pickers.system
            ? (path, field, kind) async {
                if (_picking) return null;
                _picking = true;
                final text = model.text(path);
                try {
                  final chosen = await pickers.pick(
                    context,
                    path,
                    kind,
                    name: fileName(_offered[path]) ?? fileName(text),
                  );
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
        fieldBuilder: (context, slot, standard) =>
            isPathField(slot, widget.choicesFor)
            ? PathField(
                slot: slot,
                shown: _pathFields,
                look: _queueLook,
                button: pickers.system ? null : _button(slot, pickers),
                child: standard,
              )
            : standard,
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
