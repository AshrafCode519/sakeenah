import Flutter
import UIKit
import UserNotifications
#if canImport(WidgetKit)
import WidgetKit
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var notificationsChannel: FlutterMethodChannel?
  private var widgetsChannel: FlutterMethodChannel?
  private let foregroundPresenter = ForegroundNotificationPresenter()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Adhan and dhikr alerts also show while the app is open.
    UNUserNotificationCenter.current().delegate = foregroundPresenter
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SakeenahNotifications")
    else { return }
    let channel = FlutterMethodChannel(
      name: "com.sakeenah.sakeenah/notifications",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      SakeenahNotifications.handle(call, result: result)
    }
    notificationsChannel = channel

    let wChannel = FlutterMethodChannel(
      name: "com.sakeenah.sakeenah/widgets",
      binaryMessenger: registrar.messenger()
    )
    wChannel.setMethodCallHandler { call, result in
      if call.method == "updateWidgets", let args = call.arguments as? [String: Any] {
        let store = UserDefaults(suiteName: "group.com.sakeenah.sakeenah") ?? UserDefaults.standard
        for (key, value) in args {
          store.set(value, forKey: "widget_\(key)")
        }
        #if canImport(WidgetKit)
        if #available(iOS 14.0, *) {
          WidgetCenter.shared.reloadAllTimelines()
        }
        #endif
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    widgetsChannel = wChannel
  }
}

/// Presents notifications that arrive while the app is in the foreground.
final class ForegroundNotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .list, .sound])
    } else {
      completionHandler([.alert, .sound])
    }
  }
}

/// "com.sakeenah.sakeenah/notifications" on iOS: the same calls the Android
/// build answers (requestPermission, showNotification,
/// replaceScheduledNotifications, getAlertStatus, openNotificationSettings).
/// Reminders are handed to iOS with calendar triggers, so they fire with the
/// app closed. iOS keeps at most 64 pending per app; the Dart side sends at
/// most 63 (see capPendingAlarms).
enum SakeenahNotifications {
  private static let alarmPrefix = "alarm_"
  private static let maxPending = 64

  static func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let center = UNUserNotificationCenter.current()
    let args = call.arguments as? [String: Any]

    switch call.method {
    case "requestPermission":
      center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
        DispatchQueue.main.async { result(granted) }
      }

    case "showNotification":
      let title = args?["title"] as? String ?? "سَكِينة"
      let body = args?["body"] as? String ?? ""
      let id = (args?["id"] as? NSNumber)?.intValue ?? 100
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      content.sound = .default
      let request = UNNotificationRequest(
        identifier: "now_\(id)", content: content, trigger: nil)
      center.add(request) { error in
        DispatchQueue.main.async { result(error == nil) }
      }

    case "replaceScheduledNotifications":
      let alarms = args?["alarms"] as? [[String: Any]] ?? []
      replaceScheduled(alarms, center: center, result: result)

    case "getAlertStatus":
      center.getNotificationSettings { settings in
        var granted = settings.authorizationStatus == .authorized
        if #available(iOS 12.0, *), settings.authorizationStatus == .provisional {
          granted = true
        }
        if #available(iOS 14.0, *), settings.authorizationStatus == .ephemeral {
          granted = true
        }
        DispatchQueue.main.async {
          result([
            "notificationsGranted": granted,
            // iOS delivers calendar triggers on time and has no
            // battery-optimisation list to escape.
            "exactAlarmsAllowed": true,
            "batteryUnrestricted": true,
          ])
        }
      }

    case "openNotificationSettings":
      var urlString = UIApplication.openSettingsURLString
      if #available(iOS 16.0, *) {
        urlString = UIApplication.openNotificationSettingsURLString
      }
      guard let url = URL(string: urlString) else {
        result(false)
        return
      }
      UIApplication.shared.open(url, options: [:]) { opened in result(opened) }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func replaceScheduled(
    _ alarms: [[String: Any]],
    center: UNUserNotificationCenter,
    result: @escaping FlutterResult
  ) {
    center.getPendingNotificationRequests { pending in
      let old = pending.map(\.identifier).filter { $0.hasPrefix(alarmPrefix) }
      center.removePendingNotificationRequests(withIdentifiers: old)

      let now = Date()
      let calendar = Calendar.current
      let group = DispatchGroup()
      let lock = NSLock()
      var scheduled = 0
      var installed: [String: String?] = [:]

      for alarm in alarms.prefix(maxPending - 1) {
        guard let id = (alarm["id"] as? NSNumber)?.intValue,
          let ms = (alarm["triggerAtMs"] as? NSNumber)?.doubleValue
        else { continue }
        let fireDate = Date(timeIntervalSince1970: ms / 1000.0)
        if fireDate <= now { continue }

        let content = UNMutableNotificationContent()
        content.title = alarm["title"] as? String ?? "سَكِينة"
        content.body = alarm["body"] as? String ?? ""
        content.sound = sound(for: alarm, installed: &installed)

        let components = calendar.dateComponents(
          [.year, .month, .day, .hour, .minute, .second], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(
          identifier: "\(alarmPrefix)\(id)", content: content, trigger: trigger)

        group.enter()
        center.add(request) { error in
          if error == nil {
            lock.lock()
            scheduled += 1
            lock.unlock()
          }
          group.leave()
        }
      }

      group.notify(queue: .main) { result(scheduled) }
    }
  }

  /// The sound of a scheduled alarm. Prayer alerts name theirs in "alert":
  /// the adhan clip or the chime (at most 30 seconds, which is all iOS
  /// plays), the device sound ("default"), or none ("vibrate", "silent").
  /// Other reminders use the default sound.
  private static func sound(
    for alarm: [String: Any],
    installed: inout [String: String?]
  ) -> UNNotificationSound? {
    switch (alarm["alert"] as? String) ?? "" {
    case "vibrate", "silent":
      return nil
    case "adhan", "chime":
      guard let asset = alarm["iosSoundAsset"] as? String else { return .default }
      if installed[asset] == nil {
        installed[asset] = installSound(asset)
      }
      if let name = installed[asset] ?? nil {
        return UNNotificationSound(named: UNNotificationSoundName(rawValue: name))
      }
      return .default
    default:
      return .default
    }
  }

  /// Copies a Flutter asset into Library/Sounds, where iOS looks for
  /// notification sounds, and returns its file name there.
  private static func installSound(_ asset: String) -> String? {
    let key = FlutterDartProject.lookupKey(forAsset: asset)
    guard let source = Bundle.main.path(forResource: key, ofType: nil) else { return nil }
    let fm = FileManager.default
    guard let library = fm.urls(for: .libraryDirectory, in: .userDomainMask).first else {
      return nil
    }
    let soundsDir = library.appendingPathComponent("Sounds", isDirectory: true)
    let name = "sakeenah_" + (asset as NSString).lastPathComponent
    let target = soundsDir.appendingPathComponent(name)
    do {
      try fm.createDirectory(at: soundsDir, withIntermediateDirectories: true)
      let sourceSize = (try fm.attributesOfItem(atPath: source)[.size] as? NSNumber)?.intValue
      let targetSize = (try? fm.attributesOfItem(atPath: target.path))?[.size] as? NSNumber
      if targetSize?.intValue != sourceSize {
        if fm.fileExists(atPath: target.path) {
          try fm.removeItem(at: target)
        }
        try fm.copyItem(atPath: source, toPath: target.path)
      }
      return name
    } catch {
      return nil
    }
  }
}
