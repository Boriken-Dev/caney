import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../look.dart';
import 'id_rows.dart';
import 'shell_look.dart';
import 'shell_words.dart';
import 'side_pane.dart';
import 'tool_button.dart';

/// What is open in an [ItemTree], by the items' ids, so that it stays when the data is read again.
class TreeController extends ChangeNotifier {
  TreeController([Map<String, bool> turned = const {}]) : _turned = {...turned};

  final Map<String, bool> _turned;
  (String, Set<String>)? _shown;

  /// What was opened (true) and what was closed (false); any other item is as [ItemTree.startsOpen] says. To be kept and
  /// given back to the constructor.
  Map<String, bool> get turned => Map.unmodifiable(_turned);

  void open(String id) => _turn([id], true);
  void close(String id) => _turn([id], false);

  void _turn(Iterable<String> ids, bool open) {
    var changed = false;
    for (final id in ids) {
      changed = _turned[id] != open || changed;
      _turned[id] = open;
    }
    if (changed) notifyListeners();
  }

  /// Opens what the item [id] is in, scrolls it into view and puts the keyboard's place there, without the focus. [within]:
  /// the ids of what it is in, which spares the tree from looking for it.
  void show(String id, {Iterable<String> within = const []}) {
    _shown = (id, {...within});
    notifyListeners();
  }
}

/// What a row of an [ItemTree] shows after its arrow.
@immutable
class TreeRow {
  const TreeRow({
    this.leading,
    this.title,
    this.subtitle,
    this.trailing = const [],
  });

  final Widget? leading;

  /// Drawn in place of the item's name: of any height and colours. A screen reader is told the name.
  final Widget? title;
  final String? subtitle;

  /// Buttons at the row's end.
  final List<Widget> trailing;
}

/// Items one inside the other, to open, close and choose from.
///
/// One Tab stop: the arrow keys go through what shows, and open and close it. Rows are built when they are seen.
class ItemTree<T> extends StatefulWidget {
  const ItemTree({
    super.key,
    required this.roots,
    required this.children,
    required this.itemId,
    required this.name,
    this.row,
    this.label,
    this.selected,
    this.onSelect,
    this.controller,
    this.startsOpen,
    this.menu,
    this.drag,
    this.selectableText = false,
    this.padding = EdgeInsets.zero,
    this.scrolls = true,
  }) : assert(
         drag == null || !selectableText,
         'a row that can be dragged has no text to select',
       );

  final List<T> roots;

  /// What is in an item; with nothing in it the item has no arrow. Asked for each row that shows, whenever the tree is
  /// built, so keep the lists.
  final List<T> Function(T item) children;

  /// What an item is known by when the data is read again; no two in the tree have the same.
  final String Function(T item) itemId;

  /// What a screen reader is told and typing finds; the row's title, unless [row] gives another.
  final String Function(T item) name;

  final TreeRow Function(BuildContext context, T item)? row;

  /// The tree's name for a screen reader.
  final String? label;

  /// The id of the item that is chosen.
  final String? selected;

  /// An item was pressed, or Enter or Space on it. With none, a press opens and closes.
  final ValueChanged<T>? onSelect;

  /// To open, close and show items from outside; the tree has one of its own without.
  final TreeController? controller;

  /// Whether an item is open until the person or [controller] turns it.
  final bool Function(T item)? startsOpen;

  /// The menu of an item: by the right button, a held finger, and the menu key and Shift+F10 at its row.
  final FutureOr<List<ShellMenuItem>> Function(T item)? menu;

  /// What a `DragTarget` gets of a row dragged there with a mouse or a pen; null for a row that cannot be. A finger scrolls:
  /// have an entry in the [menu] for the same.
  final Object? Function(T item)? drag;

  /// Whether a mouse drawn over the rows selects their text.
  final bool selectableText;

  final EdgeInsets padding;

  /// False for a short tree in a page that scrolls: all the rows are built and none scroll by themselves.
  final bool scrolls;

  @override
  State<ItemTree<T>> createState() => _ItemTreeState<T>();
}

/// A row that shows.
class _Shown<T> {
  const _Shown(
    this.item,
    this.id, {
    required this.parent,
    required this.level,
    required this.place,
    required this.count,
    required this.open,
  });

  final T item;
  final String id;

  /// The index of the row it is in.
  final int? parent;
  final int level, place, count;

  /// Null where nothing is in it.
  final bool? open;
}

class _ItemTreeState<T> extends State<ItemTree<T>> {
  final _rows = GlobalKey<IdRowsState>();
  final _region = FocusNode(debugLabel: 'tree text', skipTraversal: true);

  TreeController? _own;
  late TreeController _open;

  /// The rows as last built, and those before them.
  List<_Shown<T>> _shown = const [], _before = const [];

  /// The rows whose text can be selected, for a copy of several to have a line for each.
  final _lines = <_LineText>{};

  String _typed = '';
  Timer? _typing;

  @override
  void initState() {
    super.initState();
    _open = widget.controller ?? (_own = TreeController());
    _open.addListener(_turned);
    // A press on text gives the focus to what selects it; the keys are the rows'.
    _region.addListener(() {
      final at = _region.hasPrimaryFocus ? _rows.currentState : null;
      at?.focus();
    });
  }

  @override
  void didUpdateWidget(ItemTree<T> old) {
    super.didUpdateWidget(old);
    if (widget.controller == old.controller) return;
    _open.removeListener(_turned);
    if (widget.controller != null) {
      _own?.dispose();
      _own = null;
    }
    _open = widget.controller ?? (_own = TreeController());
    _open.addListener(_turned);
  }

  @override
  void dispose() {
    _open.removeListener(_turned);
    _own?.dispose();
    _region.dispose();
    _typing?.cancel();
    super.dispose();
  }

  void _turned() => setState(() {});

  bool _isOpen(T item, String id) =>
      _open._turned[id] ?? widget.startsOpen?.call(item) ?? false;

  List<_Shown<T>> _read() {
    final rows = <_Shown<T>>[];
    void add(List<T> items, int? parent, int level) {
      for (final (index, item) in items.indexed) {
        final id = widget.itemId(item);
        final inside = widget.children(item);
        final open = inside.isEmpty ? null : _isOpen(item, id);
        final at = rows.length;
        rows.add(
          _Shown(
            item,
            id,
            parent: parent,
            level: level,
            place: index + 1,
            count: items.length,
            open: open,
          ),
        );
        if (open ?? false) add(inside, at, level + 1);
      }
    }

    add(widget.roots, null, 1);
    return rows;
  }

  /// The ids of what the item [id] is in; null where it is not in the tree.
  Set<String>? _within(String id) {
    bool look(List<T> items, List<String> within) {
      for (final item in items) {
        final each = widget.itemId(item);
        if (each == id) return true;
        within.add(each);
        if (look(widget.children(item), within)) return true;
        within.removeLast();
      }
      return false;
    }

    final within = <String>[];
    return look(widget.roots, within) ? within.toSet() : null;
  }

  /// Goes to what [TreeController.show] named: after a frame, for what it opens is told to the controller's listeners.
  void _goToShown(Duration _) {
    final wanted = _open._shown;
    if (!mounted || wanted == null) return;
    _open._shown = null;
    final (id, given) = wanted;
    final within = given.isEmpty ? _within(id) : given;
    if (within == null) return;
    _open._turn(within, true);
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && _shown.any((row) => row.id == id)) {
          _rows.currentState?.goTo(id);
        }
      })
      ..ensureVisualUpdate();
  }

  /// The row the keyboard goes to when the one of [gone] is there no more: the nearest that it was in.
  String? _instead(String gone) {
    final now = {for (final row in _shown) row.id};
    int? at = _before.indexWhere((row) => row.id == gone);
    while (at != null && at >= 0) {
      if (now.contains(_before[at].id)) return _before[at].id;
      at = _before[at].parent;
    }
    return null;
  }

  void _turn(_Shown<T> row) {
    if (row.open case final open?) _open._turn([row.id], !open);
  }

  void _press(_Shown<T> row) {
    _rows.currentState!.takeKeyboard(row.id);
    _choose(row);
  }

  void _choose(_Shown<T> row) =>
      widget.onSelect == null ? _turn(row) : widget.onSelect!(row.item);

  KeyEventResult _key(KeyEvent event, int at) {
    final row = _shown[at];
    void goTo(int index) => _rows.currentState!.goTo(_shown[index].id);
    final ltr = Directionality.of(context) == TextDirection.ltr;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowRight:
        if ((event.logicalKey == LogicalKeyboardKey.arrowRight) == ltr) {
          if (row.open case final open?) open ? goTo(at + 1) : _turn(row);
        } else if (row.open ?? false) {
          _turn(row);
        } else if (row.parent case final parent?) {
          goTo(parent);
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (event is KeyDownEvent) _choose(row);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.space when _typed.isEmpty:
        if (event is KeyDownEvent) _choose(row);
        return KeyEventResult.handled;
    }
    final character = event.character;
    if (character == null || character.trim().isEmpty && character != ' ') {
      return KeyEventResult.ignored;
    }
    if (character == '*') {
      _open._turn([
        for (final each in _shown)
          if (each.parent == row.parent && each.open == false) each.id,
      ], true);
    } else {
      _type(character.toLowerCase(), at);
    }
    return KeyEventResult.handled;
  }

  /// Goes to the next row whose name begins with what is typed; one letter again and again goes through those it begins.
  void _type(String character, int at) {
    _typing?.cancel();
    _typing = Timer(const Duration(seconds: 1), () => _typed = '');
    _typed += character;
    final same = _typed.split('').every((each) => each == character);
    final sought = same ? character : _typed;
    for (var step = same ? 1 : 0; step <= _shown.length; step++) {
      final row = _shown[(at + step) % _shown.length];
      if (widget.name(row.item).toLowerCase().startsWith(sought)) {
        return _rows.currentState!.goTo(row.id);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_open._shown != null) {
      WidgetsBinding.instance.addPostFrameCallback(_goToShown);
    }
    _before = _shown;
    _shown = _read();
    if (_shown.isEmpty) return const SizedBox();
    final dense = compactnessOf(context) > .5;
    final rows = LayoutBuilder(
      builder: (context, box) => IdRows(
        key: _rows,
        ids: [for (final row in _shown) row.id],
        leastRow: dense ? 30 : 48,
        padding: widget.padding,
        scrolls: widget.scrolls,
        asList: true,
        label: widget.label,
        instead: _instead,
        onKey: _key,
        menu: widget.menu == null
            ? null
            : (index) {
                final item = _shown[index].item;
                return () => widget.menu!(item);
              },
        row: (context, index, {required focused}) => _item(
          context,
          _shown[index],
          focused: focused,
          dense: dense,
          most: box.maxWidth / 3,
        ),
      ),
    );
    if (!widget.selectableText) return rows;
    return SelectionArea(focusNode: _region, child: rows);
  }

  Widget _item(
    BuildContext context,
    _Shown<T> row, {
    required bool focused,
    required bool dense,
    required double most,
  }) {
    final look = LookTokens.of(context);
    final item = row.item;
    final name = widget.name(item);
    final given = widget.row?.call(context, item) ?? const TreeRow();
    final selected = widget.selected == row.id;
    final ring =
        focused &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final line = SideLine(
      leading: given.leading,
      title: given.title ?? Text(name),
      subtitle: given.subtitle,
      selected: selected,
    );
    Widget content = InkWell(
      onTap: () => _press(row),
      canRequestFocus: false,
      excludeFromSemantics: true,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          // Deep items keep two thirds of the width for what they show.
          start: 4 + math.min((row.level - 1) * 16, most),
          end: dense ? 8 : 12,
        ),
        child: Row(
          children: [
            _arrow(context, row, name, dense: dense),
            Expanded(
              child: Semantics(
                container: true,
                excludeSemantics: true,
                button: true,
                label: ShellWords.of(context).treeRow(
                  [name, ?given.subtitle].join(', '),
                  level: row.level,
                  place: row.place,
                  count: row.count,
                  open: row.open,
                ),
                selected: widget.onSelect == null ? null : selected,
                focusable: true,
                focused: focused,
                onTap: () => _press(row),
                customSemanticsActions: widget.menu == null
                    ? null
                    : menuAction(
                        context,
                        () => _rows.currentState!.openMenu(row.id),
                      ),
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: dense ? 5 : 10),
                  child: widget.selectableText
                      ? _Line(all: _lines, child: line)
                      : line,
                ),
              ),
            ),
            ...given.trailing,
          ],
        ),
      ),
    );
    if (widget.menu != null) {
      content = MenuPress(
        onMenu: (at) => _rows.currentState!.openMenuAt(row.id, at),
        child: content,
      );
    }
    if (widget.drag?.call(item) case final data?) {
      content = _RowDrag(
        data: data,
        feedback: _dragged(context, given, name),
        child: content,
      );
    }
    return Semantics(
      role: SemanticsRole.listItem,
      container: true,
      explicitChildNodes: true,
      child: Material(
        color: selected ? ShellLook.of(context).selected : Colors.transparent,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: ring ? Border.all(color: look.accent, width: 2) : null,
          ),
          child: content,
        ),
      ),
    );
  }

  Widget _arrow(
    BuildContext context,
    _Shown<T> row,
    String name, {
    required bool dense,
  }) {
    final size = dense ? 24.0 : 44.0;
    final open = row.open;
    if (open == null) return SizedBox(width: size);
    void turn() {
      _rows.currentState!.takeKeyboard(row.id);
      _turn(row);
    }

    return Semantics(
      container: true,
      button: true,
      expanded: open,
      label: ShellWords.of(context).treeArrow(name, open: open),
      onTap: turn,
      child: InkResponse(
        onTap: turn,
        radius: size / 2,
        canRequestFocus: false,
        excludeFromSemantics: true,
        child: SizedBox.square(
          dimension: size,
          child: Icon(
            open
                ? Icons.expand_more
                : Directionality.of(context) == TextDirection.ltr
                ? Icons.chevron_right
                : Icons.chevron_left,
            size: dense ? 18 : 24,
            color: widget.selected == row.id
                ? ShellLook.of(context).onSelected
                : LookTokens.of(context).muted,
          ),
        ),
      ),
    );
  }

  Widget _dragged(BuildContext context, TreeRow given, String name) {
    final look = LookTokens.of(context);
    return InheritedTheme.captureAll(
      context,
      Material(
        color: look.raised,
        elevation: 4,
        borderRadius: BorderRadius.circular(look.controlRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: SideLine(
              leading: given.leading,
              title: Text(name),
              selected: false,
            ),
          ),
        ),
      ),
    );
  }
}

/// A [Draggable] for a mouse and a pen: a finger that moves on a row scrolls.
class _RowDrag extends Draggable<Object> {
  const _RowDrag({
    required super.data,
    required super.feedback,
    required super.child,
  }) : super(dragAnchorStrategy: pointerDragAnchorStrategy);

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => ImmediateMultiDragGestureRecognizer(
    supportedDevices: {PointerDeviceKind.mouse, PointerDeviceKind.stylus},
    allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
  )..onStart = onStart;
}

/// A row's text, copied on a line of its own.
class _Line extends StatefulWidget {
  const _Line({required this.all, required this.child});

  final Set<_LineText> all;
  final Widget child;

  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> {
  late final _text = _LineText(widget.all, () {
    final box = context.findRenderObject()! as RenderBox;
    return box.localToGlobal(Offset.zero).dy;
  });

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SelectionContainer(delegate: _text, child: widget.child);
}

class _LineText extends StaticSelectionContainerDelegate {
  _LineText(this._all, this._top) {
    _all.add(this);
  }

  final Set<_LineText> _all;
  final double Function() _top;

  SelectedContent? get _own => super.getSelectedContent();

  @override
  SelectedContent? getSelectedContent() {
    final own = _own;
    if (own == null || own.plainText.isEmpty) return own;
    final follows = _all.any(
      (each) =>
          each._top() < _top() && (each._own?.plainText.isNotEmpty ?? false),
    );
    return follows ? SelectedContent(plainText: '\n${own.plainText}') : own;
  }

  @override
  void dispose() {
    _all.remove(this);
    super.dispose();
  }
}
