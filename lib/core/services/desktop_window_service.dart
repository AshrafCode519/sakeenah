import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../models/app_update_info.dart';

/// Native Windows desktop window chrome controller and title-bar coordinator.
class DesktopWindowService {
  DesktopWindowService._();

  static const MethodChannel _channel =
      MethodChannel('com.sakeenah.sakeenah/window');

  /// Custom frameless desktop chrome is enabled on Windows where OS title bars
  /// otherwise clash with Sakeenah's emerald-and-gold theme.
  static bool get supportsCustomTitleBar =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  static final ValueNotifier<bool> isMaximized = ValueNotifier<bool>(false);
  static final ValueNotifier<int> navigationRefreshTick = ValueNotifier<int>(0);
  static final ValueNotifier<AppUpdateInfo?> availableUpdate =
      ValueNotifier<AppUpdateInfo?>(null);
  static Future<void> Function(String command)? onMediaCommand;

  static bool _initialized = false;

  static Future<void> init() async {
    if (!supportsCustomTitleBar) return;
    if (!_initialized) {
      _initialized = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onWindowStateChanged') {
          final args = call.arguments;
          if (args is Map) {
            final maxVal = args['isMaximized'];
            if (maxVal is bool) {
              isMaximized.value = maxVal;
            }
          }
        } else if (call.method == 'onMediaCommand') {
          final args = call.arguments;
          final cmd = args is Map ? args['command'] : null;
          if (cmd is String && cmd.isNotEmpty) {
            final handler = onMediaCommand;
            if (handler != null) {
              handler(cmd).catchError((_) {});
            }
          }
        }
      });
    }
    try {
      final current = await _channel.invokeMethod<bool>('isMaximized');
      if (current != null) {
        isMaximized.value = current;
      }
    } on MissingPluginException {
      // Ignored in headless tests.
    } catch (_) {}
  }

  static Future<void> startDragging() async {
    if (!supportsCustomTitleBar) return;
    try {
      await _channel.invokeMethod<bool>('startDragging');
    } on MissingPluginException {
      // Ignored in headless tests.
    } catch (_) {}
  }

  static Future<void> minimize() async {
    if (!supportsCustomTitleBar) return;
    try {
      await _channel.invokeMethod<bool>('minimize');
    } on MissingPluginException {
      // Ignored in headless tests.
    } catch (_) {}
  }

  static Future<void> toggleMaximize() async {
    if (!supportsCustomTitleBar) return;
    try {
      final maximized = await _channel.invokeMethod<bool>('toggleMaximize');
      if (maximized != null) {
        isMaximized.value = maximized;
      }
    } on MissingPluginException {
      // Ignored in headless tests.
    } catch (_) {}
  }

  static Future<void> close() async {
    if (!supportsCustomTitleBar) return;
    try {
      await _channel.invokeMethod<bool>('close');
    } on MissingPluginException {
      // Ignored in headless tests.
    } catch (_) {}
  }

  static Future<void> showSystemMenu() async {
    if (!supportsCustomTitleBar) return;
    try {
      await _channel.invokeMethod<bool>('showSystemMenu');
    } on MissingPluginException {
      // Ignored in headless tests.
    } catch (_) {}
  }

  static Future<void> setDarkMode(bool isDark) async {
    if (!supportsCustomTitleBar) return;
    try {
      await _channel.invokeMethod<bool>('setDarkMode', {'isDark': isDark});
    } on MissingPluginException {
      // Ignored in headless tests.
    } catch (_) {}
  }

  static Future<void> setWindowTitle(String title) async {
    if (!supportsCustomTitleBar) return;
    try {
      await _channel.invokeMethod<bool>('setWindowTitle', {'title': title});
    } on MissingPluginException {
      // Ignored in headless tests.
    } catch (_) {}
  }

  static void resetForTests() {
    _initialized = false;
    onMediaCommand = null;
    availableUpdate.value = null;
  }

  static void notifyNavigationReturn() {
    navigationRefreshTick.value++;
  }
}
