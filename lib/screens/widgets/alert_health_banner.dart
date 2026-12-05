import 'package:flutter/material.dart';
import '../../core/services/notification_models.dart';
import '../../core/services/platform_notifier.dart';
import '../../core/services/storage_service.dart';
import '../../core/services/system_notification_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

/// Warns when adhan alerts are switched on in the app but the OS will not
/// deliver them on time: notification permission missing (Android 13+) or
/// "Alarms & reminders" not allowed (Android 12+). Re-checks when the user
/// returns from the system settings. Shows nothing on other platforms.
class AlertHealthBanner extends StatefulWidget {
  /// Also suggest exempting the app from battery optimisation.
  final bool showBatteryTip;

  const AlertHealthBanner({super.key, this.showBatteryTip = false});

  @override
  State<AlertHealthBanner> createState() => _AlertHealthBannerState();
}

class _AlertHealthBannerState extends State<AlertHealthBanner>
    with WidgetsBindingObserver {
  AlertHealth? _health;
  bool _alertsOnInApp = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (!PlatformNotifier.hasOsAlertStatus) return;
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    if (PlatformNotifier.hasOsAlertStatus) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final storage = await StorageService.getInstance();
    final alertsOn = storage.systemNotificationsEnabled &&
        (storage.prayerNotificationsEnabled ||
            storage.qiyamReminderEnabled ||
            storage.fastingReminderEnabled);
    final health = await SystemNotificationService.instance.getAlertHealth();
    final previous = _health;
    if (!mounted) return;
    setState(() {
      _alertsOnInApp = alertsOn;
      _health = health;
    });
    // Newly granted: re-plan so the alarms are set as exact ones.
    if (previous != null &&
        ((!previous.exactAlarmsAllowed && health.exactAlarmsAllowed) ||
            (!previous.notificationsGranted && health.notificationsGranted))) {
      await SystemNotificationService.instance.scheduleUpcomingPrayerAlarms();
    }
  }

  Future<void> _fixNotifications() async {
    if (_busy) return;
    setState(() => _busy = true);
    final granted = await SystemNotificationService.instance.requestPermissions();
    if (!mounted) return;
    setState(() => _busy = false);
    if (!granted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'فعِّل الإشعارات لتطبيق سَكِينة من إعدادات الجهاز',
            style: AppTypography.cairo(),
          ),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'فتح الإعدادات',
            onPressed: PlatformNotifier.openNotificationSettings,
          ),
        ),
      );
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final health = _health;
    if (!PlatformNotifier.hasOsAlertStatus || health == null || !_alertsOnInApp) {
      return const SizedBox.shrink();
    }

    if (!health.notificationsGranted) {
      return _card(
        context,
        icon: Icons.notifications_off_rounded,
        color: AppColors.error,
        title: 'تنبيهات الأذان لن تظهر',
        body: 'إذن الإشعارات غير مفعّل لتطبيق سَكِينة على هذا الجهاز.',
        actionLabel: 'السماح بالإشعارات',
        onAction: _fixNotifications,
      );
    }
    if (!health.exactAlarmsAllowed) {
      return _card(
        context,
        icon: Icons.alarm_off_rounded,
        color: AppColors.warning,
        title: 'قد تتأخر تنبيهات الأذان',
        body: 'فعّل إذن «المنبّهات والتذكيرات» ليصل تنبيه الأذان في وقته بالضبط.',
        actionLabel: 'فتح الإعدادات',
        onAction: PlatformNotifier.openExactAlarmSettings,
      );
    }
    if (widget.showBatteryTip && !health.batteryUnrestricted) {
      return _card(
        context,
        icon: Icons.battery_alert_rounded,
        color: AppColors.gold,
        title: 'إن تأخرت التنبيهات أو لم تصل',
        body: 'بعض الأجهزة توقف التطبيقات لتوفير البطارية. استثنِ سَكِينة من «تحسين البطارية».',
        actionLabel: 'إعدادات البطارية',
        onAction: PlatformNotifier.openBatteryOptimizationSettings,
      );
    }
    return const SizedBox.shrink();
  }

  Widget _card(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String title,
    required String body,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTypography.cairo(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      body,
                      style: AppTypography.cairo(
                        fontSize: 12,
                        color: isDark ? Colors.white70 : AppColors.textMuted,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: _busy ? null : onAction,
              style: TextButton.styleFrom(foregroundColor: color),
              child: Text(
                actionLabel,
                style: AppTypography.cairo(fontSize: 13, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
