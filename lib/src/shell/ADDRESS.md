# An address that follows the screen, and a stack of pages over it

`package:caney/shell.dart` (also in `caney.dart`). For an app where a page's address (a browser's, or a link the system hands over) says what
the screen shows. `ShellRoutes` (`AGENTS.md` beside this file) is for a shell whose address is a section and an item, each change an entry of
its own. These two are for the rest: `ScreenAddress` for an app that keeps what it shows itself, `PageStack` for pages one over the other.

## `ScreenAddress`

```dart
enum AddressStep {
  enter,     // a new entry of the history
  replace,   // the entry shown takes the new address
  pass,      // an entry of its own that the next pass takes the place of, unless it was shown for `passing`
}

class ScreenAddress extends RouterDelegate<RouteInformation>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<RouteInformation> {
  ScreenAddress({
    required WidgetBuilder home,          // drawn at every address, under a Navigator its dialogs open in
    required Listenable changes,          // tells that what is shown may have changed
    required Uri? Function() shown,       // the address of what is shown; null while not known, and nothing is written then
    required void Function(Uri address) show,   // an address opened, typed, or come to by back and forward
    AddressStep Function(Uri from, Uri to)? step,   // null: another path enters, another query or fragment replaces
    Duration passing = const Duration(seconds: 5),
    PlatformRouteInformationProvider? information,  // null: pageRouteInformationProvider()
    bool? follows,                        // whether the address is written; null: in a browser
  });
  late final RouterConfig<RouteInformation> config;   // for MaterialApp.router
  final GlobalKey<NavigatorState> navigatorKey;       // the Navigator `home` is drawn under
  Future<bool> popRoute();                            // a Back: the Navigator's dialog or PopScope has it
  void dispose();                                     // dispose it with the app; `changes` stays the app's
}
```

```dart
class Watching extends ChangeNotifier {
  String? channel;   // null: the list
  void watch(String? id) {
    channel = id;
    notifyListeners();
  }
}

final watching = Watching();
final address = ScreenAddress(
  home: (context) => Channels(watching: watching),
  changes: watching,
  shown: () => switch (watching.channel) {
    null => Uri(path: '/'),
    final id => Uri.parse('/channel/${Uri.encodeComponent(id)}'),
  },
  show: (uri) => watching.watch(switch (uri.pathSegments) {
    ['channel', final id] => id,
    _ => null,
  }),
  // Channels passed with an arrow leave one entry; one that was watched is a step of its own.
  step: (from, to) => to.path.startsWith('/channel/') ? AddressStep.pass : AddressStep.enter,
);
// MaterialApp.router(routerConfig: address.config)
```

### Rules

- **The screen is the truth.** After `changes` tells, once whatever is changing has changed, `shown` is asked; an address other than the entry's is written. One that is the same but for how it is
  escaped is not. The order of a query's pairs counts.
- **`shown` answers null until what `show` was asked for is on the screen** (a list still loading). An address it gives meanwhile is written over the one asked for.
- **What `show` did with an address is written back into its entry** (no entry of its own): an address the app writes another way (`/old/3` for `/item/3`), or one that names nothing and leaves the screen as it was, ends as the app writes it.
- **Going back in the app goes back in the browser.** When what is shown has the address under the entry, the browser is asked for one step back and nothing is written, so forward still leads on. Not for a `pass`
  entry that was shown for `passing`: leaving it is a step of its own. A browser that has not answered after 2 seconds gets the address written into the entry shown; an answer that comes later is shown like any other.
- **Each entry of the history holds the address under it** (and whether `pass` made it), and nothing else of the app's: after a reload going back still goes back. An address typed, or a link within the page, is an entry
  the browser adds: the address shown before it is recorded as the one under it.
- **The opening address** is shown after the first frame, so that `show` may change anything, what is above the router too.
- **Off the web** (`follows` false) nothing is written. `show` is still handed the opening address and every link the system gives the app, which may have a scheme and a host: read its path and query.
- **A dialog with an address** is the app's own: `shown` gives its address while it is open, `show` opens and closes it (from `navigatorKey.currentContext`). A dialog with none changes nothing.
- **A browser's Back keys** (`GoBack`, `BrowserBack`: a television's remote) are the app's where it has something to go back to (a caney menu in front, a route over `home`, a `PopScope` there), and the browser's where
  not, so one press is one step. What has the focus takes them first; a key held down counts once. Android's own Back key is the system's as everywhere.
- **The binding.** Without `information` it is made after `WidgetsFlutterBinding.ensureInitialized()`, else a `StateError` says so.
- A path strategy is set before it is made, as for `ShellRoutes` (`../windows/AGENTS.md`, "The web").

## `PageStack` and `StackPage`

```dart
class PageStack<T> extends ChangeNotifier {
  PageStack({
    required T foot,                       // the page at the start
    required Uri Function(T page) address, // a page's address; what a person may not share has no place in it
    required T? Function(Uri address) read,   // the page an address names; null: the stack stays, and its address is written back
    List<T> Function(T page)? under,       // under a page opened by its address alone, the first first; [] says it is a foot itself.
  });                                      // null: [foot] under every page of another path than the foot's
  List<StackPage<T>> get pages;            // the foot first
  StackPage<T> get top;                    // the page shown
  Future<void> push(T page, {Object? held});   // over the one shown, an entry of its own; completes when the page leaves
  void showFoot(T page);                   // in place of every page, an entry of its own
  void replace(T page, {StackPage<T>? of});    // what a page shows changed (a filter): no entry of its own
  void removed(LocalKey key);              // that page and those over it leave: for Navigator.onDidRemovePage; the foot stays
  void forget();                           // every `held` is dropped and every page gets a new key
  RouterConfig<RouteInformation> config({  // a ScreenAddress over the stack, for MaterialApp.router; call it once
    required WidgetBuilder home,           // built again as the stack or `also` tells
    Listenable? also,
    PlatformRouteInformationProvider? information,
    bool? follows,
  });
  void dispose();                          // disposes its ScreenAddress too
}

class StackPage<T> {                       // made by the stack
  T get page;
  Object? held;                            // what the app has of it in memory; null once it has left
  LocalKey get key;                        // the key of its Page
  Future<void> get closed;                 // completes when it leaves the stack
}
```

```dart
sealed class Place {
  const Place();
}

class Films extends Place {
  const Films();
}

class Film extends Place {
  const Film(this.id);
  final String id;
}

final stack = PageStack<Place>(
  foot: const Films(),
  address: (page) => switch (page) {
    Films() => Uri(path: '/'),
    Film(:final id) => Uri.parse('/film/${Uri.encodeComponent(id)}'),
  },
  read: (uri) => switch (uri.pathSegments) {
    [] => const Films(),
    ['film', final id] => Film(id),
    _ => null,
  },
);
final config = stack.config(
  home: (context) => Navigator(
    pages: [
      for (final entry in stack.pages)
        MaterialPage<void>(
          key: entry.key,
          child: switch (entry.page) {
            Films() => FilmsPage(onOpen: (title) => stack.push(Film(title.id), held: title)),
            // `held` is null after a reload or a typed address: the page asks for what `id` names.
            Film(:final id) => FilmPage(id: id, known: entry.held as Title?),
          },
        ),
    ],
    onDidRemovePage: (page) => stack.removed(page.key!),
  ),
);
// MaterialApp.router(routerConfig: config)
```

### Rules

- What [`ScreenAddress`](#screenaddress) does with the history, the keys and the binding holds here. `push` and `showFoot` make an entry; `replace` and a page taken off make none.
- **A back in the app** (`removed`: the page's back button, a gesture, `Navigator.pop`) goes back in the browser while the entry under the one shown names a page still there, one step at a time when several leave.
  Where none does, after a reload say, the entry shown takes the address.
- **`push` never goes back**, even to the address under the entry. `showFoot` with the address of the only page replaces it.
- **An address come to** whose page is in the stack takes off those over it. Another is put on top; one that `under` says is a foot takes the place of the stack. A page changed by `replace` while another was over it keeps
  its old addresses until it is on top again, so that the browser's Back still finds it.
- **After a reload or an address opened** the stack is what `under` gives and the page itself. The browser's Back to a page that is not among them puts that page on top.
- **`held`** never reaches the history. Set it outside a build: it tells the listeners. `forget()` (a sign-out, another account) drops it all, and each page is built again by its new key; `closed` does not complete.
- **A system's Back** goes to the `Navigator` under `home` that holds the page shown: its dialogs and the page's `PopScope` have their say. With no such `Navigator` the top page is taken off.
- A `Navigator` of the app's own flies no `Hero` by itself: put it under a `HeroControllerScope(controller: MaterialApp.createMaterialHeroController(), child: ...)` that lasts as long as it does.

What was tried in which browser: `tool/browser_test/MEASURED.md`, "Addresses that follow the screen".
