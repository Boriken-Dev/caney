import 'package:caney/shell.dart';
import 'package:caney/window_files.dart';
import 'package:flutter/services.dart';
import 'package:guatiao_flutter/guatiao_flutter.dart';
import 'package:material_ui/material_ui.dart';

import 'words.dart';

/// The path the app proposes for the field at [path], from the draft as it is
/// now; null for none.
typedef ProposePath = String? Function(String path, Object? draft);

/// What each path field of a draft was given: what it holds while it follows
/// the app's proposal, or null once it is the person's. Kept with the model,
/// so a form built again knows.
final followed = Expando<Map<String, String?>>();

/// A one-line path field, which the form may add to.
bool isPathField(FormFieldSlot slot, ChoicesFor? choicesFor) =>
    const {'file', 'new_file', 'folder'}.contains(slot.widget) &&
    !slot.sensitive &&
    slot.schema.isText &&
    slot.schema.choices == null &&
    slot.schema.suggestions == null &&
    choicesFor?.call(slot) == null;

/// The name a save dialog can suggest for [path], or null.
String? fileName(String? path) {
  final name = path?.split(RegExp(r'[/\\]')).last;
  if (name == null || name == '.' || name == '..') return null;
  return name.isEmpty || name.contains(RegExp(r'[:\u0000-\u001f]'))
      ? null
      : name;
}

String _inFolder(String folder, String name) {
  final separator = folder.contains(r'\') && !folder.contains('/') ? r'\' : '/';
  return folder.endsWith(separator) ? '$folder$name' : '$folder$separator$name';
}

class PathPickers {
  const PathPickers({
    required this.folders,
    required this.local,
    required this.refused,
  });

  final List<String> folders;
  final bool local;
  final ValueChanged<String> refused;

  /// The system's choosers name a path the app may keep.
  bool get system => local && pickersGivePaths;

  /// Whether there is any way but typing to fill a [widget] field, with
  /// [proposal] the path the app proposes for it.
  bool offers(String? widget, String? proposal) =>
      system || proposal != null || (widget == 'folder' && folders.isNotEmpty);

  /// The system's chooser for a field, or the app's [folders] for a folder.
  Future<String?> pick(
    BuildContext context,
    String path,
    PathKind kind, {
    String? name,
  }) async {
    if (kind == PathKind.folder && folders.isNotEmpty) {
      return _listed(context, folders);
    }
    try {
      switch (kind) {
        case PathKind.file:
          switch (await pickFiles(context, multiple: false)) {
            case PickedFiles(files: [final file, ...]) when file.path != null:
              return file.path;
            case PickCancelled():
              return null;
            case PickRefused() || PickedFiles():
              break;
          }
        case PathKind.newFile:
          switch (await pickExistingOrNewFile(context, name: name)) {
            case PickedNewFile(:final path):
              return path;
            case NewFileCancelled():
              return null;
            case NewFileRefused():
              break;
          }
        case PathKind.folder:
          switch (await pickFolder(context)) {
            case PickedFolder(:final path):
              return path;
            case FolderCancelled():
              return null;
            case FolderRefused():
              break;
          }
      }
    } on PlatformException {
      // A native picker can be absent even on a system that supports one.
    } on MissingPluginException {
      // The runner may have no file picker plugin registered.
    } on UnimplementedError {
      // A plugin may implement only some of the chooser methods.
    }
    if (context.mounted) refused(path);
    return null;
  }

  /// What the form's own button does where no system chooser gives a path: a
  /// folder of the app's [folders], for a new file with [proposal]'s name in
  /// it, else the proposal itself.
  Future<String?> offered(
    BuildContext context,
    String? widget,
    String? proposal,
  ) async {
    if (widget == 'folder' && folders.isNotEmpty) {
      return _listed(context, {?proposal, ...folders}.toList());
    }
    final name = fileName(proposal);
    if (widget == 'new_file' && folders.isNotEmpty && name != null) {
      final folder = folders.length == 1
          ? folders.single
          : await _listed(context, folders);
      return folder == null ? null : _inFolder(folder, name);
    }
    return proposal;
  }

  Future<String?> _listed(BuildContext context, List<String> paths) {
    final words = formWords(context);
    return showShellDialog<String>(
      context,
      selectableText: false,
      builder: (context) => ShellDialog(
        title: words('form.chooseFolder'),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final path in paths)
              TextButton(
                onPressed: () => Navigator.of(context).pop(path),
                child: Text(path),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(words('form.close')),
          ),
        ],
      ),
    );
  }
}

/// A path field's control as the form draws it, with [button] beside it. It is
/// in [shown] while there, and calls [look] as it appears and as the focus goes
/// from it.
class PathField extends StatefulWidget {
  const PathField({
    super.key,
    required this.slot,
    required this.shown,
    required this.look,
    required this.button,
    required this.child,
  });

  final FormFieldSlot slot;
  final Set<PathFieldState> shown;
  final VoidCallback look;
  final Widget? button;
  final Widget child;

  @override
  State<PathField> createState() => PathFieldState();
}

class PathFieldState extends State<PathField> {
  final node = FocusNode(canRequestFocus: false, skipTraversal: true);

  @override
  void initState() {
    super.initState();
    widget.shown.add(this);
    widget.look();
  }

  @override
  void dispose() {
    widget.shown.remove(this);
    node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Focus(
          focusNode: node,
          includeSemantics: false,
          onFocusChange: (has) {
            if (!has) widget.look();
          },
          child: widget.child,
        ),
      ),
      ?widget.button,
    ],
  );
}
