import 'dart:convert';
import 'dart:math' as math;
import 'package:http/http.dart' as http;
import '../../models/location_model.dart';
import '../../data/locations_data.dart';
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

  String get formattedTime {
    final h12 = time.hour == 0
        ? 12
        : (time.hour > 12 ? time.hour - 12 : time.hour);
    final amPm = time.hour < 12 ? 'AM' : 'PM';
    return '${h12.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')} $amPm';
  }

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

  const NightThirdsInfo({
    required this.midnight,
    required this.lastThirdStart,
    required this.nightDuration,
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
        return LocationModel(
          country: base.country,
          city: base.city,
          governorate: base.governorate,
          latitude: base.latitude,
          longitude: base.longitude,
          utcOffset: base.utcOffset,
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
    final nightDuration = nextFajr.difference(maghrib);
    final midnight = maghrib.add(Duration(seconds: nightDuration.inSeconds ~/ 2));
    final lastThirdStart =
        maghrib.add(Duration(seconds: (nightDuration.inSeconds * 2) ~/ 3));
    return NightThirdsInfo(
      midnight: midnight,
      lastThirdStart: lastThirdStart,
      nightDuration: nightDuration,
    );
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

      return _buildDetectedLocation(
        country: country,
        city: city,
        countryCode: countryCode,
        latitude: lat,
        longitude: lon,
        utcOffset: utcHours,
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

      return _buildDetectedLocation(
        country: country,
        city: city,
        countryCode: countryCode,
        latitude: lat,
        longitude: lon,
        utcOffset: utcHours,
      );
    } catch (_) {
      return null;
    }
  }

  static LocationModel _buildDetectedLocation({
    required String country,
    required String city,
    required String countryCode,
    required double latitude,
    required double longitude,
    required double utcOffset,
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

    return LocationModel(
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
    );
  }

  /// Effective UTC offset accounting for standard time & DST in Egypt/Palestine.
  static double getEffectiveUtcOffset(LocationModel loc, DateTime date) {
    final dayOnly = DateTime(date.year, date.month, date.day);
    final countryLower = loc.country.trim().toLowerCase();
    if (countryLower == 'مصر' || countryLower == 'egypt') {
      final dstStart = _lastWeekdayOfMonth(date.year, 4, DateTime.friday);
      final dstEnd = _lastWeekdayOfMonth(date.year, 10, DateTime.thursday);
      final isDst = !dayOnly.isBefore(dstStart) && !dayOnly.isAfter(dstEnd);
      return isDst ? 3.0 : 2.0;
    }
    if (countryLower == 'فلسطين' ||
        countryLower == 'palestine' ||
        countryLower.contains('palestin')) {
      final dstStart = _lastWeekdayOfMonth(date.year, 3, DateTime.saturday);
      final dstEnd = _lastWeekdayOfMonth(date.year, 10, DateTime.saturday);
      final isDst = !dayOnly.isBefore(dstStart) && dayOnly.isBefore(dstEnd);
      return isDst ? 3.0 : 2.0;
    }
    return loc.utcOffset;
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

  static DateTime _lastWeekdayOfMonth(int year, int month, int weekday) {
    final lastDay = DateTime(year, month + 1, 0);
    final diff = (lastDay.weekday - weekday + 7) % 7;
    return DateTime(year, month, lastDay.day - diff);
  }

  /// Marks which prayer is next for [now] without discarding API times.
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
    if (nextIndex == -1) nextIndex = 0;

    return List.generate(items.length, (i) {
      return items[i].copyWith(isNext: i == nextIndex);
    });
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
          if (day.isNotEmpty && monthAr.isNotEmpty && year.isNotEmpty) {
            final dInt = int.tryParse(day) ?? 1;
            _apiHijriDates[dateKeyForHijri] = '$dInt $monthAr $year هـ';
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
    final cacheKey =
        '${loc.country}_${loc.governorate ?? ''}_${loc.city}_${methodParam}_s${school}_${loc.latitude.toStringAsFixed(3)}_${loc.longitude.toStringAsFixed(3)}_$dateStr';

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

    final offsetHours = getEffectiveUtcOffset(loc, date);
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
    int y = adjusted.year;
    int m = adjusted.month;
    final d = adjusted.day;

    if (m < 3) {
      y -= 1;
      m += 12;
    }
    final a = y ~/ 100;
    int b = 2 - a + (a ~/ 4);
    if (y < 1583) b = 0;
    if (y == 1582) {
      if (m > 10) b = -10;
      if (m == 10) {
        b = 0;
        if (d > 4) b = -10;
      }
    }

    final jd = (365.25 * (y + 4716)).floor() +
        (30.6001 * (m + 1)).floor() +
        d +
        b -
        1524;

    const double iYear = 10631.0 / 30.0;
    const int epochAstro = 1948084;
    const double shift1 = 8.01 / 60.0;

    int z = jd - epochAstro;
    final cyc = (z / 10631.0).floor();
    z -= 10631 * cyc;
    final j = ((z - shift1) / iYear).floor();
    final hijriYear = 30 * cyc + j;
    z -= (j * iYear + shift1).floor();
    int hijriMonth = ((z + 28.5001) / 29.5).floor();
    if (hijriMonth == 13) hijriMonth = 12;
    final hijriDay = (z - (29.5001 * hijriMonth - 29).floor()).clamp(1, 30);

    const months = [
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
    return '$hijriDay ${months[(hijriMonth - 1).clamp(0, 11)]} $hijriYear هـ';
  }
}
