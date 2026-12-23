import Cocoa
import FlutterMacOS

/// What the app's checks (`lib/check_macos.dart`) ask of AppKit on the `caney_check/drive` channel: drags through caney's drop
/// views with a stand-in NSDraggingInfo (`tool/desktop_test/macos_native/DraggingStandIn.swift`), a private pasteboard, Cmd+V,
/// and closing a window as a person would. Nothing of it is caney's: it calls caney as AppKit does.
enum CheckDriver {
  /// The pasteboard the checks paste from; `prepareMacChecks` names it the same way.
  static let pasteboard = NSPasteboard(name: NSPasteboard.Name("caney.check.\(getpid())"))

  static func register(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "caney_check/drive", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let arguments = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "hasDropView":
        result(dropView(arguments["view"] as! Int64) != nil)
      case "drag":
        result(drag(arguments))
      case "setPasteboard":
        setPasteboard(arguments)
        result(nil)
      case "pressCmdV":
        result(press(arguments["view"] as! Int64, command: arguments["command"] as? Bool ?? true))
      case "close":
        window(arguments["view"] as! Int64)?.performClose(nil)
        result(nil)
      case "flutterWindows":
        result(NSApp.windows.filter { $0.isVisible && flutter(in: $0.contentViewController) != nil }.count)
      case "frontIsOurs":
        result(NSApp.isActive)
      case "end":
        pasteboard.releaseGlobally()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// The first Flutter view controller in [controller] or its children whose view is [viewId] (any when nil).
  static func flutter(in controller: NSViewController?, viewId: Int64? = nil) -> FlutterViewController? {
    guard let controller = controller else { return nil }
    if let flutter = controller as? FlutterViewController, viewId == nil || flutter.viewIdentifier == viewId {
      return flutter
    }
    return controller.children.lazy.compactMap { flutter(in: $0, viewId: viewId) }.first
  }

  static func controller(_ viewId: Int64) -> FlutterViewController? {
    NSApp.windows.lazy.compactMap { flutter(in: $0.contentViewController, viewId: viewId) }.first
  }

  static func window(_ viewId: Int64) -> NSWindow? { controller(viewId)?.view.window }

  static func dropView(_ viewId: Int64) -> NSView? {
    controller(viewId)?.view.subviews.first { NSStringFromClass(type(of: $0)).contains("CaneyDropView") }
  }

  /// Steps of one drag over the view: each `[kind, x, y, operations]` with kind 0 enter, 1 over, 2 exit, 3 drop, x and y logical
  /// pixels from the view's top left, operations 1 copy, 2 move. What the pasteboard holds: `paths`, or `promised`. Each step's
  /// answer: the operation's raw value, or 1 and 0 for a drop taken or not; -1 when there is no drop view.
  static func drag(_ arguments: [String: Any]) -> [Int] {
    let viewId = arguments["view"] as! Int64
    guard let view = dropView(viewId), let host = view.superview, let window = host.window else {
      return [-1]
    }
    let board = NSPasteboard(name: NSPasteboard.Name("caney.check.drag.\(getpid())"))
    board.clearContents()
    if arguments["promised"] as? Bool == true {
      let type = NSPasteboard.PasteboardType(NSFilePromiseReceiver.readableDraggedTypes.first!)
      board.declareTypes([type], owner: nil)
      board.setData(Data([1]), forType: type)
    } else {
      let paths = arguments["paths"] as? [String] ?? []
      board.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
    }
    defer { board.releaseGlobally() }
    let destination = view as NSDraggingDestination
    var answers: [Int] = []
    for step in arguments["steps"] as! [[Double]] {
      let y = host.isFlipped ? step[2] : host.bounds.height - step[2]
      let info = DraggingStandIn(
        window: window, location: host.convert(NSPoint(x: step[1], y: y), to: nil),
        operations: step[3] == 2 ? [.move] : [.copy, .move, .link, .generic], pasteboard: board)
      switch Int(step[0]) {
      case 0: answers.append(Int(destination.draggingEntered?(info).rawValue ?? 999))
      case 1: answers.append(Int(destination.draggingUpdated?(info).rawValue ?? 999))
      case 2:
        destination.draggingExited?(info)
        answers.append(0)
      default:
        let prepared = destination.prepareForDragOperation?(info) ?? false
        answers.append(prepared && destination.performDragOperation?(info) == true ? 1 : 0)
      }
    }
    return answers
  }

  /// Fills the private pasteboard: `paths` as file URLs, `text`, `png` (bytes), and `tiff` (made of `png`).
  static func setPasteboard(_ arguments: [String: Any]) {
    pasteboard.clearContents()
    if let paths = arguments["paths"] as? [String] {
      pasteboard.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
    }
    if let text = arguments["text"] as? String { pasteboard.setString(text, forType: .string) }
    if let png = (arguments["png"] as? FlutterStandardTypedData)?.data {
      if arguments["tiff"] as? Bool == true {
        pasteboard.setData(NSBitmapImageRep(data: png)!.tiffRepresentation!, forType: .tiff)
      } else {
        pasteboard.setData(png, forType: .png)
      }
    }
  }

  /// Cmd+V (or Ctrl+V with `command` false) as key events of the view's window, made its key window first.
  static func press(_ viewId: Int64, command: Bool) -> Bool {
    guard let window = window(viewId) else { return false }
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    // With the left key's device bit (NX_DEVICELCMDKEYMASK, NX_DEVICELCTLKEYMASK), as a keyboard sends it: the engine takes a
    // modifier as pressed from that bit, not from .command or .control.
    let flags: NSEvent.ModifierFlags =
      command ? [.command, NSEvent.ModifierFlags(rawValue: 0x8)] : [.control, NSEvent.ModifierFlags(rawValue: 0x1)]
    let modifierKey: UInt16 = command ? 55 : 59
    func event(_ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags, _ key: UInt16, _ text: String)
      -> NSEvent
    {
      if type == .flagsChanged {
        return NSEvent.keyEvent(
          with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
          isARepeat: false, keyCode: key)!
      }
      return NSEvent.keyEvent(
        with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: "v",
        isARepeat: false, keyCode: key)!
    }
    let character = command ? "v" : "\u{16}"
    for next in [
      event(.flagsChanged, flags, modifierKey, ""), event(.keyDown, flags, 9, character),
      event(.keyUp, flags, 9, character), event(.flagsChanged, [], modifierKey, ""),
    ] {
      NSApp.postEvent(next, atStart: false)
    }
    return true
  }
}
