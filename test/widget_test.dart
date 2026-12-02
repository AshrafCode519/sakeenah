import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sakeenah/main.dart';
import 'package:sakeenah/core/utils/arabic_numbers.dart';
import 'package:sakeenah/core/services/quran_15_lines_service.dart';
import 'package:sakeenah/core/services/prayer_times_service.dart';
import 'package:sakeenah/core/services/storage_service.dart';
import 'package:sakeenah/core/services/system_notification_service.dart';
import 'package:sakeenah/core/services/update_service.dart';
import 'package:sakeenah/core/services/platform_updater.dart';
import 'package:sakeenah/data/locations_data.dart';
import 'package:sakeenah/models/app_update_info.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Sakeenah App smoke test', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const SakeenahApp(initialIsDark: false));
    await tester.pumpAndSettle();
    expect(find.text('سَكِينة'), findsOneWidget);
  });

  group('ArabicUtils', () {
    test('normalizes diacritics and alef/ta-marbuta forms for search', () {
      expect(ArabicUtils.normalizeArabic('البَقَرَة'), 'البقره');
      expect(ArabicUtils.normalizeArabic('آل عِمْرَان'), 'ال عمران');
      expect(ArabicUtils.normalizeArabic('الأَعْلَى'), 'الاعلي');
    });

    test('converts digits to and from Eastern Arabic numerals', () {
      expect(ArabicUtils.toArabicDigits(255), '٢٥٥');
      expect(ArabicUtils.fromArabicDigits('٢٥٥'), 255);
    });
  });

  group('Quran15LinesService', () {
    test('maps Juz and Hizb boundaries accurately', () {
      expect(Quran15LinesService.getJuzForPage(1), 1);
      expect(Quran15LinesService.getJuzForPage(21), 1);
      expect(Quran15LinesService.getJuzForPage(22), 2);
      expect(Quran15LinesService.getJuzForPage(121), 7);
      expect(Quran15LinesService.getJuzForPage(201), 11);
      expect(Quran15LinesService.getJuzForPage(582), 30);
      expect(Quran15LinesService.getHizbForPage(1), 1);
      expect(Quran15LinesService.getHizbForPage(604), 60);
    });

    test('parses all 114 surah headers and multi-surah pages accurately', () async {
      await Quran15LinesService.instance.init();

      final p604 = Quran15LinesService.instance.parsePage(604);
      final headers604 = p604
          .where((l) => l.type == MushafLineType.surahHeader)
          .map((l) => l.surah?.number)
          .toList();
      expect(headers604, [112, 113, 114]);

      final p207 = Quran15LinesService.instance.parsePage(207);
      expect(p207.last.type, MushafLineType.surahHeader);
      expect(p207.last.surah?.number, 10);

      final p208 = Quran15LinesService.instance.parsePage(208);
      expect(p208.first.type, MushafLineType.basmalah);
      expect(p208.first.surah?.number, 10);

      final p187 = Quran15LinesService.instance.parsePage(187);
      expect(p187.first.type, MushafLineType.surahHeader);
      expect(p187.first.surah?.number, 9);
      expect(p187.where((l) => l.type == MushafLineType.basmalah), isEmpty);

      final ayahsBaqarah = Quran15LinesService.instance.getSurahAyahsOffline(2);
      expect(ayahsBaqarah.length, 286);
      expect(
        Quran15LinesService.instance.getFullAyahText(114, 6),
        isNotEmpty,
      );
    });
  });

  group('PrayerTimesService & LocationsData', () {
    test('computes valid ordered prayer times for Cairo in winter', () {
      final cairo = LocationsData.getLocation('مصر', 'القاهرة', 'محافظة القاهرة');
      final times = PrayerTimesService.getTodayPrayerTimes(
        location: cairo,
        date: DateTime(2026, 12, 2, 10, 0),
      );
      expect(times.length, 6);
      for (int i = 0; i < times.length - 1; i++) {
        expect(times[i].time.isBefore(times[i + 1].time), isTrue);
      }
      // Cairo Dhuhr in early December is around 11:44 AM (between 11:30 and 12:00)
      final dhuhr = times[2].time;
      expect(dhuhr.hour, 11);
      expect(dhuhr.minute, inInclusiveRange(30, 59));
    });

    test('computes Kuwaiti Hijri date and Qibla bearing accurately', () {
      final hijri = PrayerTimesService.getApproximateHijriDate(DateTime(2026, 12, 2));
      expect(hijri, contains('1448 هـ'));
      expect(hijri, contains('جمادى'));

      final cairo = LocationsData.allLocations.first;
      final qibla = PrayerTimesService.getQiblaAngleDegrees(cairo);
      expect(qibla, inInclusiveRange(130.0, 142.0));
    });

    test('resolves shared governorate cities accurately', () {
      final khobar = LocationsData.getLocation('السعودية', 'الخبر', 'المنطقة الشرقية');
      expect(khobar.city, 'الخبر');

      final omdurman = LocationsData.getLocation('السودان', 'أم درمان', 'ولاية الخرطوم');
      expect(omdurman.city, 'أم درمان');
    });
  });

  group('StorageService', () {
    test('deduplicates daily Quran pages and persists reciter', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.getInstance();
      await storage.markQuranPageRead(1);
      await storage.markQuranPageRead(1);
      await storage.markQuranPageRead(2);
      expect(storage.dailyQuranPages, 2);

      await storage.setSelectedReciter('ar.husary');
      expect(storage.selectedReciter, 'ar.husary');
    });
  });

  group('UpdateService', () {
    test('compares semantic versions numerically', () {
      expect(UpdateService.normalizeVersion('v1.2.3+4'), '1.2.3');
      expect(UpdateService.normalizeVersion('V2.0.1-beta'), '2.0.1');
      expect(UpdateService.compareVersions('1.10.0', '1.2.0'), greaterThan(0));
      expect(UpdateService.compareVersions('1.0.0+2', '1.0.0'), 0);
      expect(UpdateService.isNewerVersion('v1.0.1', localVersion: '1.0.0'), isTrue);
      expect(UpdateService.isNewerVersion('v1.0.0', localVersion: '1.0.0'), isFalse);
    });

    test('parses GitHub release JSON, picks platform asset, and caches result', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.getInstance();

      final mockClient = MockClient((request) async {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'tag_name': 'v1.2.0',
              'name': 'الإصدار 1.2.0',
              'body': '- إضافة نظام التحديثات التلقائي\n- تحسين المصحف',
              'html_url': 'https://github.com/AshrafCode519/sakeenah/releases/tag/v1.2.0',
              'published_at': '2026-12-01T10:00:00Z',
              'assets': [
                {
                  'name': 'sakeenah_1.2.0_amd64.deb',
                  'browser_download_url': 'https://example.com/sakeenah.deb',
                  'size': 25 * 1024 * 1024,
                },
                {
                  'name': 'sakeenah-linux-x64.tar.gz',
                  'browser_download_url': 'https://example.com/sakeenah.tar.gz',
                  'size': 24 * 1024 * 1024,
                },
                {
                  'name': 'sakeenah-windows-setup.exe',
                  'browser_download_url': 'https://example.com/sakeenah.exe',
                  'size': 20 * 1024 * 1024,
                },
                {
                  'name': 'sakeenah-macos.dmg',
                  'browser_download_url': 'https://example.com/sakeenah.dmg',
                  'size': 22 * 1024 * 1024,
                },
                {
                  'name': 'sakeenah-android.apk',
                  'browser_download_url': 'https://example.com/sakeenah.apk',
                  'size': 18 * 1024 * 1024,
                },
              ],
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final result = await UpdateService.checkForUpdates(force: true, client: mockClient);
      expect(result.status, UpdateCheckStatus.updateAvailable);
      expect(result.updateInfo?.version, '1.2.0');
      expect(result.updateInfo?.assets.length, 5);
      expect(PlatformUpdater.pickBestAsset(result.updateInfo!.assets), isNotNull);

      expect(await UpdateService.shouldAutoPrompt(result.updateInfo!), isTrue);
      await storage.setSkippedUpdateVersion('1.2.0');
      expect(await UpdateService.shouldAutoPrompt(result.updateInfo!), isFalse);
    });
  });

  group('SystemNotificationService', () {
    test('schedules periodic Athkar and deduplicates daily prayer notifications', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.getInstance();
      await storage.setSystemNotificationsEnabled(true);
      await storage.setFloatingAthkarEnabled(true);
      await storage.setFloatingInterval(15);
      await storage.setPrayerNotificationsEnabled(true);

      final sent = <Map<String, String>>[];
      Future<bool> fakeDispatcher(String title, String body, int id) async {
        sent.add({'title': title, 'body': body, 'id': '$id'});
        return true;
      }

      final t0 = DateTime(2026, 12, 2, 11, 44, 0);
      final prayers = [
        PrayerTimeItem(nameArabic: 'الفَجْر', nameEnglish: 'Fajr', time: DateTime(2026, 12, 2, 5, 2)),
        PrayerTimeItem(nameArabic: 'الشُّرُوق', nameEnglish: 'Sunrise', time: DateTime(2026, 12, 2, 6, 34)),
        PrayerTimeItem(nameArabic: 'الظُّهْر', nameEnglish: 'Dhuhr', time: DateTime(2026, 12, 2, 11, 44)),
        PrayerTimeItem(nameArabic: 'العَصْر', nameEnglish: 'Asr', time: DateTime(2026, 12, 2, 14, 36)),
        PrayerTimeItem(nameArabic: 'المَغْرِب', nameEnglish: 'Maghrib', time: DateTime(2026, 12, 2, 16, 55)),
        PrayerTimeItem(nameArabic: 'العِشَاء', nameEnglish: 'Isha', time: DateTime(2026, 12, 2, 18, 17)),
      ];

      // First check sets baseline for periodic dhikr and notifies Dhuhr entry
      await SystemNotificationService.instance.checkAndDispatchDueNotifications(
        nowOverride: t0,
        dispatcher: fakeDispatcher,
        prayersOverride: prayers,
      );
      expect(sent.length, 1);
      expect(sent.first['title'], contains('الظُّهْر'));

      // Re-checking 30 seconds later should NOT duplicate Dhuhr
      await SystemNotificationService.instance.checkAndDispatchDueNotifications(
        nowOverride: t0.add(const Duration(seconds: 30)),
        dispatcher: fakeDispatcher,
        prayersOverride: prayers,
      );
      expect(sent.length, 1);

      // 16 minutes later should trigger one periodic Athkar notification
      await SystemNotificationService.instance.checkAndDispatchDueNotifications(
        nowOverride: t0.add(const Duration(minutes: 16)),
        dispatcher: fakeDispatcher,
        prayersOverride: prayers,
      );
      expect(sent.length, 2);
      expect(sent.last['title'], contains('ذِكْر'));
    });
  });
}
