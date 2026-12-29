// Which addresses of a stranger's text may be opened, and the dialog that shows one before it is.
import 'dart:async';
import 'dart:convert';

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
final _unsafe = RegExp(r'[\\\p{Cc}]', unicode: true);
final _lineEnds = RegExp(r'[\t\r\n]');
final _coded = RegExp(r'(?:%[0-9a-fA-F]{2})+');

/// [address] with each `%XX` of it decoded; what is no such code stays as it is written.
String _decoded(String address) => address.replaceAllMapped(_coded, (match) {
  final codes = match[0]!;
  return utf8.decode([
    for (var at = 1; at < codes.length; at += 3)
      int.parse(codes.substring(at, at + 2), radix: 16),
  ], allowMalformed: true);
});

/// Whether a link of a text never reaches the app to be opened, whatever the app takes: an address that runs or reads
/// something where it is opened, that names a user, which shows one place and leads to another, that is `http` with no
/// `//host`, or that holds a backslash, a control or a hidden character, coded or not.
bool barred(String address) {
  var read = _decoded(address);
  if (_scripted.hasMatch(read.replaceAll(_noise, '').toLowerCase())) {
    return true;
  }
  final uri = Uri.tryParse(address);
  if (uri == null || uri.userInfo.isNotEmpty) return true;
  if ((uri.scheme == 'http' || uri.scheme == 'https') &&
      (uri.host.isEmpty || !address.startsWith('//', uri.scheme.length + 1))) {
    return true;
  }
  // The text of a mail has lines, which its address codes.
  if (uri.scheme == 'mailto') read = read.replaceAll(_lineEnds, ' ');
  return address.contains(r'\') ||
      reveal(address) != address ||
      _unsafe.hasMatch(read) ||
      reveal(read) != read;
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
  static final _slashes = RegExp(r'(?:[a-zA-Z][a-zA-Z0-9+.\-]*:)?//');
  static final _afterHost = RegExp('[/?#]');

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
    // By the scheme first: the query of a mail address may hold `//`.
    final mail = address.toLowerCase().startsWith('mailto:');
    if (mail) {
      final query = address.indexOf('?');
      if (query >= 0) end = query;
    } else {
      final slashes = _slashes.matchAsPrefix(address);
      if (slashes == null) return (address, '', '');
      start = slashes.end;
      final path = address.indexOf(_afterHost, start);
      if (path >= 0) end = path;
    }
    final at = address.substring(0, end).lastIndexOf('@');
    if (at >= start) {
      start = at + 1;
    } else if (mail) {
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
