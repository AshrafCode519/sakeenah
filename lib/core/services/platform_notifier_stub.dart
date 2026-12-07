import 'notification_models.dart';

class PlatformNotifier {
  static String get platformDisplayName => 'Web';
  static bool get supportsNativeNotifications => false;
  static bool get isAndroid => false;
  static bool get hasOsAlertStatus => false;
  static bool get supportsScheduledNotifications => false;
  static const int iosPendingLimit = 63;
  static const int androidPendingLimit = 450;
  static bool get supportsCloseToBackground => false;

  static Future<bool> requestPermission() async => false;

  static Future<bool> showNotification({
    required String title,
    required String body,
    int id = 100,
  }) async =>
      false;

  static Future<bool> setTrayBehavior({required bool minimizeToTray}) async =>
      false;

  static Future<bool> updateTrayStatus({
    required String tooltip,
    String? nextPrayerLine,
  }) async =>
      false;

  static Future<bool> scheduleNotification({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledTime,
  }) async =>
      false;

  static Future<bool> cancelScheduledNotification(int id) async => false;

  static Future<int> replaceScheduledNotifications(
    List<ScheduledAlarm> alarms,
  ) async =>
      0;

  static Future<AlertHealth> getAlertHealth() async => AlertHealth.allGood;

  static Future<bool> openNotificationSettings() async => false;

  static Future<bool> openExactAlarmSettings() async => false;

  static Future<bool> openBatteryOptimizationSettings() async => false;

  static Future<bool> exitApp() async => false;
}
