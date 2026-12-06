import 'package:http/http.dart' as http;

import '../../models/khatmah_plan.dart';
import '../../models/location_model.dart';
import '../utils/arabic_numbers.dart';
import '../utils/time_zone_rules.dart' show tabularHijriFromGregorian;
import 'prayer_times_service.dart';

/// One fasting day of the imsakiya. Times are city wall-clock times.
class RamadanDay {
  /// 1-based day of Ramadan.
  final int day;
  final DateTime date;
  final DateTime imsak;
  final DateTime fajr;
  final DateTime maghrib;
  final DateTime isha;

  /// True when the times came from the Aladhan API, false when they were
  /// calculated offline.
  final bool fromApi;

  const RamadanDay({
    required this.day,
    required this.date,
    required this.imsak,
    required this.fajr,
    required this.maghrib,
    required this.isha,
    required this.fromApi,
  });
}

/// The fasting days of one Ramadan for one place.
class RamadanCalendar {
  final int hijriYear;
  final List<RamadanDay> days;

  const RamadanCalendar({required this.hijriYear, required this.days});

  bool get isEmpty => days.isEmpty;
  DateTime? get firstDate => days.isEmpty ? null : days.first.date;
  DateTime? get lastDate => days.isEmpty ? null : days.last.date;

  RamadanDay? dayOn(DateTime cityDate) {
    for (final d in days) {
      if (d.date.year == cityDate.year &&
          d.date.month == cityDate.month &&
          d.date.day == cityDate.day) {
        return d;
      }
    }
    return null;
  }
}

enum RamadanPhase {
  /// The second half of Sha'ban.
  approaching,

  /// The last day of Sha'ban, before Maghrib.
  eve,

  /// Before Fajr on a fasting day.
  suhoor,

  /// Between Fajr and Maghrib on a fasting day.
  fasting,

  /// After Maghrib, with another fasting day tomorrow.
  night,

  /// After Maghrib on the last day of Ramadan.
  eidEve,

  /// 1 Shawwal.
  eid,
}

/// What the Ramadan card shows at one moment.
class RamadanStatus {
  final RamadanPhase phase;
  final int hijriYear;

  /// The fasting day this moment belongs to (tomorrow's during the night).
  final int? ramadanDay;
  final String title;
  final String? subtitle;

  /// The next moment the card counts down to (city wall-clock time).
  final DateTime? target;
  final String? targetLabel;

  const RamadanStatus({
    required this.phase,
    required this.hijriYear,
    required this.title,
    this.ramadanDay,
    this.subtitle,
    this.target,
    this.targetLabel,
  });
}

/// Ramadan dates, the imsakiya, and the Ramadan card's countdown.
class RamadanService {
  RamadanService._();

  static const int ramadanMonth = 9;

  /// Imsak is shown ten minutes before Fajr, as most published imsakiyas do.
  static const Duration imsakBeforeFajr = Duration(minutes: 10);

  static String _n(int value) => ArabicUtils.toArabicDigits(value);

  /// "يوم واحد", "يومان", "٣ أيام", "١٥ يوماً".
  static String daysPhrase(int days) {
    if (days == 1) return 'يوم واحد';
    if (days == 2) return 'يومان';
    if (days >= 3 && days <= 10) return '${_n(days)} أيام';
    return '${_n(days)} يوماً';
  }

  /// "٣ س ١٢ د" or "١٢ د", rounding up so the last seconds show "١ د".
  static String formatCountdown(Duration remaining) {
    if (remaining.isNegative) return '${_n(0)} د';
    final totalMinutes = (remaining.inSeconds / 60).ceil();
    final h = totalMinutes ~/ 60;
    final m = totalMinutes % 60;
    if (h == 0) return '${_n(m)} د';
    return '${_n(h)} س ${_n(m)} د';
  }

  static bool isRamadanDate(DateTime cityDate, {int offsetDays = 0}) =>
      PrayerTimesService.hijriPartsFor(cityDate, offsetDays: offsetDays)
          .month ==
      ramadanMonth;

  /// From 1 Sha'ban to 3 Shawwal: when the imsakiya entry is offered.
  static bool inSeason(DateTime cityDate, {int offsetDays = 0}) {
    final h = PrayerTimesService.hijriPartsFor(cityDate, offsetDays: offsetDays);
    return h.month == 8 || h.month == 9 || (h.month == 10 && h.day <= 3);
  }

  /// The Ramadan the imsakiya shows on [cityDate]: this Hijri year's until
  /// the end of Shawwal (so the tracker can still be reviewed after Eid),
  /// otherwise next year's.
  static int targetHijriYear(DateTime cityDate, {int offsetDays = 0}) {
    final h = PrayerTimesService.hijriPartsFor(cityDate, offsetDays: offsetDays);
    return h.month <= 10 ? h.year : h.year + 1;
  }

  /// The city date that the tabular calendar, moved by [offsetDays], calls
  /// 1 Ramadan [hijriYear]. The API's calendar may differ by a day; it is
  /// only used to choose which days to load.
  static DateTime estimatedFirstDay(
    int hijriYear, {
    required DateTime near,
    int offsetDays = 0,
  }) {
    final shift = offsetDays.clamp(-2, 2);
    final h = tabularHijriFromGregorian(near.year, near.month, near.day);
    final approx = ((hijriYear - h.year) * 354.367 +
            (ramadanMonth - h.month) * 29.53 +
            (1 - h.day))
        .round();
    final guess = DateTime(near.year, near.month, near.day + approx);
    for (int delta = 0; delta <= 6; delta++) {
      for (final sign in delta == 0 ? const [1] : const [-1, 1]) {
        final t = DateTime(guess.year, guess.month, guess.day + sign * delta);
        final th = tabularHijriFromGregorian(t.year, t.month, t.day);
        if (th.year == hijriYear && th.month == ramadanMonth && th.day == 1) {
          return DateTime(t.year, t.month, t.day - shift);
        }
      }
    }
    return DateTime(guess.year, guess.month, guess.day - shift);
  }

  /// Loads prayer times around Ramadan [hijriYear] (from the API when
  /// possible, which also gives the API's Hijri dates) and returns the
  /// fasting days.
  static Future<RamadanCalendar> loadCalendar(
    LocationModel loc, {
    required int hijriYear,
    required DateTime cityToday,
    int offsetDays = 0,
    bool? hanafiAsrOverride,
    http.Client? client,
    bool allowNetwork = true,
  }) async {
    final first = estimatedFirstDay(
      hijriYear,
      near: cityToday,
      offsetDays: offsetDays,
    );
    final days = await PrayerTimesService.getPrayerTimesForDays(
      loc,
      firstCityDate: DateTime(first.year, first.month, first.day - 3),
      dayCount: 36,
      hanafiAsrOverride: hanafiAsrOverride,
      client: client,
      allowNetwork: allowNetwork,
    );
    return buildCalendar(days, hijriYear: hijriYear, offsetDays: offsetDays);
  }

  /// Picks the days of [days] that fall in Ramadan [hijriYear] and numbers
  /// them 1, 2, 3… in order, so a switch between the API's and the tabular
  /// calendar can never repeat or skip a day number.
  static RamadanCalendar buildCalendar(
    List<DayPrayerTimes> days, {
    required int hijriYear,
    int offsetDays = 0,
  }) {
    final out = <RamadanDay>[];
    for (final d in days) {
      final h = PrayerTimesService.hijriPartsFor(
        d.cityDate,
        offsetDays: offsetDays,
      );
      final inRamadan = h.year == hijriYear && h.month == ramadanMonth;
      if (!inRamadan) {
        if (out.isNotEmpty) break;
        continue;
      }
      if (out.length >= 30) break;
      final fajr = _timeOf(d.items, 'Fajr');
      final maghrib = _timeOf(d.items, 'Maghrib');
      final isha = _timeOf(d.items, 'Isha');
      if (fajr == null || maghrib == null || isha == null) continue;
      out.add(RamadanDay(
        day: out.length + 1,
        date: DateTime(d.cityDate.year, d.cityDate.month, d.cityDate.day),
        imsak: fajr.subtract(imsakBeforeFajr),
        fajr: fajr,
        maghrib: maghrib,
        isha: isha,
        fromApi: d.fromApi,
      ));
    }
    return RamadanCalendar(hijriYear: hijriYear, days: out);
  }

  /// The Ramadan card at [cityNow], or null outside the season.
  ///
  /// [today] are today's prayer times; [tomorrow]'s Fajr is used after
  /// Maghrib (today's Fajr a day later when it is not known yet).
  static RamadanStatus? statusAt(
    DateTime cityNow, {
    required List<PrayerTimeItem> today,
    List<PrayerTimeItem>? tomorrow,
    int offsetDays = 0,
  }) {
    final todayDate = DateTime(cityNow.year, cityNow.month, cityNow.day);
    final tomorrowDate =
        DateTime(todayDate.year, todayDate.month, todayDate.day + 1);
    final hToday =
        PrayerTimesService.hijriPartsFor(todayDate, offsetDays: offsetDays);
    final hTomorrow =
        PrayerTimesService.hijriPartsFor(tomorrowDate, offsetDays: offsetDays);

    final fajr = _timeOf(today, 'Fajr');
    final maghrib = _timeOf(today, 'Maghrib');
    if (fajr == null || maghrib == null) return null;
    final imsak = fajr.subtract(imsakBeforeFajr);
    final nextFajr = _timeOf(tomorrow ?? const [], 'Fajr') ??
        fajr.add(const Duration(days: 1));
    final nextImsak = nextFajr.subtract(imsakBeforeFajr);

    if (hToday.month == ramadanMonth) {
      final day = hToday.day;
      if (cityNow.isBefore(imsak)) {
        return RamadanStatus(
          phase: RamadanPhase.suhoor,
          hijriYear: hToday.year,
          ramadanDay: day,
          title: 'سحور اليوم ${_n(day)} من رمضان',
          subtitle: 'تسحّروا فإن في السحور بركة',
          target: imsak,
          targetLabel: 'باقٍ على الإمساك',
        );
      }
      if (cityNow.isBefore(fajr)) {
        return RamadanStatus(
          phase: RamadanPhase.suhoor,
          hijriYear: hToday.year,
          ramadanDay: day,
          title: 'سحور اليوم ${_n(day)} من رمضان',
          subtitle: 'حان وقت الإمساك',
          target: fajr,
          targetLabel: 'باقٍ على أذان الفجر',
        );
      }
      if (cityNow.isBefore(maghrib)) {
        return RamadanStatus(
          phase: RamadanPhase.fasting,
          hijriYear: hToday.year,
          ramadanDay: day,
          title: 'اليوم ${_n(day)} من رمضان',
          subtitle: 'للصائم فرحتان: فرحة عند فطره، وفرحة عند لقاء ربه',
          target: maghrib,
          targetLabel: 'باقٍ على الإفطار',
        );
      }
      if (hTomorrow.month == ramadanMonth) {
        return RamadanStatus(
          phase: RamadanPhase.night,
          hijriYear: hTomorrow.year,
          ramadanDay: hTomorrow.day,
          title: 'ليلة ${_n(hTomorrow.day)} من رمضان',
          subtitle: 'تقبّل الله صيامكم وقيامكم',
          target: nextImsak,
          targetLabel: 'باقٍ على الإمساك',
        );
      }
      return RamadanStatus(
        phase: RamadanPhase.eidEve,
        hijriYear: hToday.year,
        ramadanDay: day,
        title: 'عيد فطر مبارك',
        subtitle: 'غداً أول أيام عيد الفطر • تقبّل الله منا ومنكم',
      );
    }

    if (hTomorrow.month == ramadanMonth) {
      if (cityNow.isBefore(maghrib)) {
        return RamadanStatus(
          phase: RamadanPhase.eve,
          hijriYear: hTomorrow.year,
          ramadanDay: 1,
          title: 'رمضان يبدأ غداً',
          subtitle: 'الليلة أول ليالي رمضان وصلاة التراويح',
          target: maghrib,
          targetLabel: 'باقٍ على المغرب',
        );
      }
      return RamadanStatus(
        phase: RamadanPhase.night,
        hijriYear: hTomorrow.year,
        ramadanDay: 1,
        title: 'ليلة ${_n(1)} من رمضان',
        subtitle: 'أول أيام الصيام غداً، بلّغنا الله وإياكم رمضان',
        target: nextImsak,
        targetLabel: 'باقٍ على الإمساك',
      );
    }

    if (hToday.month == 10 && hToday.day == 1) {
      return RamadanStatus(
        phase: RamadanPhase.eid,
        hijriYear: hToday.year,
        title: 'عيد فطر مبارك',
        subtitle: 'تقبّل الله منا ومنكم صالح الأعمال',
      );
    }

    if (hToday.month == 8 && hToday.day >= 15) {
      // Sha'ban has 29 or 30 days; the exact start depends on the moon.
      final daysUntil = (30 - hToday.day).clamp(1, 15);
      return RamadanStatus(
        phase: RamadanPhase.approaching,
        hijriYear: hToday.year,
        title: 'رمضان على الأبواب',
        subtitle: 'باقٍ نحو ${daysPhrase(daysUntil)} على رمضان',
      );
    }
    return null;
  }

  /// A khatmah over the Ramadan days left from [cityToday] (or over the whole
  /// month before it starts).
  static KhatmahPlan khatmahPlanFor(
    RamadanCalendar calendar, {
    required DateTime cityToday,
  }) {
    final today = DateTime(cityToday.year, cityToday.month, cityToday.day);
    final first = calendar.firstDate ?? today;
    final start = first.isAfter(today) ? first : today;
    final remaining =
        calendar.days.where((d) => !d.date.isBefore(start)).length;
    return KhatmahPlan(
      isActive: true,
      title: 'ختمة رمضان ${_n(calendar.hijriYear)}',
      startDate: start,
      targetDays: remaining.clamp(1, 30),
      startPage: 1,
      currentPage: 1,
    );
  }

  static DateTime? _timeOf(List<PrayerTimeItem> items, String name) {
    for (final p in items) {
      if (p.nameEnglish == name) return p.time;
    }
    return null;
  }
}
