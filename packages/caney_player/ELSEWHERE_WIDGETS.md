# caney_player: what a person sees of playing elsewhere

`package:caney_player/elsewhere_widgets.dart`: the button, the list of devices, what stands in the picture's place, a bar, and the
sentence for what a move came to. It is over `ElsewherePlayer` and `PlayMove` ([ELSEWHERE.md](ELSEWHERE.md)), and a player that does
not import it brings none of it. It knows no protocol, maker or address: the app finds devices and talks to them.

## The smallest app

`host` is the app's own: the devices it finds, and what it says to one.

```dart
import 'package:caney/caney.dart';
import 'package:caney_player/caney_player.dart';
import 'package:caney_player/elsewhere_widgets.dart';
import 'package:material_ui/material_ui.dart';

final player = AppPlayer();
final notices = ShellNotices();
final elsewhere = PlayElsewhere<String>(                    // one, beside the player; both outlive the pages
  search: host.devices,                                     // ValueListenable<DeviceSearch>
  here: player,
  open: (film, {start, required paused}) => player.open(host.ways(film), start: start, paused: paused),
  connect: (device) => DeviceLink(
    player: ElsewherePlayer(states: host.states(device.id), take: (command) => host.take(device.id, command)),
    load: (film, place) => host.load(device.id, film, place),     // ElsewhereLoad.taken(), or .refused(why)
    stop: (film) => host.stop(device.id, film),                   // null, or why not
  ),
  onMoved: (result, device) => moveMessage(AppWords('en'), result, device: device.name, hear: player.hear)?.showIn(notices),
);

void main() => WindowsHost.run(MaterialApp(
  home: ShellFrame(
    layout: ShellLayout(),
    notices: notices,
    dock: ElsewhereBar(elsewhere: elsewhere, onOpen: (film) {/* show the film's page */}),
    sections: [AppSection(id: 'film', label: 'Film', icon: Icons.movie, main: page)],
  ),
));

Widget page(BuildContext context) => Column(children: [
  Expanded(child: ElsewherePlace(
    elsewhere: elsewhere,
    item: 'one',
    builder: (context, away) => away ?? PictureSurface(host: player.host),
  )),
  ElsewhereButton(elsewhere: elsewhere, item: 'one', title: 'The film'),
]);
```

The list comes with the button.

## Devices and the search

```dart
enum PlayDeviceShape { television, speaker, screen, group, other }
final class PlayDevice {                       // == by all
  const PlayDevice({required String id, required String name, String? model,
      PlayDeviceShape shape = PlayDeviceShape.other, bool inUse = false});   // inUse: somebody has it, with no word of what
}
final class NoDevices {                        // why none can be found, == by value
  const NoDevices.noNetwork();
  const NoDevices.notAllowed();
  const NoDevices.off();
  const NoDevices.because(String words);       // the host's own, shown as written, made one line
}
final class DeviceSearch {
  const DeviceSearch({bool looking = false, List<PlayDevice> devices = const []});
  const DeviceSearch.cannot(NoDevices why);
}
```

The app gives a `ValueListenable<DeviceSearch>`; nothing is polled.

## `PlayElsewhere`

```dart
class PlayElsewhere<T extends Object> extends ChangeNotifier {   // T: the app's own id of an item, compared by ==
  PlayElsewhere({
    required ValueListenable<DeviceSearch> search,
    required AppPlayer here,
    required FutureOr<PlayerWay?> Function(T item, {Duration? start, required bool paused}) open,   // as MoveEndpoint.player's
    required FutureOr<DeviceLink<T>> Function(PlayDevice device) connect,
    void Function(bool shown)? listShown,      // the list opened or closed: search only then, if you like
    void Function(MoveResult result, PlayDevice device)? onMoved,
    bool feedsBoth = true,                     // PlayMove.there's
    Duration patience = const Duration(seconds: 30),   // to connect, to load, to go on
  });
  PlayingOn<T>? get current;                   // what is on a device or on its way there
  MoveStage? get stage;   bool get moving;   bool get canCancel;
  PlayDevice? get movingTo;                    // where a move under way takes the item
  bool get takingLong;                         // that move has taken 10 s
  bool isElsewhere(T item);                    // its picture's place says where it is, not the player here
  Future<void> playOn(PlayDevice device, T item, {String? title});
  Future<void> playHere();                     // call it in the press itself
  Future<void> stopThere();
  bool cancel();                               // false where it is too late, as PlayMove.cancel's
  void dispose();                              // before the player here
}
final class DeviceLink<T> {
  const DeviceLink({required ElsewherePlayer player,          // a new one each time; PlayElsewhere disposes it
      required FutureOr<ElsewhereLoad> Function(T item, PlaybackPlace? place) load,
      required FutureOr<String?> Function(T item) stop});     // ends that item there and no other; null, or why not
}
final class PlayingOn<T> { PlayDevice device; T item; String? title; ElsewherePlayer player; bool get inOtherHands; }
```

- One device is held at a time. Another item sent to another device asks the first to stop; one that does not confirm is told to
  `onMoved` as `stillThere`.
- **In other hands** (the host names who has it, or it has another item): nothing there is paused or stopped from here, and nothing
  takes it back by itself. "Play here" opens the item here from where it was; a live one at its newest.
- A device that does not confirm a stop keeps its controls.

## The pieces

```dart
class ElsewhereButton<T extends Object> extends StatelessWidget {
  const ElsewhereButton({required PlayElsewhere<T> elsewhere, required T item, String? title});
}
Future<void> showPlayDevices<T extends Object>(BuildContext context, PlayElsewhere<T> elsewhere, {required T item, String? title});
class ElsewherePlace<T extends Object> extends StatelessWidget {
  const ElsewherePlace({required PlayElsewhere<T> elsewhere, required T item, Widget? picture,
      required Widget Function(BuildContext context, Widget? away) builder});   // away null: show the picture here
}
class ElsewhereBar<T extends Object> extends StatelessWidget {
  const ElsewhereBar({required PlayElsewhere<T> elsewhere, required void Function(T item) onOpen});
}
```

- **The button** is there unless the search says `cannot` and no device is used: devices that come and go do not move it. It is
  marked while playing elsewhere. A press opens the list. While a move is under way it shows a spinner and says "Starting on NAME".
- **The list** is a sheet on a phone and a dialog elsewhere (`showShellDialog`), of one height, so that nothing moves under a press.
  The one in use is first, with "Play here" and "Stop there", and "Play this there" on a page of another item. A device that goes away
  keeps its row, faint, while the list is open. A device somebody else is using asks before it is replaced. While a move is under way
  the top row says where to, with "Cancel". `showPlayDevices` opens it from a menu of the app's own: call it in the press.
- **The picture's place** says where the item is once it is on a device: `picture`, what the device does, "Play here" and "Stop
  there". While it moves, a picture the player here has stays: going there with `feedsBoth` it plays until the device does. Where
  there is none (a host that cannot send to both, or nothing was open), the place says "Starting on NAME". `picture` is the item's
  poster, an `AppPicture`. In a `PictureFrame` give `away` as `ground` with a null `picture`, so that a remote reaches its buttons.
- **A slow device.** After 10 s of a move to it the button, the bar and the list add that it may take a while to wake. No time is
  promised.
- **Cancel** is offered only while the move still takes it (`PlayMove.canCancel`): going there until the device plays.
- **The bar** takes no room while nothing is on a device: title, device, play or pause and stop, or "Cancel the move" during one. A
  press on it calls `onOpen`. Put it in `ShellFrame.dock`, which lies above a phone's bottom bar.
- Play, pause and what else is offered go by the device's `PlayerState.can`. None of the pieces has a volume control.

## What a move came to

```dart
MoveMessage? moveMessage(AppWords words, MoveResult result, {required String device, VoidCallback? hear});
final class MoveMessage { final String text; final NoticeKind kind; final NoticeAction? action; void showIn(ShellNotices notices); }
```

Null where there is nothing to add to what is on the screen. `hear` is `AppPlayer.hear`: with it, a result that is `silenced`
offers "Turn the sound on", and that notice stays until it is pressed. `words` is `appearance.words`, `context.words`, or an
`AppWords` of the app's language.

## Words and looks

Every word is under `elsewhere.` in caney's words, in English and Spanish; a pack of the app's replaces any of them. Colours are the
`LookTokens`' and the `ShellLook`'s. See the gallery (`tool/gallery`, "Elsewhere") for each state with a scripted device.

## Not there

A volume slider, a queue, pages of photos, a second device at the same time, and taking over what a device was already playing
before the app started.

In a test: `ScriptedElsewhere` and `StandInPlayer` of `testing.dart`. A spinner turns while a move is under way, so pump by time
rather than `pumpAndSettle`.
