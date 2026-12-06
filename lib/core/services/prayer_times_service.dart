import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import '../../models/location_model.dart';
import '../../data/locations_data.dart';
import '../utils/arabic_numbers.dart';
import '../utils/time_zone_rules.dart';
import 'storage_service.dart';

class PrayerTimeItem {
  final String nameArabic;
  final String nameEnglish;
  final DateTime time;
  final bool isNext;

  PrayerTimeItem({
    required this.nameArabic,
    required this.nameEnglish,
    required this.time,
    this.isNext = false,
  });

  /// The time as the app shows it everywhere: Arabic digits and ص/م.
  String get formattedTime => PrayerTimesService.formatTimeArabic(time);

  PrayerTimeItem copyWith({bool? isNext, DateTime? time}) {
    return PrayerTimeItem(
      nameArabic: nameArabic,
      nameEnglish: nameEnglish,
      time: time ?? this.time,
      isNext: isNext ?? this.isNext,
    );
  }
}

class CalculationMethodOption {
  final int methodId;
  final String nameArabic;
  final double fajrAngle;
  final double ishaAngle;
  final bool ishaInterval90;

  const CalculationMethodOption({
    required this.methodId,
    required this.nameArabic,
    required this.fajrAngle,
    required this.ishaAngle,
    this.ishaInterval90 = false,
  });
}

class NightThirdsInfo {
  final DateTime midnight;
  final DateTime lastThirdStart;
  final Duration nightDuration;

  /// Maghrib that starts the night (city wall-clock time).
  final DateTime nightStart;

  const NightThirdsInfo({
    required this.midnight,
    required this.lastThirdStart,
    required this.nightDuration,
    required this.nightStart,
  });
}

/// Prayer times for one city date.
class DayPrayerTimes {
  final DateTime cityDate;
  final List<PrayerTimeItem> items;

  /// True when the times came from the Aladhan API (live or cached), false when
  /// they were calculated by the offline engine.
  final bool fromApi;

  const DayPrayerTimes({
    required this.cityDate,
    required this.items,
    required this.fromApi,
  });
}

class _CachedPrayerEntry {
  final List<PrayerTimeItem> items;
  final bool fromOfflineFallback;
  final String? hijriDate;
  final DateTime fetchedAt;

  const _CachedPrayerEntry({
    required this.items,
    required this.fromOfflineFallback,
    required this.fetchedAt,
    this.hijriDate,
  });
}

class PrayerTimesService {
  static final Map<String, _CachedPrayerEntry> _cache = {};
  static final Map<String, Future<List<PrayerTimeItem>>> _inFlight = {};
  static final Map<String, String> _apiHijriDates = {};

  /// The API's Hijri date per Gregorian `yyyy-MM-dd`, as numbers, so a
  /// user offset can be applied on top of it. [month] is 1–12, or 0 when the
  /// response did not include it.
  static final Map<String, ({int day, int month, String monthAr, int year})>
      _apiHijriParts = {};

  static const List<String> hijriMonthNames = [
    'محرم',
    'صفر',
    'ربيع الأول',
    'ربيع الآخر',
    'جمادى الأولى',
    'جمادى الآخرة',
    'رجب',
    'شعبان',
    'رمضان',
    'شوال',
    'ذو القعدة',
    'ذو الحجة',
  ];

  /// `hh:mm` with Arabic digits and ص/م.
  static String formatTimeArabic(DateTime t) {
    final h12 = t.hour == 0 ? 12 : (t.hour > 12 ? t.hour - 12 : t.hour);
    final period = t.hour < 12 ? 'ص' : 'م';
    return ArabicUtils.toArabicDigits(
      '${h12.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')} $period',
    );
  }

  static const List<CalculationMethodOption> availableCalculationMethods = [
    CalculationMethodOption(
      methodId: 0,
      nameArabic: 'تلقائي حسب الدولة والمدينة',
      fajrAngle: 18.0,
      ishaAngle: 17.5,
    ),
    CalculationMethodOption(
      methodId: 5,
      nameArabic: 'الهيئة المصرية العامة للمساحة',
      fajrAngle: 19.5,
      ishaAngle: 17.5,
    ),
    CalculationMethodOption(
      methodId: 4,
      nameArabic: 'أم القرى - مكة المكرمة',
      fajrAngle: 18.5,
      ishaAngle: 18.5,
      ishaInterval90: true,
    ),
    CalculationMethodOption(
      methodId: 3,
      nameArabic: 'رابطة العالم الإسلامي',
      fajrAngle: 18.0,
      ishaAngle: 17.0,
    ),
    CalculationMethodOption(
      methodId: 2,
      nameArabic: 'الجمعية الإسلامية بأمريكا الشمالية (ISNA)',
      fajrAngle: 15.0,
      ishaAngle: 15.0,
    ),
    CalculationMethodOption(
      methodId: 1,
      nameArabic: 'جامعة العلوم الإسلامية - كراتشي',
      fajrAngle: 18.0,
      ishaAngle: 18.0,
    ),
    CalculationMethodOption(
      methodId: 9,
      nameArabic: 'وزارة الأوقاف - الكويت',
      fajrAngle: 18.0,
      ishaAngle: 17.5,
    ),
    CalculationMethodOption(
      methodId: 10,
      nameArabic: 'قطر',
      fajrAngle: 18.0,
      ishaAngle: 18.0,
      ishaInterval90: true,
    ),
    CalculationMethodOption(
      methodId: 23,
      nameArabic: 'وزارة الأوقاف - الأردن',
      fajrAngle: 18.0,
      ishaAngle: 18.0,
    ),
    CalculationMethodOption(
      methodId: 16,
      nameArabic: 'دبي / الإمارات',
      fajrAngle: 18.2,
      ishaAngle: 18.2,
    ),
    CalculationMethodOption(
      methodId: 13,
      nameArabic: 'تركيا (رئاسة الشؤون الدينية)',
      fajrAngle: 18.0,
      ishaAngle: 17.0,
    ),
    CalculationMethodOption(
      methodId: 21,
      nameArabic: 'وزارة الأوقاف - المغرب',
      fajrAngle: 19.0,
      ishaAngle: 17.0,
    ),
    CalculationMethodOption(
      methodId: 19,
      nameArabic: 'الجزائر (الشؤون الدينية)',
      fajrAngle: 18.0,
      ishaAngle: 17.0,
    ),
    CalculationMethodOption(
      methodId: 18,
      nameArabic: 'تونس (الشؤون الدينية)',
      fajrAngle: 18.0,
      ishaAngle: 18.0,
    ),
  ];

  static LocationModel applyMethodOverride(
    LocationModel base,
    int overrideMethodId,
  ) {
    if (overrideMethodId <= 0) return base;
    for (final opt in availableCalculationMethods) {
      if (opt.methodId == overrideMethodId) {
        return base.copyWith(
          methodName: opt.nameArabic,
          methodId: opt.methodId,
          fajrAngle: opt.fajrAngle,
          ishaAngle: opt.ishaAngle,
          ishaInterval90: opt.ishaInterval90,
        );
      }
    }
    return base;
  }

  /// Calculates Islamic Midnight and start of the Last Third of the Night (Qiyam).
  static NightThirdsInfo? computeNightThirds(List<PrayerTimeItem> prayers) {
    if (prayers.isEmpty) return null;
    DateTime? maghrib;
    DateTime? fajr;
    for (final p in prayers) {
      if (p.nameEnglish == 'Maghrib') maghrib = p.time;
      if (p.nameEnglish == 'Fajr') fajr = p.time;
    }
    if (maghrib == null || fajr == null) return null;
    var nextFajr = fajr;
    if (!nextFajr.isAfter(maghrib)) {
      nextFajr = nextFajr.add(const Duration(days: 1));
    }
    return _nightBetween(maghrib, nextFajr);
  }

  static NightThirdsInfo _nightBetween(DateTime maghrib, DateTime fajr) {
    final nightDuration = fajr.difference(maghrib);
    final midnight = maghrib.add(Duration(seconds: nightDuration.inSeconds ~/ 2));
    final lastThirdStart =
        maghrib.add(Duration(seconds: (nightDuration.inSeconds * 2) ~/ 3));
    return NightThirdsInfo(
      midnight: midnight,
      lastThirdStart: lastThirdStart,
      nightDuration: nightDuration,
      nightStart: maghrib,
    );
  }

  /// The night [cityNow] belongs to: before today's Fajr that is the night
  /// that began at yesterday's Maghrib; from Fajr on it is the coming night
  /// (today's Maghrib to tomorrow's Fajr).
  ///
  /// [yesterday] and [tomorrow] are the neighbouring days' times; without
  /// them today's times are shifted by a day as an estimate.
  static NightThirdsInfo? currentNightThirds({
    required DateTime cityNow,
    required List<PrayerTimeItem> today,
    List<PrayerTimeItem>? yesterday,
    List<PrayerTimeItem>? tomorrow,
  }) {
    DateTime? timeOf(List<PrayerTimeItem>? items, String name) {
      if (items == null) return null;
      for (final p in items) {
        if (p.nameEnglish == name) return p.time;
      }
      return null;
    }

    final todayFajr = timeOf(today, 'Fajr');
    final todayMaghrib = timeOf(today, 'Maghrib');
    if (todayFajr == null || todayMaghrib == null) return null;

    if (cityNow.isBefore(todayFajr)) {
      final maghrib = timeOf(yesterday, 'Maghrib') ??
          todayMaghrib.subtract(const Duration(days: 1));
      if (!todayFajr.isAfter(maghrib)) return null;
      return _nightBetween(maghrib, todayFajr);
    }
    final nextFajr =
        timeOf(tomorrow, 'Fajr') ?? todayFajr.add(const Duration(days: 1));
    if (!nextFajr.isAfter(todayMaghrib)) return null;
    return _nightBetween(todayMaghrib, nextFajr);
  }

  /// Prayer times for one city date without using the network: the cached
  /// Aladhan times when available, otherwise the offline engine.
  static Future<List<PrayerTimeItem>> prayerTimesForDateOffline(
    LocationModel loc,
    DateTime cityDate, {
    bool? hanafiAsrOverride,
  }) async {
    final days = await getPrayerTimesForDays(
      loc,
      firstCityDate: cityDate,
      dayCount: 1,
      hanafiAsrOverride: hanafiAsrOverride,
      allowNetwork: false,
    );
    return days.first.items;
  }

  /// Auto-detects current approximate city & coordinates via HTTPS IP geolocation
  /// (primary: ipapi.co, fallback: ipwho.is).
  static Future<LocationModel?> detectLocationFromNetwork({
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    final shouldClose = client == null;
    try {
      final primary = await _detectViaIpApi(httpClient);
      if (primary != null) return primary;
      return await _detectViaIpWhoIs(httpClient);
    } finally {
      if (shouldClose) httpClient.close();
    }
  }

  static Future<LocationModel?> _detectViaIpApi(http.Client httpClient) async {
    try {
      final resp = await httpClient
          .get(
            Uri.parse('https://ipapi.co/json/'),
            headers: const {'User-Agent': 'Sakeenah-App'},
          )
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return null;

      final data =
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      final lat = (data['latitude'] as num?)?.toDouble();
      final lon = (data['longitude'] as num?)?.toDouble();
      if (lat == null || lon == null) return null;

      final city = (data['city'] as String? ?? 'موقعي الحالي').trim();
      final country = (data['country_name'] as String? ?? 'تحديد تلقائي').trim();
      final countryCode = (data['country_code'] as String? ?? '').trim().toUpperCase();
      final tzRaw = data['timezone'];
      final timeZoneId = tzRaw is String ? tzRaw.trim() : null;
      final utcRaw = (data['utc_offset'] as String? ?? '').trim();
      double utcHours = DateTime.now().timeZoneOffset.inMinutes / 60.0;
      if (utcRaw.length >= 5 &&
          (utcRaw.startsWith('+') || utcRaw.startsWith('-'))) {
        final sign = utcRaw.startsWith('-') ? -1 : 1;
        final h = int.tryParse(utcRaw.substring(1, 3));
        final m = int.tryParse(utcRaw.substring(3, 5));
        if (h != null && m != null) {
          utcHours = sign * (h + m / 60.0);
        }
      }

      return buildLocationFromCoordinates(
        country: country,
        city: city,
        countryCode: countryCode,
        latitude: lat,
        longitude: lon,
        utcOffset: utcHours,
        timeZoneId: timeZoneId,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<LocationModel?> _detectViaIpWhoIs(
      http.Client httpClient) async {
    try {
      final resp = await httpClient
          .get(
            Uri.parse('https://ipwho.is/'),
            headers: const {'User-Agent': 'Sakeenah-App'},
          )
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return null;

      final data =
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      if (data['success'] == false) return null;
      final lat = (data['latitude'] as num?)?.toDouble();
      final lon = (data['longitude'] as num?)?.toDouble();
      if (lat == null || lon == null) return null;

      final city = (data['city'] as String? ?? 'موقعي الحالي').trim();
      final country = (data['country'] as String? ?? 'تحديد تلقائي').trim();
      final countryCode = (data['country_code'] as String? ?? '').trim().toUpperCase();
      final tz = data['timezone'] as Map<String, dynamic>?;
      final offsetSec = (tz?['offset'] as num?)?.toDouble();
      final utcHours = offsetSec != null
          ? offsetSec / 3600.0
          : DateTime.now().timeZoneOffset.inMinutes / 60.0;
      final tzId = tz?['id'];

      return buildLocationFromCoordinates(
        country: country,
        city: city,
        countryCode: countryCode,
        latitude: lat,
        longitude: lon,
        utcOffset: utcHours,
        timeZoneId: tzId is String ? tzId.trim() : null,
      );
    } catch (_) {
      return null;
    }
  }

  /// Builds a location from coordinates (network detection, the device's
  /// GPS, or numbers typed by the user): picks the calculation method from
  /// the country, and turns [utcOffset] — the offset in effect *now* — into
  /// the base offset using the DST rules of [timeZoneId] or the country.
  static LocationModel buildLocationFromCoordinates({
    required String country,
    required String city,
    required String countryCode,
    required double latitude,
    required double longitude,
    required double utcOffset,
    String? timeZoneId,
    DateTime? now,
  }) {
    final cNorm = country.trim().toLowerCase();
    int methodId = 3;
    String methodName = 'رابطة العالم الإسلامي (تحديد تلقائي)';
    double fajr = 18.0;
    double isha = 17.0;
    bool interval90 = false;

    if (countryCode == 'EG' || cNorm == 'egypt' || cNorm == 'مصر') {
      methodId = 5;
      methodName = 'الهيئة المصرية العامة للمساحة';
      fajr = 19.5;
      isha = 17.5;
    } else if (countryCode == 'SA' || cNorm.contains('saudi') || cNorm == 'السعودية') {
      methodId = 4;
      methodName = 'أم القرى - مكة المكرمة';
      fajr = 18.5;
      isha = 18.5;
      interval90 = true;
    } else if (countryCode == 'KW' || cNorm == 'kuwait') {
      methodId = 9;
      methodName = 'وزارة الأوقاف - الكويت';
      isha = 17.5;
    } else if (countryCode == 'QA' || cNorm == 'qatar') {
      methodId = 10;
      methodName = 'قطر';
      isha = 18.0;
      interval90 = true;
    } else if (countryCode == 'AE' || cNorm.contains('emirates')) {
      methodId = 16;
      methodName = 'دبي / الإمارات';
      fajr = 18.2;
      isha = 18.2;
    } else if (countryCode == 'JO' || cNorm == 'jordan') {
      methodId = 23;
      methodName = 'وزارة الأوقاف - الأردن';
      isha = 18.0;
    } else if (countryCode == 'TR' || cNorm == 'turkey' || cNorm == 'türkiye') {
      methodId = 13;
      methodName = 'رئاسة الشؤون الدينية التركية (Diyanet)';
    } else if (countryCode == 'MA' || cNorm == 'morocco') {
      methodId = 21;
      methodName = 'وزارة الأوقاف - المغرب';
      fajr = 19.0;
    } else if (countryCode == 'DZ' || cNorm == 'algeria') {
      methodId = 19;
      methodName = 'الجزائر (الشؤون الدينية)';
    } else if (countryCode == 'TN' || cNorm == 'tunisia') {
      methodId = 18;
      methodName = 'تونس (الشؤون الدينية)';
      isha = 18.0;
    } else if (countryCode == 'US' || countryCode == 'CA' || cNorm.contains('united states') || cNorm == 'canada') {
      methodId = 2;
      methodName = 'الجمعية الإسلامية بأمريكا الشمالية (ISNA)';
      fajr = 15.0;
      isha = 15.0;
    }

    final detected = LocationModel(
      country: country.isEmpty ? 'تحديد تلقائي' : country,
      city: city.isEmpty ? 'موقعي الحالي' : city,
      latitude: latitude,
      longitude: longitude,
      utcOffset: utcOffset,
      methodName: methodName,
      methodId: methodId,
      fajrAngle: fajr,
      ishaAngle: isha,
      ishaInterval90: interval90,
      timeZoneId: (timeZoneId == null || timeZoneId.isEmpty) ? null : timeZoneId,
    );
    // The services report the offset in effect today (summer time included);
    // store the base offset so DST rules can be applied for any date.
    final baseOffset = TimeZoneRules.baseOffsetFromObserved(
      utcOffset,
      TimeZoneRules.scheduleFor(detected),
      now: now,
    );
    return detected.copyWith(utcOffset: baseOffset);
  }

  /// Effective UTC offset for [loc], including daylight saving.
  ///
  /// A UTC [date] is read as an instant; a local [date] is read as a wall-clock
  /// time in [loc]'s time zone.
  static double getEffectiveUtcOffset(LocationModel loc, DateTime date) {
    return date.isUtc
        ? TimeZoneRules.offsetAtUtc(loc, date)
        : TimeZoneRules.offsetAtWallTime(loc, date);
  }

  /// Returns wall-clock DateTime in [loc]'s timezone corresponding to the current instant.
  static DateTime nowInLocation(LocationModel loc, {DateTime? now}) {
    final instant = (now ?? DateTime.now()).toUtc();
    final offsetHours = getEffectiveUtcOffset(loc, instant);
    final shifted = instant.add(Duration(minutes: (offsetHours * 60).round()));
    return DateTime(
      shifted.year,
      shifted.month,
      shifted.day,
      shifted.hour,
      shifted.minute,
      shifted.second,
    );
  }

  /// Converts a city wall-clock [cityWallTime] to the device's local [DateTime].
  static DateTime toDeviceLocalTime(LocationModel loc, DateTime cityWallTime) {
    final offsetMins = (getEffectiveUtcOffset(loc, cityWallTime) * 60).round();
    final utcInstant = DateTime.utc(
      cityWallTime.year,
      cityWallTime.month,
      cityWallTime.day,
      cityWallTime.hour,
      cityWallTime.minute,
      cityWallTime.second,
    ).subtract(Duration(minutes: offsetMins));
    return utcInstant.toLocal();
  }

  /// Marks which prayer is next for [now] without discarding API times.
  ///
  /// After Isha none of the day's items is marked: the next prayer is
  /// tomorrow's Fajr (see [upcomingPrayer]), not this morning's.
  static List<PrayerTimeItem> markNextPrayer(
    List<PrayerTimeItem> items, {
    DateTime? referenceTime,
  }) {
    if (items.isEmpty) return items;
    final now = referenceTime ?? DateTime.now();
    int nextIndex = -1;
    for (int i = 0; i < items.length; i++) {
      if (items[i].time.isAfter(now)) {
        nextIndex = i;
        break;
      }
    }

    return List.generate(items.length, (i) {
      return items[i].copyWith(isNext: i == nextIndex);
    });
  }

  /// The prayer still ahead at [now]: the first of [today] after [now] or,
  /// once Isha has passed, tomorrow's Fajr. Tomorrow's real time is taken
  /// from [tomorrow] when known; otherwise today's Fajr is moved a day ahead.
  static PrayerTimeItem? upcomingPrayer(
    List<PrayerTimeItem> today,
    DateTime now, {
    List<PrayerTimeItem>? tomorrow,
  }) {
    if (today.isEmpty) return null;
    for (final p in today) {
      if (p.time.isAfter(now)) return p.copyWith(isNext: true);
    }
    final nextDay = DateTime(now.year, now.month, now.day + 1);
    if (tomorrow != null && tomorrow.isNotEmpty) {
      final fajr = tomorrow.first;
      final t = fajr.time;
      if (t.year == nextDay.year &&
          t.month == nextDay.month &&
          t.day == nextDay.day &&
          t.isAfter(now)) {
        return fajr.copyWith(isNext: true);
      }
    }
    final fajr = today.first;
    return fajr.copyWith(
      isNext: true,
      time: DateTime(
        nextDay.year,
        nextDay.month,
        nextDay.day,
        fajr.time.hour,
        fajr.time.minute,
      ),
    );
  }

  /// True when [prayer] falls on a later city date than [now].
  static bool isOnLaterDay(PrayerTimeItem prayer, DateTime now) {
    final t = prayer.time;
    return DateTime(t.year, t.month, t.day)
        .isAfter(DateTime(now.year, now.month, now.day));
  }

  /// Tomorrow's times for [loc] (city date), from the Aladhan cache or API
  /// when possible, else the offline engine. A whole month is fetched and
  /// cached at once, so later days work offline too.
  static Future<List<PrayerTimeItem>> tomorrowPrayerTimes(
    LocationModel loc, {
    bool? hanafiAsrOverride,
    bool allowNetwork = true,
  }) async {
    final cityNow = nowInLocation(loc);
    final days = await getPrayerTimesForDays(
      loc,
      firstCityDate: DateTime(cityNow.year, cityNow.month, cityNow.day + 1),
      dayCount: 1,
      hanafiAsrOverride: hanafiAsrOverride,
      allowNetwork: allowNetwork,
    );
    return days.first.items;
  }

  /// Whether today's times for [loc] were calculated by the offline engine
  /// because the API could not be reached and nothing was cached.
  static bool isTodayOfflineEstimate(
    LocationModel loc, {
    required bool hanafiAsr,
  }) {
    final cityNow = nowInLocation(loc);
    final key = _cacheKeyFor(
      loc,
      loc.methodId > 0 ? loc.methodId : 3,
      hanafiAsr ? 1 : 0,
      _formatYmd(cityNow),
    );
    return _cache[key]?.fromOfflineFallback ?? false;
  }

  /// Returns duration remaining until the next prayer (wrapping to tomorrow's Fajr if needed).
  static Duration timeUntilNextPrayer(PrayerTimeItem nextPrayer, DateTime now) {
    DateTime target = nextPrayer.time;
    if (!target.isAfter(now)) {
      target = target.add(const Duration(days: 1));
    }
    return target.difference(now);
  }

  /// Computes accurate prayer times for the chosen country/city
  static List<PrayerTimeItem> getTodayPrayerTimes({
    LocationModel? location,
    DateTime? date,
    bool hanafiAsr = false,
  }) {
    final loc = location ?? LocationsData.allLocations.first;
    final now = date ?? nowInLocation(loc);

    final timesMap = _calculateAstronomicalTimes(loc, now, hanafiAsr: hanafiAsr);

    final rawList = [
      PrayerTimeItem(nameArabic: 'الفَجْر', nameEnglish: 'Fajr', time: timesMap['Fajr']!),
      PrayerTimeItem(nameArabic: 'الشُّرُوق', nameEnglish: 'Sunrise', time: timesMap['Sunrise']!),
      PrayerTimeItem(nameArabic: 'الظُّهْر', nameEnglish: 'Dhuhr', time: timesMap['Dhuhr']!),
      PrayerTimeItem(nameArabic: 'العَصْر', nameEnglish: 'Asr', time: timesMap['Asr']!),
      PrayerTimeItem(nameArabic: 'المَغْرِب', nameEnglish: 'Maghrib', time: timesMap['Maghrib']!),
      PrayerTimeItem(nameArabic: 'العِشَاء', nameEnglish: 'Isha', time: timesMap['Isha']!),
    ];

    return markNextPrayer(rawList, referenceTime: now);
  }

  static List<PrayerTimeItem>? _parseAladhanBody(
    String responseBody,
    DateTime cityNow, {
    String? dateKeyForHijri,
  }) {
    try {
      final body = jsonDecode(responseBody);
      if (body is! Map<String, dynamic>) return null;
      final data = body['data'];
      if (data is! Map<String, dynamic>) return null;
      final timings = data['timings'];
      if (timings is! Map<String, dynamic>) return null;

      if (dateKeyForHijri != null) {
        final hijri = data['date']?['hijri'];
        if (hijri is Map<String, dynamic>) {
          final day = hijri['day']?.toString() ?? '';
          final monthAr = hijri['month']?['ar']?.toString() ?? '';
          final year = hijri['year']?.toString() ?? '';
          final monthNumber =
              int.tryParse(hijri['month']?['number']?.toString() ?? '') ?? 0;
          if (day.isNotEmpty && monthAr.isNotEmpty && year.isNotEmpty) {
            final dInt = int.tryParse(day) ?? 1;
            _apiHijriDates[dateKeyForHijri] = '$dInt $monthAr $year هـ';
            final yInt = int.tryParse(year);
            if (yInt != null) {
              _apiHijriParts[dateKeyForHijri] = (
                day: dInt,
                month: monthNumber >= 1 && monthNumber <= 12 ? monthNumber : 0,
                monthAr: monthAr,
                year: yInt,
              );
            }
          }
        }
      }

      DateTime? parseTimeStr(dynamic rawVal) {
        if (rawVal is! String) return null;
        final clean = rawVal.split(' ').first.trim();
        final parts = clean.split(':');
        if (parts.length < 2) return null;
        final h = int.tryParse(parts[0].trim());
        final m = int.tryParse(parts[1].trim());
        if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
          return null;
        }
        return DateTime(cityNow.year, cityNow.month, cityNow.day, h, m);
      }

      final fajr = parseTimeStr(timings['Fajr']);
      final sunrise = parseTimeStr(timings['Sunrise']);
      final dhuhr = parseTimeStr(timings['Dhuhr']);
      final asr = parseTimeStr(timings['Asr']);
      final maghrib = parseTimeStr(timings['Maghrib']);
      final isha = parseTimeStr(timings['Isha']);
      if (fajr == null ||
          sunrise == null ||
          dhuhr == null ||
          asr == null ||
          maghrib == null ||
          isha == null) {
        return null;
      }

      final adjMaghrib =
          maghrib.isBefore(dhuhr) ? maghrib.add(const Duration(days: 1)) : maghrib;
      final adjIsha =
          isha.isBefore(dhuhr) ? isha.add(const Duration(days: 1)) : isha;

      final rawList = [
        PrayerTimeItem(nameArabic: 'الفَجْر', nameEnglish: 'Fajr', time: fajr),
        PrayerTimeItem(nameArabic: 'الشُّرُوق', nameEnglish: 'Sunrise', time: sunrise),
        PrayerTimeItem(nameArabic: 'الظُّهْر', nameEnglish: 'Dhuhr', time: dhuhr),
        PrayerTimeItem(nameArabic: 'العَصْر', nameEnglish: 'Asr', time: asr),
        PrayerTimeItem(nameArabic: 'المَغْرِب', nameEnglish: 'Maghrib', time: adjMaghrib),
        PrayerTimeItem(nameArabic: 'العِشَاء', nameEnglish: 'Isha', time: adjIsha),
      ];

      return markNextPrayer(rawList, referenceTime: cityNow);
    } catch (_) {
      return null;
    }
  }

  static String _formatYmd(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  static String _formatDmy(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$day-$m-${d.year}';
  }

  static String? getVerifiedHijriDateForNow(DateTime date, {int offsetDays = 0}) {
    if (offsetDays == 0) {
      final dateStr = _formatYmd(date);
      final apiHijri = _apiHijriDates[dateStr];
      if (apiHijri != null && apiHijri.isNotEmpty) return apiHijri;
    }
    return null;
  }

  /// The Hijri date to show at [cityNow].
  ///
  /// The Hijri day begins at Maghrib, so once [todayPrayers]' Maghrib has
  /// passed the next day's date is shown. [offsetDays] (-2..+2, for local
  /// moon sighting) always moves the date by exactly that many days: it is
  /// applied on top of the API's (Umm al-Qura) date when one is known, and
  /// only falls back to the tabular calendar when no API date is near.
  static String hijriDateLabel(
    DateTime cityNow, {
    int offsetDays = 0,
    List<PrayerTimeItem>? todayPrayers,
  }) {
    var base = DateTime(cityNow.year, cityNow.month, cityNow.day);
    if (todayPrayers != null) {
      for (final p in todayPrayers) {
        if (p.nameEnglish != 'Maghrib') continue;
        final t = p.time;
        final sameDay =
            t.year == base.year && t.month == base.month && t.day == base.day;
        if (sameDay && !cityNow.isBefore(t)) {
          base = DateTime(base.year, base.month, base.day + 1);
        }
        break;
      }
    }
    final shift = offsetDays.clamp(-2, 2);
    final target = DateTime(base.year, base.month, base.day + shift);

    // The API's date for the shifted Gregorian day is exactly "Umm al-Qura
    // moved by [shift] days".
    final direct = _apiHijriDates[_formatYmd(target)];
    if (direct != null && direct.isNotEmpty) return direct;

    // Otherwise count from the nearest known API date while staying inside
    // its month (Hijri months always have at least 29 days).
    for (int distance = 0; distance <= 3; distance++) {
      for (final sign in distance == 0 ? const [1] : const [-1, 1]) {
        final anchor = DateTime(
          target.year,
          target.month,
          target.day + sign * distance,
        );
        final parts = _apiHijriParts[_formatYmd(anchor)];
        if (parts == null) continue;
        final day = parts.day - sign * distance;
        if (day >= 1 && day <= 29) {
          return '$day ${parts.monthAr} ${parts.year} هـ';
        }
      }
    }
    return getApproximateHijriDate(target);
  }

  /// The Hijri date of the daytime of [cityDate] as numbers (month 1–12),
  /// with the same rules as [hijriDateLabel]: [offsetDays] moves it by exactly
  /// that many days on top of the API's date, and the tabular calendar is
  /// used only when no API date is near. It does not move at Maghrib; callers
  /// that care about the evening (e.g. the first night of Ramadan) look at
  /// the next day.
  static ({int day, int month, int year}) hijriPartsFor(
    DateTime cityDate, {
    int offsetDays = 0,
  }) {
    final shift = offsetDays.clamp(-2, 2);
    final target = DateTime(cityDate.year, cityDate.month, cityDate.day + shift);

    final direct = _apiHijriParts[_formatYmd(target)];
    if (direct != null && direct.month > 0) {
      return (day: direct.day, month: direct.month, year: direct.year);
    }
    for (int distance = 1; distance <= 3; distance++) {
      for (final sign in const [-1, 1]) {
        final anchor = DateTime(
          target.year,
          target.month,
          target.day + sign * distance,
        );
        final parts = _apiHijriParts[_formatYmd(anchor)];
        if (parts == null || parts.month < 1) continue;
        final day = parts.day - sign * distance;
        if (day >= 1 && day <= 29) {
          return (day: day, month: parts.month, year: parts.year);
        }
      }
    }
    final t = tabularHijriFromGregorian(target.year, target.month, target.day);
    return (day: t.day, month: t.month, year: t.year);
  }

  @visibleForTesting
  static void debugSetApiHijri(
    DateTime gregorian, {
    required int day,
    required String monthAr,
    required int year,
    int? month,
  }) {
    final key = _formatYmd(gregorian);
    _apiHijriDates[key] = '$day $monthAr $year هـ';
    _apiHijriParts[key] = (
      day: day,
      month: month ?? hijriMonthNames.indexOf(monthAr) + 1,
      monthAr: monthAr,
      year: year,
    );
  }

  @visibleForTesting
  static void debugClearApiHijri() {
    _apiHijriDates.clear();
    _apiHijriParts.clear();
  }

  /// Tries to fetch verified ministerial prayer times from Aladhan API by coordinates,
  /// uses persistent daily cache, and falls back to the astronomical engine.
  static Future<List<PrayerTimeItem>> fetchPrayerTimesWithFallback(
    LocationModel loc, {
    bool? hanafiAsrOverride,
  }) async {
    bool useHanafi = hanafiAsrOverride ?? false;
    if (hanafiAsrOverride == null) {
      try {
        final storage = await StorageService.getInstance();
        useHanafi = storage.useHanafiAsr;
      } catch (_) {}
    }

    final cityNow = nowInLocation(loc);
    final dateStr = _formatYmd(cityNow);
    final school = useHanafi ? 1 : 0;
    final methodParam = loc.methodId > 0 ? loc.methodId : 3;
    final cacheKey = _cacheKeyFor(loc, methodParam, school, dateStr);

    final existing = _cache[cacheKey];
    if (existing != null) {
      final staleOffline = existing.fromOfflineFallback &&
          DateTime.now().difference(existing.fetchedAt).inMinutes >= 5;
      if (!staleOffline) {
        return markNextPrayer(existing.items, referenceTime: cityNow);
      }
    }

    final inFlight = _inFlight[cacheKey];
    if (inFlight != null) {
      final res = await inFlight;
      return markNextPrayer(res, referenceTime: nowInLocation(loc));
    }

    final future = _fetchAndCache(
      loc: loc,
      cityNow: cityNow,
      dateStr: dateStr,
      methodId: methodParam,
      school: school,
      useHanafi: useHanafi,
      cacheKey: cacheKey,
    );
    _inFlight[cacheKey] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(cacheKey);
    }
  }

  static String _cacheKeyFor(
    LocationModel loc,
    int methodParam,
    int school,
    String dateStr,
  ) =>
      '${loc.country}_${loc.governorate ?? ''}_${loc.city}_${methodParam}_s${school}_${loc.latitude.toStringAsFixed(3)}_${loc.longitude.toStringAsFixed(3)}_$dateStr';

  /// Prayer times for [dayCount] consecutive city dates starting at
  /// [firstCityDate].
  ///
  /// Days already cached from Aladhan are reused. Missing days are fetched a
  /// month at a time from the Aladhan calendar endpoint (one request per
  /// calendar month) and cached per day; any day the API cannot provide falls
  /// back to the offline engine.
  static Future<List<DayPrayerTimes>> getPrayerTimesForDays(
    LocationModel loc, {
    required DateTime firstCityDate,
    required int dayCount,
    bool? hanafiAsrOverride,
    http.Client? client,
    bool allowNetwork = true,
  }) async {
    bool useHanafi = hanafiAsrOverride ?? false;
    StorageService? storage;
    try {
      storage = await StorageService.getInstance();
      if (hanafiAsrOverride == null) useHanafi = storage.useHanafiAsr;
    } catch (_) {}

    final school = useHanafi ? 1 : 0;
    final methodParam = loc.methodId > 0 ? loc.methodId : 3;
    final dates = List.generate(
      dayCount,
      (i) => DateTime(
        firstCityDate.year,
        firstCityDate.month,
        firstCityDate.day + i,
      ),
    );
    final results = List<DayPrayerTimes?>.filled(dayCount, null);

    void remember(String key, String dateStr, List<PrayerTimeItem> items) {
      _cache[key] = _CachedPrayerEntry(
        items: items,
        fromOfflineFallback: false,
        fetchedAt: DateTime.now(),
        hijriDate: _apiHijriDates[dateStr],
      );
    }

    for (int i = 0; i < dayCount; i++) {
      final dateStr = _formatYmd(dates[i]);
      final key = _cacheKeyFor(loc, methodParam, school, dateStr);
      final mem = _cache[key];
      if (mem != null && !mem.fromOfflineFallback) {
        results[i] = DayPrayerTimes(
          cityDate: dates[i],
          items: mem.items,
          fromApi: true,
        );
        continue;
      }
      final persisted = storage?.getCachedPrayerTimesJson(key);
      if (persisted == null) continue;
      final parsed = _parseAladhanBody(
        persisted,
        dates[i],
        dateKeyForHijri: dateStr,
      );
      if (parsed == null) continue;
      remember(key, dateStr, parsed);
      results[i] = DayPrayerTimes(
        cityDate: dates[i],
        items: parsed,
        fromApi: true,
      );
    }

    final missingMonths = <String, ({int year, int month})>{};
    for (int i = 0; i < dayCount; i++) {
      if (results[i] != null) continue;
      final d = dates[i];
      missingMonths['${d.year}-${d.month}'] = (year: d.year, month: d.month);
    }

    if (allowNetwork && missingMonths.isNotEmpty) {
      final httpClient = client ?? http.Client();
      try {
        final months = await Future.wait(
          missingMonths.values.map(
            (ym) => _fetchCalendarMonth(
              httpClient,
              loc,
              ym.year,
              ym.month,
              methodParam,
              school,
            ),
          ),
        );
        final bodiesByDate = <String, String>{};
        for (final m in months) {
          if (m != null) bodiesByDate.addAll(m);
        }
        for (int i = 0; i < dayCount; i++) {
          if (results[i] != null) continue;
          final dateStr = _formatYmd(dates[i]);
          final body = bodiesByDate[dateStr];
          if (body == null) continue;
          final parsed = _parseAladhanBody(
            body,
            dates[i],
            dateKeyForHijri: dateStr,
          );
          if (parsed == null) continue;
          final key = _cacheKeyFor(loc, methodParam, school, dateStr);
          remember(key, dateStr, parsed);
          try {
            await storage?.saveCachedPrayerTimesJson(key, body);
          } catch (_) {}
          results[i] = DayPrayerTimes(
            cityDate: dates[i],
            items: parsed,
            fromApi: true,
          );
        }
      } finally {
        if (client == null) httpClient.close();
      }
    }

    return [
      for (int i = 0; i < dayCount; i++)
        results[i] ??
            DayPrayerTimes(
              cityDate: dates[i],
              items: getTodayPrayerTimes(
                location: loc,
                date: dates[i],
                hanafiAsr: useHanafi,
              ),
              fromApi: false,
            ),
    ];
  }

  /// Fetches one month from the Aladhan calendar endpoint and returns each
  /// day's entry, wrapped like a `timings` response, keyed by `yyyy-MM-dd`.
  static Future<Map<String, String>?> _fetchCalendarMonth(
    http.Client client,
    LocationModel loc,
    int year,
    int month,
    int methodId,
    int school,
  ) async {
    try {
      final url = Uri.parse(
        'https://api.aladhan.com/v1/calendar/$year/$month?latitude=${loc.latitude}&longitude=${loc.longitude}&method=$methodId&school=$school',
      );
      final response =
          await client.get(url).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) return null;
      final data = decoded['data'];
      if (data is! List) return null;
      final out = <String, String>{};
      for (final entry in data) {
        if (entry is! Map<String, dynamic>) continue;
        final date = entry['date'];
        final gregorian = date is Map<String, dynamic> ? date['gregorian'] : null;
        final dmy = gregorian is Map<String, dynamic> ? gregorian['date'] : null;
        if (dmy is! String) continue;
        final parts = dmy.split('-');
        if (parts.length != 3) continue;
        final dd = int.tryParse(parts[0]);
        final mm = int.tryParse(parts[1]);
        final yy = int.tryParse(parts[2]);
        if (dd == null || mm == null || yy == null) continue;
        out[_formatYmd(DateTime(yy, mm, dd))] =
            jsonEncode({'code': 200, 'data': entry});
      }
      return out;
    } catch (_) {
      return null;
    }
  }

  static Future<List<PrayerTimeItem>> _fetchAndCache({
    required LocationModel loc,
    required DateTime cityNow,
    required String dateStr,
    required int methodId,
    required int school,
    required bool useHanafi,
    required String cacheKey,
  }) async {
    try {
      final storage = await StorageService.getInstance();
      final persistedJson = storage.getCachedPrayerTimesJson(cacheKey);
      if (persistedJson != null) {
        final parsed = _parseAladhanBody(
          persistedJson,
          cityNow,
          dateKeyForHijri: dateStr,
        );
        if (parsed != null) {
          _cache[cacheKey] = _CachedPrayerEntry(
            items: parsed,
            fromOfflineFallback: false,
            fetchedAt: DateTime.now(),
            hijriDate: _apiHijriDates[dateStr],
          );
          return parsed;
        }
      }
    } catch (_) {}

    try {
      final apiDate = _formatDmy(cityNow);
      final url = Uri.parse(
        'https://api.aladhan.com/v1/timings/$apiDate?latitude=${loc.latitude}&longitude=${loc.longitude}&method=$methodId&school=$school',
      );
      final response = await http.get(url).timeout(const Duration(seconds: 4));
      if (response.statusCode == 200) {
        final items = _parseAladhanBody(
          response.body,
          cityNow,
          dateKeyForHijri: dateStr,
        );
        if (items != null) {
          _cache[cacheKey] = _CachedPrayerEntry(
            items: items,
            fromOfflineFallback: false,
            fetchedAt: DateTime.now(),
            hijriDate: _apiHijriDates[dateStr],
          );
          try {
            final storage = await StorageService.getInstance();
            await storage.saveCachedPrayerTimesJson(cacheKey, response.body);
          } catch (_) {}
          return items;
        }
      }
    } catch (_) {
      // Fallback to local astronomical engine
    }

    final localList = getTodayPrayerTimes(
      location: loc,
      date: cityNow,
      hanafiAsr: useHanafi,
    );
    _cache[cacheKey] = _CachedPrayerEntry(
      items: localList,
      fromOfflineFallback: true,
      fetchedAt: DateTime.now(),
    );
    return localList;
  }

  /// High precision Astronomical Calculation Engine for any latitude and longitude
  static Map<String, DateTime> _calculateAstronomicalTimes(
    LocationModel loc,
    DateTime date, {
    bool hanafiAsr = false,
  }) {
    double degToRad(double deg) => deg * (math.pi / 180.0);
    double radToDeg(double rad) => rad * (180.0 / math.pi);
    double fixAngle(double a) => a - 360.0 * (a / 360.0).floor();
    double fixHour(double a) => a - 24.0 * (a / 24.0).floor();

    // Use the offset in effect at local noon so a DST change during the night
    // applies to the whole day's prayers.
    final offsetHours = getEffectiveUtcOffset(
      loc,
      DateTime(date.year, date.month, date.day, 12),
    );
    final y = date.year;
    final m = date.month;
    final d = date.day.toDouble();

    // Days since J2000.0 (2000-01-01 12:00 UT) evaluated near local solar noon
    final jdJ2000 = (367 * y) -
        ((7 * (y + ((m + 9) ~/ 12))) ~/ 4) +
        ((275 * m) ~/ 9) +
        d -
        730531.5;
    final t = jdJ2000 + (0.5 - offsetHours / 24.0);

    // Sun Coordinates
    final q = fixAngle(280.459 + 0.98564736 * t);
    final g = fixAngle(357.529 + 0.98560028 * t);
    final l = fixAngle(q + 1.915 * math.sin(degToRad(g)) + 0.020 * math.sin(degToRad(2 * g)));
    final e = 23.439 - 0.00000036 * t;

    final sinL = math.sin(degToRad(l));
    final cosL = math.cos(degToRad(l));
    final sinE = math.sin(degToRad(e));
    final cosE = math.cos(degToRad(e));

    final ra = fixAngle(radToDeg(math.atan2(cosE * sinL, cosL))) / 15.0;
    final decl = radToDeg(math.asin((sinE * sinL).clamp(-1.0, 1.0)));

    // Equation of Time in hours (wrapped to [-12, 12])
    double eot = (q / 15.0) - ra;
    if (eot > 12.0) eot -= 24.0;
    if (eot < -12.0) eot += 24.0;

    // Solar Noon (Zawal)
    final solarNoon = fixHour(12.0 + offsetHours - (loc.longitude / 15.0) - eot);

    double? hourAngle(double angle) {
      final safeLat = loc.latitude.clamp(-89.9, 89.9);
      final latRad = degToRad(safeLat);
      final declRad = degToRad(decl);
      final denom = math.cos(latRad) * math.cos(declRad);
      if (denom.abs() < 1e-9) return null;
      final cosH =
          (math.sin(degToRad(-angle)) - (math.sin(latRad) * math.sin(declRad))) /
              denom;
      if (!cosH.isFinite || cosH < -1.0 || cosH > 1.0) return null;
      return radToDeg(math.acos(cosH)) / 15.0;
    }

    final h0 = hourAngle(0.833) ?? 6.0;
    // Standard Angle-Based high-latitude approximation when Twilight does not end.
    final nightHours = (24.0 - 2.0 * h0).clamp(1.0, 22.0);
    final hFajr =
        hourAngle(loc.fajrAngle) ?? (h0 + (loc.fajrAngle / 60.0) * nightHours);
    final asrFactor = hanafiAsr ? 2.0 : 1.0;
    final asrAngle = -radToDeg(
      math.atan(1.0 / (asrFactor + math.tan(degToRad((loc.latitude - decl).abs())))),
    );
    final hAsr = hourAngle(asrAngle) ?? 3.0;
    final hIsha = loc.ishaInterval90
        ? (h0 + 1.5)
        : (hourAngle(loc.ishaAngle) ??
            (h0 + (loc.ishaAngle / 60.0) * nightHours));

    final rawFajr = solarNoon - hFajr;
    final rawSunrise = solarNoon - h0;
    final rawDhuhr = solarNoon;
    final rawAsr = solarNoon + hAsr;
    final rawMaghrib = solarNoon + h0;
    final rawIsha = loc.ishaInterval90 ? (rawMaghrib + 1.5) : (solarNoon + hIsha);

    DateTime toDateWithDayDelta(double rawH) {
      int dayDelta = 0;
      double h = rawH;
      if (h < 0) {
        dayDelta = -1;
        h = fixHour(h);
      } else if (h >= 24.0) {
        dayDelta = 1;
        h = fixHour(h);
      }
      int hour = h.floor() % 24;
      int min = ((h - h.floor()) * 60.0).round();
      if (min >= 60) {
        hour = (hour + 1) % 24;
        min -= 60;
      }
      return DateTime(date.year, date.month, date.day + dayDelta, hour, min);
    }

    final fajrDt = toDateWithDayDelta(rawFajr);
    final sunriseDt = toDateWithDayDelta(rawSunrise);
    final dhuhrDt = toDateWithDayDelta(rawDhuhr);
    final asrDt = toDateWithDayDelta(rawAsr);
    var maghribDt = toDateWithDayDelta(rawMaghrib);
    var ishaDt = toDateWithDayDelta(rawIsha);
    if (maghribDt.isBefore(dhuhrDt)) {
      maghribDt = maghribDt.add(const Duration(days: 1));
    }
    if (ishaDt.isBefore(maghribDt)) {
      ishaDt = ishaDt.add(const Duration(days: 1));
    }

    return {
      'Fajr': fajrDt,
      'Sunrise': sunriseDt,
      'Dhuhr': dhuhrDt,
      'Asr': asrDt,
      'Maghrib': maghribDt,
      'Isha': ishaDt,
    };
  }

  /// Calculates true Qibla bearing in degrees clockwise from True North (0..360).
  static double getQiblaAngleDegrees(LocationModel loc) {
    const double kaabaLatDeg = 21.422487;
    const double kaabaLonDeg = 39.826206;
    final lat1 = loc.latitude * math.pi / 180.0;
    final lon1 = loc.longitude * math.pi / 180.0;
    const lat2 = kaabaLatDeg * math.pi / 180.0;
    const lon2 = kaabaLonDeg * math.pi / 180.0;

    final dLon = lon2 - lon1;
    final y = math.sin(dLon) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    final deg = math.atan2(y, x) * 180.0 / math.pi;
    return (deg + 360.0) % 360.0;
  }

  /// Returns Arabic compass direction label for a Qibla bearing in degrees.
  static String getCompassDirectionArabic(double degrees) {
    const dirs = [
      'شمال',
      'شمال شرق',
      'شرق',
      'جنوب شرق',
      'جنوب',
      'جنوب غرب',
      'غرب',
      'شمال غرب',
    ];
    final idx = ((degrees + 22.5) ~/ 45) % 8;
    return dirs[idx];
  }

  /// Formatted Islamic Hijri Date string using the Kuwaiti Tabular Calendar algorithm,
  /// optionally adjusted by [offsetDays] (-2..+2) to align with local moon sighting.
  static String getApproximateHijriDate(DateTime date, {int offsetDays = 0}) {
    final adjusted = offsetDays == 0
        ? date
        : date.add(Duration(days: offsetDays.clamp(-2, 2)));
    final hijri = tabularHijriFromGregorian(
      adjusted.year,
      adjusted.month,
      adjusted.day,
    );
    final hijriYear = hijri.year;
    final hijriMonth = hijri.month;
    final hijriDay = hijri.day;
    return '$hijriDay ${hijriMonthNames[(hijriMonth - 1).clamp(0, 11)]} $hijriYear هـ';
  }
}
