import 'dart:convert';
import 'dart:math' as math;
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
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

  String get formattedTime => DateFormat('hh:mm a', 'en').format(time);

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

class PrayerTimesService {
  static final Map<String, List<PrayerTimeItem>> _cache = {};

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

      return LocationModel(
        country: country,
        city: city.isEmpty ? 'موقعي الحالي' : city,
        latitude: lat,
        longitude: lon,
        utcOffset: utcHours,
        methodName: 'رابطة العالم الإسلامي (تحديد تلقائي)',
        methodId: 3,
        fajrAngle: 18.0,
        ishaAngle: 17.0,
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
      final tz = data['timezone'] as Map<String, dynamic>?;
      final offsetSec = (tz?['offset'] as num?)?.toDouble();
      final utcHours = offsetSec != null
          ? offsetSec / 3600.0
          : DateTime.now().timeZoneOffset.inMinutes / 60.0;

      return LocationModel(
        country: country,
        city: city.isEmpty ? 'موقعي الحالي' : city,
        latitude: lat,
        longitude: lon,
        utcOffset: utcHours,
        methodName: 'رابطة العالم الإسلامي (تحديد تلقائي)',
        methodId: 3,
        fajrAngle: 18.0,
        ishaAngle: 17.0,
      );
    } catch (_) {
      return null;
    }
  }

  /// Effective UTC offset accounting for standard time & DST in Egypt/Palestine.
  static double getEffectiveUtcOffset(LocationModel loc, DateTime date) {
    final dayOnly = DateTime(date.year, date.month, date.day);
    if (loc.country == 'مصر') {
      final dstStart = _lastWeekdayOfMonth(date.year, 4, DateTime.friday);
      final dstEnd = _lastWeekdayOfMonth(date.year, 10, DateTime.thursday);
      final isDst = !dayOnly.isBefore(dstStart) && !dayOnly.isAfter(dstEnd);
      return isDst ? 3.0 : 2.0;
    }
    if (loc.country == 'فلسطين') {
      final dstStart = _lastWeekdayOfMonth(date.year, 3, DateTime.saturday);
      final dstEnd = _lastWeekdayOfMonth(date.year, 10, DateTime.saturday);
      final isDst = !dayOnly.isBefore(dstStart) && dayOnly.isBefore(dstEnd);
      return isDst ? 3.0 : 2.0;
    }
    return loc.utcOffset;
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
  }) {
    final loc = location ?? LocationsData.allLocations.first;
    final now = date ?? DateTime.now();

    final timesMap = _calculateAstronomicalTimes(loc, now);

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

  static List<PrayerTimeItem>? _parseAladhanBody(String responseBody, DateTime now) {
    final body = jsonDecode(responseBody);
    final timings = body['data']?['timings'] as Map<String, dynamic>?;
    if (timings == null) return null;

    DateTime parseTimeStr(String str) {
      final parts = str.split(':');
      final h = int.parse(parts[0].trim());
      final m = int.parse(parts[1].split(' ')[0].trim());
      return DateTime(now.year, now.month, now.day, h, m);
    }

    final rawList = [
      PrayerTimeItem(nameArabic: 'الفَجْر', nameEnglish: 'Fajr', time: parseTimeStr(timings['Fajr'])),
      PrayerTimeItem(nameArabic: 'الشُّرُوق', nameEnglish: 'Sunrise', time: parseTimeStr(timings['Sunrise'])),
      PrayerTimeItem(nameArabic: 'الظُّهْر', nameEnglish: 'Dhuhr', time: parseTimeStr(timings['Dhuhr'])),
      PrayerTimeItem(nameArabic: 'العَصْر', nameEnglish: 'Asr', time: parseTimeStr(timings['Asr'])),
      PrayerTimeItem(nameArabic: 'المَغْرِب', nameEnglish: 'Maghrib', time: parseTimeStr(timings['Maghrib'])),
      PrayerTimeItem(nameArabic: 'العِشَاء', nameEnglish: 'Isha', time: parseTimeStr(timings['Isha'])),
    ];

    return markNextPrayer(rawList, referenceTime: now);
  }

  /// Tries to fetch verified ministerial prayer times from Aladhan API by coordinates,
  /// uses persistent daily cache, and falls back to the astronomical engine.
  static Future<List<PrayerTimeItem>> fetchPrayerTimesWithFallback(LocationModel loc) async {
    final now = DateTime.now();
    final dateStr = DateFormat('yyyy-MM-dd', 'en').format(now);
    final cacheKey = '${loc.country}_${loc.governorate ?? ''}_${loc.city}_${loc.methodId}_${loc.latitude.toStringAsFixed(3)}_${loc.longitude.toStringAsFixed(3)}_$dateStr';

    if (_cache.containsKey(cacheKey)) {
      final updated = markNextPrayer(_cache[cacheKey]!, referenceTime: now);
      _cache[cacheKey] = updated;
      return updated;
    }

    try {
      final storage = await StorageService.getInstance();
      final persistedJson = storage.getCachedPrayerTimesJson(cacheKey);
      if (persistedJson != null) {
        final parsed = _parseAladhanBody(persistedJson, now);
        if (parsed != null) {
          _cache[cacheKey] = parsed;
          return parsed;
        }
      }
    } catch (_) {}

    try {
      final apiDate = DateFormat('dd-MM-yyyy', 'en').format(now);
      final url = Uri.parse(
        'https://api.aladhan.com/v1/timings/$apiDate?latitude=${loc.latitude}&longitude=${loc.longitude}&method=${loc.methodId}',
      );
      final response = await http.get(url).timeout(const Duration(seconds: 4));
      if (response.statusCode == 200) {
        final items = _parseAladhanBody(response.body, now);
        if (items != null) {
          _cache[cacheKey] = items;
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

    final localList = getTodayPrayerTimes(location: loc, date: now);
    _cache[cacheKey] = localList;
    return localList;
  }

  /// High precision Astronomical Calculation Engine for any latitude and longitude
  static Map<String, DateTime> _calculateAstronomicalTimes(LocationModel loc, DateTime date) {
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
    final decl = radToDeg(math.asin(sinE * sinL));

    // Equation of Time in hours (wrapped to [-12, 12])
    double eot = (q / 15.0) - ra;
    if (eot > 12.0) eot -= 24.0;
    if (eot < -12.0) eot += 24.0;

    // Solar Noon (Zawal)
    final solarNoon = fixHour(12.0 + offsetHours - (loc.longitude / 15.0) - eot);

    double? hourAngle(double angle) {
      final latRad = degToRad(loc.latitude);
      final declRad = degToRad(decl);
      final cosH = (math.sin(degToRad(-angle)) - (math.sin(latRad) * math.sin(declRad))) /
          (math.cos(latRad) * math.cos(declRad));
      if (cosH < -1.0 || cosH > 1.0) return null;
      return radToDeg(math.acos(cosH)) / 15.0;
    }

    final h0 = hourAngle(0.833) ?? 6.0;
    final hFajr = hourAngle(loc.fajrAngle) ?? (h0 + 1.5);
    final asrAngle = -radToDeg(math.atan(1.0 / (1.0 + math.tan(degToRad((loc.latitude - decl).abs())))));
    final hAsr = hourAngle(asrAngle) ?? 3.0;
    final hIsha = loc.ishaInterval90 ? (h0 + 1.5) : (hourAngle(loc.ishaAngle) ?? (h0 + 1.5));

    final fajrHours = fixHour(solarNoon - hFajr);
    final sunriseHours = fixHour(solarNoon - h0);
    final dhuhrHours = solarNoon;
    final asrHours = fixHour(solarNoon + hAsr);
    final maghribHours = fixHour(solarNoon + h0);
    final ishaHours = loc.ishaInterval90 ? fixHour(maghribHours + 1.5) : fixHour(solarNoon + hIsha);

    DateTime toDate(double h) {
      int hour = h.floor() % 24;
      int min = ((h - h.floor()) * 60.0).round();
      if (min >= 60) {
        hour = (hour + 1) % 24;
        min -= 60;
      }
      return DateTime(date.year, date.month, date.day, hour, min);
    }

    return {
      'Fajr': toDate(fajrHours),
      'Sunrise': toDate(sunriseHours),
      'Dhuhr': toDate(dhuhrHours),
      'Asr': toDate(asrHours),
      'Maghrib': toDate(maghribHours),
      'Isha': toDate(ishaHours),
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

  /// Formatted Islamic Hijri Date string using the Kuwaiti Tabular Calendar algorithm.
  static String getApproximateHijriDate(DateTime date) {
    int y = date.year;
    int m = date.month;
    final d = date.day;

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
