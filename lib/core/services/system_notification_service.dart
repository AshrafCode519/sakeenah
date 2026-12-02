import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import '../../data/athkar_data.dart';
import '../../data/locations_data.dart';
import '../utils/arabic_numbers.dart';
import 'audio_service.dart';
import 'platform_notifier.dart';
import 'prayer_times_service.dart';
import 'storage_service.dart';

typedef NotificationDispatcher = Future<bool> Function(
  String title,
  String body,
  int id,
);

class SystemNotificationService {
  static final SystemNotificationService instance = SystemNotificationService._();

  SystemNotificationService._();

  Timer? _schedulerTimer;
  int _activeSubscribers = 0;
  bool _isTicking = false;

  void Function(String title, String body)? onInAppFallbackNotification;

  static String get platformDisplayName =>
      kIsWeb ? 'Web' : PlatformNotifier.platformDisplayName;

  static bool get supportsNativeNotifications =>
      !kIsWeb && PlatformNotifier.supportsNativeNotifications;

  /// Attaches a lifecycle owner (e.g. HomeScreen) and starts the periodic scheduler.
  void attach() {
    _activeSubscribers++;
    syncDesktopTrayBehavior();
    syncNextPrayerTrayStatus();
    scheduleUpcomingPrayerAlarms();
    _schedulerTimer ??= Timer.periodic(
      const Duration(seconds: 30),
      (_) => checkAndDispatchDueNotifications(),
    );
  }

  Future<void> syncNextPrayerTrayStatus({
    DateTime? nowOverride,
    List<PrayerTimeItem>? prayersOverride,
  }) async {
    if (kIsWeb) return;
    try {
      final storage = await StorageService.getInstance();
      final baseLoc = storage.getCustomLocation() ??
          LocationsData.getLocation(
            storage.selectedCountry,
            storage.selectedCity,
            storage.selectedGovernorate,
          );
      final loc = PrayerTimesService.applyMethodOverride(
        baseLoc,
        storage.prayerCalculationMethodOverride,
      );
      final prayers = prayersOverride ??
          await PrayerTimesService.fetchPrayerTimesWithFallback(loc);
      if (prayers.isEmpty) return;
      final now = nowOverride ?? DateTime.now();
      final marked =
          PrayerTimesService.markNextPrayer(prayers, referenceTime: now);
      final next = marked.firstWhere(
        (p) => p.isNext,
        orElse: () => marked.first,
      );
      final remaining = PrayerTimesService.timeUntilNextPrayer(next, now);
      final hours = remaining.inHours.toString().padLeft(2, '0');
      final mins = (remaining.inMinutes % 60).toString().padLeft(2, '0');
      final countdown = ArabicUtils.toArabicDigits('$hours:$mins');
      final timeStr = ArabicUtils.toArabicDigits(next.formattedTime);

      await PlatformNotifier.updateTrayStatus(
        tooltip: 'سَكِينة • ${next.nameArabic} بعد $countdown ($timeStr)',
        nextPrayerLine:
            'الصلاة القادمة: ${next.nameArabic} ($timeStr • بعد $countdown)',
      );
    } catch (_) {}
  }

  Future<void> syncDesktopTrayBehavior() async {
    if (kIsWeb) return;
    try {
      final storage = await StorageService.getInstance();
      await PlatformNotifier.setTrayBehavior(
        minimizeToTray: storage.minimizeToTrayOnClose,
      );
    } catch (_) {}
  }

  Future<void> scheduleUpcomingPrayerAlarms() async {
    if (kIsWeb) return;
    try {
      final storage = await StorageService.getInstance();
      if (!storage.systemNotificationsEnabled ||
          !storage.prayerNotificationsEnabled) {
        return;
      }
      final baseLoc = storage.getCustomLocation() ??
          LocationsData.getLocation(
            storage.selectedCountry,
            storage.selectedCity,
            storage.selectedGovernorate,
          );
      final loc = PrayerTimesService.applyMethodOverride(
        baseLoc,
        storage.prayerCalculationMethodOverride,
      );
      final prayers = await PrayerTimesService.fetchPrayerTimesWithFallback(loc);
      final now = DateTime.now();
      for (int i = 0; i < prayers.length; i++) {
        final p = prayers[i];
        if (p.nameEnglish == 'Sunrise') continue;
        if (p.time.isAfter(now)) {
          final timeStr = ArabicUtils.toArabicDigits(p.formattedTime);
          await PlatformNotifier.scheduleNotification(
            id: 400 + i,
            title: 'حان الآن موعد أذان ${p.nameArabic}',
            body: '${loc.shortDisplayName} • $timeStr',
            scheduledTime: p.time,
          );
        }
      }
    } catch (_) {}
  }

  /// Detaches a lifecycle owner and cancels the timer when no owners remain.
  void detach() {
    if (_activeSubscribers > 0) {
      _activeSubscribers--;
    }
    if (_activeSubscribers == 0) {
      _schedulerTimer?.cancel();
      _schedulerTimer = null;
    }
  }

  Future<bool> requestPermissions() {
    if (kIsWeb) return Future.value(false);
    return PlatformNotifier.requestPermission();
  }

  Future<bool> showNotification({
    required String title,
    required String body,
    int id = 100,
    NotificationDispatcher? dispatcher,
  }) async {
    final sent = dispatcher != null
        ? await dispatcher(title, body, id)
        : (kIsWeb
            ? false
            : await PlatformNotifier.showNotification(
                title: title,
                body: body,
                id: id,
              ));

    if (!sent) {
      onInAppFallbackNotification?.call(title, body);
    }
    return sent;
  }

  /// Sends an immediate test notification so the user can verify OS integration.
  Future<bool> sendTestNotification({NotificationDispatcher? dispatcher}) async {
    await requestPermissions();
    return showNotification(
      title: 'سَكِينة • تفعيل إشعارات النظام',
      body:
          'أَلَا بِذِكْرِ اللَّهِ تَطْمَئِنُّ الْقُلُوبُ — الإشعارات تعمل الآن على $platformDisplayName',
      id: 900,
      dispatcher: dispatcher,
    );
  }

  /// Evaluates periodic Athkar and prayer entry notifications against [nowOverride].
  Future<void> checkAndDispatchDueNotifications({
    DateTime? nowOverride,
    NotificationDispatcher? dispatcher,
    List<PrayerTimeItem>? prayersOverride,
  }) async {
    if (_isTicking) return;
    _isTicking = true;
    try {
      final storage = await StorageService.getInstance();
      if (!storage.systemNotificationsEnabled) return;

      final now = nowOverride ?? DateTime.now();

      // 1. Periodic Athkar system notification
      if (storage.floatingAthkarEnabled && AthkarData.floatingAthkar.isNotEmpty) {
        final nowMs = now.millisecondsSinceEpoch;
        final lastMs = storage.lastSystemDhikrNotificationMs;
        final intervalMs = storage.floatingIntervalMinutes.clamp(1, 120) * 60 * 1000;

        if (lastMs == 0) {
          await storage.setLastSystemDhikrNotificationMs(nowMs);
        } else if ((nowMs - lastMs) >= intervalMs) {
          final idx = storage.systemDhikrIndex % AthkarData.floatingAthkar.length;
          final dhikr = AthkarData.floatingAthkar[idx];
          await storage.setLastSystemDhikrNotificationMs(nowMs);
          await storage.setSystemDhikrIndex(
            (idx + 1) % AthkarData.floatingAthkar.length,
          );
          await showNotification(
            title: 'سَكِينة • ذِكْر وتذكرة',
            body: dhikr,
            id: 200 + idx,
            dispatcher: dispatcher,
          );
        }
      }

      // 2. Prayer entry notifications (Fajr, Dhuhr, Asr, Maghrib, Isha)
      if (storage.prayerNotificationsEnabled) {
        final baseLoc = storage.getCustomLocation() ??
            LocationsData.getLocation(
              storage.selectedCountry,
              storage.selectedCity,
              storage.selectedGovernorate,
            );
        final loc = PrayerTimesService.applyMethodOverride(
          baseLoc,
          storage.prayerCalculationMethodOverride,
        );
        final prayers = prayersOverride ??
            await PrayerTimesService.fetchPrayerTimesWithFallback(loc);
        await syncNextPrayerTrayStatus(
          nowOverride: now,
          prayersOverride: prayers,
        );
        final dateKey = DateFormat('yyyy-MM-dd', 'en').format(now);

        for (int i = 0; i < prayers.length; i++) {
          final p = prayers[i];
          if (p.nameEnglish == 'Sunrise') continue;
          final diffSeconds = now.difference(p.time).inSeconds;
          if (diffSeconds >= 0 &&
              diffSeconds <= 120 &&
              !storage.wasPrayerNotifiedToday(dateKey, p.nameEnglish)) {
            await storage.markPrayerNotifiedToday(dateKey, p.nameEnglish);
            final timeStr = ArabicUtils.toArabicDigits(p.formattedTime);
            await showNotification(
              title: 'حان الآن موعد أذان ${p.nameArabic}',
              body: '${loc.shortDisplayName} • $timeStr',
              id: 300 + i,
              dispatcher: dispatcher,
            );
            if (storage.athanSoundEnabled && dispatcher == null) {
              await QuranAudioService().playPrayerAlertSound();
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Notification scheduler error: $e');
    } finally {
      _isTicking = false;
    }
  }
}
