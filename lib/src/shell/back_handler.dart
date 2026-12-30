import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'kept_alive.dart';
import 'menu_back.dart';

/// Where the app's own Back goes from here: the system's Back, a remote's, Escape where it stands for Back, an
/// `AppBar`'s button and `popRoute` call [onBack]. A browser's Back goes where its history says.
///
/// What asks before it is left is a [PopScope]. What is nearer to the content goes first: one inside this handler, or
/// beside it, before it; one around it once [onBack] is null.
class BackHandler extends StatelessWidget {
  const BackHandler({super.key, required this.onBack, required this.child});

  /// Null while there is nowhere to go back to.
  final VoidCallback? onBack;

  final Widget child;

  @override
  Widget build(BuildContext context) => BackTaker(
    takes: onBack != null && KeptAlive.shownOf(context),
    onBack: () => onBack?.call(),
    child: child,
  );
}

/// What follows an address, told of each step back that opens below it.
abstract interface class BackWatch {
  void opened(BackStep step);
  void closed(BackStep step);
}

/// A step back while a route takes it.
abstract interface class BackStep {
  ModalRoute<Object?>? get route;

  /// The greater, the further in.
  int get depth;
}

class BackScope extends InheritedWidget {
  const BackScope({super.key, required this.watch, required super.child});

  final BackWatch watch;

  @override
  bool updateShouldNotify(BackScope old) => false;
}

enum _Asking { held, guards }

// What a route's pop disposition is being read for; null: for a pop, which every step takes.
_Asking? _asking;

T _asked<T>(_Asking of, T Function() read) {
  final before = _asking;
  _asking = of;
  try {
    return read();
  } finally {
    _asking = before;
  }
}

/// [read] with every step back letting its route go: what still refuses holds more than a step.
T readHeld<T>(T Function() read) => _asked(_Asking.held, read);

/// Whether [route] refuses a pop for more than going a step back.
bool holdsBack(Route<Object?> route) =>
    readHeld(() => route.popDisposition == RoutePopDisposition.doNotPop);

/// Whether a step back takes on [route]: what is around it there leaves it the Back.
bool stepTakesBack(Route<Object?> route) =>
    _takers.any((each) => each.route == route);

Route<Object?>? topRoute(NavigatorState? navigator) {
  Route<Object?>? top;
  navigator?.popUntil((route) {
    top = route;
    return true;
  });
  return top;
}

/// [BackHandler], and what a frame takes Back with.
class BackTaker extends StatefulWidget {
  const BackTaker({
    super.key,
    required this.takes,
    required this.onBack,
    this.holdsUnder,
    required this.child,
  });

  final bool takes;
  final VoidCallback onBack;

  /// Whether it takes Back for more than a step, as a frame with its drawer open does. Null: a step, never more.
  final bool Function()? holdsUnder;

  final Widget child;

  @override
  State<BackTaker> createState() => _BackTakerState();
}

/// Those that take now, on every route.
final _takers = <_BackTakerState>[];

class _BackTakerState extends State<BackTaker> implements BackStep {
  late final _entry = _Entry(_popped, () => _holds);
  BackWatch? _watch;

  @override
  ModalRoute<Object?>? route;

  @override
  int get depth => (context as Element).depth;

  bool get _holds => widget.holdsUnder?.call() ?? false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(BackTaker old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _enter(null);
    super.dispose();
  }

  void _sync() => _enter(widget.takes ? ModalRoute.of(context) : null);

  // The route has the entry only while it takes: it tells the system of each it gets or loses.
  void _enter(ModalRoute<Object?>? to) {
    if (to == route) return;
    if (route case final from?) {
      _takers.remove(this);
      _watch?.closed(this);
      from.unregisterPopEntry(_entry);
    }
    route = to;
    if (to == null) return;
    _takers.add(this);
    to.registerPopEntry(_entry);
    _watch = widget.holdsUnder == null
        ? context.getInheritedWidgetOfExactType<BackScope>()?.watch
        : null;
    _watch?.opened(this);
  }

  // Every entry of the route is told of the pop. One acts, and after all have been told, as they ask one another.
  void _popped() {
    final here = route;
    if (here == null || menuTakesBack(context)) return;
    final first = _takers.where((each) => each.route == here).reduce((a, b) {
      final (over, under) = (b._holds, a._holds);
      if (over != under) return over ? b : a;
      return b.depth >= a.depth ? b : a;
    });
    if (first != this || !_holds && _waits(here)) return;
    // A drawer or a sheet of the route's own lies over the step, and closes first.
    final over = !_holds && here.willHandlePopInternally;
    scheduleMicrotask(() {
      if (!mounted) return;
      if (over) {
        here.navigator?.pop();
      } else {
        widget.onBack();
      }
    });
  }

  // Whether what holds [here] has its say before this one: a `PopScope` inside it or beside it, as nearer to the
  // content. One around it has its say once this one takes no more.
  bool _waits(ModalRoute<Object?> here) {
    if (_asked(_Asking.guards, () => here.popDisposition) !=
        RoutePopDisposition.doNotPop) {
      return false;
    }
    final around = <Element>{};
    context.visitAncestorElements((each) {
      around.add(each);
      return true;
    });
    // Whether a `PopScope` holds at all, and whether one does that is nearer.
    var found = false, nearer = false;
    void visit(Element element, bool front) {
      final widget = element.widget;
      // The routes of a navigator within have their own.
      if (nearer || widget is Navigator) return;
      if (widget is PopScope && !widget.canPop) {
        found = true;
        nearer = front && !around.contains(element);
      }
      final shown = front && (widget is! InFront || widget.shown);
      element.visitChildren((child) => visit(child, shown));
    }

    (here.subtreeContext as Element?)?.visitChildren(
      (child) => visit(child, true),
    );
    // With none, what holds is a pop entry of another kind, of which no place is known.
    return nearer || !found;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

final class _Entry extends PopEntry<Object?> implements ValueListenable<bool> {
  _Entry(this.popped, this.holds);

  final VoidCallback popped;
  final bool Function() holds;

  @override
  ValueListenable<bool> get canPopNotifier => this;

  @override
  bool get value => switch (_asking) {
    null => false,
    _Asking.guards => true,
    _Asking.held => !holds(),
  };

  // It changes by being registered and unregistered alone.
  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (!didPop) popped();
  }
}
