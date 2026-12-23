import Cocoa
import FlutterMacOS

/// caney's macOS plug-in: passkeys (`caney/passkeys`) and files dropped and pasted (`caney/files`).
public final class CaneyPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    CaneyPasskeysPlugin.register(with: registrar)
    let channel = FlutterMethodChannel(name: "caney/files", binaryMessenger: registrar.messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "functions" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(CaneyFilesTable.functions(attach: caneyAttach, detach: caneyDetach))
    }
  }
}

/// The view of the Flutter view [viewId] in [window]: its controller is the window's, or one inside it.
func caneyFlutterHost(_ window: UnsafeMutableRawPointer?, _ viewId: Int64) -> NSView? {
  guard let window = window else { return nil }
  let nsWindow = Unmanaged<NSWindow>.fromOpaque(window).takeUnretainedValue()
  func find(_ controller: NSViewController?) -> FlutterViewController? {
    guard let controller = controller else { return nil }
    if let flutter = controller as? FlutterViewController, flutter.viewIdentifier == viewId {
      return flutter
    }
    for child in controller.children {
      if let found = find(child) { return found }
    }
    return nil
  }
  guard let controller = find(nsWindow.contentViewController), controller.isViewLoaded else {
    return nil
  }
  return controller.view
}

let caneyAttach: @convention(c) (UnsafeMutableRawPointer?, Int64, Int64) -> Int32 = {
  window, viewId, key in
  guard let host = caneyFlutterHost(window, viewId) else { return 2 }
  return CaneyDropView.attach(to: host, key: key)
}

let caneyDetach: @convention(c) (UnsafeMutableRawPointer?, Int64) -> Void = { window, viewId in
  if let host = caneyFlutterHost(window, viewId) { CaneyDropView.detach(from: host) }
}
