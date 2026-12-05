import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sakeenah/core/services/audio_cache_helper.dart';
import 'package:sakeenah/core/services/notification_models.dart';
import 'package:sakeenah/core/services/prayer_times_service.dart';
import 'package:sakeenah/core/services/quran_15_lines_service.dart';
import 'package:sakeenah/core/services/storage_service.dart';
import 'package:sakeenah/core/services/system_notification_service.dart';
import 'package:sakeenah/core/utils/arabic_numbers.dart';
import 'package:sakeenah/core/utils/surah_audio_sync.dart';
import 'package:sakeenah/data/athkar_data.dart';
import 'package:sakeenah/data/daily_ayat.dart';
import 'package:sakeenah/models/khatmah_plan.dart';
import 'package:sakeenah/screens/athkar/athkar_reader_screen.dart';
import 'package:sakeenah/screens/masbaha/masbaha_screen.dart';

PrayerTimeItem _p(String en, DateTime t) =>
    PrayerTimeItem(nameArabic: en, nameEnglish: en, time: t);

/// Fajr 04:00, Sunrise 05:30, Dhuhr 12:00, Asr 15:30, Maghrib 18:30,
/// Isha 20:00 on [d].
List<PrayerTimeItem> _day(DateTime d, {int fajrMinute = 0}) => [
      _p('Fajr', DateTime(d.year, d.month, d.day, 4, fajrMinute)),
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('#23 next prayer after Isha is tomorrow\'s Fajr', () {
    final today = DateTime(2026, 12, 5);

    test('no prayer of the day is marked once Isha has passed', () {
      final marked = PrayerTimesService.markNextPrayer(
        _day(today),
        referenceTime: DateTime(2026, 12, 5, 21),
      );
      expect(marked.where((p) => p.isNext), isEmpty);
    });

    test('the next prayer uses tomorrow\'s real Fajr time', () {
      final next = PrayerTimesService.upcomingPrayer(
        _day(today),
        DateTime(2026, 12, 5, 21),
        tomorrow: _day(DateTime(2026, 12, 6), fajrMinute: 2),
      )!;
      expect(next.nameEnglish, 'Fajr');
      expect(next.time, DateTime(2026, 12, 6, 4, 2));
      expect(
        PrayerTimesService.isOnLaterDay(next, DateTime(2026, 12, 5, 21)),
        isTrue,
      );
    });

    test('without tomorrow\'s times, today\'s Fajr moves a day ahead', () {
      final next = PrayerTimesService.upcomingPrayer(
        _day(today),
        DateTime(2026, 12, 5, 23, 59),
      )!;
      expect(next.time, DateTime(2026, 12, 6, 4));
    });

    test('during the day the next prayer is unchanged', () {
      final next = PrayerTimesService.upcomingPrayer(
        _day(today),
        DateTime(2026, 12, 5, 13),
      )!;
      expect(next.nameEnglish, 'Asr');
      expect(next.isNext, isTrue);
    });
  });

  group('#26 Hijri offset and Maghrib', () {
    setUp(PrayerTimesService.debugClearApiHijri);
    tearDown(PrayerTimesService.debugClearApiHijri);

    test('each offset step moves the API date by exactly one day', () {
      PrayerTimesService.debugSetApiHijri(
        DateTime(2026, 12, 5),
        day: 15,
        monthAr: 'جمادى الآخرة',
        year: 1448,
      );
      final noon = DateTime(2026, 12, 5, 12);
      expect(PrayerTimesService.hijriDateLabel(noon), '15 جمادى الآخرة 1448 هـ');
      expect(
        PrayerTimesService.hijriDateLabel(noon, offsetDays: 1),
        '16 جمادى الآخرة 1448 هـ',
      );
      expect(
        PrayerTimesService.hijriDateLabel(noon, offsetDays: -1),
        '14 جمادى الآخرة 1448 هـ',
      );
      expect(
        PrayerTimesService.hijriDateLabel(noon, offsetDays: 2),
        '17 جمادى الآخرة 1448 هـ',
      );
    });

    test('a known API date for the shifted day is used as is', () {
      PrayerTimesService.debugSetApiHijri(
        DateTime(2026, 12, 5),
        day: 29,
        monthAr: 'جمادى الآخرة',
        year: 1448,
      );
      PrayerTimesService.debugSetApiHijri(
        DateTime(2026, 12, 6),
        day: 1,
        monthAr: 'رجب',
        year: 1448,
      );
      expect(
        PrayerTimesService.hijriDateLabel(
          DateTime(2026, 12, 5, 12),
          offsetDays: 1,
        ),
        '1 رجب 1448 هـ',
      );
    });

    test('past a month end with no API date it falls back to the tabular date',
        () {
      PrayerTimesService.debugSetApiHijri(
        DateTime(2026, 12, 5),
        day: 29,
        monthAr: 'جمادى الآخرة',
        year: 1448,
      );
      expect(
        PrayerTimesService.hijriDateLabel(
          DateTime(2026, 12, 5, 12),
          offsetDays: 1,
        ),
        PrayerTimesService.getApproximateHijriDate(DateTime(2026, 12, 6)),
      );
    });

    test('after Maghrib the next Hijri day is shown', () {
      PrayerTimesService.debugSetApiHijri(
        DateTime(2026, 12, 5),
        day: 15,
        monthAr: 'جمادى الآخرة',
        year: 1448,
      );
      final prayers = _day(DateTime(2026, 12, 5));
      expect(
        PrayerTimesService.hijriDateLabel(
          DateTime(2026, 12, 5, 18, 0),
          todayPrayers: prayers,
        ),
        '15 جمادى الآخرة 1448 هـ',
      );
      expect(
        PrayerTimesService.hijriDateLabel(
          DateTime(2026, 12, 5, 18, 30),
          todayPrayers: prayers,
        ),
        '16 جمادى الآخرة 1448 هـ',
      );
    });
  });

  group('#27 one Arabic time format', () {
    test('formattedTime uses Arabic digits and ص/م', () {
      expect(_p('Fajr', DateTime(2026, 12, 5, 5, 7)).formattedTime, '٠٥:٠٧ ص');
      expect(_p('Asr', DateTime(2026, 12, 5, 13, 30)).formattedTime, '٠١:٣٠ م');
      expect(_p('Isha', DateTime(2026, 12, 5, 0, 15)).formattedTime, '١٢:١٥ ص');
      expect(_p('Dhuhr', DateTime(2026, 12, 5, 12, 0)).formattedTime, '١٢:٠٠ م');
    });
  });

  group('#22 offline estimate is flagged', () {
    test('times calculated without the API are marked as an estimate', () async {
      await _freshStorage();
      // Unique coordinates so no earlier cache entry is reused. The test
      // binding answers every HTTP request with 400, as when offline.
      final loc = PrayerTimesService.buildLocationFromCoordinates(
        country: 'Test',
        city: 'Offline',
        countryCode: 'ZZ',
        latitude: 12.3456,
        longitude: 65.4321,
        utcOffset: 4,
      );
      final times = await PrayerTimesService.fetchPrayerTimesWithFallback(
        loc,
        hanafiAsrOverride: false,
      );
      expect(times, hasLength(6));
      expect(
        PrayerTimesService.isTodayOfflineEstimate(loc, hanafiAsr: false),
        isTrue,
      );
    });
  });

  group('#28 dhikr notifications are separate and off by default', () {
    test('the banner switch alone sends no notifications', () async {
      final storage = await _freshStorage();
      expect(storage.floatingAthkarEnabled, isTrue);
      expect(storage.athkarNotificationsEnabled, isFalse);
      expect(storage.athkarNotificationIntervalMinutes, 60);
      await storage.setSystemNotificationsEnabled(true);
      await storage.setPrayerNotificationsEnabled(false);

      final sent = <String>[];
      Future<bool> dispatcher(String title, String body, int id) async {
        sent.add(title);
        return true;
      }

      final t0 = DateTime(2026, 12, 5, 10);
      for (final minutes in [0, 90, 400]) {
        await SystemNotificationService.instance.checkAndDispatchDueNotifications(
          nowOverride: t0.add(Duration(minutes: minutes)),
          dispatcher: dispatcher,
          prayersOverride: _day(DateTime(2026, 12, 5)),
        );
      }
      expect(sent, isEmpty);
    });
  });

  group('#33 search accepts Arabic-Indic digits', () {
    test('normalizeArabic turns ٠-٩ and ۰-۹ into 0-9', () {
      expect(ArabicUtils.normalizeArabic('١٨'), '18');
      expect(ArabicUtils.normalizeArabic('۱۱۴'), '114');
      expect(ArabicUtils.normalizeArabic('سورة ٢'), 'سوره 2');
    });
  });

  group('#35 incomplete downloads are rejected', () {
    test('a file shorter than its Content-Length is not complete', () {
      expect(
        AudioCacheHelper.isCompleteDownload(received: 500000, expected: 900000),
        isFalse,
      );
      expect(
        AudioCacheHelper.isCompleteDownload(received: 900000, expected: 900000),
        isTrue,
      );
      // No Content-Length: only the minimum size applies.
      expect(
        AudioCacheHelper.isCompleteDownload(received: 900000, expected: 0),
        isTrue,
      );
      expect(
        AudioCacheHelper.isCompleteDownload(received: 1000, expected: 0),
        isFalse,
      );
    });
  });

  group('#29 #39 Quran data helpers', () {
    test('mujawwad page sync follows the text, not the page range', () async {
      await Quran15LinesService.instance.init();
      final plan = SurahAudioSyncPlan.build(2);
      expect(plan.pageAt(0), 2);
      // Al-Baqarah ends on page 49 (Aal-Imran starts on 50); the old linear
      // estimate reached page 50 at the end of the recording.
      expect(plan.pageAt(1), 49);
      var previous = 0;
      for (int i = 0; i <= 100; i++) {
        final page = plan.pageAt(i / 100);
        expect(page, greaterThanOrEqualTo(previous));
        expect(page, inInclusiveRange(2, 49));
        previous = page;
      }
      expect(
        estimatePageForSurahProgress(2, 0.5, plan: plan),
        plan.pageAt(0.5),
      );
    });

    test('the ayah of the day changes daily and comes from the mushaf data',
        () async {
      await Quran15LinesService.instance.init();
      final a = DailyAyat.referenceFor(DateTime(2026, 12, 5, 8));
      final b = DailyAyat.referenceFor(DateTime(2026, 12, 5, 23));
      final c = DailyAyat.referenceFor(DateTime(2026, 12, 6, 8));
      expect(a, b);
      expect(a, isNot(c));

      for (int d = 0; d < DailyAyat.references.length; d++) {
        final date = DateTime(2026, 1, 1 + d);
        final ref = DailyAyat.referenceFor(date);
        final ayah = DailyAyat.ayahFor(date);
        expect(ayah.surahNumber, ref.surah);
        expect(ayah.numberInSurah, ref.ayah);
        expect(ayah.text.trim(), isNotEmpty);
      }
    });
  });

  group('#38 starting a new khatmah resets everything', () {
    test('bookmark, continue-reading page and plan restart', () async {
      final storage = await _freshStorage();
      await storage.saveBookmark(surah: 5, ayah: 10, page: 110);
      await storage.setLastReadPage(200);
      await storage.saveKhatmahPlan(KhatmahPlan(
        isActive: true,
        title: 'ختمة',
        startDate: DateTime(2026, 10, 1),
        targetDays: 30,
        startPage: 50,
        currentPage: 300,
      ));

      final now = DateTime(2026, 12, 5, 9);
      await storage.restartKhatmahFromBeginning(now: now);

      expect(storage.bookmarkSurah, 1);
      expect(storage.bookmarkAyah, 1);
      expect(storage.lastReadPage, 1);
      final plan = storage.getKhatmahPlan()!;
      expect(plan.currentPage, 1);
      expect(plan.startPage, 1);
      expect(plan.isCompleted, isFalse);
      expect(plan.targetDays, 30);
      expect(plan.startDate, now);
    });
  });

  group('#40 a closed update banner stays closed for that version', () {
    test('the dismissed version is remembered', () async {
      final storage = await _freshStorage();
      expect(storage.dismissedUpdateBannerVersion, isNull);
      await storage.setDismissedUpdateBannerVersion('3.2.0');
      StorageService.resetForTests();
      final reopened = await StorageService.getInstance();
      expect(reopened.dismissedUpdateBannerVersion, '3.2.0');
    });
  });

  group('#44 iOS pending-notification limit', () {
    test('the plan is cut to the earliest reminders plus an "open the app" one',
        () {
      final start = DateTime(2026, 12, 5, 6);
      final alarms = [
        for (int i = 0; i < 100; i++)
          ScheduledAlarm(
            id: 2010 + i,
            notifyId: 400,
            title: 'أذان',
            body: '',
            triggerAt: start.add(Duration(hours: 5 * i)),
            kind: ScheduledAlarm.kindPrayer,
          ),
      ];
      final capped = capPendingAlarms(alarms, 63);
      expect(capped, hasLength(63));
      final refresh =
          capped.where((a) => a.kind == ScheduledAlarm.kindRefresh).toList();
      expect(refresh, hasLength(1));
      expect(refresh.single.id, 2999);
      final prayers =
          capped.where((a) => a.kind == ScheduledAlarm.kindPrayer).toList();
      expect(prayers.map((a) => a.id), [for (int i = 0; i < 62; i++) 2010 + i]);
      // Sorted, and the reminder comes before the plan runs out.
      for (int i = 1; i < capped.length; i++) {
        expect(capped[i].triggerAt.isBefore(capped[i - 1].triggerAt), isFalse);
      }
      expect(refresh.single.triggerAt.isBefore(prayers.last.triggerAt), isTrue);

      expect(capPendingAlarms(alarms.take(10).toList(), 63), hasLength(10));
    });
  });

  group('#31 masbaha: undo a tap and undo a reset', () {
    testWidgets('−1 takes back a tap; a reset can be undone', (tester) async {
      final storage = await _freshStorage({'masbaha_vibration': false});
      await tester.pumpWidget(const MaterialApp(home: MasbahaScreen()));
      await tester.pumpAndSettle();

      for (int i = 0; i < 3; i++) {
        await tester.tap(find.text('انقر للتسبيح'));
        await tester.pumpAndSettle();
      }
      expect(storage.masbahaCurrentCounter, 3);
      expect(storage.dailyTasbihCount, 3);

      await tester.tap(find.byKey(const ValueKey('masbaha_undo_tap')));
      await tester.pumpAndSettle();
      expect(storage.masbahaCurrentCounter, 2);
      expect(storage.dailyTasbihCount, 2);
      expect(storage.totalTasbihCount, 2);

      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pumpAndSettle();
      expect(storage.masbahaCurrentCounter, 0);
      expect(find.text('تراجع'), findsOneWidget);

      await tester.tap(find.text('تراجع'));
      await tester.pumpAndSettle();
      expect(storage.masbahaCurrentCounter, 2);
    });
  });

  group('#32 athkar: −1 per dhikr and a confirmed reset', () {
    testWidgets('a mistaken tap can be taken back', (tester) async {
      final storage = await _freshStorage();
      final first = AthkarData.foodAthkar.first;
      await tester.pumpWidget(MaterialApp(
        home: AthkarReaderScreen(
          title: 'أذكار الطعام والشراب',
          athkarList: AthkarData.foodAthkar,
          categoryKey: 'food',
        ),
      ));
      await tester.pumpAndSettle();

      final minus = find.byKey(ValueKey('dhikr_minus_${first.id}'));
      expect(minus, findsNothing);
      await tester.tap(find.text(first.text));
      await tester.pumpAndSettle();
      expect(storage.getAthkarProgress('food')[first.id], 1);

      // Completed (target 1), yet the count can still be taken back.
      expect(minus, findsOneWidget);
      await tester.tap(minus);
      await tester.pumpAndSettle();
      expect(storage.getAthkarProgress('food')[first.id], 0);
      expect(minus, findsNothing);

      // "Reset all" asks first; cancelling keeps the counts.
      await tester.tap(find.text(first.text));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pumpAndSettle();
      expect(find.text('تصفير كل العدادات؟'), findsOneWidget);
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(storage.getAthkarProgress('food')[first.id], 1);

      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm_reset_athkar')));
      await tester.pumpAndSettle();
      expect(storage.getAthkarProgress('food')[first.id], 0);
    });
  });

  group('#42 more athkar categories', () {
    test('new categories have unique ids and sources', () {
      final lists = [
        AthkarData.homeAndMosqueAthkar,
        AthkarData.foodAthkar,
        AthkarData.travelAthkar,
        AthkarData.distressAthkar,
        AthkarData.miscAthkar,
      ];
      final ids = <String>{
        ...AthkarData.morningAthkar.map((d) => d.id),
        ...AthkarData.eveningAthkar.map((d) => d.id),
        ...AthkarData.afterPrayerAthkar.map((d) => d.id),
        ...AthkarData.sleepAthkar.map((d) => d.id),
      };
      for (final list in lists) {
        expect(list, isNotEmpty);
        for (final d in list) {
          expect(ids.add(d.id), isTrue, reason: 'duplicate id ${d.id}');
          expect(d.text.trim(), isNotEmpty);
          expect(d.source.trim(), isNotEmpty);
          expect(d.targetCount, greaterThan(0));
        }
      }
    });
  });
}
