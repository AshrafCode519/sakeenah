import 'package:flutter/material.dart';
import '../../core/services/platform_notifier.dart';
import '../../core/services/prayer_times_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/services/system_notification_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../data/locations_data.dart';
import '../../models/location_model.dart';
import '../prayers/widgets/country_city_picker_dialog.dart';

/// Steps shown once when the app starts: choose the prayer location, then (on
/// Android) allow notifications and exact alarms so adhan alerts arrive.
class FirstRunFlow {
  FirstRunFlow._();

  static bool _running = false;

  static Future<void> run(
    BuildContext context, {
    VoidCallback? onLocationChanged,
  }) async {
    if (_running) return;
    _running = true;
    try {
      final storage = await StorageService.getInstance();
      if (!storage.prayerLocationConfirmed) {
        if (!context.mounted) return;
        final chosen = await showLocationOnboardingSheet(context);
        if (chosen) {
          onLocationChanged?.call();
          await SystemNotificationService.instance.scheduleUpcomingPrayerAlarms();
        }
      }
      if (!context.mounted) return;
      await _promptAlertPermissions(context, storage);
    } finally {
      _running = false;
    }
  }

  static Future<void> _promptAlertPermissions(
    BuildContext context,
    StorageService storage,
  ) async {
    // Android and iOS ask the user for the notification permission.
    if (!PlatformNotifier.hasOsAlertStatus) return;
    final alertsOn = storage.systemNotificationsEnabled &&
        (storage.prayerNotificationsEnabled ||
            storage.qiyamReminderEnabled ||
            storage.fastingReminderEnabled);
    if (!alertsOn) return;

    final service = SystemNotificationService.instance;
    var health = await service.getAlertHealth();
    if (!health.notificationsGranted && !storage.notificationPermissionPrompted) {
      await storage.setNotificationPermissionPrompted(true);
      await service.requestPermissions();
      health = await service.getAlertHealth();
    }

    if (health.notificationsGranted &&
        !health.exactAlarmsAllowed &&
        !storage.exactAlarmPrompted) {
      await storage.setExactAlarmPrompted(true);
      if (!context.mounted) return;
      final open = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            'ليصل الأذان في وقته',
            style: AppTypography.cairo(fontWeight: FontWeight.bold),
          ),
          content: Text(
            'يحتاج سَكِينة إذن «المنبّهات والتذكيرات» حتى تصل تنبيهات الأذان في الدقيقة الصحيحة. بدونه قد يؤخرها النظام عدة دقائق.',
            style: AppTypography.cairo(fontSize: 13, height: 1.6),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('لاحقاً', style: AppTypography.cairo()),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                'السماح الآن',
                style: AppTypography.cairo(color: Colors.white),
              ),
            ),
          ],
        ),
      );
      if (open == true) await PlatformNotifier.openExactAlarmSettings();
    }
  }
}

/// Asks the user where they live. Returns true once a location is chosen or
/// the current one is explicitly kept; false if the sheet was left (it will be
/// shown again on the next launch).
Future<bool> showLocationOnboardingSheet(BuildContext context) async {
  final storage = await StorageService.getInstance();
  final current = storage.getCustomLocation() ??
      LocationsData.getLocation(
        storage.selectedCountry,
        storage.selectedCity,
        storage.selectedGovernorate,
      );
  if (!context.mounted) return false;
  final result = await showModalBottomSheet<bool>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    isScrollControlled: true,
    showDragHandle: false,
    builder: (_) => _LocationOnboardingSheet(current: current),
  );
  return result ?? false;
}

class _LocationOnboardingSheet extends StatefulWidget {
  final LocationModel current;

  const _LocationOnboardingSheet({required this.current});

  @override
  State<_LocationOnboardingSheet> createState() =>
      _LocationOnboardingSheetState();
}

class _LocationOnboardingSheetState extends State<_LocationOnboardingSheet> {
  bool _detecting = false;
  String? _error;

  Future<void> _detect() async {
    setState(() {
      _detecting = true;
      _error = null;
    });
    final detected = await PrayerTimesService.detectLocationFromNetwork();
    if (!mounted) return;
    if (detected == null) {
      setState(() {
        _detecting = false;
        _error = 'تعذّر تحديد موقعك تلقائياً. اختر مدينتك من القائمة.';
      });
      return;
    }
    final storage = await StorageService.getInstance();
    await storage.saveCustomLocation(detected);
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          'تم تحديد موقعك: ${detected.displayName}',
          style: AppTypography.cairo(),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
    Navigator.pop(context, true);
  }

  Future<void> _pickFromList() async {
    LocationModel? picked;
    await showDialog<void>(
      context: context,
      builder: (_) => CountryCityPickerDialog(
        currentLocation: widget.current,
        onLocationSelected: (loc) => picked = loc,
      ),
    );
    if (!mounted || picked == null) return;
    Navigator.pop(context, true);
  }

  Future<void> _keepCurrent() async {
    final storage = await StorageService.getInstance();
    await storage.setPrayerLocationConfirmed(true);
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.goldLight : AppColors.primary;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.location_on_rounded, color: AppColors.gold, size: 40),
              const SizedBox(height: 10),
              Text(
                'أين تقيم؟',
                textAlign: TextAlign.center,
                style: AppTypography.cairo(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                  color: accent,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'تُحسب مواقيت الصلاة وتنبيهات الأذان والقبلة حسب مدينتك، فاختر موقعك قبل البدء.',
                textAlign: TextAlign.center,
                style: AppTypography.cairo(
                  fontSize: 13,
                  color: AppColors.textMuted,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _detecting ? null : _detect,
                icon: _detecting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.my_location_rounded),
                label: Text(
                  _detecting ? 'جاري تحديد موقعك…' : 'تحديد موقعي تلقائياً',
                  style: AppTypography.cairo(fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: accent,
                  side: BorderSide(color: AppColors.gold.withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _detecting ? null : _pickFromList,
                icon: const Icon(Icons.list_alt_rounded),
                label: Text(
                  'اختيار المدينة من القائمة',
                  style: AppTypography.cairo(fontWeight: FontWeight.bold),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: AppTypography.cairo(fontSize: 12.5, color: AppColors.error),
                ),
              ],
              const SizedBox(height: 6),
              TextButton(
                onPressed: _detecting ? null : _keepCurrent,
                child: Text(
                  'الإبقاء على ${widget.current.displayName}',
                  textAlign: TextAlign.center,
                  style: AppTypography.cairo(
                    fontSize: 12.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
