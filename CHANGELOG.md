# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- `AppWindows.open(WindowRequest)` returns an `AppWindowHandle`, or null when the content must be shown inline (`lastRefusal`:
  `inline`, `unavailable` or `blocked`). `WindowPlacement` is `auto`, `window`, `tab` or `inline`.
- `WindowsHost.wrap` draws the app's windows beside an app on the stock runner; `WindowsHost.run` starts an app, with a main window
  the app makes (`MainWindow`) or the engine's one view, and in a browser started in multi-view mode draws the page's own view with
  `runWidget`.
- Native windows on Windows, Linux and macOS over Flutter's multi-window API. A window is unregistered before it is destroyed and
  its controller is disposed in the frame after its widget left the tree.
- Browser windows that are views of the running app: `WebWindowingOwner`, installed as `WidgetsBinding.windowingOwner`, opens a
  `window.open` pop-up (or a tab) inside the click and adds a view to it with `app.addView`; `removeView` runs when the pop-up
  closes, and the opener's `pagehide` closes every pop-up. A blocked pop-up opens nothing.
- Page-side shims that give a pop-up's view what the engine reads from the opener's window and document: keys re-dispatched on the
  opener, `selectionchange` forwarded, widened `instanceof` for the checked constructors, the opener's `activeElement` following
  the window focused last, and frames and visibility from a visible pop-up while the opener is hidden.
- The fallback: `WindowLaunch` (an address query or text), `WindowLink` (`MemoryWindowLink`, and a `BroadcastChannel` link in the
  browser), `WindowBackend` with `BackendWindows` for windows a host owns, and `CopyWindows`, a second copy of the app at a URL.
  `WebWindowMode` chooses between them.
- `tool/web/flutter_bootstrap.js` starts the engine in multi-view mode; `tool/browser_test` drives a real browser through typing,
  composition, Enter, arrows, Tab, a shortcut, a paste, focus switching, frames with the opener minimised, three ways a window
  ends, and a blocked pop-up; it passes in Chromium 156 on Linux and in Chrome 159 and Edge 159 on Windows.
- `docs/upstream` holds the engine change and its pull request text.
