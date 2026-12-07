import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../data/athkar_data.dart';
import '../../data/daily_ayat.dart';
import '../../data/locations_data.dart';
import '../../data/quran_data.dart';
import '../utils/arabic_numbers.dart';
import 'prayer_times_service.dart';
import 'storage_service.dart';

/// Snapshot of data rendered by the Android & iOS home-screen widgets:
/// next prayer + countdown, ayah of the day, and dhikr counter.
class HomeWidgetPayload {
  final String cityName;
  final String hijriDate;
  final String nextPrayerName;
  final String nextPrayerTimeFormatted;
  final int nextPrayerEpochMs;
  final List<Map<String, dynamic>> upcomingPrayers;
  final String ayahText;
  final String ayahRef;
  final String dhikrText;
  final int dhikrCount;
  final int dhikrTarget;

  const HomeWidgetPayload({
    required this.cityName,
    required this.hijriDate,
    required this.nextPrayerName,
    required this.nextPrayerTimeFormatted,
    required this.nextPrayerEpochMs,
    required this.upcomingPrayers,
    required this.ayahText,
    required this.ayahRef,
    required this.dhikrText,
    required this.dhikrCount,
    required this.dhikrTarget,
  });

  Map<String, dynamic> toMap() => {
        'cityName': cityName,
        'hijriDate': hijriDate,
        'nextPrayerName': nextPrayerName,
        'nextPrayerTimeFormatted': nextPrayerTimeFormatted,
        'nextPrayerEpochMs': nextPrayerEpochMs,
        'upcomingPrayersJson': jsonEncode(upcomingPrayers),
        'ayahText': ayahText,
        'ayahRef': ayahRef,
        'dhikrText': dhikrText,
        'dhikrCount': dhikrCount,
        'dhikrTarget': dhikrTarget,
      };
}

/// Bridges Flutter state to native Android AppWidgets (and iOS WidgetKit).
class HomeWidgetService {
  HomeWidgetService._();

  static const MethodChannel _channel =
      MethodChannel('com.sakeenah.sakeenah/widgets');

  /// Builds a widget payload purely from [storage] and offline prayer times so
  /// it can be tested deterministically and run without blocking the UI.
  static HomeWidgetPayload buildPayload(
    StorageService storage, {
    DateTime? nowOverride,
    List<PrayerTimeItem>? todayPrayersOverride,
    List<PrayerTimeItem>? tomorrowPrayersOverride,
  }) {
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
    final now = nowOverride ?? PrayerTimesService.nowInLocation(loc);
    final today = todayPrayersOverride ??
        PrayerTimesService.getTodayPrayerTimes(location: loc, date: now);
    final tomorrowDate = DateTime(now.year, now.month, now.day + 1);
    final tomorrow = tomorrowPrayersOverride ??
        PrayerTimesService.getTodayPrayerTimes(
          location: loc,
          date: tomorrowDate,
        );

    final nextPrayer = PrayerTimesService.upcomingPrayer(
      today,
      now,
      tomorrow: tomorrow,
    );

    final upcoming = <Map<String, dynamic>>[];
    for (final item in [...today, ...tomorrow]) {
      if (item.nameEnglish == 'Sunrise') continue;
      final deviceDt = PrayerTimesService.toDeviceLocalTime(loc, item.time);
      upcoming.add({
        'name': item.nameArabic,
        'timeFormatted': item.formattedTime,
        'epochMs': deviceDt.millisecondsSinceEpoch,
      });
    }

    final nextEpochMs = nextPrayer != null
        ? PrayerTimesService.toDeviceLocalTime(
            loc,
            nextPrayer.time,
          ).millisecondsSinceEpoch
        : 0;

    final hijri = PrayerTimesService.hijriDateLabel(
      now,
      offsetDays: storage.hijriOffsetDays,
      todayPrayers: today,
    );

    final dailyAyah = DailyAyat.ayahFor(now);
    final surah = QuranData.allSurahs[(dailyAyah.surahNumber - 1).clamp(0, 113)];
    final ayahRef =
        'سورة ${surah.name} • آية ${ArabicUtils.toArabicDigits(dailyAyah.numberInSurah)}';

    final dhikrText =
        (storage.masbahaDhikr != null && storage.masbahaDhikr!.isNotEmpty)
            ? storage.masbahaDhikr!
            : AthkarData.tasbihPresets.first;

    return HomeWidgetPayload(
      cityName: loc.city,
      hijriDate: hijri,
      nextPrayerName: nextPrayer?.nameArabic ?? 'الفجر',
      nextPrayerTimeFormatted: nextPrayer?.formattedTime ?? '--:--',
      nextPrayerEpochMs: nextEpochMs,
      upcomingPrayers: upcoming,
      ayahText: dailyAyah.text,
      ayahRef: ayahRef,
      dhikrText: dhikrText,
      dhikrCount: storage.masbahaCurrentCounter,
      dhikrTarget: storage.masbahaTarget,
    );
  }

  /// Pushes the latest prayer, ayah, and dhikr state to native home widgets.
  static Future<void> syncFromApp({
    List<PrayerTimeItem>? todayPrayers,
    List<PrayerTimeItem>? tomorrowPrayers,
  }) async {
    if (kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    try {
      final storage = await StorageService.getInstance();
      final payload = buildPayload(
        storage,
        todayPrayersOverride: todayPrayers,
        tomorrowPrayersOverride: tomorrowPrayers,
      );
      await _channel.invokeMethod<void>('updateWidgets', payload.toMap());
    } on MissingPluginException {
      // Tests or platforms without a widget host.
    } catch (e) {
      debugPrint('HomeWidgetService.syncFromApp error: $e');
    }
  }

  /// Pulls any dhikr taps made directly on the home-screen widget while the
  /// app was closed and applies them to [StorageService].
  static Future<void> syncDhikrFromWidgets() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final map = await _channel
          .invokeMapMethod<String, dynamic>('consumeWidgetDhikrDelta');
      if (map == null) return;
      final delta = (map['delta'] as num?)?.toInt() ?? 0;
      if (delta <= 0) return;

      final storage = await StorageService.getInstance();
      final target = storage.masbahaTarget;
      var counter = storage.masbahaCurrentCounter + delta;
      var rounds = storage.masbahaRoundCount;
      if (target > 0) {
        rounds += counter ~/ target;
        counter = counter % target;
      }
      final dhikr = (map['dhikrText'] as String?) ??
          storage.masbahaDhikr ??
          AthkarData.tasbihPresets.first;
      for (int i = 0; i < delta; i++) {
        await storage.incrementTasbih();
      }
      await storage.saveMasbahaState(
        counter: counter,
        roundCount: rounds,
        target: target,
        dhikr: dhikr,
        vibration: storage.masbahaVibration,
      );
      await syncFromApp();
    } on MissingPluginException {
      // Widget host unavailable on this platform.
    } catch (e) {
      debugPrint('HomeWidgetService.syncDhikrFromWidgets error: $e');
    }
  }
}
