import 'dart:math' as math;
import '../../models/location_model.dart';

/// Daylight-saving schedules the app can apply without a time-zone database.
enum DstSchedule {
  /// No daylight saving: the base offset applies all year.
  none,

  /// EU/UK: last Sunday of March 01:00 UTC → last Sunday of October 01:00 UTC.
  europe,

  /// US/Canada: second Sunday of March 02:00 → first Sunday of November 02:00 (local).
  northAmerica,

  /// Lebanon: last Sunday of March 00:00 → last Sunday of October 00:00 (local).
  lebanon,

  /// Asia/Jerusalem: Friday before the last Sunday of March 02:00 →
  /// last Sunday of October 02:00 (local).
  jerusalem,

  /// Egypt: +3 from the last Friday of April to the last Thursday of October, else +2.
  egypt,

  /// Palestine (Gaza/Hebron): +3 from the last Saturday of March to the last
  /// Saturday of October, else +2.
  palestine,

  /// Morocco: +1 all year, +0 from the Sunday before Ramadan to the Sunday after Eid.
  morocco,

  /// NSW, Victoria, Tasmania, ACT, South Australia: first Sunday of October 02:00 →
  /// first Sunday of April 03:00 (local).
  australiaSouthEast,

  /// New Zealand: last Sunday of September 02:00 → first Sunday of April 03:00 (local).
  newZealand,

  /// Chile: first Sunday on/after 2 September 04:00 UTC → first Sunday on/after
  /// 2 April 03:00 UTC.
  chile,
}

class _Window {
  final DateTime start;
  final DateTime end;
  const _Window(this.start, this.end);
  bool contains(DateTime t) => !t.isBefore(start) && t.isBefore(end);
}

/// Converts a Gregorian date to the tabular (Kuwaiti) Hijri calendar.
({int year, int month, int day}) tabularHijriFromGregorian(
  int gYear,
  int gMonth,
  int gDay,
) {
  int y = gYear;
  int m = gMonth;
  final d = gDay;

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
  int hijriDay = z - (29.5001 * hijriMonth - 29).floor();
  if (hijriDay < 1) hijriDay = 1;
  if (hijriDay > 30) hijriDay = 30;
  return (year: hijriYear, month: hijriMonth, day: hijriDay);
}

/// Works out which UTC offset applies to a location on a given date, including
/// daylight saving for the regions the app supports.
///
/// [LocationModel.utcOffset] is treated as the *base* (winter/standard) offset.
/// For Morocco the base is +1 and Ramadan subtracts an hour; Egypt and
/// Palestine use fixed +2/+3 rules regardless of the stored offset.
class TimeZoneRules {
  TimeZoneRules._();

  static const Set<String> _europeCountries = {
    // English names (IP geolocation)
    'united kingdom', 'uk', 'england', 'scotland', 'wales', 'ireland',
    'france', 'germany', 'netherlands', 'the netherlands', 'belgium',
    'luxembourg', 'spain', 'portugal', 'italy', 'malta', 'switzerland',
    'austria', 'liechtenstein', 'monaco', 'andorra', 'san marino',
    'denmark', 'norway', 'sweden', 'finland', 'estonia', 'latvia',
    'lithuania', 'poland', 'czechia', 'czech republic', 'slovakia',
    'hungary', 'slovenia', 'croatia', 'bosnia and herzegovina', 'serbia',
    'montenegro', 'kosovo', 'albania', 'north macedonia', 'macedonia',
    'greece', 'bulgaria', 'romania', 'moldova', 'ukraine', 'cyprus',
    // Arabic names
    'بريطانيا', 'المملكة المتحدة', 'إنجلترا', 'انجلترا', 'أيرلندا', 'ايرلندا',
    'فرنسا', 'ألمانيا', 'المانيا', 'هولندا', 'بلجيكا', 'لوكسمبورغ',
    'إسبانيا', 'اسبانيا', 'البرتغال', 'إيطاليا', 'ايطاليا', 'مالطا',
    'سويسرا', 'النمسا', 'الدنمارك', 'النرويج', 'السويد', 'فنلندا',
    'بولندا', 'التشيك', 'سلوفاكيا', 'المجر', 'سلوفينيا', 'كرواتيا',
    'البوسنة والهرسك', 'البوسنة', 'صربيا', 'الجبل الأسود', 'كوسوفو',
    'ألبانيا', 'مقدونيا الشمالية', 'اليونان', 'بلغاريا', 'رومانيا',
    'مولدوفا', 'أوكرانيا', 'قبرص',
  };

  static const Set<String> _europeNoDstZones = {
    'Europe/Istanbul', 'Europe/Moscow', 'Europe/Minsk', 'Europe/Kaliningrad',
    'Europe/Samara', 'Europe/Volgograd', 'Europe/Astrakhan', 'Europe/Saratov',
    'Europe/Ulyanovsk', 'Europe/Kirov', 'Europe/Simferopol',
  };

  static const Set<String> _europeExtraZones = {
    'Atlantic/Canary', 'Atlantic/Madeira', 'Atlantic/Faroe', 'Atlantic/Faeroe',
    'Asia/Nicosia', 'Asia/Famagusta', 'GB', 'Eire', 'WET', 'CET', 'MET', 'EET',
  };

  static const Set<String> _northAmericaZones = {
    'America/New_York', 'America/Chicago', 'America/Denver',
    'America/Los_Angeles', 'America/Anchorage', 'America/Juneau',
    'America/Sitka', 'America/Yakutat', 'America/Nome', 'America/Metlakatla',
    'America/Adak', 'America/Detroit', 'America/Boise', 'America/Menominee',
    'America/Fort_Wayne', 'America/Indianapolis', 'America/Louisville',
    'America/Knox_IN', 'America/Shiprock', 'America/Toronto',
    'America/Montreal', 'America/Nipigon', 'America/Thunder_Bay',
    'America/Rainy_River', 'America/Iqaluit', 'America/Pangnirtung',
    'America/Winnipeg', 'America/Rankin_Inlet', 'America/Resolute',
    'America/Edmonton', 'America/Cambridge_Bay', 'America/Yellowknife',
    'America/Inuvik', 'America/Vancouver', 'America/Halifax',
    'America/Glace_Bay', 'America/Moncton', 'America/Goose_Bay',
    'America/St_Johns', 'America/Tijuana', 'America/Ensenada',
    'America/Ciudad_Juarez', 'America/Ojinaga', 'America/Matamoros',
    'America/Nassau', 'America/Port-au-Prince', 'America/Grand_Turk',
    'America/Miquelon', 'America/Thule', 'Atlantic/Bermuda',
  };

  static const Set<String> _australiaSouthEastZones = {
    'Australia/Sydney', 'Australia/Melbourne', 'Australia/Hobart',
    'Australia/Adelaide', 'Australia/Canberra', 'Australia/ACT',
    'Australia/NSW', 'Australia/Victoria', 'Australia/Tasmania',
    'Australia/South', 'Australia/Broken_Hill', 'Australia/Currie',
    'Australia/Yancowinna',
  };

  /// A real IANA zone that follows each schedule. Locations entered by hand
  /// store it as their [LocationModel.timeZoneId] so the chosen daylight-saving
  /// rule applies; only the schedule is read from it, the offset comes from
  /// [LocationModel.utcOffset].
  static const Map<DstSchedule, String> representativeZone = {
    DstSchedule.none: 'Etc/UTC',
    DstSchedule.europe: 'Europe/Paris',
    DstSchedule.northAmerica: 'America/New_York',
    DstSchedule.lebanon: 'Asia/Beirut',
    DstSchedule.jerusalem: 'Asia/Jerusalem',
    DstSchedule.egypt: 'Africa/Cairo',
    DstSchedule.palestine: 'Asia/Gaza',
    DstSchedule.morocco: 'Africa/Casablanca',
    DstSchedule.australiaSouthEast: 'Australia/Sydney',
    DstSchedule.newZealand: 'Pacific/Auckland',
    DstSchedule.chile: 'America/Santiago',
  };

  /// The schedule for [loc]: from its IANA time-zone id when known (detected
  /// locations), otherwise from its country name and coordinates.
  static DstSchedule scheduleFor(LocationModel loc) {
    final tz = loc.timeZoneId?.trim();
    if (tz != null && tz.isNotEmpty) return scheduleForTimeZoneId(tz);
    return scheduleForCountry(
      loc.country,
      latitude: loc.latitude,
      longitude: loc.longitude,
    );
  }

  static DstSchedule scheduleForTimeZoneId(String id) {
    if (id.startsWith('Europe/')) {
      return _europeNoDstZones.contains(id)
          ? DstSchedule.none
          : DstSchedule.europe;
    }
    if (_europeExtraZones.contains(id)) return DstSchedule.europe;
    if (id == 'Africa/Cairo' || id == 'Egypt') return DstSchedule.egypt;
    if (id == 'Asia/Gaza' || id == 'Asia/Hebron') return DstSchedule.palestine;
    if (id == 'Asia/Jerusalem' || id == 'Asia/Tel_Aviv') {
      return DstSchedule.jerusalem;
    }
    if (id == 'Asia/Beirut') return DstSchedule.lebanon;
    if (id == 'Africa/Casablanca' || id == 'Africa/El_Aaiun') {
      return DstSchedule.morocco;
    }
    if (_northAmericaZones.contains(id) ||
        id.startsWith('America/Indiana/') ||
        id.startsWith('America/Kentucky/') ||
        id.startsWith('America/North_Dakota/') ||
        (id.startsWith('US/') && id != 'US/Arizona' && id != 'US/Hawaii') ||
        (id.startsWith('Canada/') && id != 'Canada/Saskatchewan')) {
      return DstSchedule.northAmerica;
    }
    if (_australiaSouthEastZones.contains(id)) {
      return DstSchedule.australiaSouthEast;
    }
    if (id == 'Pacific/Auckland' || id == 'NZ') return DstSchedule.newZealand;
    if (id == 'America/Santiago' || id == 'Chile/Continental') {
      return DstSchedule.chile;
    }
    return DstSchedule.none;
  }

  static DstSchedule scheduleForCountry(
    String country, {
    double? latitude,
    double? longitude,
  }) {
    final c = country.trim().toLowerCase();
    if (c == 'مصر' || c == 'egypt') return DstSchedule.egypt;
    if (c == 'فلسطين' || c.contains('palestin')) return DstSchedule.palestine;
    if (c == 'لبنان' || c == 'lebanon') return DstSchedule.lebanon;
    if (c == 'المغرب' || c == 'morocco') return DstSchedule.morocco;
    if (_europeCountries.contains(c)) return DstSchedule.europe;

    final isUs = c == 'الولايات المتحدة' ||
        c == 'أمريكا' ||
        c == 'usa' ||
        c == 'us' ||
        c.contains('united states');
    final isCanada = c == 'canada' || c == 'كندا';
    if (isUs || isCanada) {
      if (latitude != null && longitude != null) {
        // Hawaii, Arizona and Saskatchewan keep standard time all year.
        if (longitude < -150 && latitude < 30) return DstSchedule.none;
        if (isUs &&
            latitude >= 31.3 &&
            latitude <= 37.0 &&
            longitude >= -114.8 &&
            longitude <= -109.05) {
          return DstSchedule.none;
        }
        if (isCanada &&
            latitude >= 49 &&
            latitude <= 60 &&
            longitude >= -110 &&
            longitude <= -101.4) {
          return DstSchedule.none;
        }
      }
      return DstSchedule.northAmerica;
    }
    if (c == 'australia' || c == 'أستراليا' || c == 'استراليا') {
      if (latitude != null &&
          longitude != null &&
          latitude < -29 &&
          longitude > 129) {
        return DstSchedule.australiaSouthEast;
      }
      return DstSchedule.none;
    }
    if (c == 'new zealand' || c == 'نيوزيلندا') return DstSchedule.newZealand;
    if (c == 'chile' || c == 'تشيلي' || c == 'شيلي') return DstSchedule.chile;
    return DstSchedule.none;
  }

  /// UTC offset (hours) in effect at [instant] for [loc].
  static double offsetAtUtc(LocationModel loc, DateTime instant) {
    final utc = instant.toUtc();
    final schedule = scheduleFor(loc);
    switch (schedule) {
      case DstSchedule.egypt:
        return _egyptOffsetOnDay(utc.add(const Duration(hours: 2)));
      case DstSchedule.palestine:
        return _palestineOffsetOnDay(utc.add(const Duration(hours: 2)));
      case DstSchedule.none:
        return loc.utcOffset;
      default:
        return loc.utcOffset + _deltaAtUtc(schedule, loc.utcOffset, utc);
    }
  }

  /// UTC offset (hours) for a wall-clock time [wall] in [loc]'s time zone.
  static double offsetAtWallTime(LocationModel loc, DateTime wall) {
    final schedule = scheduleFor(loc);
    switch (schedule) {
      case DstSchedule.egypt:
        return _egyptOffsetOnDay(wall);
      case DstSchedule.palestine:
        return _palestineOffsetOnDay(wall);
      case DstSchedule.none:
        return loc.utcOffset;
      default:
        // Read the wall time as base time first, then check whether DST
        // applies at that instant.
        final asUtc = DateTime.utc(
          wall.year,
          wall.month,
          wall.day,
          wall.hour,
          wall.minute,
          wall.second,
        ).subtract(_hours(loc.utcOffset));
        return loc.utcOffset + _deltaAtUtc(schedule, loc.utcOffset, asUtc);
    }
  }

  /// Turns an offset observed right now (e.g. from IP geolocation, which
  /// includes DST) into the base offset stored on [LocationModel].
  static double baseOffsetFromObserved(
    double observed,
    DstSchedule schedule, {
    DateTime? now,
  }) {
    final utcNow = (now ?? DateTime.now()).toUtc();
    switch (schedule) {
      case DstSchedule.none:
      case DstSchedule.egypt:
      case DstSchedule.palestine:
        return observed;
      case DstSchedule.morocco:
        return 1.0;
      default:
        final inDst = _deltaAtUtc(schedule, observed - 1, utcNow) > 0;
        return inDst ? observed - 1 : observed;
    }
  }

  /// Locations saved before v3.2 stored whatever offset was current when they
  /// were detected (summer or winter). Recover the base offset: if the device
  /// itself observes DST and the saved offset matches one of its seasonal
  /// offsets, the device is most likely in that zone, so use its winter offset.
  static double legacyBaseOffset(LocationModel loc, {DateTime? now}) {
    final schedule = scheduleFor(loc);
    switch (schedule) {
      case DstSchedule.none:
      case DstSchedule.egypt:
      case DstSchedule.palestine:
        return loc.utcOffset;
      case DstSchedule.morocco:
        return 1.0;
      default:
        final ref = now ?? DateTime.now();
        final jan = DateTime(ref.year, 1, 15, 12).timeZoneOffset.inMinutes / 60.0;
        final jul = DateTime(ref.year, 7, 15, 12).timeZoneOffset.inMinutes / 60.0;
        if (jan != jul && (loc.utcOffset == jan || loc.utcOffset == jul)) {
          return math.min(jan, jul);
        }
        return loc.utcOffset;
    }
  }

  // ---------------------------------------------------------------------------

  static Duration _hours(double h) => Duration(minutes: (h * 60).round());

  /// Hours to add to the base offset at [utc] (+1 in DST, −1 in Moroccan Ramadan).
  static double _deltaAtUtc(DstSchedule schedule, double base, DateTime utc) {
    final y = utc.year;
    switch (schedule) {
      case DstSchedule.europe:
        final start = DateTime.utc(y, 3, _lastSunday(y, 3), 1);
        final end = DateTime.utc(y, 10, _lastSunday(y, 10), 1);
        return _Window(start, end).contains(utc) ? 1 : 0;
      case DstSchedule.northAmerica:
        final start = DateTime.utc(y, 3, _nthSunday(y, 3, 2), 2)
            .subtract(_hours(base));
        final end = DateTime.utc(y, 11, _nthSunday(y, 11, 1), 2)
            .subtract(_hours(base + 1));
        return _Window(start, end).contains(utc) ? 1 : 0;
      case DstSchedule.lebanon:
        final start =
            DateTime.utc(y, 3, _lastSunday(y, 3)).subtract(_hours(base));
        final end =
            DateTime.utc(y, 10, _lastSunday(y, 10)).subtract(_hours(base + 1));
        return _Window(start, end).contains(utc) ? 1 : 0;
      case DstSchedule.jerusalem:
        final start = DateTime.utc(y, 3, _lastSunday(y, 3) - 2, 2)
            .subtract(_hours(base));
        final end = DateTime.utc(y, 10, _lastSunday(y, 10), 2)
            .subtract(_hours(base + 1));
        return _Window(start, end).contains(utc) ? 1 : 0;
      case DstSchedule.australiaSouthEast:
        final dstStarts = DateTime.utc(y, 10, _nthSunday(y, 10, 1), 2)
            .subtract(_hours(base));
        final dstEnds = DateTime.utc(y, 4, _nthSunday(y, 4, 1), 3)
            .subtract(_hours(base + 1));
        return (!utc.isBefore(dstStarts) || utc.isBefore(dstEnds)) ? 1 : 0;
      case DstSchedule.newZealand:
        final dstStarts = DateTime.utc(y, 9, _lastSunday(y, 9), 2)
            .subtract(_hours(base));
        final dstEnds = DateTime.utc(y, 4, _nthSunday(y, 4, 1), 3)
            .subtract(_hours(base + 1));
        return (!utc.isBefore(dstStarts) || utc.isBefore(dstEnds)) ? 1 : 0;
      case DstSchedule.chile:
        final dstStarts = DateTime.utc(y, 9, _sundayOnOrAfter(y, 9, 2), 4);
        final dstEnds = DateTime.utc(y, 4, _sundayOnOrAfter(y, 4, 2), 3);
        return (!utc.isBefore(dstStarts) || utc.isBefore(dstEnds)) ? 1 : 0;
      case DstSchedule.morocco:
        return isMoroccoRamadanTime(utc) ? -1 : 0;
      case DstSchedule.none:
      case DstSchedule.egypt:
      case DstSchedule.palestine:
        return 0;
    }
  }

  static final Map<int, List<_Window>> _moroccoWindowsByYear = {};

  /// Whether Morocco is on its Ramadan time (UTC+0) at [instant].
  ///
  /// Morocco moves to UTC+0 at 02:00 UTC on the Sunday before Ramadan and back
  /// to UTC+1 at 02:00 UTC on the Sunday after Eid al-Fitr. Ramadan dates come
  /// from the tabular Hijri calendar, so the switch can be a week off when the
  /// announced start of Ramadan differs from it around a Sunday.
  static bool isMoroccoRamadanTime(DateTime instant) {
    final utc = instant.toUtc();
    for (final year in [utc.year - 1, utc.year, utc.year + 1]) {
      for (final w in _moroccoWindows(year)) {
        if (w.contains(utc)) return true;
      }
    }
    return false;
  }

  static List<_Window> _moroccoWindows(int year) {
    return _moroccoWindowsByYear.putIfAbsent(year, () {
      final windows = <_Window>[];
      var day = DateTime.utc(year, 1, 1);
      final stop = DateTime.utc(year + 1, 1, 1);
      while (day.isBefore(stop)) {
        final h = tabularHijriFromGregorian(day.year, day.month, day.day);
        if (h.month == 9 && h.day == 1) {
          var shawwal = day.add(const Duration(days: 30));
          for (int i = 28; i <= 31; i++) {
            final c = day.add(Duration(days: i));
            final hc = tabularHijriFromGregorian(c.year, c.month, c.day);
            if (hc.month == 10 && hc.day == 1) {
              shawwal = c;
              break;
            }
          }
          final sundayBefore =
              day.subtract(Duration(days: day.weekday == DateTime.sunday ? 7 : day.weekday));
          final sundayAfter =
              shawwal.add(Duration(days: 7 - (shawwal.weekday % 7)));
          windows.add(_Window(
            sundayBefore.add(const Duration(hours: 2)),
            sundayAfter.add(const Duration(hours: 2)),
          ));
        }
        day = day.add(const Duration(days: 1));
      }
      return windows;
    });
  }

  static double _egyptOffsetOnDay(DateTime d) {
    final dayOnly = DateTime(d.year, d.month, d.day);
    final dstStart = _lastWeekdayOfMonth(d.year, 4, DateTime.friday);
    final dstEnd = _lastWeekdayOfMonth(d.year, 10, DateTime.thursday);
    final isDst = !dayOnly.isBefore(dstStart) && !dayOnly.isAfter(dstEnd);
    return isDst ? 3.0 : 2.0;
  }

  static double _palestineOffsetOnDay(DateTime d) {
    final dayOnly = DateTime(d.year, d.month, d.day);
    final dstStart = _lastWeekdayOfMonth(d.year, 3, DateTime.saturday);
    final dstEnd = _lastWeekdayOfMonth(d.year, 10, DateTime.saturday);
    final isDst = !dayOnly.isBefore(dstStart) && dayOnly.isBefore(dstEnd);
    return isDst ? 3.0 : 2.0;
  }

  static DateTime _lastWeekdayOfMonth(int year, int month, int weekday) {
    final lastDay = DateTime(year, month + 1, 0);
    final diff = (lastDay.weekday - weekday + 7) % 7;
    return DateTime(year, month, lastDay.day - diff);
  }

  static int _lastSunday(int year, int month) {
    final lastDay = DateTime.utc(year, month + 1, 0);
    return lastDay.day - (lastDay.weekday % 7);
  }

  static int _nthSunday(int year, int month, int n) {
    final first = DateTime.utc(year, month, 1);
    final firstSunday = 1 + (7 - (first.weekday % 7)) % 7;
    return firstSunday + (n - 1) * 7;
  }

  static int _sundayOnOrAfter(int year, int month, int day) {
    final d = DateTime.utc(year, month, day);
    return day + (7 - (d.weekday % 7)) % 7;
  }
}
