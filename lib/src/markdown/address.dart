// Which addresses of a stranger's text may be opened, and the dialog that shows one before it is.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../files/calls.dart' show copyText, openLink;
import '../shell/dialog.dart';
import '../shell/shell_words.dart';
import 'hidden.dart';

final _odd = RegExp(r'[\s\\\p{Cc}]', unicode: true);

/// Whether [address] is offered to be opened: `http` or `https` with a host, or `mailto`, with no user name, and nothing
/// in it that is not seen.
bool offered(String address) {
  if (_odd.hasMatch(address) || reveal(address) != address) return false;
  final uri = Uri.tryParse(address);
  if (uri == null || uri.userInfo.isNotEmpty) return false;
  return switch (uri.scheme) {
    'http' || 'https' => uri.host.isNotEmpty,
    'mailto' => uri.path.isNotEmpty,
    _ => false,
  };
}

final _noise = RegExp(r'[\s\p{Cc}\p{Cf}]', unicode: true);
final _scripted = RegExp(r'^(javascript|vbscript|data|file):');

/// Whether a link of a text never reaches the app to be opened, whatever the app takes: an address that runs or reads
/// something where it is opened, or that names a user, which shows one place and leads to another.
bool barred(String address) {
  var read = address;
  try {
    read = Uri.decodeFull(address);
  } on Object {
    // Left as it is written.
  }
  if (_scripted.hasMatch(read.replaceAll(_noise, '').toLowerCase())) {
    return true;
  }
  final uri = Uri.tryParse(address);
  return uri == null || uri.userInfo.isNotEmpty;
}

/// Shows the whole of [address], to be copied, and opened where it is [offered].
void showAddress(BuildContext context, String address) => unawaited(
  showShellDialog<void>(context, builder: (_) => _Address(address)),
);

class _Address extends StatefulWidget {
  const _Address(this.address);

  final String address;

  @override
  State<_Address> createState() => _AddressState();
}

class _AddressState extends State<_Address> {
  /// Whether the last copy took, null before one.
  bool? _copied;

  Future<void> _copy(BuildContext context) async {
    final copied = await copyText(context, reveal(widget.address));
    if (mounted) setState(() => _copied = copied);
  }

  /// The address in three: up to its host, the host, and the rest.
  (String, String, String) get _split {
    final address = reveal(widget.address);
    var start = 0, end = address.length;
    final slashes = address.indexOf('//');
    if (slashes >= 0) {
      start = slashes + 2;
      final path = address.indexOf(RegExp('[/?#]'), start);
      if (path >= 0) end = path;
    } else if (address.toLowerCase().startsWith('mailto:')) {
      final query = address.indexOf('?');
      if (query >= 0) end = query;
    } else {
      return (address, '', '');
    }
    final at = address.substring(0, end).lastIndexOf('@');
    if (at >= start) {
      start = at + 1;
    } else if (slashes < 0) {
      return (address, '', '');
    }
    return (
      address.substring(0, start),
      address.substring(start, end),
      address.substring(end),
    );
  }

  @override
  Widget build(BuildContext context) {
    final words = ShellWords.of(context);
    final (before, host, after) = _split;
    final open = offered(widget.address);
    return ShellDialog(
      title: words.markdownAddress,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: before),
                if (host.isNotEmpty)
                  TextSpan(
                    text: host,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                TextSpan(text: after),
              ],
            ),
            textDirection: TextDirection.ltr,
          ),
          if (_copied == false)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(words.copyRefused),
            ),
        ],
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => unawaited(_copy(context)),
          child: Text(_copied == true ? words.copied : words.linkCopy),
        ),
        if (open)
          FilledButton(
            onPressed: () {
              // In the press itself, which a browser asks for.
              unawaited(openLink(context, Uri.parse(widget.address)));
              Navigator.pop(context);
            },
            child: Text(words.linkOpen),
          ),
      ],
    );
  }
}
