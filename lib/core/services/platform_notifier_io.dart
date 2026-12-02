import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class PlatformNotifier {
  static const MethodChannel _channel =
      MethodChannel('com.sakeenah.sakeenah/notifications');

  static String get platformDisplayName {
    if (Platform.isWindows) return 'Windows';
    if (Platform.isLinux) return 'Linux';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    return 'Desktop';
  }

  static bool get supportsNativeNotifications =>
      Platform.isWindows ||
      Platform.isLinux ||
      Platform.isMacOS ||
      Platform.isAndroid;

  static Future<bool> requestPermission() async {
    if (Platform.isAndroid) {
      try {
        final granted = await _channel.invokeMethod<bool>('requestPermission');
        return granted ?? false;
      } catch (e) {
        debugPrint('Android notification permission request error: $e');
        return false;
      }
    }
    return supportsNativeNotifications;
  }

  static Future<bool> showNotification({
    required String title,
    required String body,
    int id = 100,
  }) async {
    try {
      if (Platform.isWindows || Platform.isAndroid) {
        try {
          final ok = await _channel.invokeMethod<bool>('showNotification', {
            'title': title,
            'body': body,
            'id': id,
          });
          if (ok == true) return true;
        } on MissingPluginException {
          // Fall through to PowerShell fallback on Windows if runner channel is absent.
        } catch (e) {
          debugPrint('MethodChannel notification error: $e');
        }
        if (Platform.isWindows) {
          return await _showWindowsPowerShellToast(title, body);
        }
        return false;
      }

      if (Platform.isLinux) {
        return await _showLinuxNotification(title, body);
      }

      if (Platform.isMacOS) {
        return await _showMacOsNotification(title, body);
      }
    } catch (e) {
      debugPrint('System notification error: $e');
    }
    return false;
  }

  static Future<bool> setTrayBehavior({required bool minimizeToTray}) async {
    if (!Platform.isWindows) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('setTrayBehavior', {
        'minimizeToTray': minimizeToTray,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> updateTrayStatus({
    required String tooltip,
    String? nextPrayerLine,
  }) async {
    if (!Platform.isWindows) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('updateTrayStatus', {
        'tooltip': tooltip,
        'nextPrayerLine': ?nextPrayerLine,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> scheduleNotification({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledTime,
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('scheduleNotification', {
        'id': id,
        'title': title,
        'body': body,
        'triggerAtMs': scheduledTime.millisecondsSinceEpoch,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> cancelScheduledNotification(int id) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'cancelScheduledNotification',
        {'id': id},
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> exitApp() async {
    if (!Platform.isWindows) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('exitApp');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _showWindowsPowerShellToast(
    String title,
    String body,
  ) async {
    String escapePs(String s) => s.replaceAll("'", "''").replaceAll('\n', ' ');
    final safeTitle = escapePs(title);
    final safeBody = escapePs(body);
    final script =
        "[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] > \$null; "
        "\$xml = [Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent([Windows.UI.Notifications.ToastTemplateType]::ToastText02); "
        "\$nodes = \$xml.GetElementsByTagName('text'); "
        "\$nodes.Item(0).AppendChild(\$xml.CreateTextNode('$safeTitle')) > \$null; "
        "\$nodes.Item(1).AppendChild(\$xml.CreateTextNode('$safeBody')) > \$null; "
        "\$toast = [Windows.UI.Notifications.ToastNotification]::new(\$xml); "
        "[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\\WindowsPowerShell\\v1.0\\powershell.exe').Show(\$toast);";

    try {
      final result = await Process.run(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-Command', script],
      ).timeout(const Duration(seconds: 5));
      return result.exitCode == 0;
    } catch (e) {
      debugPrint('Windows PowerShell toast fallback failed: $e');
      return false;
    }
  }

  static Future<bool> _showLinuxNotification(String title, String body) async {
    try {
      final res = await Process.run('notify-send', [
        '--app-name=سَكِينة',
        '--icon=sakeenah',
        '--',
        title,
        body,
      ]).timeout(const Duration(seconds: 4));
      if (res.exitCode == 0) return true;
    } catch (_) {}

    try {
      String gVariantEscape(String s) {
        final escaped = s
            .replaceAll('\\', '\\\\')
            .replaceAll("'", "\\'")
            .replaceAll('\r', ' ')
            .replaceAll('\n', ' ');
        return "'$escaped'";
      }

      final res = await Process.run('gdbus', [
        'call',
        '--session',
        '--dest',
        'org.freedesktop.Notifications',
        '--object-path',
        '/org/freedesktop/Notifications',
        '--method',
        'org.freedesktop.Notifications.Notify',
        gVariantEscape('سَكِينة'),
        '0',
        gVariantEscape('sakeenah'),
        gVariantEscape(title),
        gVariantEscape(body),
        '[]',
        '{}',
        '6000',
      ]).timeout(const Duration(seconds: 4));
      return res.exitCode == 0;
    } catch (e) {
      debugPrint('Linux notification error: $e');
      return false;
    }
  }

  static Future<bool> _showMacOsNotification(String title, String body) async {
    try {
      final res = await Process.run('osascript', [
        '-e',
        'on run argv\ndisplay notification (item 2 of argv) with title (item 1 of argv)\nend run',
        title,
        body,
      ]).timeout(const Duration(seconds: 4));
      return res.exitCode == 0;
    } catch (e) {
      debugPrint('macOS notification error: $e');
      return false;
    }
  }
}
