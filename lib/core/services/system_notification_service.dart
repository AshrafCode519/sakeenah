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
    if (_activeSubscribers == 1) {
      syncDesktopTrayBehavior();
      syncNextPrayerTrayStatus();
      scheduleUpcomingPrayerAlarms();
      _schedulerTimer ??= Timer.periodic(
        const Duration(seconds: 30),
        (_) => checkAndDispatchDueNotifications(),
      );
    }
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
      final now = nowOverride ?? PrayerTimesService.nowInLocation(loc);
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

  Future<void> cancelScheduledPrayerAlarms() async {
    if (kIsWeb) return;
    try {
      final storage = await StorageService.getInstance();
      final savedIds = storage.getScheduledAlarmIds();
      final idsToClear = {
        ...savedIds,
        400, 401, 402, 403, 404, 405, 406, 407, 408,
      };
      for (final id in idsToClear) {
        await PlatformNotifier.cancelScheduledNotification(id);
      }
      await storage.saveScheduledAlarmIds(const []);
    } catch (_) {}
  }

  Future<void> scheduleUpcomingPrayerAlarms() async {
    if (kIsWeb) return;
    try {
      final storage = await StorageService.getInstance();
      await cancelScheduledPrayerAlarms();
      final anyEnabled = storage.prayerNotificationsEnabled ||
          storage.qiyamReminderEnabled ||
          storage.fastingReminderEnabled;
      if (!storage.systemNotificationsEnabled || !anyEnabled) {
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
      final nowLocal = DateTime.now();
      final cityNow = PrayerTimesService.nowInLocation(loc);
      final scheduledIds = <int>[];

      if (storage.prayerNotificationsEnabled) {
        int futureCount = 0;

        for (int i = 0; i < prayers.length; i++) {
          final p = prayers[i];
          if (p.nameEnglish == 'Sunrise') continue;
          final triggerLocal = PrayerTimesService.toDeviceLocalTime(loc, p.time);
          if (triggerLocal.isAfter(nowLocal)) {
            futureCount++;
            final timeStr = ArabicUtils.toArabicDigits(p.formattedTime);
            final id = 400 + i;
            final ok = await PlatformNotifier.scheduleNotification(
              id: id,
              title: 'حان الآن موعد أذان ${p.nameArabic}',
              body: '${loc.shortDisplayName} • $timeStr',
              scheduledTime: triggerLocal,
            );
            if (ok) scheduledIds.add(id);
          }
        }

        // If all of today's prayers already passed (after Isha), schedule tomorrow's Fajr.
        if (futureCount == 0 && prayers.isNotEmpty) {
          final tomorrowFajr = PrayerTimesService.getTodayPrayerTimes(
            location: loc,
            date: cityNow.add(const Duration(days: 1)),
            hanafiAsr: storage.useHanafiAsr,
          ).firstWhere((p) => p.nameEnglish == 'Fajr', orElse: () => prayers.first);
          final triggerLocal = PrayerTimesService.toDeviceLocalTime(
            loc,
            tomorrowFajr.time,
          );
          if (triggerLocal.isAfter(nowLocal)) {
            final timeStr = ArabicUtils.toArabicDigits(tomorrowFajr.formattedTime);
            const fajrTomorrowId = 406;
            final ok = await PlatformNotifier.scheduleNotification(
              id: fajrTomorrowId,
              title: 'حان الآن موعد أذان ${tomorrowFajr.nameArabic}',
              body: '${loc.shortDisplayName} • $timeStr',
              scheduledTime: triggerLocal,
            );
            if (ok) scheduledIds.add(fajrTomorrowId);
          }
        }
      }

      if (storage.qiyamReminderEnabled) {
        final thirds = PrayerTimesService.computeNightThirds(prayers);
        if (thirds != null) {
          final qiyamLocal = PrayerTimesService.toDeviceLocalTime(
            loc,
            thirds.lastThirdStart,
          );
          if (qiyamLocal.isAfter(nowLocal)) {
            const qiyamId = 407;
            final ok = await PlatformNotifier.scheduleNotification(
              id: qiyamId,
              title: 'الثلث الأخير من الليل • وقت قيام الليل',
              body: 'أقرب ما يكون الرب من العبد في جوف الليل الآخر — صلِّ ولو بركعتين',
              scheduledTime: qiyamLocal,
            );
            if (ok) scheduledIds.add(qiyamId);
          }
        }
      }

      if (storage.fastingReminderEnabled) {
        final tomorrow = cityNow.add(const Duration(days: 1));
        final isMonOrThu = tomorrow.weekday == DateTime.monday ||
            tomorrow.weekday == DateTime.thursday;
        if (isMonOrThu) {
          final reminderCityTime =
              DateTime(cityNow.year, cityNow.month, cityNow.day, 20, 0);
          final fastingLocal = PrayerTimesService.toDeviceLocalTime(
            loc,
            reminderCityTime,
          );
          if (fastingLocal.isAfter(nowLocal)) {
            const fastingId = 408;
            final dayName =
                tomorrow.weekday == DateTime.monday ? 'الإثنين' : 'الخميس';
            final ok = await PlatformNotifier.scheduleNotification(
              id: fastingId,
              title: 'تذكير صيام النافلة',
              body: 'غداً $dayName — تُعرض الأعمال على الله في الإثنين والخميس',
              scheduledTime: fastingLocal,
            );
            if (ok) scheduledIds.add(fastingId);
          }
        }
      }

      await storage.saveScheduledAlarmIds(scheduledIds);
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
      final cityNow = nowOverride ?? PrayerTimesService.nowInLocation(loc);
      final prayers = prayersOverride ??
          await PrayerTimesService.fetchPrayerTimesWithFallback(loc);
      await syncNextPrayerTrayStatus(
        nowOverride: cityNow,
        prayersOverride: prayers,
      );

      if (!storage.systemNotificationsEnabled) return;

      // 1. Periodic Athkar system notification
      if (storage.floatingAthkarEnabled && AthkarData.floatingAthkar.isNotEmpty) {
        final nowMs = (nowOverride ?? DateTime.now()).millisecondsSinceEpoch;
        final lastMs = storage.lastSystemDhikrNotificationMs;
        final intervalMs = storage.floatingIntervalMinutes.clamp(1, 120) * 60 * 1000;

        if (lastMs == 0) {
          await storage.setLastSystemDhikrNotificationMs(nowMs);
        } else if ((nowMs - lastMs) >= intervalMs) {
          final idx = storage.systemDhikrIndex % AthkarData.floatingAthkar.length;
          final dhikr = AthkarData.floatingAthkar[idx];
          await showNotification(
            title: 'سَكِينة • ذِكْر وتذكرة',
            body: dhikr,
            id: 200 + idx,
            dispatcher: dispatcher,
          );
          await storage.setLastSystemDhikrNotificationMs(nowMs);
          await storage.setSystemDhikrIndex(
            (idx + 1) % AthkarData.floatingAthkar.length,
          );
        }
      }

      // 2. Prayer entry notifications (Fajr, Dhuhr, Asr, Maghrib, Isha)
      if (storage.prayerNotificationsEnabled) {
        final dateKey = DateFormat('yyyy-MM-dd', 'en').format(cityNow);

        for (int i = 0; i < prayers.length; i++) {
          final p = prayers[i];
          if (p.nameEnglish == 'Sunrise') continue;
          final diffSeconds = cityNow.difference(p.time).inSeconds;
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

      // 3. Optional Qiyam (last third) and Sunnah fasting reminders
      final dateKey = DateFormat('yyyy-MM-dd', 'en').format(cityNow);
      if (storage.qiyamReminderEnabled &&
          !storage.wasPrayerNotifiedToday(dateKey, 'Qiyam')) {
        final thirds = PrayerTimesService.computeNightThirds(prayers);
        if (thirds != null) {
          final diff = cityNow.difference(thirds.lastThirdStart).inSeconds;
          if (diff >= 0 && diff <= 180) {
            await storage.markPrayerNotifiedToday(dateKey, 'Qiyam');
            await showNotification(
              title: 'الثلث الأخير من الليل • قيام الليل',
              body: 'حان وقت المناجاة والاستغفار بالأسحار',
              id: 310,
              dispatcher: dispatcher,
            );
          }
        }
      }
      if (storage.fastingReminderEnabled &&
          cityNow.hour == 20 &&
          !storage.wasPrayerNotifiedToday(dateKey, 'FastingReminder')) {
        final tomorrow = cityNow.add(const Duration(days: 1));
        final isMonOrThu = tomorrow.weekday == DateTime.monday ||
            tomorrow.weekday == DateTime.thursday;
        if (isMonOrThu) {
          await storage.markPrayerNotifiedToday(dateKey, 'FastingReminder');
          final dayName =
              tomorrow.weekday == DateTime.monday ? 'الإثنين' : 'الخميس';
          await showNotification(
            title: 'تذكير صيام النافلة',
            body: 'غداً $dayName — تُعرض الأعمال على الله في الإثنين والخميس',
            id: 311,
            dispatcher: dispatcher,
          );
        }
      }
    } catch (e) {
      debugPrint('Notification scheduler error: $e');
    } finally {
      _isTicking = false;
    }
  }
}
