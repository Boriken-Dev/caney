part of 'window_places.dart';

/// A window that was open as the app last ran: see [WindowPlaces.lastOpen].
final class LastWindow {
  LastWindow._(this.kind, this.title, this.args, this.placement, this._place);

  /// Its `WindowRequest.kind`.
  final String kind;

  /// The title it had last.
  final String title;

  /// Its `WindowRequest.args`.
  final Map<String, String> args;

  /// `window` or `tab`: what had opened. An app that asks for the same again gives this to `WindowRequest.placement`.
  final WindowPlacement placement;

  final _Kept? _place;

  @override
  String toString() => 'LastWindow($kind, ${placement.name})';
}

/// An open window, as it is written for the next time.
final class OpenNote {
  OpenNote._(
    this._keeper,
    this.kind,
    this.args,
    this._tab,
    this._title,
    this._place,
    this._again,
  );

  final PlaceKeeper _keeper;
  final String kind;
  final Map<String, String> args;
  final bool _tab;
  String _title;
  _Kept? _place;

  // The window of last time it opens again.
  final LastWindow? _again;

  WindowPlacement get _placement =>
      _tab ? WindowPlacement.tab : WindowPlacement.window;

  void titled(String title) {
    if (title == _title) return;
    _title = title;
    _keeper._writeSoon();
  }

  // Written by whoever looked.
  void _placed(_Kept place) {
    if (place == _place) return;
    _place = place;
    _keeper._dirty = true;
  }

  /// The window was closed, by the person or the app: it does not come back. [later] is for where a page that goes may be
  /// what closed it: one that is gone by then has it still.
  void forget({bool later = false}) {
    if (later) {
      Timer(placesQuiet, forget);
    } else if (_keeper._notes.remove(this)) {
      _keeper._writeNow();
    }
  }
}

// The newest [mostOpen] of them, however many a store holds.
List<LastWindow> _decodeOpen(Map<Object?, Object?>? json) {
  final open = _entries(json);
  return open.sublist(math.max(0, open.length - mostOpen));
}

List<LastWindow> _entries(Map<Object?, Object?>? json) => [
  if (json?['open'] case final List<Object?> open)
    for (final it in open)
      if (it case {'kind': final String kind})
        if (_args(it['args']) case final args?)
          LastWindow._(
            kind,
            switch (it['title']) {
              final String title => title,
              _ => '',
            },
            args,
            it['tab'] == true ? WindowPlacement.tab : WindowPlacement.window,
            _place(it),
          ),
];

// None for no arguments; null for what are none.
Map<String, String>? _args(Object? json) {
  if (json == null) return const {};
  if (json is! Map || json.values.any((it) => it is! String)) return null;
  return Map.unmodifiable(json.cast<String, String>());
}
