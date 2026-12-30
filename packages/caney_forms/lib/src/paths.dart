import 'package:caney/shell.dart';
import 'package:caney/window_files.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:guatiao_flutter/guatiao_flutter.dart';
import 'package:material_ui/material_ui.dart';

import 'words.dart';

class PathPickers {
  const PathPickers({
    required this.folders,
    required this.local,
    required this.refused,
    this.choicesFor,
  });

  final List<String> folders;
  final bool local;
  final ValueChanged<String> refused;
  final ChoicesFor? choicesFor;

  bool get allNative =>
      local &&
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.windows ||
        TargetPlatform.macOS ||
        TargetPlatform.linux => true,
        _ => false,
      };

  Future<String?> pick(BuildContext context, String path, PathKind kind) async {
    if (kind == PathKind.folder && folders.isNotEmpty) {
      final words = formWords(context);
      return showShellDialog<String>(
        context,
        selectableText: false,
        builder: (context) => ShellDialog(
          title: words('form.chooseFolder'),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final folder in folders)
                TextButton(
                  onPressed: () => Navigator.of(context).pop(folder),
                  child: Text(folder),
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
          switch (await pickNewFile(context)) {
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

  // Guatiao's picker hook is all or none. Where there is no system chooser, a
  // folder field gets a button for the app's folders.
  Widget field(BuildContext context, FormFieldSlot slot, Widget standard) {
    if (folders.isEmpty ||
        slot.widget != 'folder' ||
        slot.sensitive ||
        !slot.enabled ||
        !slot.schema.isText ||
        slot.schema.choices != null ||
        slot.schema.suggestions != null ||
        choicesFor?.call(slot) != null) {
      return standard;
    }
    return _FolderControl(slot: slot, pickers: this, child: standard);
  }
}

class _FolderControl extends StatefulWidget {
  const _FolderControl({
    required this.slot,
    required this.pickers,
    required this.child,
  });

  final FormFieldSlot slot;
  final PathPickers pickers;
  final Widget child;

  @override
  State<_FolderControl> createState() => _FolderControlState();
}

class _FolderControlState extends State<_FolderControl> {
  bool _picking = false;

  Future<void> _pick() async {
    if (_picking) return;
    final before = widget.slot;
    final text = before.text;
    setState(() => _picking = true);
    final path = await widget.pickers.pick(
      context,
      before.path,
      PathKind.folder,
    );
    if (!mounted) return;
    setState(() => _picking = false);
    final now = widget.slot;
    if (path != null && now.path == before.path && now.text == text) {
      now.setText(path);
    }
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: widget.child),
      IconButton(
        key: Key('form-pick-${widget.slot.path}'),
        tooltip: formWords(context)('form.chooseFolder'),
        onPressed: _picking ? null : _pick,
        icon: const Icon(Icons.folder_open),
      ),
    ],
  );
}
