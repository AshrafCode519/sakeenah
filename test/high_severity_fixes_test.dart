import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sakeenah/core/services/notification_models.dart';
import 'package:sakeenah/core/services/prayer_times_service.dart';
import 'package:sakeenah/core/services/storage_service.dart';
import 'package:sakeenah/core/services/system_notification_service.dart';
import 'package:sakeenah/core/utils/time_zone_rules.dart';
import 'package:sakeenah/data/locations_data.dart';
import 'package:sakeenah/models/khatmah_plan.dart';
import 'package:sakeenah/models/location_model.dart';
import 'package:sakeenah/main.dart';
import 'package:sakeenah/screens/prayers/widgets/qibla_compass_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final london = LocationsData.getLocation('بريطانيا', 'لندن');
  final newYork = LocationsData.getLocation('الولايات المتحدة', 'نيويورك');
  final beirut = LocationsData.getLocation('لبنان', 'بيروت');
  final rabat = LocationsData.getLocation('المغرب', 'الرباط');
  final cairo = LocationsData.getLocation('مصر', 'القاهرة', 'محافظة القاهرة');
  final riyadh = LocationsData.getLocation('السعودية', 'الرياض');

  double off(LocationModel loc, DateTime utc) =>
      TimeZoneRules.offsetAtUtc(loc, utc);

  group('#5 Daylight saving time', () {
    test('London follows EU summer time, switching at 01:00 UTC', () {
      expect(off(london, DateTime.utc(2026, 1, 15, 12)), 0);
      expect(off(london, DateTime.utc(2026, 7, 15, 12)), 1);
      expect(off(london, DateTime.utc(2026, 3, 29, 0, 59)), 0);
      expect(off(london, DateTime.utc(2026, 3, 29, 1)), 1);
      expect(off(london, DateTime.utc(2026, 10, 25, 0, 59)), 1);
      expect(off(london, DateTime.utc(2026, 10, 25, 1)), 0);
    });

    test('New York switches at 02:00 local on 8 Mar and 1 Nov 2026', () {
      expect(off(newYork, DateTime.utc(2026, 3, 8, 6, 59)), -5);
      expect(off(newYork, DateTime.utc(2026, 3, 8, 7)), -4);
      expect(off(newYork, DateTime.utc(2026, 11, 1, 5, 59)), -4);
      expect(off(newYork, DateTime.utc(2026, 11, 1, 6)), -5);
    });

    test('Beirut, Cairo and Riyadh', () {
      expect(off(beirut, DateTime.utc(2026, 1, 1, 12)), 2);
      expect(off(beirut, DateTime.utc(2026, 7, 1, 12)), 3);
      expect(off(cairo, DateTime.utc(2026, 12, 1, 12)), 2);
      expect(off(cairo, DateTime.utc(2026, 7, 1, 12)), 3);
      expect(off(riyadh, DateTime.utc(2026, 1, 1, 12)), 3);
      expect(off(riyadh, DateTime.utc(2026, 7, 1, 12)), 3);
    });

    test('Morocco drops to UTC+0 from the Sunday before Ramadan to the Sunday after Eid', () {
      // Matches the published switches: 2025-02-23 → 2025-04-06 and
      // 2026-02-15 → 2026-03-22, both at 02:00 UTC.
      expect(off(rabat, DateTime.utc(2025, 2, 23, 1, 59)), 1);
      expect(off(rabat, DateTime.utc(2025, 2, 23, 2)), 0);
      expect(off(rabat, DateTime.utc(2025, 4, 6, 1, 59)), 0);
      expect(off(rabat, DateTime.utc(2025, 4, 6, 2)), 1);
      expect(off(rabat, DateTime.utc(2026, 2, 15, 1, 59)), 1);
      expect(off(rabat, DateTime.utc(2026, 2, 15, 2)), 0);
      expect(off(rabat, DateTime.utc(2026, 3, 1, 12)), 0);
      expect(off(rabat, DateTime.utc(2026, 3, 22, 1, 59)), 0);
      expect(off(rabat, DateTime.utc(2026, 3, 22, 2)), 1);
      expect(off(rabat, DateTime.utc(2026, 7, 1, 12)), 1);
    });

    test('Southern-hemisphere zones from IANA ids', () {
      const sydney = LocationModel(
        country: 'Australia',
        city: 'Sydney',
        latitude: -33.87,
        longitude: 151.21,
        utcOffset: 10,
        methodName: 'MWL',
        timeZoneId: 'Australia/Sydney',
      );
      expect(off(sydney, DateTime.utc(2026, 1, 15, 12)), 11);
      expect(off(sydney, DateTime.utc(2026, 7, 15, 12)), 10);
      expect(
        TimeZoneRules.scheduleForTimeZoneId('Australia/Brisbane'),
        DstSchedule.none,
      );
      expect(
        TimeZoneRules.scheduleForTimeZoneId('America/Phoenix'),
        DstSchedule.none,
      );
      expect(
        TimeZoneRules.scheduleForTimeZoneId('Europe/Istanbul'),
        DstSchedule.none,
      );
      expect(
        TimeZoneRules.scheduleForTimeZoneId('Europe/Paris'),
        DstSchedule.europe,
      );
    });

    test('observed offsets are converted to base offsets', () {
      expect(
        TimeZoneRules.baseOffsetFromObserved(
          1,
          DstSchedule.europe,
          now: DateTime.utc(2026, 7, 1),
        ),
        0,
      );
      expect(
        TimeZoneRules.baseOffsetFromObserved(
          0,
          DstSchedule.europe,
          now: DateTime.utc(2026, 1, 1),
        ),
        0,
      );
      expect(
        TimeZoneRules.baseOffsetFromObserved(
          -4,
          DstSchedule.northAmerica,
          now: DateTime.utc(2026, 7, 1),
        ),
        -5,
      );
      expect(
        TimeZoneRules.baseOffsetFromObserved(0, DstSchedule.morocco),
        1,
      );
      expect(TimeZoneRules.baseOffsetFromObserved(3, DstSchedule.none), 3);
    });

    test('London prayer times and alarm instants use BST in summer', () {
      final summer = PrayerTimesService.getTodayPrayerTimes(
        location: london,
        date: DateTime(2026, 7, 1, 10),
      );
      final winter = PrayerTimesService.getTodayPrayerTimes(
        location: london,
        date: DateTime(2026, 1, 15, 10),
      );
      expect(summer.firstWhere((p) => p.nameEnglish == 'Dhuhr').time.hour, 13);
      expect(winter.firstWhere((p) => p.nameEnglish == 'Dhuhr').time.hour, 12);

      expect(
        PrayerTimesService.toDeviceLocalTime(london, DateTime(2026, 7, 1, 13)),
        DateTime.utc(2026, 7, 1, 12).toLocal(),
      );
      expect(
        PrayerTimesService.nowInLocation(
          london,
          now: DateTime.utc(2026, 7, 1, 12),
        ),
        DateTime(2026, 7, 1, 13),
      );
    });

    test('network detection keeps the IANA zone and stores the base offset', () async {
      final observed = TimeZoneRules.offsetAtUtc(
        const LocationModel(
          country: 'United Kingdom',
          city: 'London',
          latitude: 51.5,
          longitude: -0.12,
          utcOffset: 0,
          methodName: 'x',
          timeZoneId: 'Europe/London',
        ),
        DateTime.now(),
      );
      final mockClient = MockClient((_) async {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'city': 'London',
            'country_name': 'United Kingdom',
            'country_code': 'GB',
            'latitude': 51.5,
            'longitude': -0.12,
            'utc_offset': observed == 1 ? '+0100' : '+0000',
            'timezone': 'Europe/London',
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final detected =
          await PrayerTimesService.detectLocationFromNetwork(client: mockClient);
      expect(detected, isNotNull);
      expect(detected!.timeZoneId, 'Europe/London');
      expect(detected.utcOffset, 0);
    });

    test('saved locations keep their zone; pre-3.2 saves are read as before', () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({
        'custom_prayer_location_v1': jsonEncode({
          'country': 'Saudi Arabia',
          'city': 'Riyadh',
          'latitude': 24.7,
          'longitude': 46.7,
          'utcOffset': 3.0,
          'methodName': 'x',
        }),
      });
      final storage = await StorageService.getInstance();
      expect(storage.getCustomLocation()?.utcOffset, 3.0);

      await storage.saveCustomLocation(const LocationModel(
        country: 'United Kingdom',
        city: 'London',
        latitude: 51.5,
        longitude: -0.12,
        utcOffset: 0,
        methodName: 'x',
        timeZoneId: 'Europe/London',
      ));
      final loaded = storage.getCustomLocation()!;
      expect(loaded.timeZoneId, 'Europe/London');
      expect(loaded.utcOffset, 0);
      expect(storage.prayerLocationConfirmed, isTrue);
    });
  });

  group('#1 30-day alarm plan', () {
    List<DayPrayerTimes> offlineDays(LocationModel loc, DateTime first, int n) {
      return List.generate(n, (i) {
        final date = DateTime(first.year, first.month, first.day + i);
        return DayPrayerTimes(
          cityDate: date,
          items: PrayerTimesService.getTodayPrayerTimes(location: loc, date: date),
          fromApi: false,
        );
      });
    }

    test('schedules every prayer, Qiyam and fasting reminder for 30 days', () {
      final first = DateTime(2026, 12, 5);
      final days = offlineDays(cairo, first, 30);
      // 1 PM in Cairo: Fajr and Dhuhr of day 0 have passed.
      final now = PrayerTimesService.toDeviceLocalTime(
        cairo,
        DateTime(2026, 12, 5, 13),
      );
      final alarms = SystemNotificationService.planAlarms(
        loc: cairo,
        days: days,
        yesterday: PrayerTimesService.getTodayPrayerTimes(
          location: cairo,
          date: DateTime(2026, 12, 4),
        ),
        now: now,
        includePrayers: true,
        includeQiyam: true,
        includeFasting: true,
      );

      List<ScheduledAlarm> ofKind(String k) =>
          alarms.where((a) => a.kind == k).toList();

      expect(ofKind(ScheduledAlarm.kindPrayer).length, 3 + 29 * 5);
      expect(ofKind(ScheduledAlarm.kindQiyam).length, 29);
      final expectedFasting = List.generate(30, (d) {
        final tomorrow = DateTime(2026, 12, 5 + d + 1);
        return tomorrow.weekday == DateTime.monday ||
            tomorrow.weekday == DateTime.thursday;
      }).where((x) => x).length;
      expect(ofKind(ScheduledAlarm.kindFasting).length, expectedFasting);
      expect(ofKind(ScheduledAlarm.kindRefresh).length, 1);

      expect(alarms.map((a) => a.id).toSet().length, alarms.length);
      expect(alarms.every((a) => a.triggerAt.isAfter(now)), isTrue);
      for (int i = 1; i < alarms.length; i++) {
        expect(alarms[i].triggerAt.isBefore(alarms[i - 1].triggerAt), isFalse);
      }
      // The last alarms are weeks away, not just today/tomorrow.
      expect(
        alarms.last.triggerAt.difference(now).inDays,
        greaterThanOrEqualTo(28),
      );

      // Qiyam falls between that evening's Maghrib and the next Fajr.
      final firstQiyam = ofKind(ScheduledAlarm.kindQiyam).first;
      final maghrib = PrayerTimesService.toDeviceLocalTime(
        cairo,
        days[0].items.firstWhere((p) => p.nameEnglish == 'Maghrib').time,
      );
      final nextFajr = PrayerTimesService.toDeviceLocalTime(
        cairo,
        days[1].items.firstWhere((p) => p.nameEnglish == 'Fajr').time,
      );
      expect(firstQiyam.triggerAt.isAfter(maghrib), isTrue);
      expect(firstQiyam.triggerAt.isBefore(nextFajr), isTrue);
    });

    test('only enabled reminder kinds are planned', () {
      final days = offlineDays(cairo, DateTime(2026, 12, 5), 30);
      final alarms = SystemNotificationService.planAlarms(
        loc: cairo,
        days: days,
        now: PrayerTimesService.toDeviceLocalTime(cairo, DateTime(2026, 12, 5)),
        includePrayers: false,
        includeQiyam: true,
        includeFasting: false,
      );
      expect(alarms.every((a) => a.kind == ScheduledAlarm.kindQiyam), isTrue);
    });

    test('fetches a month per request from the Aladhan calendar and caches it', () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      final requested = <String>[];
      String two(int v) => v.toString().padLeft(2, '0');
      final client = MockClient((request) async {
        requested.add(request.url.path);
        final parts = request.url.pathSegments;
        final year = int.parse(parts[parts.length - 2]);
        final month = int.parse(parts.last);
        final daysInMonth = DateTime(year, month + 1, 0).day;
        final data = [
          for (int d = 1; d <= daysInMonth; d++)
            {
              'timings': {
                'Fajr': '05:0${d % 10} (EET)',
                'Sunrise': '06:30 (EET)',
                'Dhuhr': '11:45 (EET)',
                'Asr': '14:40 (EET)',
                'Maghrib': '17:00 (EET)',
                'Isha': '18:20 (EET)',
              },
              'date': {
                'gregorian': {'date': '${two(d)}-${two(month)}-$year'},
                'hijri': {
                  'day': '1',
                  'month': {'ar': 'رجب'},
                  'year': '1448',
                },
              },
            },
        ];
        return http.Response.bytes(
          utf8.encode(jsonEncode({'code': 200, 'data': data})),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final days = await PrayerTimesService.getPrayerTimesForDays(
        cairo,
        firstCityDate: DateTime(2026, 12, 20),
        dayCount: 20,
        hanafiAsrOverride: false,
        client: client,
      );
      expect(requested.length, 2); // December and January
      expect(days.length, 20);
      expect(days.every((d) => d.fromApi), isTrue);
      final fajr0 = days.first.items.firstWhere((p) => p.nameEnglish == 'Fajr');
      expect(fajr0.time, DateTime(2026, 12, 20, 5, 0));
      expect(days.last.cityDate, DateTime(2027, 1, 8));

      // Second call is served from the cache.
      final offline = MockClient((_) async => throw http.ClientException('offline'));
      final again = await PrayerTimesService.getPrayerTimesForDays(
        cairo,
        firstCityDate: DateTime(2026, 12, 20),
        dayCount: 20,
        hanafiAsrOverride: false,
        client: offline,
      );
      expect(again.every((d) => d.fromApi), isTrue);
    });

    test('falls back to the offline engine when the API is unreachable', () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      final offline = MockClient((_) async => throw http.ClientException('offline'));
      final days = await PrayerTimesService.getPrayerTimesForDays(
        riyadh,
        firstCityDate: DateTime(2027, 3, 1),
        dayCount: 5,
        hanafiAsrOverride: false,
        client: offline,
      );
      expect(days.length, 5);
      expect(days.every((d) => !d.fromApi && d.items.length == 6), isTrue);
    });
  });

  group('#4 Khatmah only advances on in-order reading', () {
    Future<StorageService> withPlan(int currentPage) async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.getInstance();
      await storage.saveKhatmahPlan(KhatmahPlan(
        isActive: true,
        title: 'ختمة',
        startDate: DateTime(2026, 12, 1),
        targetDays: 30,
        startPage: 1,
        currentPage: currentPage,
      ));
      return storage;
    }

    test('jumping to the last page does not complete the plan', () async {
      final storage = await withPlan(10);
      await storage.markQuranPageRead(604);
      expect(await storage.creditKhatmahPageRead(604), isFalse);
      final plan = storage.getKhatmahPlan()!;
      expect(plan.currentPage, 10);
      expect(plan.isCompleted, isFalse);
    });

    test('reading the plan\'s page moves it on, and page 604 completes it', () async {
      final storage = await withPlan(603);
      expect(await storage.creditKhatmahPageRead(603), isTrue);
      expect(storage.getKhatmahPlan()!.currentPage, 604);
      expect(await storage.creditKhatmahPageRead(604), isTrue);
      expect(storage.getKhatmahPlan()!.isCompleted, isTrue);
    });

    test('the user can correct the current page', () async {
      final storage = await withPlan(604);
      await storage.saveKhatmahPlan(
        storage.getKhatmahPlan()!.copyWith(isCompleted: true),
      );
      await storage.setKhatmahCurrentPage(300);
      final plan = storage.getKhatmahPlan()!;
      expect(plan.currentPage, 300);
      expect(plan.isCompleted, isFalse);
    });
  });

  group('#6 First-run location step', () {
    testWidgets('a fresh install asks for the location before using Cairo',
        (tester) async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({'auto_check_updates': false});

      await tester.pumpWidget(const SakeenahApp(initialIsDark: false));
      await tester.pumpAndSettle();

      expect(find.text('أين تقيم؟'), findsOneWidget);
      expect(find.text('تحديد موقعي تلقائياً'), findsOneWidget);
      expect(find.text('اختيار المدينة من القائمة'), findsOneWidget);

      await tester.tap(find.textContaining('الإبقاء على'));
      await tester.pumpAndSettle();

      expect(find.text('أين تقيم؟'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('prayer_location_confirmed_v1'), isTrue);
    });

    test('existing installs that picked a city are not asked again', () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({'prayer_country': 'الأردن'});
      final storage = await StorageService.getInstance();
      expect(storage.prayerLocationConfirmed, isTrue);
    });
  });

  group('#7 Qibla compass', () {
    testWidgets('without a compass sensor the dial is labelled as a fixed diagram',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: SingleChildScrollView(child: QiblaCompassCard(location: cairo)),
          ),
        ),
      ));
      await tester.pump();
      expect(find.textContaining('البوصلة الحية غير متاحة'), findsOneWidget);
      expect(find.byType(Slider), findsNothing);
    });
  });
}
