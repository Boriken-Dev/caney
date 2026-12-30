import 'dart:async';
import 'dart:convert';

import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:caney_forms/caney_forms.dart';
import 'package:material_ui/material_ui.dart';

/// Which general settings the editor draws.
const _fields = {
  'names': {
    'type': 'boolean',
    'title': 'Names in the narrow rail',
    'description': 'Each section has its name under its icon.',
    'default': false,
  },
  'person': {
    'type': 'string',
    'title': 'Your name',
    'description': 'Stands in for a text of the app. Nothing reads it yet.',
    'maxLength': 40,
  },
};
const _schema = {'type': 'object', 'properties': _fields};

/// What the person chose for the whole app.
class Settings extends ChangeNotifier {
  Settings(this._store) {
    _read(_store.readNow());
  }

  final SyncLayoutStore _store;
  String? _text;
  Map<String, Object?> _kept = {};
  Future<void> _writing = Future<void>.value();
  bool _closed = false;

  AppearanceChoice get appearance => AppearanceChoice.fromMap(
    _kept['appearance'] as Map<String, Object?>? ?? const {},
  );

  Future<void> keepAppearance(AppearanceChoice to) =>
      _keep({'appearance': to.toMap()});

  bool get names => _kept['names'] == true;

  Map<String, String> get keys =>
      _kept['keys'] as Map<String, String>? ?? const {};
  set keys(Map<String, String> to) => unawaited(_keep({'keys': to}));

  FormModel draft() => FormModel(
    schema: _schema,
    value: {for (final name in _fields.keys) name: ?_kept[name]},
  );

  Future<Map<String, String>> saveForm(FormModel draft) async {
    final values = draft.value();
    await _write({
      for (final name in draft.schema.memberKeys) name: values[name],
    });
    return const {};
  }

  void _read(String? text) {
    _text = text;
    try {
      final kept = jsonDecode(text ?? '{}') as Map<String, Object?>;
      kept['keys'] = Map<String, String>.from(kept['keys'] as Map? ?? const {});
      kept['appearance'] = Map<String, Object?>.from(
        kept['appearance'] as Map? ?? const {},
      );
      _kept = kept;
    } on Object {
      debugPrint('The settings could not be read.');
    }
  }

  /// Takes what the store has now, where another tab has changed it.
  void take() {
    final text = _store.readNow();
    if (text == _text) return;
    _read(text);
    notifyListeners();
  }

  Future<void> _keep(Map<String, Object?> changes) async {
    try {
      await _write(changes);
    } on Object {
      debugPrint('The settings could not be kept.');
    }
  }

  Future<void> _write(Map<String, Object?> changes) {
    final writing = _writing.then((_) async {
      final next = {..._kept, ...changes};
      final text = jsonEncode(next);
      await _store.write(text);
      _text = text;
      _kept = next;
      if (!_closed) notifyListeners();
    });
    _writing = writing.then<void>((_) {}, onError: (Object _) {});
    return writing;
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }

  /// `Mod` is Cmd on a Mac and Ctrl elsewhere.
  ShortcutTable get shortcuts => ShortcutTable(const [
    ShortcutSpec(id: 'find', what: 'Find a command', keys: 'Mod+K'),
    ShortcutSpec(id: 'rail', what: 'Fold the sections', keys: 'Mod+B'),
    ShortcutSpec(id: 'settings', what: 'Open the settings', keys: 'Mod+,'),
  ], overrides: keys);
}

class SettingsPage extends StatelessWidget {
  const SettingsPage(this.settings, this.appearance, {super.key});

  final Settings settings;
  final Appearance appearance;

  Future<void> _edit(BuildContext context) async {
    final draft = settings.draft();
    try {
      await showCaneyFormDialog(
        context,
        title: 'General settings',
        model: draft,
        onSave: settings.saveForm,
      );
    } finally {
      draft.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      AppearanceSettings(appearance: appearance),
      const SizedBox(height: 24),
      SettingsGroup(
        children: [
          SettingsRow(
            title: 'General settings',
            onTap: () => unawaited(_edit(context)),
          ),
        ],
      ),
      const SizedBox(height: 24),
      ListenableBuilder(
        listenable: settings,
        builder: (context, _) => ShortcutSettings(
          title: 'Shortcuts',
          table: settings.shortcuts,
          onChanged: (to) => settings.keys = to,
        ),
      ),
    ],
  );
}
