// The rare orders of caney's main window (macos/caney/Sources/caney/CaneyMainWindow.swift),
// made to happen by calling it as the plug-in does, with nothing of Flutter's. It opens windows.
import AppKit

// The app's events, for [seconds] or until [done].
@discardableResult
private func turn(_ seconds: Double, until done: () -> Bool = { false }) -> Bool {
  let end = Date().addingTimeInterval(seconds)
  repeat {
    if done() { return true }
    if let event = app.nextEvent(matching: .any, until: Date().addingTimeInterval(0.01), inMode: .default, dequeue: true) {
      app.sendEvent(event)
    }
  } while Date() < end
  return done()
}

// A window as a slow Mac may have it: asked back from the Dock it is on the screen at once and says that it is not minimised, and AppKit
// shows it once more [late] seconds later, and only then says that it is back. The Macs these were run on say both at once.
private final class LateWindow: NSWindow {
  var inDock = false
  var late = 4.0

  override var isMiniaturized: Bool { inDock }

  override func miniaturize(_ sender: Any?) {
    inDock = true
    orderOut(nil)
  }

  override func deminiaturize(_ sender: Any?) {
    inDock = false
    orderFront(nil)
    DispatchQueue.main.asyncAfter(deadline: .now() + late) {
      self.orderFront(nil)
      NotificationCenter.default.post(name: NSWindow.didDeminiaturizeNotification, object: self)
    }
  }
}

private let frame = NSRect(x: 300, y: 300, width: 360, height: 240)
private let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]

private func made<Kind: NSWindow>(_ window: Kind) -> Kind {
  window.isReleasedWhenClosed = false
  return window
}

private func plainWindow() -> NSWindow { made(NSWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: false)) }

private func state(_ window: NSWindow) -> String {
  "visible: \(window.isVisible), minimised: \(window.isMiniaturized), alpha: \(window.alphaValue)"
}

private func away(_ window: NSWindow) -> Bool { !window.isVisible && !window.isMiniaturized }

private func checkMainWindow() {
  let main = CaneyMainWindow(wanted: {})

  // One in the Dock, as AppKit itself brings it back.
  func docked() -> NSWindow {
    let it = plainWindow()
    it.makeKeyAndOrderFront(nil)
    turn(0.5)
    it.miniaturize(nil)
    turn(20) { it.isMiniaturized }
    turn(2)
    return it
  }
  // What was done with it has to hold past the return, which AppKit may bring a second time a while after the first.
  let orders: [(String, Bool, (NSWindow) -> Void)] = [
    ("hidden while minimised", false, { main.hide($0) }),
    (
      "hidden while minimised and hidden again at once", false,
      {
        main.hide($0)
        main.hide($0)
      }
    ),
    (
      "hidden while minimised, shown and hidden at once", false,
      {
        main.hide($0)
        main.show($0)
        main.hide($0)
      }
    ),
    (
      "shown from the Dock and hidden at once", false,
      {
        main.show($0)
        main.hide($0)
      }
    ),
    (
      "raised from the Dock and hidden at once", false,
      {
        main.raise($0) { _ in }
        main.hide($0)
      }
    ),
    (
      "hidden while minimised and shown at once", true,
      {
        main.hide($0)
        main.show($0)
      }
    ),
    ("shown from the Dock", true, { main.show($0) }),
  ]
  for (name, shown, order) in orders {
    let it = docked()
    order(it)
    turn(8)
    if shown {
      check("a window \(name) is there, with the keyboard", it.isVisible && !it.isMiniaturized && it.alphaValue == 1 && it.isKeyWindow, "\(state(it)), key: \(it.isKeyWindow), the app active: \(app.isActive)")
    } else {
      check("a window \(name) stays away", away(it) && it.alphaValue == 1, state(it))
      main.show(it)
      turn(2)
      check("... and is shown after that", it.isVisible && !it.isMiniaturized && it.alphaValue == 1, state(it))
    }
    // Hidden once it is there, it stays away too.
    main.hide(it)
    turn(4)
    check("... and hidden then, it goes", away(it), state(it))
    it.close()
  }

  // What this Mac was not seen to do.
  func late(_ seconds: Double) -> LateWindow {
    let it = made(LateWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: false))
    it.late = seconds
    it.orderFront(nil)
    turn(0.3)
    it.miniaturize(nil)
    return it
  }
  var it = late(4)
  main.hide(it)
  turn(6)
  check("one that AppKit is done with after the patience is over stays away", !it.isVisible, state(it))
  it.close()

  it = late(2)
  main.hide(it)
  turn(0.5)
  main.show(it)
  turn(1.8)
  main.minimize(it)
  turn(0.2)
  main.hide(it)
  turn(5)
  check("the patience with an earlier hide cuts no later one short", !it.isVisible && it.alphaValue == 1, state(it))
  it.close()

  it = late(30)
  main.hide(it)
  turn(4)
  check("one that AppKit says nothing of is taken off the screen, seen through", !it.isVisible && it.alphaValue == 0, state(it))
  main.minimize(it)
  turn(0.5)
  check("... and can be minimised then", it.isMiniaturized && it.alphaValue == 1, state(it))
  it.close()
}

func checkOrders() {
  checkMainWindow()
}
