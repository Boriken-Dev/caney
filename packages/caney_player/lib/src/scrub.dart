import 'values.dart';

/// A word of what an engine says. An address may hold any mark but these.
final _word = RegExp(r'[^\s"<>]+');

/// What makes a word an address or a part of one: a path, a query or a scheme.
final _address = RegExp(
  r'[/?]|\b(?:https?|wss?|blob|data|file|rtsp):',
  caseSensitive: false,
);

/// An engine's words about [way] with every address and header taken out, also an address written in part.
String scrub(String words, PlayerWay way) {
  var said = words.replaceAllMapped(
    _word,
    (word) => _address.hasMatch(word[0]!) ? '…' : word[0]!,
  );
  final secrets = <String>[
    for (final address in [
      way.address,
      for (final file in way.subtitles) file.address,
    ]) ...[
      address.host,
      // The name and password an address carries, together and each.
      address.userInfo,
      ...address.userInfo.split(':').where((part) => part.length > 3),
      if (address.path.length > 1) address.path,
      if (address.query.length > 1) address.query,
      // A list's own name, and the ticket an address carries as a part of its path.
      for (final part in address.pathSegments)
        if (part.length > 5) part,
      for (final value in address.queryParameters.values)
        if (value.length > 3) value,
    ],
    for (final value in way.headers.values) ...[
      value,
      ...value.split(' ').where((part) => part.length > 5),
    ],
    ...way.headers.keys.where((name) => name.length > 3),
  ]..sort((a, b) => b.length.compareTo(a.length));
  for (final secret in secrets) {
    if (secret.isNotEmpty) {
      said = said.replaceAll(
        RegExp(RegExp.escape(secret), caseSensitive: false),
        '…',
      );
    }
  }
  return said;
}
