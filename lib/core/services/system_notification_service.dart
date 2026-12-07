import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../data/athkar_data.dart';
import '../../data/locations_data.dart';
import '../../models/location_model.dart';
import '../utils/arabic_numbers.dart';
import 'adhan_sounds.dart';
import 'audio_service.dart';
import 'notification_models.dart';
import 'platform_notifier.dart';
import 'prayer_times_service.dart';
import 'ramadan_service.dart';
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

  /// The Maghrib alert on a Ramadan day.
  static const String iftarAlertTitle = 'حان موعد الإفطار • أذان المغرب';
  static const String iftarDua =
      'ذهب الظمأ، وابتلّت العروق، وثبت الأجر إن شاء الله';

  static String suhoorReminderBody(int minutesBeforeFajr) =>
      'باقٍ ${ArabicUtils.toArabicDigits(minutesBeforeFajr)} دقيقة على أذان '
      'الفجر • تسحّروا فإن في السحور بركة';

  /// "٥ دقائق", "١٥ دقيقة": the counted noun follows Arabic number agreement.
  static String minutesLabel(int minutes) {
    final n = ArabicUtils.toArabicDigits(minutes);
    if (minutes == 1) return 'دقيقة واحدة';
    if (minutes == 2) return 'دقيقتان';
    if (minutes >= 3 && minutes <= 10) return '$n دقائق';
    return '$n دقيقة';
  }

  /// The reminder [minutes] before [prayerArabic]'s adhan.
  static String prePrayerTitle(String prayerArabic, int minutes) =>
      'أذان $prayerArabic بعد ${minutesLabel(minutes)}';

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
      // After Isha the next prayer is tomorrow's Fajr, at tomorrow's time.
      List<PrayerTimeItem>? tomorrow;
      if (prayersOverride == null && !prayers.any((p) => p.time.isAfter(now))) {
        tomorrow = await PrayerTimesService.tomorrowPrayerTimes(loc);
      }
      final next = PrayerTimesService.upcomingPrayer(
        prayers,
        now,
        tomorrow: tomorrow,
      )!;
      final remaining = PrayerTimesService.timeUntilNextPrayer(next, now);
      final hours = remaining.inHours.toString().padLeft(2, '0');
      final mins = (remaining.inMinutes % 60).toString().padLeft(2, '0');
      final countdown = ArabicUtils.toArabicDigits('$hours:$mins');
      final timeStr = next.formattedTime;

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

  /// How many days of reminders are handed to the OS at once, so adhan alerts
  /// keep firing even when the app is not opened for weeks.
  static const int alarmHorizonDays = 30;

  Future<void>? _scheduling;
  bool _rescheduleRequested = false;
  DateTime? _lastScheduledAt;

  LocationModel _currentLocation(StorageService storage) {
    final baseLoc = storage.getCustomLocation() ??
        LocationsData.getLocation(
          storage.selectedCountry,
          storage.selectedCity,
          storage.selectedGovernorate,
        );
    return PrayerTimesService.applyMethodOverride(
      baseLoc,
      storage.prayerCalculationMethodOverride,
    );
  }

  Future<void> cancelScheduledPrayerAlarms() async {
    if (kIsWeb) return;
    try {
      final storage = await StorageService.getInstance();
      await PlatformNotifier.replaceScheduledNotifications(const []);
      await storage.saveScheduledAlarmIds(const []);
    } catch (_) {}
  }

  /// Re-plans the OS reminders for the next [alarmHorizonDays] days. Calls made
  /// while a run is in progress are folded into one extra run.
  Future<void> scheduleUpcomingPrayerAlarms() {
    final running = _scheduling;
    if (running != null) {
      _rescheduleRequested = true;
      return running;
    }
    final run = () async {
      try {
        do {
          _rescheduleRequested = false;
          await _scheduleUpcomingPrayerAlarmsNow();
        } while (_rescheduleRequested);
      } finally {
        _scheduling = null;
      }
    }();
    _scheduling = run;
    return run;
  }

  /// Re-plans reminders if the last plan is older than [maxAge], e.g. when the
  /// app returns to the foreground after a long time.
  Future<void> refreshAlarmsIfStale({
    Duration maxAge = const Duration(hours: 12),
  }) async {
    final last = _lastScheduledAt;
    if (last != null && DateTime.now().difference(last) < maxAge) return;
    await scheduleUpcomingPrayerAlarms();
  }

  Future<void> _scheduleUpcomingPrayerAlarmsNow() async {
    if (kIsWeb || !PlatformNotifier.supportsScheduledNotifications) return;
    try {
      final storage = await StorageService.getInstance();
      final suhoorOn = storage.ramadanModeEnabled &&
          storage.ramadanSuhoorReminderEnabled;
      final anyEnabled = storage.prayerNotificationsEnabled ||
          storage.qiyamReminderEnabled ||
          storage.fastingReminderEnabled ||
          suhoorOn;
      if (!storage.systemNotificationsEnabled || !anyEnabled) {
        await PlatformNotifier.replaceScheduledNotifications(const []);
        await storage.saveScheduledAlarmIds(const []);
        _lastScheduledAt = DateTime.now();
        return;
      }

      final loc = _currentLocation(storage);
      final cityNow = PrayerTimesService.nowInLocation(loc);
      final today = DateTime(cityNow.year, cityNow.month, cityNow.day);
      final days = await PrayerTimesService.getPrayerTimesForDays(
        loc,
        firstCityDate: today,
        dayCount: alarmHorizonDays,
      );
      final yesterday = PrayerTimesService.getTodayPrayerTimes(
        location: loc,
        date: DateTime(today.year, today.month, today.day - 1),
        hanafiAsr: storage.useHanafiAsr,
      );
      // getPrayerTimesForDays has just loaded the API's Hijri dates for
      // these days, so Ramadan days follow the same calendar as the app.
      final offset = storage.hijriOffsetDays;
      final alarms = planAlarms(
        loc: loc,
        days: days,
        yesterday: yesterday,
        now: DateTime.now(),
        includePrayers: storage.prayerNotificationsEnabled,
        includeQiyam: storage.qiyamReminderEnabled,
        includeFasting: storage.fastingReminderEnabled,
        isRamadanDay: storage.ramadanModeEnabled
            ? (d) => RamadanService.isRamadanDate(d, offsetDays: offset)
            : null,
        suhoorReminderMinutes:
            suhoorOn ? storage.ramadanSuhoorReminderMinutes : 0,
        alertFor: storage.prayerAlertSpec,
        prePrayerMinutes: storage.prePrayerReminderMinutes,
      );
      await PlatformNotifier.replaceScheduledNotifications(alarms);
      await storage.saveScheduledAlarmIds(alarms.map((a) => a.id).toList());
      _lastScheduledAt = DateTime.now();
    } catch (e) {
      debugPrint('Alarm scheduling error: $e');
    }
  }

  /// Builds the OS reminder plan for [days] (consecutive city dates starting
  /// today). Only reminders after [now] are returned, sorted by time.
  ///
  /// Ids are `2000 + (day + 1) * 20 + slot`: slots 0–5 follow the prayer list
  /// (1 = sunrise, never scheduled), 6 = Qiyam, 7 = fasting, 8 = "open the
  /// app", 9 = suhoor, 10–15 = the reminder before prayer 0–5.
  ///
  /// [isRamadanDay] marks fasting days (city dates): their Maghrib alert is
  /// worded for iftar, and when [suhoorReminderMinutes] is above 0 a suhoor
  /// reminder comes that many minutes before their Fajr.
  ///
  /// [alertFor] gives each prayer's alert (by English name); a prayer whose
  /// alert is null is not scheduled. Without it every prayer is scheduled
  /// with the platform's usual sound. When [prePrayerMinutes] is above 0,
  /// each scheduled prayer also gets a reminder that many minutes earlier.
  @visibleForTesting
  static List<ScheduledAlarm> planAlarms({
    required LocationModel loc,
    required List<DayPrayerTimes> days,
    List<PrayerTimeItem>? yesterday,
    required DateTime now,
    required bool includePrayers,
    required bool includeQiyam,
    required bool includeFasting,
    bool Function(DateTime cityDate)? isRamadanDay,
    int suhoorReminderMinutes = 0,
    PrayerAlertSpec? Function(String prayerEnglish)? alertFor,
    int prePrayerMinutes = 0,
  }) {
    final alarms = <ScheduledAlarm>[];
    int alarmId(int dayIndex, int slot) => 2000 + (dayIndex + 1) * 20 + slot;
    DateTime? timeOf(List<PrayerTimeItem> items, String name) {
      for (final p in items) {
        if (p.nameEnglish == name) return p.time;
      }
      return null;
    }

    void add({
      required int id,
      required int notifyId,
      required String title,
      required String body,
      required DateTime cityWallTime,
      required String kind,
      PrayerAlertSpec? spec,
    }) {
      final trigger = PrayerTimesService.toDeviceLocalTime(loc, cityWallTime);
      if (!trigger.isAfter(now)) return;
      alarms.add(ScheduledAlarm(
        id: id,
        notifyId: notifyId,
        title: title,
        body: body,
        triggerAt: trigger,
        kind: kind,
        alert: spec?.alert,
        soundAsset: spec?.soundAsset,
        soundFile: spec?.soundFile,
        iosSoundAsset: spec?.iosSoundAsset,
      ));
    }

    for (int d = 0; d < days.length; d++) {
      final items = days[d].items;
      final ramadan = isRamadanDay?.call(days[d].cityDate) ?? false;
      if (includePrayers) {
        for (int i = 0; i < items.length; i++) {
          final p = items[i];
          if (p.nameEnglish == 'Sunrise') continue;
          PrayerAlertSpec? spec;
          if (alertFor != null) {
            spec = alertFor(p.nameEnglish);
            if (spec == null) continue;
          }
          final timeStr = ArabicUtils.toArabicDigits(p.formattedTime);
          final iftar = ramadan && p.nameEnglish == 'Maghrib';
          add(
            id: alarmId(d, i),
            notifyId: 400 + i,
            title: iftar
                ? iftarAlertTitle
                : 'حان الآن موعد أذان ${p.nameArabic}',
            body: iftar
                ? '$iftarDua\n${loc.shortDisplayName} • $timeStr'
                : '${loc.shortDisplayName} • $timeStr',
            cityWallTime: p.time,
            kind: ScheduledAlarm.kindPrayer,
            spec: spec,
          );
          if (prePrayerMinutes > 0) {
            add(
              id: alarmId(d, 10 + i),
              // The prayer's own notification is 400 + i; Android clears
              // this reminder (420 + i) when the adhan comes.
              notifyId: 420 + i,
              title: prePrayerTitle(p.nameArabic, prePrayerMinutes),
              body: '${loc.shortDisplayName} • $timeStr',
              cityWallTime:
                  p.time.subtract(Duration(minutes: prePrayerMinutes)),
              kind: ScheduledAlarm.kindPrePrayer,
            );
          }
        }
      }
      if (ramadan && suhoorReminderMinutes > 0) {
        final fajr = timeOf(items, 'Fajr');
        if (fajr != null) {
          add(
            id: alarmId(d, 9),
            notifyId: 410,
            title: 'وقت السحور',
            body: suhoorReminderBody(suhoorReminderMinutes),
            cityWallTime:
                fajr.subtract(Duration(minutes: suhoorReminderMinutes)),
            kind: ScheduledAlarm.kindSuhoor,
          );
        }
      }
      if (includeFasting) {
        final date = days[d].cityDate;
        final tomorrow = DateTime(date.year, date.month, date.day + 1);
        if (tomorrow.weekday == DateTime.monday ||
            tomorrow.weekday == DateTime.thursday) {
          final dayName =
              tomorrow.weekday == DateTime.monday ? 'الإثنين' : 'الخميس';
          add(
            id: alarmId(d, 7),
            notifyId: 408,
            title: 'تذكير صيام النافلة',
            body: 'غداً $dayName — تُعرض الأعمال على الله في الإثنين والخميس',
            cityWallTime: DateTime(date.year, date.month, date.day, 20),
            kind: ScheduledAlarm.kindFasting,
          );
        }
      }
    }

    if (includeQiyam) {
      // Night d runs from Maghrib on day d to Fajr on day d + 1; night -1 is
      // the one that began yesterday evening.
      final nights = <(int, List<PrayerTimeItem>, List<PrayerTimeItem>)>[
        if (yesterday != null && days.isNotEmpty)
          (-1, yesterday, days.first.items),
        for (int d = 0; d + 1 < days.length; d++)
          (d, days[d].items, days[d + 1].items),
      ];
      for (final (dayIndex, evening, morning) in nights) {
        final maghrib = timeOf(evening, 'Maghrib');
        final fajr = timeOf(morning, 'Fajr');
        if (maghrib == null || fajr == null || !fajr.isAfter(maghrib)) continue;
        final lastThird = maghrib.add(
          Duration(seconds: (fajr.difference(maghrib).inSeconds * 2) ~/ 3),
        );
        add(
          id: alarmId(dayIndex, 6),
          notifyId: 407,
          title: 'الثلث الأخير من الليل • وقت قيام الليل',
          body: 'أقرب ما يكون الرب من العبد في جوف الليل الآخر — صلِّ ولو بركعتين',
          cityWallTime: lastThird,
          kind: ScheduledAlarm.kindQiyam,
        );
      }
    }

    // Near the end of the plan, ask the user to open the app so the next
    // weeks get scheduled. Opening the app replaces the plan, moving this on.
    if (includePrayers && days.length >= 3) {
      final idx = days.length - 3;
      final date = days[idx].cityDate;
      add(
        id: alarmId(idx, 8),
        notifyId: 409,
        title: 'سَكِينة • جدِّد تنبيهات الأذان',
        body: 'لم تفتح التطبيق منذ مدة. افتحه ليستمر جدول تنبيهات الأذان للأيام القادمة.',
        cityWallTime: DateTime(date.year, date.month, date.day, 12, 30),
        kind: ScheduledAlarm.kindRefresh,
      );
    }

    alarms.sort((a, b) => a.triggerAt.compareTo(b.triggerAt));
    return alarms;
  }

  /// Plays [spec]'s sound in the app (desktop, or when the OS cannot show the
  /// alert): the full adhan, or the chime. The device-sound, vibrate and
  /// silent alerts add nothing here.
  static Future<void> playAlertSound(
    PrayerAlertSpec spec, {
    required String title,
  }) async {
    final audio = QuranAudioService();
    switch (spec.alert) {
      case ScheduledAlarm.alertAdhan:
        final ok = await audio.playAdhan(
          asset: spec.soundAsset,
          file: spec.soundFile,
          title: title,
        );
        if (!ok) await audio.playPrayerAlertSound();
      case ScheduledAlarm.alertChime:
        await audio.playPrayerAlertSound();
      default:
        break;
    }
  }

  /// What the OS currently allows for adhan alerts on this device.
  Future<AlertHealth> getAlertHealth() async {
    if (kIsWeb) return AlertHealth.allGood;
    return PlatformNotifier.getAlertHealth();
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

      // On Android the prayer, Qiyam and fasting reminders are scheduled with
      // the OS (see scheduleUpcomingPrayerAlarms) and fire on their own, with
      // the adhan sound of their channel. Firing them here as well would show
      // each one twice and play a second chime. Only when the OS cannot show
      // them (notifications blocked) do they still come from here, as in-app
      // messages.
      bool osDeliversReminders = false;
      if (dispatcher == null &&
          PlatformNotifier.supportsScheduledNotifications) {
        final health = await PlatformNotifier.getAlertHealth();
        osDeliversReminders = health.notificationsGranted;
      }

      // 1. Periodic Athkar system notification (its own switch, off by
      // default; the in-app banner has a separate one).
      if (storage.athkarNotificationsEnabled &&
          AthkarData.floatingAthkar.isNotEmpty) {
        final nowMs = (nowOverride ?? DateTime.now()).millisecondsSinceEpoch;
        final lastMs = storage.lastSystemDhikrNotificationMs;
        final intervalMs =
            storage.athkarNotificationIntervalMinutes * 60 * 1000;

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

      if (osDeliversReminders) return;

      // 2. Prayer entry notifications (Fajr, Dhuhr, Asr, Maghrib, Isha)
      String keyFor(DateTime d) =>
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final dateKey = keyFor(cityNow);
      final ramadanToday = storage.ramadanModeEnabled &&
          RamadanService.isRamadanDate(
            DateTime(cityNow.year, cityNow.month, cityNow.day),
            offsetDays: storage.hijriOffsetDays,
          );
      if (storage.prayerNotificationsEnabled) {
        final preMinutes = storage.prePrayerReminderMinutes;
        for (int i = 0; i < prayers.length; i++) {
          final p = prayers[i];
          if (p.nameEnglish == 'Sunrise') continue;
          final spec = storage.prayerAlertSpec(p.nameEnglish);
          if (spec == null) continue;
          final timeStr = ArabicUtils.toArabicDigits(p.formattedTime);
          if (preMinutes > 0) {
            final remindAt = p.time.subtract(Duration(minutes: preMinutes));
            final diff = cityNow.difference(remindAt).inSeconds;
            final key = 'Pre${p.nameEnglish}';
            if (diff >= 0 &&
                diff <= 120 &&
                !storage.wasPrayerNotifiedToday(dateKey, key)) {
              await storage.markPrayerNotifiedToday(dateKey, key);
              await showNotification(
                title: prePrayerTitle(p.nameArabic, preMinutes),
                body: '${loc.shortDisplayName} • $timeStr',
                id: 320 + i,
                dispatcher: dispatcher,
              );
            }
          }
          final diffSeconds = cityNow.difference(p.time).inSeconds;
          if (diffSeconds >= 0 &&
              diffSeconds <= 120 &&
              !storage.wasPrayerNotifiedToday(dateKey, p.nameEnglish)) {
            await storage.markPrayerNotifiedToday(dateKey, p.nameEnglish);
            final iftar = ramadanToday && p.nameEnglish == 'Maghrib';
            await showNotification(
              title: iftar
                  ? iftarAlertTitle
                  : 'حان الآن موعد أذان ${p.nameArabic}',
              body: iftar
                  ? '$iftarDua\n${loc.shortDisplayName} • $timeStr'
                  : '${loc.shortDisplayName} • $timeStr',
              id: 300 + i,
              dispatcher: dispatcher,
            );
            if (dispatcher == null) {
              await playAlertSound(spec, title: 'أذان ${p.nameArabic}');
            }
          }
        }
      }

      // 3. Optional Qiyam (last third) and Sunnah fasting reminders.
      // The last third nearly always starts after midnight, so before Fajr the
      // night is the one that began at yesterday's Maghrib. Each night is
      // remembered under the date its Maghrib falls on.
      if (storage.qiyamReminderEnabled) {
        final today = DateTime(cityNow.year, cityNow.month, cityNow.day);
        List<PrayerTimeItem>? yesterday;
        if (prayersOverride == null) {
          yesterday = await PrayerTimesService.prayerTimesForDateOffline(
            loc,
            today.subtract(const Duration(days: 1)),
          );
        }
        final thirds = PrayerTimesService.currentNightThirds(
          cityNow: cityNow,
          today: prayers,
          yesterday: yesterday,
        );
        if (thirds != null) {
          final nightKey = keyFor(thirds.nightStart);
          final diff = cityNow.difference(thirds.lastThirdStart).inSeconds;
          if (diff >= 0 &&
              diff <= 180 &&
              !storage.wasPrayerNotifiedToday(nightKey, 'Qiyam')) {
            await storage.markPrayerNotifiedToday(nightKey, 'Qiyam');
            await showNotification(
              title: 'الثلث الأخير من الليل • قيام الليل',
              body: 'حان وقت المناجاة والاستغفار بالأسحار',
              id: 310,
              dispatcher: dispatcher,
            );
          }
        }
      }
      if (ramadanToday && storage.ramadanSuhoorReminderEnabled) {
        final minutes = storage.ramadanSuhoorReminderMinutes;
        for (final p in prayers) {
          if (p.nameEnglish != 'Fajr') continue;
          final remindAt = p.time.subtract(Duration(minutes: minutes));
          final diff = cityNow.difference(remindAt).inSeconds;
          if (diff >= 0 &&
              diff <= 180 &&
              !storage.wasPrayerNotifiedToday(dateKey, 'Suhoor')) {
            await storage.markPrayerNotifiedToday(dateKey, 'Suhoor');
            await showNotification(
              title: 'وقت السحور',
              body: suhoorReminderBody(minutes),
              id: 312,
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
