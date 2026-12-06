import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sakeenah/main.dart';
import 'package:sakeenah/core/utils/arabic_numbers.dart';
import 'package:sakeenah/core/utils/tajweed_parser.dart';
import 'package:sakeenah/core/services/audio_service.dart';
import 'package:sakeenah/core/services/desktop_window_service.dart';
import 'package:sakeenah/core/services/quran_15_lines_service.dart';
import 'package:sakeenah/core/services/prayer_times_service.dart';
import 'package:sakeenah/core/services/storage_service.dart';
import 'package:sakeenah/core/services/system_notification_service.dart';
import 'package:sakeenah/core/services/update_service.dart';
import 'package:sakeenah/core/services/platform_updater.dart';
import 'package:sakeenah/data/locations_data.dart';
import 'package:sakeenah/models/app_update_info.dart';
import 'package:sakeenah/models/khatmah_plan.dart';
import 'package:sakeenah/models/quran_bookmark.dart';
import 'package:sakeenah/data/quran_data.dart';
import 'package:sakeenah/screens/athkar/athkar_categories_screen.dart';
import 'package:sakeenah/screens/quran/surah_reader_screen.dart';
import 'package:sakeenah/screens/quran/widgets/ayah_mushaf_view.dart';
import 'package:sakeenah/screens/widgets/desktop_title_bar.dart';
import 'package:sakeenah/screens/widgets/mini_audio_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Sakeenah App smoke test', (WidgetTester tester) async {
    StorageService.resetForTests();
    SharedPreferences.setMockInitialValues({'auto_check_updates': false, 'prayer_location_confirmed_v1': true});
    await tester.pumpWidget(const SakeenahApp(initialIsDark: false));
    await tester.pumpAndSettle();
    expect(find.text('سَكِينة'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('Sakeenah renders NavigationRail on wide desktop viewports',
      (WidgetTester tester) async {
    StorageService.resetForTests();
    SharedPreferences.setMockInitialValues({'auto_check_updates': false, 'prayer_location_confirmed_v1': true});
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(const SakeenahApp(initialIsDark: true));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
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
    test('maps Juz, Hizb, and global ayah references accurately', () {
      expect(Quran15LinesService.getJuzForPage(1), 1);
      expect(Quran15LinesService.getJuzForPage(21), 1);
      expect(Quran15LinesService.getJuzForPage(22), 2);
      expect(Quran15LinesService.getJuzForPage(121), 7);
      expect(Quran15LinesService.getJuzForPage(201), 11);
      expect(Quran15LinesService.getJuzForPage(582), 30);
      expect(Quran15LinesService.getHizbForPage(1), 1);
      expect(Quran15LinesService.getHizbForPage(604), 60);
      expect(Quran15LinesService.getHizbStartPage(1), 1);

      final ref = Quran15LinesService.getSurahAndAyahFromGlobal(262); // 2:255
      expect(ref.surahNumber, 2);
      expect(ref.ayahNumberInSurah, 255);
    });

    test('parses all 114 surahs and performs offline diacritic-free ayah search',
        () async {
      await Quran15LinesService.instance.init();

      final p604 = Quran15LinesService.instance.parsePage(604);
      final headers604 = p604
          .where((l) => l.type == MushafLineType.surahHeader)
          .map((l) => l.surah?.number)
          .toList();
      expect(headers604, [112, 113, 114]);

      // King Fahd Complex layout: At-Tawbah fills page 207, Yunus opens 208
      // with its header and basmalah.
      final p207 = Quran15LinesService.instance.parsePage(207);
      expect(p207.last.type, MushafLineType.text);

      final p208 = Quran15LinesService.instance.parsePage(208);
      expect(p208[0].type, MushafLineType.surahHeader);
      expect(p208[0].surah?.number, 10);
      expect(p208[1].type, MushafLineType.basmalah);
      expect(p208[1].surah?.number, 10);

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

      final searchResults =
          Quran15LinesService.instance.searchAyahs('تطمئن القلوب');
      expect(searchResults, isNotEmpty);
      expect(
        searchResults.any(
          (r) => r.surah.number == 13 && r.ayahNumberInSurah == 28,
        ),
        isTrue,
      );
    });
  });

  group('PrayerTimesService & LocationsData', () {
    test('computes valid ordered prayer times and night thirds for Cairo', () {
      final cairo = LocationsData.getLocation('مصر', 'القاهرة', 'محافظة القاهرة');
      final times = PrayerTimesService.getTodayPrayerTimes(
        location: cairo,
        date: DateTime(2026, 12, 2, 10, 0),
      );
      expect(times.length, 6);
      for (int i = 0; i < times.length - 1; i++) {
        expect(times[i].time.isBefore(times[i + 1].time), isTrue);
      }
      final dhuhr = times[2].time;
      expect(dhuhr.hour, 11);
      expect(dhuhr.minute, inInclusiveRange(30, 59));

      final thirds = PrayerTimesService.computeNightThirds(times);
      expect(thirds, isNotNull);
      expect(thirds!.midnight.isAfter(times[4].time), isTrue);
      expect(thirds.lastThirdStart.isAfter(thirds.midnight), isTrue);
    });

    test('computes Kuwaiti Hijri date, Qibla bearing, and method override', () {
      final hijri = PrayerTimesService.getApproximateHijriDate(DateTime(2026, 12, 2));
      expect(hijri, contains('1448 هـ'));
      expect(hijri, contains('جمادى'));

      final cairo = LocationsData.allLocations.first;
      final qibla = PrayerTimesService.getQiblaAngleDegrees(cairo);
      expect(qibla, inInclusiveRange(130.0, 142.0));

      final overridden = PrayerTimesService.applyMethodOverride(cairo, 4);
      expect(overridden.methodId, 4);
      expect(overridden.ishaInterval90, isTrue);
    });

    test('resolves shared governorate cities and auto-detects from JSON', () async {
      final khobar = LocationsData.getLocation('السعودية', 'الخبر', 'المنطقة الشرقية');
      expect(khobar.city, 'الخبر');

      final omdurman = LocationsData.getLocation('السودان', 'أم درمان', 'ولاية الخرطوم');
      expect(omdurman.city, 'أم درمان');

      final mockClient = MockClient((_) async {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'city': 'Cairo',
            'country_name': 'Egypt',
            'latitude': 30.0444,
            'longitude': 31.2357,
            'utc_offset': '+0200',
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final detected =
          await PrayerTimesService.detectLocationFromNetwork(client: mockClient);
      expect(detected, isNotNull);
      expect(detected!.city, 'Cairo');
      expect(detected.utcOffset, 2.0);
    });
  });

  group('StorageService, KhatmahPlan, Streaks & Backup', () {
    test('deduplicates pages, tracks Khatmah & streaks, and round-trips JSON backup',
        () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.getInstance();

      final plan = KhatmahPlan(
        isActive: true,
        title: 'ختمة ٣٠ يوماً',
        startDate: DateTime.now(),
        targetDays: 30,
        startPage: 1,
        currentPage: 1,
      );
      await storage.saveKhatmahPlan(plan);

      await storage.markQuranPageRead(1);
      await storage.markQuranPageRead(1);
      await storage.markQuranPageRead(25);
      expect(storage.dailyQuranPages, 2);
      // Viewing pages fills the daily ring but does not move the Khatmah.
      expect(storage.getKhatmahPlan()?.currentPage, 1);
      expect(await storage.creditKhatmahPageRead(25), isFalse);
      expect(await storage.creditKhatmahPageRead(1), isTrue);
      expect(storage.getKhatmahPlan()?.currentPage, 2);
      expect(storage.getCurrentStreakDays(), 1);
      expect(storage.getLongestStreakDays(), 1);

      await storage.addOrUpdateBookmark(QuranBookmark(
        id: '2_255',
        surahNumber: 2,
        ayahNumber: 255,
        pageNumber: 42,
        label: 'آية الكرسي',
        colorValue: 0xFFD4AF37,
        createdAt: DateTime(2026, 12, 2),
      ));
      await storage.saveAyahNote(262, 'تدبر آية الكرسي');
      await storage.setSelectedReciter('ar.husary');

      final backupJson = storage.exportBackupJson();
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      final freshStorage = await StorageService.getInstance();
      expect(freshStorage.getBookmarks(), isEmpty);
      expect(freshStorage.selectedReciter, 'banna.egypt_radio');

      final imported = await freshStorage.importBackupJson(backupJson);
      expect(imported, isTrue);
      expect(freshStorage.selectedReciter, 'ar.husary');
      expect(freshStorage.getBookmarks().length, 1);
      expect(freshStorage.getAyahNote(262), 'تدبر آية الكرسي');
      expect(freshStorage.getKhatmahPlan()?.currentPage, 2);
    });
  });

  group('UpdateService', () {
    test('compares semantic versions numerically', () {
      expect(UpdateService.normalizeVersion('v1.2.3+4'), '1.2.3');
      expect(UpdateService.normalizeVersion('V2.0.1-beta'), '2.0.1');
      expect(UpdateService.compareVersions('1.10.0', '1.2.0'), greaterThan(0));
      expect(UpdateService.compareVersions('1.0.0+2', '1.0.0'), 0);
      expect(UpdateService.isNewerVersion('v2.1.0', localVersion: '2.0.0'), isTrue);
      expect(UpdateService.isNewerVersion('v2.0.0', localVersion: '2.0.0'), isFalse);
    });

    test('parses GitHub release JSON, picks platform asset, and caches result',
        () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.getInstance();

      final mockClient = MockClient((request) async {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'tag_name': 'v9.0.0',
              'name': 'الإصدار 9.0.0',
              'body': '- إضافة نظام التحديثات التلقائي\n- تحسين المصحف',
              'html_url': 'https://github.com/AshrafCode519/sakeenah/releases/tag/v9.0.0',
              'published_at': '2026-12-02T10:00:00Z',
              'assets': [
                {
                  'name': 'sakeenah_9.0.0_amd64.deb',
                  'browser_download_url': 'https://example.com/sakeenah.deb',
                  'size': 25 * 1024 * 1024,
                },
                {
                  'name': 'sakeenah-linux-x64.tar.gz',
                  'browser_download_url': 'https://example.com/sakeenah.tar.gz',
                  'size': 24 * 1024 * 1024,
                },
                {
                  'name': 'sakeenah-9.0.0-windows-setup.exe',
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

      final result =
          await UpdateService.checkForUpdates(force: true, client: mockClient);
      expect(result.status, UpdateCheckStatus.updateAvailable);
      expect(result.updateInfo?.version, '9.0.0');
      expect(result.updateInfo?.assets.length, 5);
      expect(PlatformUpdater.pickBestAsset(result.updateInfo!.assets), isNotNull);

      expect(await UpdateService.shouldAutoPrompt(result.updateInfo!), isTrue);
      await storage.setSkippedUpdateVersion('9.0.0');
      expect(await UpdateService.shouldAutoPrompt(result.updateInfo!), isFalse);
    });
  });

  group('QuranAudioService', () {
    test('defaults to Mahmoud Ali Al-Banna Egyptian Radio reciter and builds URLs',
        () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.getInstance();
      expect(storage.selectedReciter, 'banna.egypt_radio');

      final audio = QuranAudioService();
      await audio.init();
      expect(audio.selectedReciter, 'banna.egypt_radio');
      expect(
        QuranAudioService.availableReciters['banna.egypt_radio'],
        contains('محمود علي البنا'),
      );
      expect(
        audio.buildAyahUrl(262),
        'https://everyayah.com/data/mahmoud_ali_al_banna_32kbps/002255.mp3',
      );
      expect(
        audio.buildSurahEgyptianRadioUrl(2),
        'https://cdn.mp3quran.net/audio/mahmoud-banna/r2/002.mp3',
      );
    });
  });

  group('SystemNotificationService', () {
    test('schedules periodic Athkar and deduplicates daily prayer notifications',
        () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.getInstance();
      await storage.setSystemNotificationsEnabled(true);
      await storage.setAthkarNotificationsEnabled(true);
      await storage.setAthkarNotificationIntervalMinutes(30);
      await storage.setPrayerNotificationsEnabled(true);

      final sent = <Map<String, String>>[];
      Future<bool> fakeDispatcher(String title, String body, int id) async {
        sent.add({'title': title, 'body': body, 'id': '$id'});
        return true;
      }

      final t0 = DateTime(2026, 12, 2, 11, 44, 0);
      final prayers = [
        PrayerTimeItem(
            nameArabic: 'الفَجْر',
            nameEnglish: 'Fajr',
            time: DateTime(2026, 12, 2, 5, 2)),
        PrayerTimeItem(
            nameArabic: 'الشُّرُوق',
            nameEnglish: 'Sunrise',
            time: DateTime(2026, 12, 2, 6, 34)),
        PrayerTimeItem(
            nameArabic: 'الظُّهْر',
            nameEnglish: 'Dhuhr',
            time: DateTime(2026, 12, 2, 11, 44)),
        PrayerTimeItem(
            nameArabic: 'العَصْر',
            nameEnglish: 'Asr',
            time: DateTime(2026, 12, 2, 14, 36)),
        PrayerTimeItem(
            nameArabic: 'المَغْرِب',
            nameEnglish: 'Maghrib',
            time: DateTime(2026, 12, 2, 16, 55)),
        PrayerTimeItem(
            nameArabic: 'العِشَاء',
            nameEnglish: 'Isha',
            time: DateTime(2026, 12, 2, 18, 17)),
      ];

      await SystemNotificationService.instance.checkAndDispatchDueNotifications(
        nowOverride: t0,
        dispatcher: fakeDispatcher,
        prayersOverride: prayers,
      );
      expect(sent.length, 1);
      expect(sent.first['title'], contains('الظُّهْر'));

      await SystemNotificationService.instance.checkAndDispatchDueNotifications(
        nowOverride: t0.add(const Duration(seconds: 30)),
        dispatcher: fakeDispatcher,
        prayersOverride: prayers,
      );
      expect(sent.length, 1);

      await SystemNotificationService.instance.checkAndDispatchDueNotifications(
        nowOverride: t0.add(const Duration(minutes: 31)),
        dispatcher: fakeDispatcher,
        prayersOverride: prayers,
      );
      expect(sent.length, 2);
      expect(sent.last['title'], contains('ذِكْر'));
    });
  });

  group('DesktopTitleBar', () {
    testWidgets('renders custom emerald title bar on Windows and controls window',
        (WidgetTester tester) async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({'auto_check_updates': false, 'prayer_location_confirmed_v1': true});
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;

      const channel = MethodChannel('com.sakeenah.sakeenah/window');
      final invokedMethods = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        invokedMethods.add(call.method);
        if (call.method == 'isMaximized') return false;
        if (call.method == 'toggleMaximize') return true;
        return true;
      });

      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        DesktopWindowService.isMaximized.value = false;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const SakeenahApp(initialIsDark: false));
      await tester.pumpAndSettle();

      expect(find.byType(DesktopTitleBar), findsOneWidget);
      expect(find.text('سَكِينة'), findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(NavigationRail), findsOneWidget);

      await tester.tap(find.byIcon(Icons.horizontal_rule_rounded));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.crop_square_rounded));
      await tester.pump();
      expect(find.byIcon(Icons.filter_none_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();

      expect(invokedMethods, containsAll(['minimize', 'toggleMaximize', 'close']));
    });
  });

  group('v3.0 Offline Tafsir, Tajweed, Hifz & Multi-Geo', () {
    test('loads complete 6236-ayah offline Muyassar tafsir bundle', () async {
      await Quran15LinesService.instance.init();
      expect(Quran15LinesService.instance.hasFullOfflineTafseer, isTrue);

      final t1 = Quran15LinesService.instance.getTafseer(1, 1);
      final tKursi = Quran15LinesService.instance.getTafseer(2, 255);
      final tLast = Quran15LinesService.instance.getTafseer(114, 6);
      expect(t1, isNotNull);
      expect(t1, contains('الفاتحة'));
      expect(tKursi, isNotNull);
      expect(tKursi, contains('الله'));
      expect(tLast, isNotNull);
      expect(tLast!.length, greaterThan(5));
    });

    test('classifies core Uthmani Tajweed rules accurately at word level', () {
      expect(TajweedParser.classifyWord('ٱلسَّمَآءِ'), TajweedRule.madd);
      expect(TajweedParser.classifyWord('قَدْ'), TajweedRule.qalqalah);
      expect(TajweedParser.classifyWord('إِنَّ'), TajweedRule.ghunnah);
      expect(
        TajweedParser.classifyWord('سَمِيعٌۢ', nextWord: 'بَصِيرٌ'),
        TajweedRule.iqlab,
      );
      final tokens = TajweedParser.tokenizeSegment('إِنَّ قَدْ ٱلسَّمَآءِ');
      expect(tokens.length, 3);
      expect(tokens.map((t) => t.rule).toList(), [
        TajweedRule.ghunnah,
        TajweedRule.qalqalah,
        TajweedRule.madd,
      ]);
    });

    testWidgets('AyahMushafView supports Hifz masking and selective reveal',
        (WidgetTester tester) async {
      await Quran15LinesService.instance.init();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 760,
              width: 480,
              child: AyahMushafView(
                pageNumber: 1,
                selectedAyahNumberInSurah: null,
                playingAyahGlobalNumber: null,
                bookmarkAyahNumberInSurah: null,
                tajweedEnabled: true,
                hifzModeEnabled: true,
                hifzFirstWordHint: true,
                revealedHifzGlobals: const {},
                onAyahSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w is Text && (w.textSpan?.toPlainText().contains('••••') ?? false),
        ),
        findsWidgets,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 760,
              width: 480,
              child: AyahMushafView(
                pageNumber: 1,
                selectedAyahNumberInSurah: null,
                playingAyahGlobalNumber: null,
                bookmarkAyahNumberInSurah: null,
                tajweedEnabled: true,
                hifzModeEnabled: true,
                hifzFirstWordHint: true,
                revealedHifzGlobals: const {1, 2, 3, 4, 5, 6, 7},
                onAyahSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w is Text && (w.textSpan?.toPlainText().contains('••••') ?? false),
        ),
        findsNothing,
      );
    });

    test('detectLocationFromNetwork falls back to ipwho.is on primary failure',
        () async {
      final mockClient = MockClient((request) async {
        if (request.url.host == 'ipapi.co') {
          return http.Response('rate limited', 429);
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'success': true,
            'city': 'Riyadh',
            'country': 'Saudi Arabia',
            'latitude': 24.7136,
            'longitude': 46.6753,
            'timezone': {'offset': 10800},
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final loc = await PrayerTimesService.detectLocationFromNetwork(
        client: mockClient,
      );
      expect(loc, isNotNull);
      expect(loc!.city, 'Riyadh');
      expect(loc.utcOffset, 3.0);
    });
  });

  group('Mobile layout & SafeArea regressions', () {
    testWidgets(
        'SurahReaderScreen keeps AppBar title visible and MiniAudioBar above system navbar on 360px phone',
        (WidgetTester tester) async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({'auto_check_updates': false, 'prayer_location_confirmed_v1': true});
      await Quran15LinesService.instance.init();

      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        QuranAudioService().currentAyahPlaying.value = null;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 760),
              padding: EdgeInsets.only(bottom: 48),
            ),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: SurahReaderScreen(surah: QuranData.allSurahs.first),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final firstSurah = QuranData.allSurahs.first;
      final titleFinder = find.descendant(
        of: find.byType(AppBar),
        matching: find.text('سُورَةُ ${firstSurah.name}'),
      );
      expect(titleFinder, findsOneWidget);
      expect(tester.getSize(titleFinder).width, greaterThan(40));
      expect(find.byIcon(Icons.tune_rounded), findsOneWidget);

      QuranAudioService().currentAyahPlaying.value = 1;
      await tester.pumpAndSettle();

      final barFinder = find.byType(MiniAudioBar);
      expect(barFinder, findsOneWidget);
      expect(tester.getRect(barFinder).bottom, lessThanOrEqualTo(760 - 48 + 0.1));

      QuranAudioService().currentAyahPlaying.value = null;
      await tester.pump();
    });

    testWidgets(
        'AthkarCategoriesScreen wraps long category title cleanly at 360px width',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: AthkarCategoriesScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('أذكار النوم والاستيقاظ'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
