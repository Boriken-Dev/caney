// Which addresses of a stranger's text reach the app to be opened.
import 'dart:convert';

import 'package:caney_core/text.dart';

final _odd = RegExp(r'[\s\\\p{Cc}]', unicode: true);

/// Whether [address] is offered to the app to be opened: `http` or `https` with a host, or `mailto`, with no user name, and nothing
/// in it that is not seen.
bool offered(String address) {
  if (_odd.hasMatch(address) || showHidden(address) != address) return false;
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
      showHidden(address) != address ||
      _unsafe.hasMatch(read) ||
      showHidden(read) != read;
}
