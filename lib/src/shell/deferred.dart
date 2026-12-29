import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../web/reload_page.dart';
import 'empty_state.dart';
import 'shell_words.dart';

/// A part of the app that is loaded when it is first asked for: the `loadLibrary` of a `deferred as` import, or any load
/// done once. All who ask share one load; one that failed is started again by the next.
///
/// Its listeners are told as a load ends. Keep one for each part, in a `final` beside the import.
class DeferredPart extends ChangeNotifier {
  DeferredPart(this._load);

  final Future<void> Function() _load;
  Future<void>? _loading;
  bool _ready = false;
  Object? _error;

  bool get isReady => _ready;

  /// What the last load threw; null while one runs and once one has succeeded.
  Object? get error => _error;

  /// Loads it, or answers the load that runs or has succeeded. Throws what that load threw, which is also given to
  /// `FlutterError.reportError`.
  Future<void> load() => _loading ??= _run();

  Future<void> _run() async {
    _error = null;
    try {
      // In a task of its own, so that nothing is told of it while the one who asked is still being built.
      await Future<void>.microtask(_load);
      _ready = true;
      notifyListeners();
    } catch (error, stack) {
      _loading = null;
      _error = error;
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'caney',
          context: ErrorDescription('while loading a deferred part'),
        ),
      );
      notifyListeners();
      rethrow;
    }
  }
}

/// What a [DeferredPart] draws: nothing for a quarter of a second, then that it is loading, then [builder]'s; where the
/// load failed, that it did, with a button to try again and, in a browser, one that loads the page again.
///
/// It fills the room it is given, so it goes where a page or a pane goes.
class DeferredView extends StatefulWidget {
  const DeferredView({super.key, required this.part, required this.builder});

  final DeferredPart part;

  /// Called once the part is here: what it names of the deferred library is safe to use.
  final WidgetBuilder builder;

  @override
  State<DeferredView> createState() => _DeferredViewState();
}

class _DeferredViewState extends State<DeferredView> {
  static const _quiet = Duration(milliseconds: 250);

  bool _slow = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.part.addListener(_changed);
    _ask();
  }

  @override
  void didUpdateWidget(DeferredView old) {
    super.didUpdateWidget(old);
    if (old.part == widget.part) return;
    old.part.removeListener(_changed);
    widget.part.addListener(_changed);
    _ask();
  }

  @override
  void dispose() {
    widget.part.removeListener(_changed);
    _timer?.cancel();
    super.dispose();
  }

  void _changed() => setState(() {});

  void _ask() {
    _timer?.cancel();
    _slow = false;
    if (widget.part.isReady) return;
    _timer = Timer(_quiet, () => setState(() => _slow = true));
    // Its failure is read from the part.
    widget.part.load().ignore();
  }

  @override
  Widget build(BuildContext context) {
    final part = widget.part;
    if (part.isReady) {
      _timer?.cancel();
      return widget.builder(context);
    }
    final words = ShellWords.of(context);
    if (part.error != null) {
      final reload = pageReload;
      return EmptyState(
        icon: Icons.cloud_off,
        title: words.partFailed,
        body: reload == null ? null : words.partUpdated,
        problem: true,
        actions: [
          FilledButton(
            onPressed: () => setState(_ask),
            child: Text(words.tryAgain),
          ),
          if (reload != null)
            TextButton(onPressed: reload, child: Text(words.reloadPage)),
        ],
      );
    }
    if (!_slow) return const SizedBox.shrink();
    return Center(
      child: SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          semanticsLabel: words.partLoading,
        ),
      ),
    );
  }
}
