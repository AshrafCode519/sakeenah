import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSWindowDelegate {
  /// Set from the app's settings. When true, closing the window only hides
  /// it, so the app keeps running and prayer/athkar alerts still arrive;
  /// clicking the Dock icon shows it again (see AppDelegate).
  static var hideOnClose = false

  private var notificationsChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "com.sakeenah.sakeenah/notifications",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "setTrayBehavior":
        let args = call.arguments as? [String: Any]
        MainFlutterWindow.hideOnClose = (args?["minimizeToTray"] as? Bool) ?? false
        result(true)
      case "showWindow":
        NSApp.activate(ignoringOtherApps: true)
        self?.makeKeyAndOrderFront(nil)
        result(self != nil)
      case "exitApp":
        result(true)
        NSApp.terminate(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    notificationsChannel = channel
    self.delegate = self

    super.awakeFromNib()
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if MainFlutterWindow.hideOnClose {
      orderOut(nil)
      return false
    }
    return true
  }
}
