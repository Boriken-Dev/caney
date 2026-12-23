import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../look.dart';
import '../../windows.dart';
import 'breakpoints.dart';
import 'frame_drawer.dart';
import 'frame_panels.dart';
import 'frame_phone_bar.dart';
import 'kept_alive.dart';
import 'layout.dart';
import 'notices.dart';
import 'panels.dart';
import 'section.dart';
import 'section_rail.dart';
import 'shell_look.dart';
import 'shell_words.dart';
import 'split.dart';

/// What the widgets inside a [ShellFrame] may ask of it: [ShellFrame.of].
abstract interface class ShellFrameControl {
  /// The form the frame draws at its width.
  ShellForm get form;

  /// The section shown, or null while there is none.
  String? get section;

  /// Chooses the section [id], as the rail does.
  void select(String id);

  /// Whether there is a drawer to open: the rail and the side pane below `compact`, the side pane
  /// on a phone.
  bool get hasNavigation;

  /// Opens the drawer, when there is one.
  void openNavigation();

  /// The part that takes the work area; [PanelFocus.none] when each is where the layout puts it.
  PanelFocus get focus;

  /// Gives the work area to [focus], or back with [PanelFocus.none]. A panel takes it only while it
  /// is beside the main view or a sheet over it; asked of any other this does nothing.
  void setFocus(PanelFocus focus);

  /// How the panel in [slot] is drawn now: null when it is not.
  PanelPlacement? placement(PanelSlot slot);

  /// The placement the person pinned for the panel in [slot], or null when the width decides.
  PanelPlacement? pinned(PanelSlot slot);

  /// Whether a panel can go out to a window: there is an [AppWindows] that has them.
  bool get canOpenWindows;

  /// Sends the panel in [slot] out to a window of its own, through [AppWindows.open]: call it in the
  /// person's click, with nothing awaited first. Where no window opens it is pinned beside the main
  /// view.
  void openWindow(PanelSlot slot);

  /// Pins [placement] for the panel in [slot], or with null lets the width decide; a window it was
  /// in closes.
  void place(PanelSlot slot, PanelPlacement? placement);

  /// Closes the panel in [slot], and the window it was in.
  void closePanel(PanelSlot slot);
}

/// The frame of an app's window, laid out by the width: the top bar, notices under it, the rail of
/// [sections] (or a drawer, or a bar on a phone), the section's side pane and main view, panels at
/// the right and the bottom, a dock and a status bar.
///
/// Each slot is the app's: the frame places it, sizes it and remembers what the person changed
/// through [layout], by section, and nowhere else. It never calls [ShellLayout.load]: it draws at
/// once and follows the layout when the text has been read.
///
/// Each section's main view is built when first shown and kept alive (a [KeptAlive]) while
/// another is, unless its [AppSection.keep] is false. It sits in a [Navigator] of the frame's own: a route pushed with
/// `Navigator.of(context)` from a section covers that main view only, under the bars, the rail,
/// the panels and the dock, and choosing a section takes it away; a route pushed on the app's own
/// navigator (`rootNavigator: true`, a dialog) covers the whole window.
///
/// [dock] (a player, a call) lies along the bottom of the frame, above the phone bar on a phone,
/// and keeps its state through a change of section, of width and of form. [over] is drawn over
/// everything but the frame's sheets and drawer, and takes only the pointers its own children
/// take; [ShellFrame.areaOf] tells it where the work area is.
///
/// The back key or gesture closes the drawer, a panel's sheet or full screen, then a route in the
/// frame, before the app's own routes. Safe areas (a notch, a home indicator) are padded once: by
/// the top bar or what is first at the top, by the last bar at the bottom; where nothing takes
/// one, the section's views have it in their `MediaQuery` padding.
class ShellFrame extends StatefulWidget {
  const ShellFrame({
    super.key,
    required this.sections,
    required this.layout,
    this.breakpoints = const ShellBreakpoints(),
    this.section,
    this.onSection,
    this.topBar,
    this.topBarOver = const {},
    this.strips = const [],
    this.railHead,
    this.railFoot,
    this.right,
    this.bottom,
    this.dock,
    this.statusBar,
    this.notices,
    this.over,
    this.phoneBarCount = 4,
    this.sideWidth = 280,
  }) : assert(
         (section == null) == (onSection == null),
         'give section and onSection together, or neither',
       ),
       assert(phoneBarCount > 0, 'the phone bar holds at least one section');

  /// The app's sections, in the rail's order.
  final List<AppSection> sections;

  /// What the frame remembers.
  final ShellLayout layout;

  final ShellBreakpoints breakpoints;

  /// The section to show, when the app owns it (from the address, for one): the frame shows it and
  /// calls [onSection] when the person chooses another, and neither reads nor writes
  /// [ShellLayout.section]. Null: the layout's.
  final String? section;
  final ValueChanged<String>? onSection;

  /// Across the top. The frame pads it for the safe area at the top.
  final Widget? topBar;

  /// The forms in which [topBar] lies over the sections, which draw from the top of the frame and
  /// have its height added to their top padding in `MediaQuery`, as a body under an `AppBar`.
  final Set<ShellForm> topBarOver;

  /// Full-width notices under the top bar (offline, a session about to end).
  final List<Widget> strips;

  /// The app's slots above and below the rail's entries (an account, a bell); on a phone, in the
  /// sheet that More opens.
  final Widget? railHead, railFoot;

  /// The panels at the right (or, with [ShellPanel.atStart], beside the rail) and the bottom; [ShellLayout.panelOpen] says whether each is open.
  final ShellPanel? right, bottom;

  /// Along the bottom, above the status bar; above the phone bar on a phone. Null takes no room.
  final Widget? dock;

  /// Along the very bottom, above the phone bar.
  final Widget? statusBar;

  /// The main window's notices; the frame makes a queue of its own when null. [ShellNotices.of]
  /// finds it below the frame.
  final ShellNotices? notices;

  /// Over the frame, under its sheets and drawer (a floating panel of the app's own).
  final Widget? over;

  /// How many sections the phone bar shows before More.
  final int phoneBarCount;

  /// The side pane's width before the person changes it.
  final double sideWidth;

  /// What the frame above [context] does.
  static ShellFrameControl of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_FrameScope>();
    assert(scope != null, 'no ShellFrame above this widget');
    return scope!.state;
  }

  /// The work area of the frame above [context] (right of the rail, between the bars), in the
  /// coordinates of the frame's [over] slot.
  static Rect areaOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_AreaScope>();
    assert(scope != null, 'no ShellFrame above this widget');
    return scope!.area;
  }

  @override
  State<ShellFrame> createState() => _ShellFrameState();
}

class _ShellFrameState extends State<ShellFrame> implements ShellFrameControl {
  final _scaffold = GlobalKey<ScaffoldState>();
  final _navigator = GlobalKey<NavigatorState>();
  final _mainKey = GlobalKey(debugLabel: 'main');
  final _sideKey = GlobalKey(debugLabel: 'side');
  final _dockKey = GlobalKey(debugLabel: 'dock');
  final _stackKey = GlobalKey(debugLabel: 'frame');
  final _workKey = GlobalKey(debugLabel: 'work');
  final _overBarKey = GlobalKey(debugLabel: 'bar over');
  final _noticeKey = GlobalKey(debugLabel: 'notice');
  final _bodyKeys = {
    PanelSlot.right: GlobalKey(debugLabel: 'right panel'),
    PanelSlot.bottom: GlobalKey(debugLabel: 'bottom panel'),
  };
  late final _routes = _Routes(_routesChanged);
  // Tells the windows that panels went out to that the frame was built again.
  final _windowChanges = ValueNotifier(0);

  ShellNotices? _ownNotices;
  ShellNotices get _notices =>
      widget.notices ?? (_ownNotices ??= ShellNotices());

  final _shown = <String>{};
  String? _lastShown;
  ShellForm _form = ShellForm.labelledRail;
  double _width = 0;
  PanelFocus _focus = PanelFocus.none;
  bool _measuring = false;
  Rect _area = Rect.zero;
  double? _overHeight;

  // Panels out in a window, and the placement each had before it went.
  final _out = <PanelSlot, AppWindowHandle>{};
  final _before = <PanelSlot, PanelPlacement?>{};

  @override
  void initState() {
    super.initState();
    widget.layout.addListener(_layoutChanged);
    // Every Navigator autofocuses its own node, so the frame's would hold the focus at start and the
    // first Tab would land in the main view. Autofocus is applied in a microtask after the frame.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        final node = _navigator.currentState?.focusNode;
        if (mounted && node != null && node.hasPrimaryFocus) {
          node.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
        }
      });
    });
  }

  @override
  void didUpdateWidget(ShellFrame old) {
    super.didUpdateWidget(old);
    if (old.layout != widget.layout) {
      old.layout.removeListener(_layoutChanged);
      widget.layout.addListener(_layoutChanged);
    }
    if (old.notices != widget.notices && widget.notices != null) {
      _ownNotices?.dispose();
      _ownNotices = null;
    }
  }

  bool get _scaffoldOpen => _scaffold.currentState?.isDrawerOpen ?? false;
  bool get _drawerOpen => hasNavigation && _scaffoldOpen;

  /// An empty drawer in place of one that is open and has nothing to hold any more (a wider window,
  /// a section with no side pane), closed after the frame: a drawer taken away while open leaves its
  /// step for the back key behind.
  Widget? _leavingDrawer() {
    if (!_scaffoldOpen) return null;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && !hasNavigation) _scaffold.currentState?.closeDrawer();
    });
    return FrameDrawer(width: drawerWidth(_width));
  }

  @override
  void dispose() {
    widget.layout.removeListener(_layoutChanged);
    final out = [..._out.values];
    _out.clear();
    for (final window in out) {
      window.close();
    }
    _ownNotices?.dispose();
    _windowChanges.dispose();
    super.dispose();
  }

  ShellLayout get _layout => widget.layout;

  void _layoutChanged() {
    for (final MapEntry(key: slot, value: window) in [..._out.entries]) {
      final open = _layout.panelOpen(slot);
      final pinned = _layout.panelPlacement(slot);
      if (open && pinned == PanelPlacement.window) continue;
      _out.remove(slot);
      final before = _before.remove(slot);
      window.close();
      if (!open && pinned == PanelPlacement.window) {
        _layout.setPanelPlacement(slot, before);
      }
    }
    if (_slotOf(_focus) case final slot? when !_layout.panelOpen(slot)) {
      _focus = PanelFocus.none;
    }
    if (mounted) setState(() {});
  }

  void _routesChanged() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  // The control.

  @override
  ShellForm get form => _form;

  List<AppSection> get _sections => widget.sections;

  @override
  String? get section {
    final want = widget.section ?? _layout.section;
    for (final each in _sections) {
      if (each.id == want) return want;
    }
    return _sections.firstOrNull?.id;
  }

  AppSection? get _current {
    final id = section;
    for (final each in _sections) {
      if (each.id == id) return each;
    }
    return null;
  }

  @override
  void select(String id) {
    final onSection = widget.onSection;
    if (onSection != null) {
      onSection(id);
    } else {
      _layout.select(id);
    }
    final chosen = _sections.where((s) => s.id == id).firstOrNull;
    if (_drawerOpen && _form == ShellForm.drawer && chosen?.side == null) {
      _scaffold.currentState?.closeDrawer();
    }
  }

  bool get _hasRail =>
      _sections.length >= 2 ||
      widget.railHead != null ||
      widget.railFoot != null;

  @override
  bool get hasNavigation => switch (_form) {
    ShellForm.drawer => _hasRail || _current?.side != null,
    ShellForm.phone => _current?.side != null,
    _ => false,
  };

  @override
  void openNavigation() {
    if (hasNavigation) _scaffold.currentState?.openDrawer();
  }

  static PanelSlot? _slotOf(PanelFocus focus) => switch (focus) {
    PanelFocus.right => PanelSlot.right,
    PanelFocus.bottom => PanelSlot.bottom,
    _ => null,
  };

  bool _canTake(PanelFocus focus) {
    final slot = _slotOf(focus);
    return slot == null ||
        switch (placement(slot)) {
          PanelPlacement.side || PanelPlacement.sheet => true,
          _ => false,
        };
  }

  @override
  PanelFocus get focus => _canTake(_focus) ? _focus : PanelFocus.none;

  @override
  void setFocus(PanelFocus focus) {
    if (_focus != focus && _canTake(focus)) setState(() => _focus = focus);
  }

  ShellPanel? _panel(PanelSlot slot) =>
      slot == PanelSlot.right ? widget.right : widget.bottom;

  @override
  PanelPlacement? placement(PanelSlot slot) {
    if (_panel(slot) == null || !_layout.panelOpen(slot)) return null;
    if (_out.containsKey(slot)) return PanelPlacement.window;
    final pinned = _layout.panelPlacement(slot);
    if (pinned == PanelPlacement.hidden) return null;
    // A panel remembered in a window opens none until the person asks: a browser wants a click.
    if (pinned != null && pinned != PanelPlacement.window) return pinned;
    return placementByWidth(_width, widget.breakpoints);
  }

  @override
  PanelPlacement? pinned(PanelSlot slot) => _layout.panelPlacement(slot);

  @override
  bool get canOpenWindows => AppWindows.maybeOf(context)?.available ?? false;

  @override
  void openWindow(PanelSlot slot) {
    final panel = _panel(slot);
    final windows = AppWindows.maybeOf(context);
    if (panel == null || windows == null || _out.containsKey(slot)) return;
    final pinned = _layout.panelPlacement(slot);
    AppWindowHandle? opened;
    opened = windows.open(
      WindowRequest(
        kind: 'panel',
        title: panel.windowTitle ?? panel.title,
        size: panel.windowSize,
        builder: (_) => PanelWindow(
          panel: () => mounted ? _panel(slot) : null,
          app: () => mounted ? context : null,
          changes: _windowChanges,
          onBack: () => _out[slot]?.close(),
        ),
        onClosed: () => _windowGone(slot, opened),
      ),
    );
    if (opened == null) {
      _layout
        ..setPanelPlacement(slot, PanelPlacement.side)
        ..setPanelOpen(slot, true);
      return;
    }
    if (_focus != PanelFocus.none) _focus = PanelFocus.none;
    // The layout first: a window listed while the layout has not both is closed (_layoutChanged).
    _layout
      ..setPanelPlacement(slot, PanelPlacement.window)
      ..setPanelOpen(slot, true);
    _out[slot] = opened;
    _before[slot] = pinned == PanelPlacement.window ? null : pinned;
    setState(() {});
  }

  void _windowGone(PanelSlot slot, AppWindowHandle? window) {
    if (window == null || !identical(_out[slot], window)) return;
    _out.remove(slot);
    final before = _before.remove(slot);
    if (!mounted) return;
    _layout.setPanelPlacement(slot, before);
    setState(() {});
  }

  @override
  void place(PanelSlot slot, PanelPlacement? placement) {
    final window = _out.remove(slot);
    _before.remove(slot);
    window?.close();
    _layout.setPanelPlacement(slot, placement);
    setState(() {});
  }

  @override
  void closePanel(PanelSlot slot) => _layout.setPanelOpen(slot, false);

  // Back: the drawer, a sheet or a full-screen panel, then a route in the frame.

  List<PanelSlot> get _overlaid => [
    for (final slot in PanelSlot.values)
      if (slot != _slotOf(focus))
        if (placement(slot)
            case PanelPlacement.sheet || PanelPlacement.fullScreen)
          slot,
  ];

  bool get _nestedCanPop => _navigator.currentState?.canPop() ?? false;

  void _back() {
    if (_drawerOpen) {
      _scaffold.currentState?.closeDrawer();
    } else if (_overlaid case [..., final top]) {
      closePanel(top);
    } else if (_nestedCanPop) {
      unawaited(_navigator.currentState?.maybePop());
    }
  }

  // Measuring: the work area for `over`, and the height of a bar that lies over the sections.

  void _measureLater() {
    if (_measuring) return;
    _measuring = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _measuring = false;
      if (!mounted) return;
      final stack = _stackKey.currentContext?.findRenderObject();
      final work = _workKey.currentContext?.findRenderObject();
      var area = _area;
      if (stack is RenderBox &&
          work is RenderBox &&
          stack.hasSize &&
          work.hasSize &&
          work.attached) {
        area = work.localToGlobal(Offset.zero, ancestor: stack) & work.size;
      }
      final bar = _overBarKey.currentContext?.findRenderObject();
      final over = bar is RenderBox && bar.hasSize ? bar.size.height : null;
      if (area != _area || (over != null && over != _overHeight)) {
        setState(() {
          _area = area;
          _overHeight = over ?? _overHeight;
        });
      }
    });
  }

  // Building.

  Widget _region(double order, Widget child) => FocusTraversalOrder(
    order: NumericFocusOrder(order),
    child: FocusTraversalGroup(child: child),
  );

  Widget _rail({required bool labelled, List<AppSection>? sections}) =>
      SectionRail(
        sections: sections ?? _sections,
        selected: section ?? '',
        onSelect: select,
        labelled: labelled,
        head: widget.railHead,
        foot: widget.railFoot,
      );

  Widget? _sideView() {
    final current = _current;
    final side = current?.side;
    if (current == null || side == null) return null;
    return KeyedSubtree(
      key: _sideKey,
      child: KeyedSubtree(
        key: ValueKey(current.id),
        child: Builder(builder: side),
      ),
    );
  }

  Widget _mainView() => KeyedSubtree(
    key: _mainKey,
    child: Navigator(
      key: _navigator,
      // The first route would take the focus from the top bar at start; a route pushed later takes
      // it (_Routes).
      requestFocus: false,
      observers: [_routes],
      onGenerateRoute: (settings) => PageRouteBuilder<void>(
        settings: settings,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => const _Sections(),
      ),
    ),
  );

  Widget _panelView(PanelSlot slot) => PanelView(
    panel: _panel(slot)!,
    bodyKey: _bodyKeys[slot]!,
    controls: LayoutControls(slot: slot),
  );

  @override
  Widget build(BuildContext context) {
    // A panel's window takes these from the frame: read here so that a change builds the frame, and
    // tell the windows after the frame (they are not below it, so not during its build).
    Theme.of(context);
    Directionality.of(context);
    ShellWords.of(context);
    if (_out.isNotEmpty) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        for (final MapEntry(key: slot, value: window) in [..._out.entries]) {
          if (_panel(slot) == null) window.close();
        }
        _windowChanges.value++;
      });
    }
    return _build(context);
  }

  Widget _build(BuildContext context) => ShellNoticesScope(
    notices: _notices,
    child: LayoutBuilder(
      builder: (context, box) {
        _width = box.maxWidth;
        _form = widget.breakpoints.formFor(box.maxWidth);
        final shown = section;
        if (shown != null) _shown.add(shown);
        for (final each in _sections) {
          if (!each.keep && each.id != shown) _shown.remove(each.id);
        }
        if (shown != _lastShown) {
          if (_lastShown != null) {
            SchedulerBinding.instance.addPostFrameCallback((_) {
              _navigator.currentState?.popUntil((route) => route.isFirst);
            });
          }
          _lastShown = shown;
        }
        _measureLater();
        return _FrameScope(
          state: this,
          // Every build tells the widgets that asked: the frame's state is read through it.
          version: Object(),
          child: PopScope<Object?>(
            canPop: !_drawerOpen && _overlaid.isEmpty && !_nestedCanPop,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _back();
            },
            child: FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: _AreaScope(
                area: _area,
                // A bar or a strip may grow without the frame being built.
                child: NotificationListener<SizeChangedLayoutNotification>(
                  onNotification: (_) {
                    _measureLater();
                    return false;
                  },
                  child: _scaffoldFor(context),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _scaffoldFor(BuildContext context) {
    final tokens = LookTokens.of(context);
    final side = _sideView();
    final drawer = hasNavigation
        ? FrameDrawer(
            width: drawerWidth(_width),
            rail: _form == ShellForm.drawer && _hasRail
                ? _rail(labelled: true)
                : null,
            side: side,
          )
        : _leavingDrawer();
    final overlaid = _overlaid;
    final fullScreen = overlaid.any(
      (slot) => placement(slot) == PanelPlacement.fullScreen,
    );
    // What lies under a sheet keeps its place but takes no focus; under a full-screen panel it is
    // not drawn either. The rest stays built, so nothing of it starts again.
    final under = [
      _body(context, side),
      if (widget.over case final over?) _region(4.5, over),
    ];
    return Scaffold(
      key: _scaffold,
      backgroundColor: tokens.bg,
      drawer: drawer,
      onDrawerChanged: (_) => setState(() {}),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Stack(
          key: _stackKey,
          fit: StackFit.expand,
          children: [
            for (final part in under)
              _Hidden(
                hidden: fullScreen,
                focusable: overlaid.isEmpty,
                child: part,
              ),
            for (final slot in overlaid)
              _region(
                slot == PanelSlot.right ? 5 : 6,
                placement(slot) == PanelPlacement.sheet
                    ? PanelSheet(
                        slot: slot,
                        atStart: _atStart(slot),
                        size: _layout.panelSize(slot) ?? _panel(slot)!.size,
                        onClose: () => closePanel(slot),
                        child: _panelView(slot),
                      )
                    : PanelFullScreen(
                        onClose: () => closePanel(slot),
                        child: _panelView(slot),
                      ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, Widget? side) {
    final form = _form;
    final over = widget.topBarOver.contains(form) && widget.topBar != null;
    final bottoms = _bottoms(context);
    final top = [
      if (widget.topBar case final bar?)
        _region(1, SafeArea(bottom: false, child: bar)),
      if (widget.strips.isNotEmpty)
        _region(
          1.5,
          _Unpad(
            top: widget.topBar != null,
            child: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.strips,
              ),
            ),
          ),
        ),
    ];
    final middle = _Unpad(
      top: top.isNotEmpty && !over,
      bottom: bottoms.isNotEmpty,
      child: _middle(context, side),
    );
    if (!over) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...top,
          Expanded(child: middle),
          ...bottoms,
        ],
      );
    }
    final height =
        _overHeight ??
        MediaQuery.paddingOf(context).top + ShellLook.of(context).barHeight;
    return Stack(
      fit: StackFit.expand,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _UnderBar(height: height, child: middle),
            ),
            ...bottoms,
          ],
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SizeChangedLayoutNotifier(
            child: Column(
              key: _overBarKey,
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: top,
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _bottoms(BuildContext context) {
    final bar = _phoneBar(context);
    final parts = [
      if (widget.dock case final dock?)
        _region(8, KeyedSubtree(key: _dockKey, child: dock)),
      if (widget.statusBar case final status?) _region(9, status),
      ?bar,
    ];
    return [
      for (final (index, part) in parts.indexed)
        _Unpad(
          top: true,
          bottom: index < parts.length - 1,
          child: index == parts.length - 1
              ? SafeArea(top: false, child: part)
              : part,
        ),
    ];
  }

  Widget? _phoneBar(BuildContext context) {
    if (_form != ShellForm.phone || !_hasRail) return null;
    final extra = widget.railHead != null || widget.railFoot != null;
    final (:bar, :rest) = phoneBarSplit(
      _sections,
      widget.phoneBarCount,
      extra: extra,
    );
    final more = rest.isNotEmpty || extra;
    final shown = section;
    return _region(
      10,
      PhoneBar(
        sections: bar,
        selected: shown,
        onSelect: select,
        moreSelected: more && !bar.any((s) => s.id == shown),
        onMore: more
            ? () => showMoreSheet(
                context,
                rest: rest,
                selected: shown,
                onSelect: select,
                head: widget.railHead,
                foot: widget.railFoot,
              )
            : null,
      ),
    );
  }

  Widget _middle(BuildContext context, Widget? side) {
    final form = _form;
    final tokens = LookTokens.of(context);
    final railShown =
        _hasRail &&
        (form == ShellForm.iconRail || form == ShellForm.labelledRail);
    return Stack(
      fit: StackFit.expand,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (railShown) ...[
              _region(
                2,
                SafeArea(
                  left: false,
                  right: false,
                  child: _rail(labelled: form == ShellForm.labelledRail),
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, color: tokens.border),
            ],
            Expanded(
              child: SizeChangedLayoutNotifier(
                child: KeyedSubtree(
                  key: _workKey,
                  child: _work(context, railShown ? side : null),
                ),
              ),
            ),
          ],
        ),
        if (!_bottomBeside) _noticeView(),
      ],
    );
  }

  /// Whether the bottom panel lies under the main view, where a notice would cover it.
  bool get _bottomBeside =>
      placement(PanelSlot.bottom) == PanelPlacement.side &&
      focus == PanelFocus.none;

  Widget _noticeView() => Positioned(
    left: 0,
    right: 0,
    bottom: 0,
    child: _region(7, NoticeView(key: _noticeKey, notices: _notices)),
  );

  bool _atStart(PanelSlot slot) =>
      slot == PanelSlot.right && (_panel(slot)?.atStart ?? false);

  Widget _work(BuildContext context, Widget? side) {
    final words = ShellWords.of(context);
    final current = _current;
    final focus = this.focus;
    final main = _mainView();
    const placeholder = SizedBox.expand();
    final showSide =
        side != null && current != null && !_layout.sideCollapsed(current.id);
    final rightSide = placement(PanelSlot.right) == PanelPlacement.side;
    final bottomSide = placement(PanelSlot.bottom) == PanelPlacement.side;

    final mainPart = _region(4, focus == PanelFocus.main ? placeholder : main);
    Widget center = mainPart;
    if (showSide) {
      final id = current.id;
      center = SplitPane(
        first: _region(3, side),
        second: mainPart,
        size: _layout.sideWidth(id) ?? widget.sideWidth,
        defaultSize: widget.sideWidth,
        minSize: 160,
        otherMin: 240,
        label: words.resizeSide,
        onChanged: (width) => _layout.setSideWidth(id, width),
        onEnd: (width) => _layout.setSideWidth(id, width, keep: true),
      );
    }
    Widget split(PanelSlot slot, Widget first) {
      final panel = _panel(slot)!;
      final mine = slot == PanelSlot.right
          ? PanelFocus.right
          : PanelFocus.bottom;
      final vertical = slot == PanelSlot.bottom;
      final atStart = _atStart(slot);
      final beside = _region(
        vertical
            ? 6
            : atStart
            ? 2.5
            : 5,
        focus == mine
            ? placeholder
            : vertical
            ? _Unpad(top: true, child: _panelView(slot))
            : _panelView(slot),
      );
      final rest = vertical ? _Unpad(bottom: true, child: first) : first;
      return SplitPane(
        axis: vertical ? Axis.vertical : Axis.horizontal,
        sized: atStart ? SplitPart.first : SplitPart.second,
        first: atStart ? beside : rest,
        second: atStart ? rest : beside,
        size: _layout.panelSize(slot) ?? panel.size,
        defaultSize: panel.size,
        minSize: panel.minSize,
        maxSize: panel.maxSize,
        otherMin: 120,
        label: words.resizePanel(panel.title),
        onChanged: (size) => _layout.setPanelSize(slot, size),
        onEnd: (size) => _layout.setPanelSize(slot, size, keep: true),
      );
    }

    if (_bottomBeside) {
      center = Stack(fit: StackFit.expand, children: [center, _noticeView()]);
    }
    var normal = center;
    if (bottomSide) normal = split(PanelSlot.bottom, normal);
    if (rightSide) normal = split(PanelSlot.right, normal);
    final Widget? taken = switch (focus) {
      PanelFocus.none => null,
      PanelFocus.main => _region(4, main),
      PanelFocus.right => _region(5, _panelView(PanelSlot.right)),
      PanelFocus.bottom => _region(6, _panelView(PanelSlot.bottom)),
    };
    return Stack(
      fit: StackFit.expand,
      children: [
        _Hidden(hidden: taken != null, child: normal),
        ?taken,
      ],
    );
  }
}

/// [child] without the top or bottom padding of the `MediaQuery` where it is.
class _Unpad extends StatelessWidget {
  const _Unpad({this.top = false, this.bottom = false, required this.child});

  final bool top, bottom;
  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.removePadding(
    context: context,
    removeTop: top,
    removeBottom: bottom,
    child: child,
  );
}

/// [child] under a bar [height] high, with that height as its top padding, as a body under an
/// `AppBar` has.
class _UnderBar extends StatelessWidget {
  const _UnderBar({required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(top: height),
        viewPadding: media.viewPadding.copyWith(
          top: media.viewPadding.top > height ? media.viewPadding.top : height,
        ),
      ),
      child: child,
    );
  }
}

/// Counts the routes of the frame's navigator, so that back knows whether it can pop one.
class _Routes extends NavigatorObserver {
  _Routes(this.changed);

  final VoidCallback changed;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null && route is ModalRoute) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        final context = route.subtreeContext;
        if (route.isActive && context != null && context.mounted) {
          FocusScope.of(context).requestFocus();
        }
      });
    }
    changed();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => changed();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      changed();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      changed();
}

class _FrameScope extends InheritedWidget {
  const _FrameScope({
    required this.state,
    required this.version,
    required super.child,
  });

  final _ShellFrameState state;
  final Object version;

  @override
  bool updateShouldNotify(_FrameScope old) => version != old.version;
}

class _AreaScope extends InheritedWidget {
  const _AreaScope({required this.area, required super.child});

  final Rect area;

  @override
  bool updateShouldNotify(_AreaScope old) => area != old.area;
}

/// The sections' main views, each built when first shown and kept alive after.
class _Sections extends StatelessWidget {
  const _Sections();

  @override
  Widget build(BuildContext context) {
    final frame = context
        .dependOnInheritedWidgetOfExactType<_FrameScope>()!
        .state;
    final shown = frame.section;
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final each in frame._sections)
          if (frame._shown.contains(each.id))
            KeptAlive(
              key: ValueKey(each.id),
              shown: each.id == shown,
              child: Builder(builder: each.main),
            ),
      ],
    );
  }
}

/// [child] kept built and laid out but not drawn, heard, focused or touched while [hidden].
class _Hidden extends StatelessWidget {
  const _Hidden({
    required this.hidden,
    this.focusable = true,
    required this.child,
  });

  /// Whether [child] is hidden; while it is not, [focusable] says whether it takes the focus.
  final bool hidden, focusable;
  final Widget child;

  @override
  Widget build(BuildContext context) => TickerMode(
    enabled: !hidden,
    child: ExcludeFocus(
      excluding: hidden || !focusable,
      child: ExcludeSemantics(
        excluding: hidden,
        child: IgnorePointer(
          ignoring: hidden,
          child: Opacity(opacity: hidden ? 0 : 1, child: child),
        ),
      ),
    ),
  );
}
