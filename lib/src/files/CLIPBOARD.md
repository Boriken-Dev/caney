# The clipboard of every kind

`package:caney/window_files.dart` (also in `caney.dart`). For an app that watches the clipboard, copies more than text, or links two clipboards. A Paste button that wants the files or the text alone is
served by `clipboardFiles`, `clipboardText` and `copyText` ([AGENTS.md](AGENTS.md)).

```dart
enum ClipKind { text, html, picture, files }

ClipboardWatch get clipboardWatch;                       // a ValueListenable<ClipboardNews?>
abstract interface class ClipboardWatch implements ValueListenable<ClipboardNews?> {
  bool get available;                                    // whether this system tells an app of changes
  ClipboardNews? get value;                              // what somebody else put there last; null for nobody, and for the app's own
}
ClipboardNews({Set<ClipKind>? kinds, bool? isPrivate});  // each null where the system does not tell

Future<ClipboardAnswer> readClipboard(BuildContext context, {Set<ClipKind> kinds = <all four>, int maxBytes = 64 * 1024 * 1024,
    bool alsoPrivate = false, Duration timeout = const Duration(seconds: 5)});       // never throws
sealed class ClipboardAnswer
  ClipboardRead(ClipboardContents contents, {Set<ClipKind> tooLarge = const {}})     // contents may hold none of the kinds
  ClipboardIsPrivate()                                   // private contents, not read
  ClipboardRefused()                                     // held by another program; in a browser no leave, no click, no such call
  ClipboardUnanswered()                                  // nothing within timeout
ClipboardContents({String? text, String? html, Uint8List? picture /* PNG */, List<WindowFile> files = const [], bool? isPrivate});   .kinds

Future<ClipboardWriteAnswer> writeClipboard(BuildContext context, ClipboardOffer offer, {bool fetchNow = false});  // throws ArgumentError for an empty offer
ClipboardOffer({ClipValue<String>? text, ClipValue<String>? html, ClipValue<Uint8List>? picture /* PNG */, ClipValue<List<String>>? files /* paths */,
    bool isPrivate = false});                            .kinds  .later  [kind]
ClipValue(value)   ClipValue.later(Future<T?> Function() fetch)       // there already, or fetched when somebody pastes
sealed class ClipboardWriteAnswer
  ClipboardWritten({Set<ClipKind> fetchedNow = const {}})
  ClipboardWriteRefused()                                // not taken now; what was there is as it was
  ClipboardWriteUnavailable({Set<ClipKind> kinds, Set<ClipKind> later})   // this system never takes `kinds`, and takes `later` only when they are there already
```

```dart
clipboardWatch.addListener(() {
  final news = clipboardWatch.value;
  if (news != null && news.isPrivate != true) offerToTheOtherSide(news.kinds);
});

onPressed: () => writeClipboard(context, ClipboardOffer(
  text: ClipValue('a drawing'),
  picture: ClipValue.later(() => drawing.toPng()),       // only when somebody pastes a picture
));
```

## Rules

- **Nothing is watched until `clipboardWatch` has a listener**, nor after the last has gone. A change is told without its contents being read. Each change is told, also when `value` says the same as before.
- **The app's own writes are told as nobody's** (`value` is null), whichever window wrote them, so two clipboards linked by an app do not echo each other. On Windows and Linux text the person copies in a field
  of the app is the app's own too. macOS and browsers name no owner: there `writeClipboard` and (macOS) `copyText` are known for the app's own, a field's copy is told as somebody else's.
- **Private contents** are those a password manager marks as not to be watched or kept. They are told as `isPrivate` and `readClipboard` answers `ClipboardIsPrivate`; `alsoPrivate: true` is for a
  person who asked for this very paste. An app that forwards or keeps a clipboard leaves them alone. A browser says nothing of it (`isPrivate` null).
- **Contents come from any program and nothing of them is checked.** HTML is what the program wrote, scripts and all. A picture is at most `maxBytes`, which bounds its bytes and not its pixels: decode it to the size it is
  drawn in. Linux and browsers give the contents' size only once they are in memory; Windows is asked for it first.
- **`ClipValue.later` is for what is large or slow.** `fetch` runs at the first paste, once, on the app's isolate; the program that pastes waits, on Windows with its window frozen. After 10 seconds, or when `fetch`
  throws (reported to `FlutterError.reportError`) or gives null, the paste gets nothing. Give text at once and the picture later.
- **Contents for later need the app.** They go when it ends, and a paste that waits then gets nothing. On Windows what was not for later stays; on Linux everything the app offers goes with it, as every program's does. An app that
  is closing and wants its copy to stay writes it again with values.
- **Contents for later are always marked private**: a program that keeps every clipboard would fetch them at once.
- **The app's own paste of its contents for later**: `readClipboard` waits for them. A text field, `FilePasteArea`, `clipboardText` and `clipboardFiles` get nothing of a kind that was not fetched yet.
- **Where there is no fetching at the paste** (macOS, browsers) an offer with something for later writes nothing and is answered with `ClipboardWriteUnavailable(later: ...)`. With `fetchNow: true` it is fetched at once, before
  the clipboard changes, and `ClipboardWritten.fetchedNow` says which.
- Call both from the click or key, awaiting nothing before them (AGENTS.md).

## By system

| | Windows | macOS | Linux, X11 | Linux, Wayland | Chrome, Edge | Firefox | Safari |
| --- | --- | --- | --- | --- | --- | --- | --- |
| A change is told | as it happens | the count is asked twice a second | as it happens | while a window of the app is in use, and as one is used again | yes, with the page in use | no | no |
| ... with its kinds | yes | yes | yes | yes | yes | - | - |
| ... and private | yes | yes | yes | yes | no | - | - |
| Read text, HTML, a picture | yes | yes | yes | with a window in use | a click, and the person's leave | a click; the browser asks for what another site copied | as Firefox |
| Read files | yes | yes | yes | yes | no | no | no |
| Write | yes | yes | yes | with a window in use | a click | a click | a click |
| Write files | yes | yes | yes | yes | no | no | no |
| Fetch at the paste | yes | no | yes | yes | no | no | no |
| Run | over stand-ins; the clipboard's thread for real, the clipboard not | for real | for real | for real | Chromium for real; Edge not | for real | not |

A phone has none of it: not watched, reads refused, writes unavailable.

- **Windows.** A thread of its own owns what the app copies, so a paste in another program does not wait for the app's isolate longer than the 10 seconds; it runs while the clipboard is watched or holds the app's contents. Private:
  `ExcludeClipboardContentFromMonitorProcessing`, `Clipboard Viewer Ignore`, or `CanIncludeInClipboardHistory` / `CanUploadToCloudClipboard` with 0; written as the first, and the last two with 0. A bitmap (`CF_DIBV5`, `CF_DIB`) is given
  as a PNG up to 64 million pixels; a picture is written as `PNG` and as `CF_DIBV5`. A hot restart leaves the clipboard's window behind for some seconds.
- **macOS.** Private: `org.nspasteboard.ConcealedType` and `TransientType`; written as the first. AppKit wants contents for later before its call returns, on the thread Dart would fetch them on, so there are none. A newer macOS may ask the
  person before an app reads the pasteboard.
- **Linux.** Private: the target `x-kde-passwordManagerHint`. On Wayland the compositor gives and takes the clipboard only for the program in use: `readClipboard` and `writeClipboard` are refused otherwise. Pastes with something to fetch are answered one after the other there.
  A GTK program keeps on Wayland the empty answer it got until the clipboard changes; on X11 it waits up to 30 seconds of its own for an app that ended.
- **Browsers.** `clipboardchange` is Chromium's alone. The app's own change is known by its time, half a second after the write. The clipboard is there only on https and localhost. HTML comes as the browser cleaned it.

## Tests

Under `flutter test` an app has no clipboard: not watched, reads refused, writes unavailable, so a test never touches that of whoever runs it. `TestDesktopFiles` (`package:caney/testing.dart`) puts one in place:

```dart
final files = TestDesktopFiles();
addTearDown(files.dispose);
files.copy(text: 'theirs', html: '<b>theirs</b>', isPrivate: false);   // another program copies: told, and read
await writeClipboard(context, offer);                                   // of the app
files.written!.picture!.fetch!();                                       // another program pastes a picture for later
files.clipboardHeld = true;                                             // reads and writes are refused
```
