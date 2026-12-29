part of 'screen_address.dart';

/// One page of a [PageStack].
class StackPage<T> {
  StackPage._(this._stack, this._page, [this._held]);

  final PageStack<T> _stack;
  T _page;
  Object? _held;
  LocalKey _key = UniqueKey();
  final Completer<void> _closed = Completer();

  /// Addresses it had when it was changed under another page: its history
  /// entry may still say one of them.
  final _was = <Uri>[];

  /// What the page shows; [PageStack.replace] changes it.
  T get page => _page;

  /// What the app has of it in memory, which no address carries; null once the
  /// page has left. Setting it tells the stack's listeners, so not while
  /// building.
  Object? get held => _held;

  set held(Object? value) {
    if (_closed.isCompleted || identical(value, _held)) return;
    _held = value;
    _stack._tell();
  }

  /// The key of its `Page`.
  LocalKey get key => _key;

  /// Completes when the page leaves the stack.
  Future<void> get closed => _closed.future;

  void _close() {
    _held = null;
    if (!_closed.isCompleted) _closed.complete();
  }
}

/// What has changed in a stack since its address was last written, the one that
/// counts most last.
enum _Change { none, replaced, removed, foot, push }

/// Pages one over the other, each with an address.
///
/// Give [config] to `MaterialApp.router`, draw [pages] in a `Navigator` whose
/// `onDidRemovePage` calls [removed], and dispose this with the app.
class PageStack<T> extends ChangeNotifier {
  /// [foot] is the page at the start. [address] is a page's address and [read]
  /// the page an address names, null for none. [under] is the pages under one
  /// that was opened by its address alone, the first first: an empty list says
  /// that it is a foot itself. Without [under] it is [foot] for every page of
  /// another path than the foot's.
  PageStack({
    required T foot,
    required this.address,
    required this.read,
    this._under,
  }) : _foot = foot {
    _pages = [StackPage._(this, foot)];
  }

  /// A page's address. What a person may not share has no place in it.
  final Uri Function(T page) address;

  /// The page an address names; null leaves the stack as it is, and the address
  /// of the page shown is written back.
  final T? Function(Uri address) read;

  final T _foot;
  final List<T> Function(T page)? _under;
  late List<StackPage<T>> _pages;
  final _screens = <ScreenAddress>[];

  _Change _change = _Change.none;

  /// The addresses of the pages a back took off, until the address says so.
  final _gone = <Uri>[];

  /// The pages, the foot first.
  List<StackPage<T>> get pages => List.unmodifiable(_pages);

  /// The page shown.
  StackPage<T> get top => _pages.last;

  /// Puts [page] over the one shown, with a history entry of its own; [held] is
  /// what the app has of it in memory. Completes when the page leaves.
  Future<void> push(T page, {Object? held}) {
    final entry = StackPage._(this, page, held);
    _set([..._pages, entry]);
    _changed(_Change.push);
    return entry.closed;
  }

  /// Shows [page] in place of every page, with a history entry of its own.
  void showFoot(T page) {
    if (_pages.length == 1 && _isAt(top, _written(address(page)))) {
      replace(page);
      return;
    }
    _set([StackPage._(this, page)]);
    _changed(_Change.foot);
  }

  /// What a page shows changed (a filter, a text): the one shown, or [of]. Its
  /// address follows in the entry shown, with no entry of its own.
  void replace(T page, {StackPage<T>? of}) {
    final entry = of ?? top;
    if (!_pages.contains(entry)) return;
    if (entry != top) entry._was.add(_written(address(entry.page)));
    entry._page = page;
    _changed(_Change.replaced);
  }

  /// Takes off the page of [key] and those over it, as a back in the app: for
  /// `Navigator.onDidRemovePage`. The foot stays.
  void removed(LocalKey key) {
    final at = _pages.indexWhere((entry) => entry.key == key);
    if (at <= 0) return;
    _gone.addAll([
      for (final entry in _pages.skip(at)) _written(address(entry.page)),
    ]);
    _set(_pages.sublist(0, at));
    _changed(_Change.removed);
  }

  /// Drops what every page holds. The pages get new keys, so they are built
  /// again and read what they show again.
  void forget() {
    for (final entry in _pages) {
      entry
        .._held = null
        .._key = UniqueKey();
    }
    notifyListeners();
  }

  /// A [ScreenAddress] over this stack, for `MaterialApp.router`. [home] is
  /// drawn at every address and built again as the stack or [also] tells.
  /// [information] and [follows] are the [ScreenAddress]'s. Call it once.
  RouterConfig<RouteInformation> config({
    required WidgetBuilder home,
    Listenable? also,
    PlatformRouteInformationProvider? information,
    bool? follows,
  }) {
    final changes = also == null ? this : Listenable.merge([this, also]);
    final screen = ScreenAddress(
      information: information,
      follows: follows,
      changes: changes,
      shown: () => address(top.page),
      show: _come,
      step: (from, to) => switch (_change) {
        _Change.push || _Change.foot => AddressStep.enter,
        _ => AddressStep.replace,
      },
      home: (context) => ListenableBuilder(
        listenable: changes,
        builder: (context, _) => home(context),
      ),
    );
    screen
      .._openNow = _open
      .._opened = notifyListeners
      // A page put over another has an entry of its own, and a filter as it
      // is typed none: neither is a way back.
      .._mayGoBack = (() =>
          _change != _Change.push && _change != _Change.replaced)
      .._left = ((below) =>
          [..._gone, ...top._was].any((each) => _same(each, below)))
      .._settled = _settle
      .._popUnder = (() => _back(screen.navigatorKey.currentContext))
      .._canPopUnder = () => _canBack(screen.navigatorKey.currentContext);
    _screens.add(screen);
    return screen.config;
  }

  bool _isAt(StackPage<T> entry, Uri at) =>
      _same(_written(address(entry.page)), at);

  void _set(List<StackPage<T>> pages) {
    for (final entry in _pages) {
      if (!pages.contains(entry)) entry._close();
    }
    _pages = pages;
  }

  void _changed(_Change change) {
    if (change.index > _change.index) _change = change;
    notifyListeners();
  }

  /// The entry shown says what is shown.
  void _settle() {
    _forgetChanges();
    top._was.clear();
  }

  void _forgetChanges() {
    _change = _Change.none;
    _gone.clear();
  }

  void _tell() => notifyListeners();

  /// The address the app was opened at, taken without telling: the router is
  /// being built. The pages under it are those [_under] gives.
  void _open(Uri uri) {
    final page = read(uri);
    if (page == null) return;
    final at = _written(address(page));
    if (_pages.any((entry) => _isAt(entry, at))) return;
    _set([
      for (final each in _pagesUnder(page)) StackPage._(this, each),
      StackPage._(this, page),
    ]);
  }

  /// An address come to: what is over its page is taken off, or it is put on.
  void _come(Uri uri) {
    _forgetChanges();
    final page = read(uri);
    if (page == null) return;
    final at = _written(address(page));
    var index = _pages.lastIndexWhere((entry) => _isAt(entry, at));
    if (index < 0) {
      index = _pages.lastIndexWhere(
        (entry) => entry._was.any((each) => _same(each, at)),
      );
    }
    if (index >= 0) {
      _set(_pages.sublist(0, index + 1));
    } else {
      _set([
        if (_pagesUnder(page).isNotEmpty) ..._pages,
        StackPage._(this, page),
      ]);
    }
    notifyListeners();
  }

  List<T> _pagesUnder(T page) {
    final under = _under;
    if (under != null) return under(page);
    return _samePath(_written(address(page)), _written(address(_foot)))
        ? const []
        : [_foot];
  }

  /// The navigator under [context] that holds the page shown.
  NavigatorState? _navigatorUnder(BuildContext? context) {
    NavigatorState? found;
    final shown = top.key;
    void visit(Element element) {
      if (found != null) return;
      if (element case StatefulElement(state: final NavigatorState navigator)
          when navigator.widget.pages.any((page) => page.key == shown)) {
        found = navigator;
      } else {
        element.visitChildren(visit);
      }
    }

    context?.visitChildElements(visit);
    return found;
  }

  /// Whether [_back] would do something.
  bool _canBack(BuildContext? context) {
    final navigator = _navigatorUnder(context);
    return navigator == null ? _pages.length > 1 : _hasBack(navigator);
  }

  /// The system's Back where the navigator of [ScreenAddress] has nothing to
  /// close: the navigator under it that holds the page shown is asked, so that
  /// a dialog there and the page's `PopScope` have their say.
  Future<bool> _back(BuildContext? context) async {
    final navigator = _navigatorUnder(context);
    if (navigator != null) return navigator.maybePop();
    if (_pages.length < 2) return false;
    removed(top.key);
    return true;
  }

  @override
  void dispose() {
    for (final screen in _screens) {
      screen.dispose();
    }
    super.dispose();
  }
}
