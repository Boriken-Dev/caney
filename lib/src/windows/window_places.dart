import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui'
    show AppExitResponse, Display, Offset, PlatformDispatcher, Size;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show WidgetsBinding, WidgetsBindingObserver;

import '../shell/layout.dart' show LayoutStore, SyncLayoutStore;
import 'app_life.dart';
import 'app_windows.dart';
import 'place_fit.dart';
import 'place_system.dart';
import 'placing.dart';

export 'placing.dart' show placeSystemForTesting;

/// Remembers how large the app's windows were, where they were and whether they were maximised, in [store].
///
/// Give one to `WindowsHost.run` or `WindowsHost.wrap`. The main window made in Dart has a place of its own, and the windows
/// `AppWindows.open` opens have one for each `WindowRequest.kind`. Another window of a kind that is open already opens in the size alone.
///
/// With `rememberOpen` it also keeps which windows are open, so that the app can open them again the next time: [lastOpen].
///
/// The size asked for stands until a person, or the app, changes the window. A place on a display that is not there now opens on the nearest
/// one, and is kept for when that display is back. Where a system does not tell a window's place (Wayland, a browser) the rest is kept.
final class WindowPlaces {
  /// [onError] is told of a store that failed; nothing here throws it. With [rememberOpen], the kind, the title, the
  /// `WindowRequest.args`, the size and the place of each open window are written to [store] too: put nothing secret in them.
  /// Without it, what a store holds of open windows is forgotten as it is read.
  WindowPlaces(
    LayoutStore store, {
    bool rememberOpen = false,
    void Function(Object error, StackTrace stack)? onError,
  }) : _keeper = PlaceKeeper(
         store,
         rememberOpen: rememberOpen,
         onError: onError,
       );

  final PlaceKeeper _keeper;

  /// Reads what was kept. A `SyncLayoutStore` was read already. With another store, wait for this before the first window is made:
  /// one that opens before it has its own size and place.
  Future<void> load() => _keeper.load();

  /// The windows open as the app last ran that have not been opened again, oldest first. One the person or the app closed is
  /// not among them; those that went with the app are, an app's that was killed too. Empty without `rememberOpen`, and until
  /// a store that is not a `SyncLayoutStore` has been read.
  List<LastWindow> get lastOpen => List.unmodifiable(
    _keeper._last.where((it) => !_keeper._taken.contains(it)),
  );

  /// Opens the windows of [lastOpen] in [windows], each as [request] says, at the size and place it was left in, maximised if
  /// it was. A window [request] answers null for is dropped. Returns those that could not be opened, which stay in
  /// [lastOpen]; `windows.lastRefusal` says why the last of them did not. In a browser call it from a click, with nothing
  /// awaited before it: a browser that lets one window open for a click gives the others back.
  List<LastWindow> openAgain(
    AppWindows windows,
    WindowRequest? Function(LastWindow window) request,
  ) => _keeper._openAgain(windows, request);

  /// Empties [lastOpen], for an app that offered its windows and was told no.
  void forgetLastOpen() => _keeper._forgetLast();
}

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

/// The keeper of [places].
PlaceKeeper keeperOf(WindowPlaces places) => places._keeper;

/// A window as its place is kept.
abstract interface class PlacedWindow implements Listenable {
  int get view;
  bool get isGone;

  /// The size of its drawable area.
  Size get size;
  bool get isMaximized;

  /// Runs [work] now, or as a window that started hidden is shown.
  void whenShown(VoidCallback work);
  bool get isMinimized;
  bool get isFullscreen;
  void maximize();
}

typedef _Kept = ({Size size, Offset? at, bool maximized});

/// The smallest a remembered window opens, and the largest number read from a store.
const _least = Size(160, 100), _most = 1 << 16;

Size _atLeast(Size size) => Size(
  math.max(_least.width, size.width),
  math.max(_least.height, size.height),
);

/// The greatest width and height of the displays, in logical pixels.
@visibleForTesting
Size? largestDisplay([Iterable<Display>? displays]) {
  Size? most;
  for (final display in displays ?? PlatformDispatcher.instance.displays) {
    // On Linux the engine passes on what GDK says, which is logical already.
    final size = !kIsWeb && defaultTargetPlatform == TargetPlatform.linux
        ? display.size
        : display.size / display.devicePixelRatio;
    if (size.isEmpty) continue;
    most = Size(
      math.max(most?.width ?? 0, size.width),
      math.max(most?.height ?? 0, size.height),
    );
  }
  return most;
}

/// How long a window has been left alone when its place is read and kept.
const placesQuiet = Duration(milliseconds: 500);

/// How many kinds of windows are remembered: the ones used last.
const mostKinds = 64;

/// How many open windows are remembered: the newest.
const mostOpen = 32;

/// Keeps the places; the seam gives it the windows.
final class PlaceKeeper with WidgetsBindingObserver {
  PlaceKeeper(
    this._store, {
    this._rememberOpen = false,
    this.onError,
    PlaceSystem? system,
    this._largest = largestDisplay,
  }) : _given = system {
    final store = _store;
    if (store is! SyncLayoutStore) return;
    try {
      _take(store.readNow());
    } on Object catch (error, stack) {
      onError?.call(error, stack);
    }
  }

  final LayoutStore _store;
  final bool _rememberOpen;
  final void Function(Object error, StackTrace stack)? onError;
  final PlaceSystem? _given;
  final Size? Function() _largest;
  late final PlaceSystem? _system = _given ?? placeSystem();

  // By kind, the one used last at the end; null is the main window.
  final _kept = <String?, _Kept>{};
  final _open = <KeptWindow>[];

  // The windows of last time not opened again yet, those open now, and the one being opened again. A taken one is being made:
  // it is offered no more, and stays written as it was until its window is there.
  final _last = <LastWindow>[];
  final _taken = <LastWindow>{};
  final _notes = <OpenNote>[];
  LastWindow? _again;
  Timer? _noting;
  bool _read = false, _dirty = false, _watching = false;
  Future<void>? _loading, _writing;

  Future<void> load() => _read
      ? Future.value()
      : _loading ??= _load().whenComplete(() => _loading = null);

  Future<void> _load() async {
    try {
      _take(await _store.read());
    } on Object catch (error, stack) {
      onError?.call(error, stack);
    }
  }

  // What was kept while the text was still being read is newer.
  void _take(String? text) {
    final json = _object(text);
    final newer = {..._kept};
    _kept
      ..clear()
      ..addAll(_decode(json))
      ..addAll(newer);
    if (_rememberOpen) {
      _last.insertAll(0, _decodeOpen(json));
      // One opened while the store was still being read is not one to offer.
      for (final note in _notes) {
        _offerNoMore(note.kind, note.args);
      }
    }
    _read = true;
    // Not remembered any more: what was is not left in the store. Later, for a store read before the app has started.
    if (!_rememberOpen && json?['open'] != null) scheduleMicrotask(_writeNow);
  }

  /// The size a window of [kind] is made in: that of [again], else the one kept, no larger than the largest display.
  Size sizeFor(String? kind, Size asked, {LastWindow? again}) {
    final kept = again?._place?.size ?? _kept[kind]?.size;
    if (kept == null) return asked;
    final most = _largest();
    return _atLeast(
      most == null
          ? kept
          : Size(
              math.min(kept.width, most.width),
              math.min(kept.height, most.height),
            ),
    );
  }

  /// Puts [window], just made in the size of [sizeFor], at [asked] or else where it was, and keeps where it goes, in [note] too.
  KeptWindow add(
    String? kind,
    PlacedWindow window, {
    Spot? asked,
    LastWindow? again,
    OpenNote? note,
  }) {
    _watch();
    final kept = _kept[kind];
    final first = !_open.any((it) => it.kind == kind);
    final added = KeptWindow._(
      this,
      kind,
      window,
      kept,
      note,
      first: first,
      again: again,
    );
    _open.add(added);
    final last = again?._place;
    if (kept != null || asked != null || last != null) {
      added._restore(kept, asked, last);
    }
    added._begin();
    return added;
  }

  void _watch() {
    if (_watching) return;
    _watching = true;
    WidgetsBinding.instance.addObserver(this);
    appLife.placesKept.add(settle);
  }

  /// The window that [_openAgain] is opening, for the one who makes it; once.
  LastWindow? takeAgain() {
    final again = _again;
    _again = null;
    return again;
  }

  /// Keeps that a window of [request] is open, until [OpenNote.forget]; null where the open windows are not remembered.
  OpenNote? note(
    WindowRequest request,
    String title, {
    required bool tab,
    LastWindow? again,
  }) {
    if (!_rememberOpen) return null;
    if (again == null) _offerNoMore(request.kind, request.args);
    _watch();
    final note = OpenNote._(
      this,
      request.kind,
      {...request.args},
      tab,
      title,
      again?._place,
      again,
    );
    _notes.add(note);
    _writeNow();
    return note;
  }

  // One the app has opened itself is not one to open again.
  void _offerNoMore(String kind, Map<String, String> args) {
    final found = _last.indexWhere(
      (it) =>
          !_taken.contains(it) && it.kind == kind && mapEquals(it.args, args),
    );
    if (found >= 0) _last.removeAt(found);
  }

  List<LastWindow> _openAgain(
    AppWindows windows,
    WindowRequest? Function(LastWindow window) request,
  ) {
    _watch();
    final refused = <LastWindow>[];
    bool offered(LastWindow it) => _last.contains(it) && !_taken.contains(it);
    for (final last in [..._last]) {
      if (!offered(last)) continue;
      final asked = request(last);
      // [request] may have opened it itself, or asked for them all again.
      if (!offered(last)) continue;
      if (asked == null) {
        opened(last);
        continue;
      }
      // Taken before it is made: a frame drawn as it is may ask again.
      _taken.add(last);
      _again = last;
      AppWindowHandle? window;
      var untaken = false;
      try {
        window = windows.open(asked);
      } finally {
        // Still here: who opened it knows nothing of the windows of last time.
        untaken = identical(_again, last);
        _again = null;
        if (window == null) giveBack(last);
      }
      if (window == null) {
        refused.add(last);
      } else if (untaken) {
        opened(last);
      }
    }
    return refused;
  }

  /// [last] has its window, or is to have none: it is not offered again.
  void opened(LastWindow last) {
    _taken.remove(last);
    if (_last.remove(last)) _writeNow();
  }

  /// The window of [last] could not be made: it is offered still.
  void giveBack(LastWindow last) => _taken.remove(last);

  void _forgetLast() {
    if (_last.isEmpty) return;
    _watch();
    _last.clear();
    _taken.clear();
    _writeNow();
  }

  void _writeNow() {
    _dirty = true;
    unawaited(_write());
  }

  // A title may change many times a second.
  void _writeSoon() {
    _dirty = true;
    _noting ??= Timer(placesQuiet, () {
      _noting = null;
      unawaited(_write());
    });
  }

  void _keep(String? kind, _Kept now) {
    if (_kept[kind] == now) return;
    _kept
      ..remove(kind)
      ..[kind] = now;
    final kinds = _kept.keys.nonNulls.toList();
    if (kinds.length > mostKinds) _kept.remove(kinds.first);
    _dirty = true;
  }

  void _removed(KeptWindow window) {
    _open.remove(window);
    // An end of the app that comes before this is written has to wait for it, with no window left as well.
    unawaited(
      _write().whenComplete(() {
        // What a failed write left is written at the app's end.
        if (_open.isNotEmpty || _notes.isNotEmpty || _dirty || !_watching) {
          return;
        }
        _watching = false;
        WidgetsBinding.instance.removeObserver(this);
        appLife.placesKept.remove(settle);
      }),
    );
  }

  /// Keeps every window as it is now, and completes when that is written or the store failed.
  Future<void> settle() async {
    for (final window in _open) {
      window._look();
    }
    await _write();
    // A write that was under way and failed is tried once more: nothing may come after.
    if (_dirty && _read) await _write();
  }

  // One write at a time, and the last holds the latest.
  Future<void> _write() =>
      _writing ?? (_dirty ? _writing = _writeAll() : Future.value());

  Future<void> _writeAll() async {
    while (_dirty) {
      // Nothing is written over a text that could not be read.
      await load();
      if (!_read) break;
      _dirty = false;
      try {
        await _store.write(
          _encode(_kept, [
            if (_rememberOpen) ...[
              for (final it in _last)
                if (!_notes.any((note) => identical(note._again, it)))
                  _entry(it.kind, it.title, it.args, it.placement, it._place),
              for (final it in _notes)
                _entry(it.kind, it._title, it.args, it._placement, it._place),
            ],
          ]),
        );
      } on Object catch (error, stack) {
        // Not written: the next change, or the app's end, tries again.
        _dirty = true;
        onError?.call(error, stack);
        break;
      }
    }
    _writing = null;
  }

  // The app is told to end (Cmd+Q, the last window of a runner's): its windows go with it and say nothing.
  @override
  Future<AppExitResponse> didRequestAppExit() async {
    if (!appLife.isOwnRound) {
      await settle().timeout(const Duration(seconds: 2), onTimeout: () {});
    }
    return AppExitResponse.exit;
  }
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

/// A window whose place is kept until [end].
final class KeptWindow {
  KeptWindow._(
    this._keeper,
    this.kind,
    this._window,
    this._opened,
    this._note, {
    required this._first,
    LastWindow? again,
  }) : _stands = again != null,
       _againMaximized = again?._place?.maximized ?? false;

  final OpenNote? _note;

  final PlaceKeeper _keeper;
  final String? kind;
  final PlacedWindow _window;

  // What was kept as it opened, and whether it was the only one of its kind then.
  final _Kept? _opened;
  final bool _first;

  // As it was once open: what nobody changed since stays as it was kept. [_seen]: the corner was read with the window on the screen.
  late final Size _firstSize;
  Offset? _firstCorner;
  Timer? _timer, _maximizing, _showing;
  bool _ended = false;

  // Whether it is still to be maximised as it was kept: one that starts hidden is so only once it is shown.
  bool _owed = false;

  // Whether what its kind keeps stands until the window is changed, as for one opened again or plain in a place asked for; and
  // whether it was opened again as a maximised one.
  bool _stands, _againMaximized;

  // The app moved it: wherever it is now is where it was put.
  bool _sent = false, _seen = false;

  PlaceSystem? get _system => _keeper._system;

  // A place asked for wins over the one kept, and such a window opens plain; that it was maximised stays kept. A window
  // opened again goes as it was itself, not as the last of its kind.
  void _restore(_Kept? kept, Spot? asked, _Kept? again) {
    final system = _system;
    final view = _window.view;
    final areas = system?.areas ?? const [];
    if (system != null && areas.isNotEmpty) {
      final at = asked?.corner ?? again?.at ?? (_first ? kept?.at : null);
      final size = switch (again ?? kept) {
        null => _window.size,
        final it => _atLeast(it.size),
      };
      if (at != null) {
        // First to that display, whose scale the window then has.
        if (system.frameOf(view) case final before?) {
          system.place(view, fitFrame(at & before.area.size, areas));
        }
        final there = system.frameOf(view);
        final frame = switch (there) {
          (:final area, :final scale) =>
            at &
                Size(
                  area.width + (size.width - _window.size.width) * scale,
                  area.height + (size.height - _window.size.height) * scale,
                ),
          null => at & size * (asked?.home.scale ?? 1),
        };
        system.place(view, fitFrame(frame, areas));
      } else if (system.frameOf(view) case final now?) {
        final fitted = fitFrame(now.area, areas);
        if (fitted != now.area) system.place(view, fitted);
      }
    }
    if (again?.maximized ?? (_first && (kept?.maximized ?? false))) {
      if (asked != null) {
        _stands = true;
        _againMaximized = false;
      } else {
        _owed = _stands = true;
        _window.whenShown(_maximize);
      }
    }
  }

  void _maximize() {
    // Not to be any more where the app has moved it meanwhile.
    if (_ended || _window.isGone || !_owed) return;
    final system = _system;
    final view = _window.view;
    if (system == null || !system.showsPlain) return _window.maximize();
    _maximizing = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      final shown = !_window.isGone && system.shown(view);
      // A window whose first frame has not come after 10 seconds stays plain.
      if (!shown && !_window.isGone && timer.tick < 600) return;
      timer.cancel();
      _maximizing = null;
      if (!shown) return;
      // Read before it is maximised: the place it goes back to.
      _readShown();
      _window.maximize();
    });
  }

  void _begin() {
    // Closed by a frame that placing it drew: nothing is asked of a window that is gone.
    if (_window.isGone) return;
    _firstSize = _window.size;
    _window.addListener(_changed);
    final frame = _system?.frameOf(_window.view);
    _firstCorner = frame?.area.topLeft;
    // One not on the screen yet is read again once it is: a system may put it elsewhere as it shows it, which is nobody's
    // move. One that tells no frame before that is read at the first look, and one still to be maximised by [_maximize].
    if (!_owed && frame != null && !_system!.shown(_window.view)) {
      _window.whenShown(_readOnceShown);
    }
    _noteNow();
  }

  void _readOnceShown() {
    if (_ended) return;
    final system = _system!;
    final view = _window.view;
    _showing = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      final shown = !_window.isGone && system.shown(view);
      if (!shown && !_window.isGone && timer.tick < 600) return;
      timer.cancel();
      if (!shown) return;
      _readShown();
      _noteNow();
      unawaited(_keeper._write());
    });
  }

  void _readShown() {
    if (_seen || _sent) return;
    _seen = true;
    _firstCorner = _system?.frameOf(_window.view)?.area.topLeft ?? _firstCorner;
  }

  // The window as it is, for the next time: where a maximised one goes back to, not where it is.
  void _noteNow() {
    final note = _note;
    if (note == null) return;
    final frame = _system?.frameOf(_window.view);
    final before = note._place;
    note._placed(
      _window.isMaximized || _owed
          ? (
              size: before?.size ?? _firstSize,
              at: _onSameDisplay(before?.at ?? _firstCorner, frame),
              maximized: true,
            )
          : (size: _window.size, at: frame?.area.topLeft, maximized: false),
    );
  }

  /// The app moved the window itself: kept as a change the window told of is, and it is not to be maximised any more.
  void moved() {
    _sent = true;
    _owed = false;
    _maximizing?.cancel();
    _maximizing = null;
    _changed();
  }

  // Read once it is quiet: a window tells of a new size before it says that it is maximised.
  void _changed() {
    _timer?.cancel();
    _timer = Timer(placesQuiet, () {
      _look();
      unawaited(_keeper._write());
    });
  }

  void _look() {
    if (_ended || _maximizing != null) return;
    if (_window.isGone || _window.isMinimized || _window.isFullscreen) return;
    _keepKind();
    _noteNow();
  }

  // What the next window of its kind opens as.
  void _keepKind() {
    final before = _keeper._kept[kind];
    final frame = _system?.frameOf(_window.view);
    final corner = frame?.area.topLeft;
    // One that is told only once the window is shown is the system's own choice.
    _firstCorner ??= corner;
    if (_window.isMaximized) {
      _owed = false;
      // Maximised as it was opened again: nobody changed it.
      if (_againMaximized) return;
      _stands = false;
      _keeper._keep(kind, (
        size: before?.size ?? _firstSize,
        at: _onSameDisplay(before?.at ?? _firstCorner, frame),
        maximized: true,
      ));
      return;
    }
    // One opened again maximised that is not now was made plain.
    if (_againMaximized && !_owed) _againMaximized = _stands = false;
    final size = _window.size;
    final sameSize =
        (size.width - _firstSize.width).abs() < 1 &&
        (size.height - _firstSize.height).abs() < 1;
    final samePlace = !_sent && corner == _firstCorner;
    if (sameSize && samePlace && (before == null || !_first || _stands)) return;
    _owed = _stands = _againMaximized = false;
    _keeper._keep(kind, (
      size: sameSize ? _opened?.size ?? size : size,
      at: samePlace ? _opened?.at ?? corner : corner,
      maximized: false,
    ));
  }

  // Where a maximised window goes back to: [at], or a corner of the display it is on when that is another.
  Offset? _onSameDisplay(Offset? at, WorkArea? frame) {
    final areas = _system?.areas ?? const [];
    if (frame == null || areas.isEmpty) return at;
    final home = homeOf(frame.area, areas);
    return at != null && home.area.contains(at)
        ? at
        : home.area.topLeft + const Offset(48, 48) * home.scale;
  }

  /// The window is about to close: its place is kept as it is now, and not followed further.
  void end() {
    if (_ended) return;
    _look();
    _ended = true;
    _timer?.cancel();
    _maximizing?.cancel();
    _showing?.cancel();
    _window.removeListener(_changed);
    _keeper._removed(this);
  }
}

// What a store holds, where it is an object.
Map<Object?, Object?>? _object(String? text) {
  try {
    final json = text == null ? null : jsonDecode(text);
    return json is Map ? json : null;
  } on FormatException {
    return null;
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

Map<String?, _Kept> _decode(Map<Object?, Object?>? json) {
  if (json == null) return {};
  final kinds = json['windows'];
  return {
    if (kinds is Map)
      for (final MapEntry(:key, :value) in kinds.entries)
        key as String: ?_place(value),
    null: ?_place(json['main']),
  };
}

_Kept? _place(Object? json) {
  Offset? pair(Object? of) => switch (of) {
    [final num x, final num y] when x.abs() <= _most && y.abs() <= _most =>
      Offset(x.toDouble(), y.toDouble()),
    _ => null,
  };
  if (json is! Map) return null;
  final size = pair(json['size']);
  return size == null || size.dx <= 0 || size.dy <= 0
      ? null
      : (
          size: Size(size.dx, size.dy),
          at: pair(json['at']),
          maximized: json['maximized'] == true,
        );
}

Map<String, Object?> _placed(_Kept it) => {
  'size': [it.size.width, it.size.height],
  'at': ?switch (it.at) {
    final at? => [at.dx, at.dy],
    null => null,
  },
  if (it.maximized) 'maximized': true,
};

Map<String, Object?> _entry(
  String kind,
  String title,
  Map<String, String> args,
  WindowPlacement placement,
  _Kept? place,
) => {
  'kind': kind,
  'title': title,
  'args': args,
  if (placement == WindowPlacement.tab) 'tab': true,
  if (place != null) ..._placed(place),
};

String _encode(Map<String?, _Kept> kept, List<Map<String, Object?>> open) =>
    jsonEncode({
      'main': ?switch (kept[null]) {
        final main? => _placed(main),
        null => null,
      },
      'windows': {
        for (final MapEntry(:key, :value) in kept.entries) ?key: _placed(value),
      },
      if (open.isNotEmpty)
        'open': open.sublist(math.max(0, open.length - mostOpen)),
    });
