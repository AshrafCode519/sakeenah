class PlatformNotifier {
  static String get platformDisplayName => 'Web';
  static bool get supportsNativeNotifications => false;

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

  static Future<bool> exitApp() async => false;
}
