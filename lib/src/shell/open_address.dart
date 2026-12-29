import 'dart:async';

import 'package:caney_core/text.dart';
import 'package:material_ui/material_ui.dart';

import '../../look.dart';
import '../../window_files.dart' show openLink;
import 'copy.dart';
import 'dialog.dart';
import 'held_back.dart';
import 'punycode.dart';
import 'shell_words.dart';

/// Opens [address] outside the app after showing it: the whole address, its host set off, and a host in other letters in
/// both of its forms. Answers true where it was asked to open, false where the person left it or it is not opened.
///
/// Only `http` and `https`, with a host and no user name before it: anything else is shown with why and a button that copies
/// it, as is one the system did not open. A host in [trusted] (`docs.example.org`; that host alone, none under it) is
/// opened with no question. Call it from the click or key, awaiting nothing before it. It needs a `Navigator` above
/// [context].
Future<bool> openAddress(
  BuildContext context,
  Uri address, {
  Set<String> trusted = const {},
}) async {
  final target = _Target.of(address);
  if (target.refused == null &&
      trusted.any((host) => _bare(asciiHost(host)) == _bare(target.host))) {
    // Taken now: what asked may be gone by the time the answer comes.
    final navigator = Navigator.of(context, rootNavigator: true);
    final opened = await openLink(context, target.address);
    if (!opened && navigator.mounted) {
      unawaited(
        _show(
          context.mounted ? context : navigator.context,
          target,
          _Refused.bySystem,
        ),
      );
    }
    return opened;
  }
  return await _show(context, target, target.refused) ?? false;
}

String _bare(String host) =>
    host.endsWith('.') ? host.substring(0, host.length - 1) : host;

enum _Refused { notWeb, namesUser, bySystem }

/// What is opened for an address, and why not.
class _Target {
  const _Target(this.address, this.host, this.reads, this.refused);

  factory _Target.of(Uri address) {
    final web = address.scheme == 'http' || address.scheme == 'https';
    var host = address.host;
    var opened = address;
    try {
      final written = Uri.decodeComponent(host);
      host = asciiHost(written);
      // A host in other letters is opened in ASCII, so that what is shown is where it goes.
      if (written.runes.any((rune) => rune >= 128)) {
        opened = address.replace(host: host);
      }
    } on ArgumentError {
      // Bytes that are no text: nobody can be told where it goes.
      return _Target(address, host, host, _Refused.notWeb);
    } on FormatException {
      return _Target(address, host, host, _Refused.notWeb);
    }
    return _Target(
      opened,
      host,
      unicodeHost(host),
      !web || host.isEmpty
          ? _Refused.notWeb
          : address.userInfo.isNotEmpty
          ? _Refused.namesUser
          : null,
    );
  }

  final Uri address;

  /// In ASCII.
  final String host;

  /// As its letters read; [host] where those are ASCII.
  final String reads;

  final _Refused? refused;
}

Future<bool?> _show(BuildContext context, _Target target, _Refused? refused) =>
    showShellDialog<bool>(
      context,
      builder: (context) => _Address(target, refused),
    );

class _Address extends StatefulWidget {
  const _Address(this.target, this.refused);

  final _Target target;
  final _Refused? refused;

  @override
  State<_Address> createState() => _AddressState();
}

class _AddressState extends State<_Address> {
  late _Refused? _refused = widget.refused;
  bool _opening = false;

  Future<void> _open() async {
    if (_opening) return;
    _opening = true;
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    // In the press itself: a browser opens a tab for the window that has the click.
    final opened = await openLink(context, widget.target.address);
    if (!mounted || route?.isCurrent != true) return;
    if (opened) return navigator.pop(true);
    setState(() => _refused = _Refused.bySystem);
  }

  @override
  Widget build(BuildContext context) {
    final words = ShellWords.of(context);
    final look = LookTokens.of(context);
    final target = widget.target;
    final refused = _refused;
    return ShellDialog(
      title: refused == null ? words.openAddressAsk : words.addressNotOpened,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (refused != null) ...[
            Text(switch (refused) {
              _Refused.notWeb => words.addressNotWeb,
              _Refused.namesUser => words.addressNamesUser,
              _Refused.bySystem => words.addressRefused,
            }),
            const SizedBox(height: 12),
          ],
          _shown(context, look),
          if (target.reads != target.host) ...[
            const SizedBox(height: 12),
            Text(words.addressHostReads(showHidden(target.reads))),
          ],
        ],
      ),
      actions: [
        if (refused == null) ...[
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(words.cancel),
          ),
          HeldBack(
            child: FilledButton(onPressed: _open, child: Text(words.open)),
          ),
        ] else ...[
          CopyButton('${target.address}', label: words.linkCopy),
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(words.closeDialog),
          ),
        ],
      ],
    );
  }

  /// The address as it goes, from left to right in every language, its host in bold on a ground of its own.
  Widget _shown(BuildContext context, LookTokens look) {
    final whole = '${widget.target.address}';
    // After the scheme and a user name; a host in brackets is found between them.
    final host = widget.target.address.host;
    final from = whole.contains('//') ? whole.indexOf('//') + 2 : -1;
    final at = from < 0 || host.isEmpty
        ? -1
        : whole.indexOf(host, from + _userLength(whole, from));
    final style = TextStyle(color: look.muted, fontFamily: 'monospace');
    return Text.rich(
      key: const Key('address'),
      textDirection: TextDirection.ltr,
      at < 0
          ? TextSpan(text: showHidden(whole), style: style)
          : TextSpan(
              style: style,
              children: [
                TextSpan(text: whole.substring(0, at)),
                TextSpan(
                  text: host,
                  style: TextStyle(
                    color: look.text,
                    fontWeight: FontWeight.bold,
                    backgroundColor: look.raised,
                  ),
                ),
                TextSpan(text: whole.substring(at + host.length)),
              ],
            ),
    );
  }

  /// How much of [whole] from [from] is a user name and its `@`.
  int _userLength(String whole, int from) {
    final user = widget.target.address.userInfo;
    return user.isEmpty || !whole.startsWith('$user@', from)
        ? 0
        : user.length + 1;
  }
}
