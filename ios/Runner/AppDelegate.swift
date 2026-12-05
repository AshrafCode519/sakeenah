import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var notificationsChannel: FlutterMethodChannel?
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

      for alarm in alarms.prefix(maxPending - 1) {
        guard let id = (alarm["id"] as? NSNumber)?.intValue,
          let ms = (alarm["triggerAtMs"] as? NSNumber)?.doubleValue
        else { continue }
        let fireDate = Date(timeIntervalSince1970: ms / 1000.0)
        if fireDate <= now { continue }

        let content = UNMutableNotificationContent()
        content.title = alarm["title"] as? String ?? "سَكِينة"
        content.body = alarm["body"] as? String ?? ""
        content.sound = .default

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
}
