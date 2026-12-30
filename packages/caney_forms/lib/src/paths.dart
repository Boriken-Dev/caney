import 'package:caney/shell.dart';
import 'package:caney/window_files.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:guatiao_flutter/guatiao_flutter.dart';
import 'package:material_ui/material_ui.dart';

import 'dialog.dart';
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

  bool _offers(BuildContext context, PathKind kind) {
    if (kind == PathKind.folder && folders.isNotEmpty) return true;
    if (!local || kIsWeb) return false;
    return switch (defaultTargetPlatform) {
      TargetPlatform.windows ||
      TargetPlatform.macOS ||
      TargetPlatform.linux => true,
      TargetPlatform.android => !byArrows(context) && kind != PathKind.newFile,
      TargetPlatform.iOS => kind == PathKind.file,
      TargetPlatform.fuchsia => false,
    };
  }

  Future<String?> pick(BuildContext context, String path, PathKind kind) async {
    if (kind == PathKind.folder && folders.isNotEmpty) {
      final words = formWords(context);
      return formDialog<String>(
        context,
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

  // Guatiao's picker hook is all or none. On platforms with only some
  // choosers, attach buttons to the fields that can use them.
  Widget field(BuildContext context, FormFieldSlot slot, Widget standard) {
    if (slot.sensitive ||
        !slot.enabled ||
        !slot.schema.isText ||
        slot.schema.choices != null ||
        slot.schema.suggestions != null ||
        choicesFor?.call(slot) != null) {
      return standard;
    }
    final kind = switch (slot.widget) {
      'file' => PathKind.file,
      'new_file' => PathKind.newFile,
      'folder' => PathKind.folder,
      _ => null,
    };
    if (kind == null || !_offers(context, kind)) return standard;
    return _PathControl(slot: slot, kind: kind, pickers: this, child: standard);
  }
}

class _PathControl extends StatefulWidget {
  const _PathControl({
    required this.slot,
    required this.kind,
    required this.pickers,
    required this.child,
  });

  final FormFieldSlot slot;
  final PathKind kind;
  final PathPickers pickers;
  final Widget child;

  @override
  State<_PathControl> createState() => _PathControlState();
}

class _PathControlState extends State<_PathControl> {
  bool _picking = false;

  Future<void> _pick() async {
    if (_picking) return;
    final before = widget.slot;
    final text = before.text;
    setState(() => _picking = true);
    final path = await widget.pickers.pick(context, before.path, widget.kind);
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
        tooltip: switch (widget.kind) {
          PathKind.file => formWords(context)('form.chooseFile'),
          PathKind.newFile => formWords(context)('form.chooseNewFile'),
          PathKind.folder => formWords(context)('form.chooseFolder'),
        },
        onPressed: _picking ? null : _pick,
        icon: Icon(
          widget.kind == PathKind.folder
              ? Icons.folder_open
              : Icons.insert_drive_file_outlined,
        ),
      ),
    ],
  );
}
