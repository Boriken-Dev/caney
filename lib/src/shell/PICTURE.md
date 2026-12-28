# A picture that fills the window

`PictureFrame` (`package:caney/shell.dart`, also in `caney.dart`): one picture, edge to edge, with the app's controls and lists over it: a film, a live channel, a book, a photo. It is in the shell
because the picture is any widget; a film's is a `PictureSurface` ([../playback/AGENTS.md](../playback/AGENTS.md)).

```dart
class PictureFrame extends StatefulWidget {
  const PictureFrame({required PictureLayers layers, required Widget? picture, WidgetBuilder? ground,
      ValueListenable<bool>? mayHide, Duration hideAfter = const Duration(seconds: 4), Widget? top, bottom,
      Map<String, PictureList> lists = const {}, FocusOnKeyEventCallback? onKey, Set<LogicalKeyboardKey>? opens,
      Widget? child, Rect Function(Size size)? tapArea, PictureStart? start, WebPointer webPointer = WebPointer.flutter});
}
class PictureLayers extends ChangeNotifier {       // the app keeps one, one frame at a time, and disposes it
  bool get controlsShown;                          // true at first
  void showControls();  void hideControls();       // shown: its time is counted anew; hideControls does nothing while held
  void holdControls([bool hold = true]);           // shows them, and no tap or time takes them off: words with a button
  String? get openList;
  void open(String id);  void close();             // one list at a time
  bool back();                                     // what Back does here; false where it had nothing to do
  ValueListenable<EdgeInsets> get covered;         // how far the controls and the open list reach in from each edge
}
class PictureList {
  const PictureList({required PictureEdge edge, required WidgetBuilder builder, bool Function()? onBack, bool walk = true,
      bool takesKeys = true, PictureSide side = PictureSide.overPicture, bool fillsNarrow = false, bool scrolls = true});
}
enum PictureEdge { start, end, top, bottom, all }
enum PictureStart { picture, controls }
enum PictureSide { overPicture, viewer }
enum WebPointer { flutter, frame, picture }
```

## The picture and the ground

- `picture` fills the frame. No layer builds, moves or resizes it: give it no padding for the controls, and put captions clear of them by `layers.covered`.
- `ground` is what stands where `picture` is null. Under a picture it is kept built, not drawn, out of reach of touch, keys and a screen reader, and has its focus again as the picture goes.
- `child` is the app's own over the picture and under the controls (a banner, captions). A press goes through it to the picture, which hears it too; its buttons take their own.

## The controls

`top` and `bottom` come and go together, at once with reduced motion. Each lies on a ground of the theme's `raised` that reaches the window's edges, keeps clear of the safe area, and scrolls
where there is no room for it.

- After `hideAfter` they go by themselves, and the time is counted anew at each key, tap, move of the mouse and change of the focus. They stay:
  - while `mayHide` is false (give the player's "playing"); as it turns false they come back;
  - while held, while a list is open, under a dialog or a menu, and while a screen reader is on, which also brings them back;
  - while a mouse is over them or a finger down on them;
  - while the focus of a keyboard or a remote is in them, or of a text field.
- A tap on the picture shows or hides them, a move of the mouse shows them. A tap, drag or double tap that the picture has a use for (its own button, a page turned at its edge) is the picture's
  and does nothing here. `tapArea` gives the part of the frame whose tap counts.
- A tap or `hideControls()` takes them off at any time, unless held.
- For a screen reader the picture is a button, "Show the controls" (`ShellWords.showControls`), while they are away.

## Keys and the focus

- `start` is where the focus begins each time a picture appears: `controls` (shown, the first at the bottom, else at the top) where arrows steer (`ShellReach.steering`), else `picture`.
  With a remote the controls then stay until Back, since the focus is in them. **A picture that is to begin bare** takes `start: PictureStart.picture` and `layers.hideControls()` before the frame
  is built.
- While the picture has the focus, the keys of `opens` show the controls and put the focus in them: OK (Enter, the remote's, a pad's A) and the four arrows where `opens` is null, none for `{}`.
  The rest of that press is nobody's: a held OK presses nothing.
- `onKey` is asked before that, and hears the other keys wherever the focus is in the frame. A focused control or a list that walks has the arrows, OK, Space and Tab before it.
- As everywhere in caney, with a remote the first arrow or OK on a screen nobody has keyed only marks what has the focus ([ARROWS.md](ARROWS.md)).

## Lists

`layers.open(id)` shows `lists[id]`. It has the focus (at its `autofocus`, else its first stop), which does not leave it; closed, the focus is where it was. A tap outside closes it, the rest is
out of a screen reader's reach, and it is built again whenever the frame is, so a list whose rows change is drawn anew. An `id` not in `lists` yet is kept until it is; one that leaves `lists` while
open closes.

- **Where.** `start` and `end`: 360 wide, the whole height, mirrored right to left; with `fillsNarrow` the whole width below `ShellBreakpoints.compact` (900). `top` and `bottom`: the whole width,
  as high as what they hold up to seven tenths. `all`: the whole window. Below `ShellBreakpoints.phone` (600) every one but `all` comes from the bottom and is closed by a drag down too.
- Its ground is the theme's `raised` and reaches the edges it comes from; what it holds keeps clear of the safe area.
- `scrolls`: the frame scrolls what `builder` gives. False for a body that scrolls itself (a `ListView`, a grid), which then has the height that there is.
- `onBack`: asked first by Back; true where the list took a step of its own.
- `walk: false`: the focus takes the list as one thing. No arrow is moved by the walk, and what the list leaves goes to `onKey`.
- `takesKeys: false`: a panel that stands while the keys go on to the app. No focus, a tap outside goes to the picture, and it goes by Back or `close()`.
- `side`: `overPicture` is drawn in the look's dark side over a picture and the viewer's own over the ground, as the controls are; `viewer` in the viewer's own always. A theme that is not an
  `AppLook`'s has no other side, and is drawn as it is ([LookSideOf](../appearance/AGENTS.md)).

## Back

The system's Back, a remote's key and Escape do one thing each press: the open list (its `onBack` first); else, where arrows steer, the controls if they are shown and not held; else the app's or the
route's turn, as anywhere. With a pointer or touch the controls are not taken off first. A dialog or a menu over the frame closes before any of it.

- A route's `PopScope` hears the Back that the frame leaves. In an app not started by `WindowsHost.run`, it is also told of one the frame takes (`didPop` false), as for caney's menus.
- **An arrow in a title bar leaves by itself and does not ask the frame**: call `Navigator.pop`. `maybePop` is a Back, and would close the list or hide the controls first.
- In a browser's full screen Escape is the browser's, and a browser's own Back changes the address and is not asked.

## A platform view in a browser

A platform view may keep taps and moves from Flutter. `webPointer` says which kind the picture is; elsewhere it changes nothing.

- `flutter` (the default): the picture hands them on, as Flutter's widgets do and a `PictureSurface` does.
- `frame`: a platform view that would keep them and has no use for them (an `HtmlElementView` or an `<iframe>` that only shows). The frame lays an element of its own over it, which takes them.
  Nothing under that element is pressed, the picture's own Flutter widgets neither.
- `picture`: a platform view with a use of its own (a document viewer). It keeps the pointer, so nothing could bring the controls back: they do not go by themselves. Buttons in the controls and
  lists are pressed; those of `child` over the view need something under them of the app's own.

A press in the controls reaches `onPressed` in the same event, as a browser needs for full screen or a window.

## A live channel on a television, with a guide

```dart
final layers = PictureLayers()..hideControls();        // a channel comes up bare

PictureFrame(
  layers: layers,
  picture: PictureSurface(host: player.picture),
  mayHide: player.playing,
  start: PictureStart.picture,
  opens: const {LogicalKeyboardKey.select, LogicalKeyboardKey.enter, LogicalKeyboardKey.gameButtonA},   // OK alone
  onKey: (node, event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.channelUp: channels.next();
      case LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.channelDown: channels.previous();
      case LogicalKeyboardKey.arrowLeft: layers.open('channels');
      case LogicalKeyboardKey.guide: layers.open('guide');
      default: return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  },
  bottom: NowAndNext(onGuide: () => layers.open('guide')),
  lists: {
    'channels': PictureList(edge: PictureEdge.start, builder: (context) => ChannelRows(onChoose: (channel) {
      channels.play(channel);
      layers.close();
    })),
    'guide': PictureList(edge: PictureEdge.all, scrolls: false, onBack: guide.back, builder: (context) => Guide(guide)),
  },
)
```

## A book, with pages turned by taps at its edges

```dart
PictureFrame(
  layers: layers,
  // The detectors at the edges are the picture's own, and win over the frame's tap.
  picture: BookPage(page: book.page, onStartEdge: book.previous, onEndEdge: book.next),
  start: PictureStart.picture,
  onKey: (node, event) {                                 // the arrows turn pages; Enter still shows the controls
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.pageDown: book.next();
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.pageUp: book.previous();
      default: return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  },
  top: BookTitle(book, onLeave: () => Navigator.pop(context)),
  bottom: PageSlider(book, onContents: () => layers.open('contents')),
  lists: {'contents': PictureList(edge: PictureEdge.start, fillsNarrow: true, side: PictureSide.viewer, builder: (context) => Contents(book))},
)
```

A document viewer that is a platform view adds `webPointer: WebPointer.picture`.
