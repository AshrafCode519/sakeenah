import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sakeenah/core/services/notification_models.dart';
import 'package:sakeenah/core/services/prayer_times_service.dart';
import 'package:sakeenah/core/services/ramadan_service.dart';
import 'package:sakeenah/core/services/storage_service.dart';
import 'package:sakeenah/core/services/system_notification_service.dart';
import 'package:sakeenah/core/utils/time_zone_rules.dart';
import 'package:sakeenah/data/locations_data.dart';
import 'package:sakeenah/screens/ramadan/imsakiya_screen.dart';

PrayerTimeItem _p(String en, DateTime t) =>
    PrayerTimeItem(nameArabic: en, nameEnglish: en, time: t);

/// Fajr 04:00, Sunrise 05:30, Dhuhr 12:00, Asr 15:30, Maghrib 18:30,
/// Isha 20:00 on [d].
List<PrayerTimeItem> _day(DateTime d) => [
      _p('Fajr', DateTime(d.year, d.month, d.day, 4)),
      _p('Sunrise', DateTime(d.year, d.month, d.day, 5, 30)),
      _p('Dhuhr', DateTime(d.year, d.month, d.day, 12)),
      _p('Asr', DateTime(d.year, d.month, d.day, 15, 30)),
      _p('Maghrib', DateTime(d.year, d.month, d.day, 18, 30)),
      _p('Isha', DateTime(d.year, d.month, d.day, 20)),
    ];

Future<StorageService> _freshStorage([Map<String, Object> prefs = const {}]) {
  StorageService.resetForTests();
  SharedPreferences.setMockInitialValues(Map.of(prefs));
  return StorageService.getInstance();
}

/// The API's calendar for these tests: 29 Sha'ban 1448 on 7 Feb 2027,
/// Ramadan from 8 Feb to 9 Mar (30 days), 1 Shawwal on 10 Mar.
void _setRamadan1448Api() {
  for (int i = -14; i < 40; i++) {
    final d = DateTime(2027, 2, 8 + i);
    if (i < 0) {
      PrayerTimesService.debugSetApiHijri(d,
          day: 30 + i, monthAr: 'شعبان', year: 1448, month: 8);
    } else if (i < 30) {
      PrayerTimesService.debugSetApiHijri(d,
          day: i + 1, monthAr: 'رمضان', year: 1448, month: 9);
    } else {
      PrayerTimesService.debugSetApiHijri(d,
          day: i - 29, monthAr: 'شوال', year: 1448, month: 10);
    }
  }
}

List<DayPrayerTimes> _days(DateTime first, int count) => [
      for (int i = 0; i < count; i++)
        DayPrayerTimes(
          cityDate: DateTime(first.year, first.month, first.day + i),
          items: _day(DateTime(first.year, first.month, first.day + i)),
          fromApi: true,
        ),
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(PrayerTimesService.debugClearApiHijri);
  tearDown(PrayerTimesService.debugClearApiHijri);

  group('Hijri month numbers', () {
    test('the API date gives the month, moved by the offset', () {
      _setRamadan1448Api();
      expect(
        PrayerTimesService.hijriPartsFor(DateTime(2027, 2, 8)),
        (day: 1, month: 9, year: 1448),
      );
      expect(
        PrayerTimesService.hijriPartsFor(DateTime(2027, 2, 7), offsetDays: 1),
        (day: 1, month: 9, year: 1448),
      );
      expect(
        PrayerTimesService.hijriPartsFor(DateTime(2027, 3, 10)),
        (day: 1, month: 10, year: 1448),
      );
    });

    test('a day just past the known API dates counts from the nearest one', () {
      PrayerTimesService.debugSetApiHijri(DateTime(2027, 2, 8),
          day: 1, monthAr: 'رمضان', year: 1448, month: 9);
      expect(
        PrayerTimesService.hijriPartsFor(DateTime(2027, 2, 10)),
        (day: 3, month: 9, year: 1448),
      );
    });

    test('without API dates the tabular calendar is used', () {
      final d = DateTime(2027, 2, 20);
      final t = tabularHijriFromGregorian(2027, 2, 20);
      expect(
        PrayerTimesService.hijriPartsFor(d),
        (day: t.day, month: t.month, year: t.year),
      );
    });
  });

  group('Imsakiya', () {
    test('picks exactly the Ramadan days and numbers them 1 to 30', () {
      _setRamadan1448Api();
      final cal = RamadanService.buildCalendar(
        _days(DateTime(2027, 2, 5), 36),
        hijriYear: 1448,
      );
      expect(cal.days.length, 30);
      expect(cal.firstDate, DateTime(2027, 2, 8));
      expect(cal.lastDate, DateTime(2027, 3, 9));
      expect(cal.days.map((d) => d.day), List.generate(30, (i) => i + 1));
      final first = cal.days.first;
      expect(first.fajr, DateTime(2027, 2, 8, 4));
      expect(first.imsak, DateTime(2027, 2, 8, 3, 50));
      expect(first.maghrib, DateTime(2027, 2, 8, 18, 30));
    });

    test('moving the start by a day moves the whole month', () {
      _setRamadan1448Api();
      final later = RamadanService.buildCalendar(
        _days(DateTime(2027, 2, 5), 36),
        hijriYear: 1448,
        offsetDays: -1,
      );
      expect(later.firstDate, DateTime(2027, 2, 9));
      expect(later.days.length, 30);

      final earlier = RamadanService.buildCalendar(
        _days(DateTime(2027, 2, 5), 36),
        hijriYear: 1448,
        offsetDays: 1,
      );
      expect(earlier.firstDate, DateTime(2027, 2, 7));
      expect(earlier.days.length, 30);
    });

    test('the estimated first day is 1 Ramadan in the tabular calendar', () {
      for (final offset in [-1, 0, 1]) {
        final first = RamadanService.estimatedFirstDay(
          1448,
          near: DateTime(2026, 12, 6),
          offsetDays: offset,
        );
        final h = PrayerTimesService.hijriPartsFor(first, offsetDays: offset);
        expect((h.day, h.month, h.year), (1, 9, 1448), reason: 'offset $offset');
      }
    });

    test('offline, a full month is still built from calculated times', () async {
      await _freshStorage();
      final cal = await RamadanService.loadCalendar(
        LocationsData.allLocations.first,
        hijriYear: 1448,
        cityToday: DateTime(2026, 12, 6),
        allowNetwork: false,
      );
      expect(cal.days.length, inInclusiveRange(29, 30));
      expect(cal.days.every((d) => !d.fromApi), isTrue);
      expect(cal.days.first.day, 1);
      for (final d in cal.days) {
        expect(d.imsak, d.fajr.subtract(const Duration(minutes: 10)));
        expect(d.maghrib.isAfter(d.fajr), isTrue);
      }
    });
  });

  group('Ramadan card', () {
    setUp(_setRamadan1448Api);

    RamadanStatus? at(DateTime now) => RamadanService.statusAt(
          now,
          today: _day(now),
          tomorrow: _day(DateTime(now.year, now.month, now.day + 1)),
        );

    test('before imsak it counts down to imsak, then to Fajr', () {
      final s = at(DateTime(2027, 2, 10, 3))!;
      expect(s.phase, RamadanPhase.suhoor);
      expect(s.ramadanDay, 3);
      expect(s.target, DateTime(2027, 2, 10, 3, 50));
      expect(s.targetLabel, 'باقٍ على الإمساك');

      final late = at(DateTime(2027, 2, 10, 3, 55))!;
      expect(late.target, DateTime(2027, 2, 10, 4));
      expect(late.targetLabel, 'باقٍ على أذان الفجر');
    });

    test('during the day it counts down to iftar', () {
      final s = at(DateTime(2027, 2, 10, 13))!;
      expect(s.phase, RamadanPhase.fasting);
      expect(s.title, 'اليوم ٣ من رمضان');
      expect(s.target, DateTime(2027, 2, 10, 18, 30));
      expect(s.targetLabel, 'باقٍ على الإفطار');
    });

    test('after iftar it is the next night, counting to tomorrow\'s imsak', () {
      final s = at(DateTime(2027, 2, 10, 20))!;
      expect(s.phase, RamadanPhase.night);
      expect(s.title, 'ليلة ٤ من رمضان');
      expect(s.target, DateTime(2027, 2, 11, 3, 50));
    });

    test('the last day of Sha\'ban: tomorrow first, then the first night', () {
      final eve = at(DateTime(2027, 2, 7, 13))!;
      expect(eve.phase, RamadanPhase.eve);
      expect(eve.title, 'رمضان يبدأ غداً');
      final night = at(DateTime(2027, 2, 7, 19))!;
      expect(night.phase, RamadanPhase.night);
      expect(night.title, 'ليلة ١ من رمضان');
      expect(night.target, DateTime(2027, 2, 8, 3, 50));
    });

    test('Eid after the last iftar and on 1 Shawwal', () {
      expect(at(DateTime(2027, 3, 9, 19))!.phase, RamadanPhase.eidEve);
      expect(at(DateTime(2027, 3, 10, 9))!.phase, RamadanPhase.eid);
      expect(at(DateTime(2027, 3, 12, 9)), isNull);
    });

    test('from mid-Sha\'ban a countdown in days; earlier nothing', () {
      final s = at(DateTime(2027, 1, 29, 12))!;
      expect(s.phase, RamadanPhase.approaching);
      expect(s.subtitle, 'باقٍ نحو ١٠ أيام على رمضان');
      // 14 Sha'ban.
      expect(at(DateTime(2027, 1, 23, 12)), isNull);
    });

    test('countdown and day wording', () {
      expect(
        RamadanService.formatCountdown(
            const Duration(hours: 3, minutes: 12, seconds: 5)),
        '٣ س ١٣ د',
      );
      expect(RamadanService.formatCountdown(const Duration(seconds: 20)), '١ د');
      expect(RamadanService.daysPhrase(1), 'يوم واحد');
      expect(RamadanService.daysPhrase(2), 'يومان');
      expect(RamadanService.daysPhrase(7), '٧ أيام');
      expect(RamadanService.daysPhrase(12), '١٢ يوماً');
    });
  });

  group('Suhoor reminder and iftar alert', () {
    final loc = LocationsData.allLocations.first;
    final day0 = DateTime(2027, 2, 10);

    List<ScheduledAlarm> plan({required int suhoorMinutes}) =>
        SystemNotificationService.planAlarms(
          loc: loc,
          days: _days(day0, 2),
          now: DateTime(2000),
          includePrayers: true,
          includeQiyam: false,
          includeFasting: false,
          isRamadanDay: (d) => d == day0,
          suhoorReminderMinutes: suhoorMinutes,
        );

    test('a suhoor reminder before Fajr, only on Ramadan days', () {
      final suhoor =
          plan(suhoorMinutes: 45).where((a) => a.kind == ScheduledAlarm.kindSuhoor);
      expect(suhoor.length, 1);
      final a = suhoor.single;
      // Day 0, slot 9: 2000 + (0 + 1) * 20 + 9.
      expect(a.id, 2029);
      expect(a.notifyId, 410);
      expect(
        a.triggerAt,
        PrayerTimesService.toDeviceLocalTime(loc, DateTime(2027, 2, 10, 3, 15)),
      );
      expect(a.body, SystemNotificationService.suhoorReminderBody(45));
    });

    test('no suhoor reminder when it is off', () {
      expect(
        plan(suhoorMinutes: 0).where((a) => a.kind == ScheduledAlarm.kindSuhoor),
        isEmpty,
      );
    });

    test('Maghrib on a Ramadan day is worded for iftar', () {
      final alarms = plan(suhoorMinutes: 0);
      final maghribs = alarms.where((a) => a.notifyId == 404).toList();
      expect(maghribs.length, 2);
      expect(maghribs[0].title, SystemNotificationService.iftarAlertTitle);
      expect(maghribs[0].body, contains(SystemNotificationService.iftarDua));
      expect(maghribs[0].kind, ScheduledAlarm.kindPrayer);
      expect(maghribs[1].title, isNot(SystemNotificationService.iftarAlertTitle));
    });
  });

  group('Tracker, settings and backup', () {
    test('fasting and taraweeh marks are kept per Ramadan', () async {
      final storage = await _freshStorage();
      await storage.setRamadanDayMarked(1448, StorageService.ramadanFastedKind, 1,
          marked: true);
      await storage.setRamadanDayMarked(1448, StorageService.ramadanFastedKind, 2,
          marked: true);
      await storage.setRamadanDayMarked(
          1448, StorageService.ramadanTaraweehKind, 1,
          marked: true);
      await storage.setRamadanDayMarked(1448, StorageService.ramadanFastedKind, 2,
          marked: false);
      await storage.setRamadanDayMarked(1448, StorageService.ramadanFastedKind, 31,
          marked: true);
      expect(storage.ramadanMarkedDays(1448, StorageService.ramadanFastedKind), {1});
      expect(
          storage.ramadanMarkedDays(1448, StorageService.ramadanTaraweehKind), {1});
      expect(storage.ramadanMarkedDays(1449, StorageService.ramadanFastedKind),
          isEmpty);
    });

    test('defaults: Ramadan mode on, suhoor reminder off at 45 minutes',
        () async {
      final storage = await _freshStorage();
      expect(storage.ramadanModeEnabled, isTrue);
      expect(storage.ramadanSuhoorReminderEnabled, isFalse);
      expect(storage.ramadanSuhoorReminderMinutes, 45);
      await storage.setRamadanSuhoorReminderMinutes(17);
      expect(storage.ramadanSuhoorReminderMinutes, 45);
    });

    test('the tracker and Ramadan settings survive a backup', () async {
      final storage = await _freshStorage();
      await storage.setRamadanDayMarked(1448, StorageService.ramadanFastedKind, 5,
          marked: true);
      await storage.setRamadanModeEnabled(false);
      await storage.setRamadanSuhoorReminderEnabled(true);
      await storage.setRamadanSuhoorReminderMinutes(60);
      final backup = storage.exportBackupJson();

      final restored = await _freshStorage();
      expect(await restored.importBackupJson(backup), isTrue);
      expect(
          restored.ramadanMarkedDays(1448, StorageService.ramadanFastedKind), {5});
      expect(restored.ramadanModeEnabled, isFalse);
      expect(restored.ramadanSuhoorReminderEnabled, isTrue);
      expect(restored.ramadanSuhoorReminderMinutes, 60);
    });
  });

  group('Ramadan khatmah', () {
    setUp(_setRamadan1448Api);

    test('before Ramadan it spans the whole month', () {
      final cal = RamadanService.buildCalendar(
          _days(DateTime(2027, 2, 5), 36),
          hijriYear: 1448);
      final plan =
          RamadanService.khatmahPlanFor(cal, cityToday: DateTime(2027, 1, 20));
      expect(plan.startDate, DateTime(2027, 2, 8));
      expect(plan.targetDays, 30);
      expect(plan.title, 'ختمة رمضان ١٤٤٨');
      expect(plan.startPage, 1);
    });

    test('started mid-Ramadan it spans the days left', () {
      final cal = RamadanService.buildCalendar(
          _days(DateTime(2027, 2, 5), 36),
          hijriYear: 1448);
      final plan =
          RamadanService.khatmahPlanFor(cal, cityToday: DateTime(2027, 2, 18));
      expect(plan.startDate, DateTime(2027, 2, 18));
      expect(plan.targetDays, 20);
    });
  });

  group('Imsakiya screen', () {
    testWidgets('fits 360px, marks today\'s fast, starts a Ramadan khatmah',
        (tester) async {
      final storage = await _freshStorage();
      _setRamadan1448Api();
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: ImsakiyaScreen(nowOverride: DateTime(2027, 2, 12, 13)),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('إمساكية رمضان ١٤٤٨ هـ'), findsOneWidget);
      expect(find.textContaining('أول أيام رمضان: الإثنين ٨ فبراير'),
          findsOneWidget);
      expect(find.textContaining('باقٍ على الإفطار'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final scrollable = find.byType(Scrollable).first;
      // Brings day 5 to the top of the screen, with day 6 just below it.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('fast_day_5')),
        120,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();

      // Day 5 is today and can be marked; day 6 has not begun yet.
      await tester.tap(find.byKey(const ValueKey('fast_day_6')));
      await tester.pumpAndSettle();
      expect(storage.ramadanMarkedDays(1448, StorageService.ramadanFastedKind),
          isEmpty);
      await tester.tap(find.byKey(const ValueKey('fast_day_5')));
      await tester.pumpAndSettle();
      expect(storage.ramadanMarkedDays(1448, StorageService.ramadanFastedKind),
          {5});
      // Tonight's taraweeh belongs to day 6.
      await tester.tap(find.byKey(const ValueKey('taraweeh_day_6')));
      await tester.pumpAndSettle();
      expect(
          storage.ramadanMarkedDays(1448, StorageService.ramadanTaraweehKind),
          {6});

      await tester.drag(scrollable, const Offset(0, 5000));
      await tester.pumpAndSettle();
      expect(find.text('الصيام: ١ من ٣٠'), findsOneWidget);
      expect(find.text('التراويح: ١'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('start_ramadan_khatmah')),
        120,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('start_ramadan_khatmah')));
      await tester.pumpAndSettle();
      final plan = storage.getKhatmahPlan()!;
      expect(plan.title, 'ختمة رمضان ١٤٤٨');
      expect(plan.targetDays, 26);

      // The tests have no network, so the times are calculated offline and
      // the page says so under the table.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('imsakiya_offline_note')),
        400,
        scrollable: scrollable,
      );
      expect(find.byKey(const ValueKey('imsakiya_day_30')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
