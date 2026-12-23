import Cocoa
import FlutterMacOS

/// Starts the engine with no view of its own: the app makes its main window in Dart (`WindowsHost.run` with a `MainWindow`), as
/// Flutter's windowing asks on macOS, and its second window beside it. The app does not end when its last window closes: a hot
/// restart closes the windows Dart made before making them again, and the main window's closing ends the app (`MainWindow`).
@main
class AppDelegate: FlutterAppDelegate {
  var engine: FlutterEngine?

  override func applicationDidFinishLaunching(_ notification: Notification) {
    let engine = FlutterEngine(name: "caney_desktop_test", project: nil)
    RegisterGeneratedPlugins(registry: engine)
    CheckDriver.register(engine.binaryMessenger)
    engine.run(withEntrypoint: nil)
    self.engine = engine
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
