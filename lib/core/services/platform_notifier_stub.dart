class PlatformNotifier {
  static String get platformDisplayName => 'Web';
  static bool get supportsNativeNotifications => false;

  static Future<bool> requestPermission() async => false;

  static Future<bool> showNotification({
    required String title,
    required String body,
    int id = 100,
  }) async {
    return false;
  }
}
