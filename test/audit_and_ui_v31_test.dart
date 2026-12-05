import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sakeenah/core/services/audio_service.dart';
import 'package:sakeenah/core/services/prayer_times_service.dart';
import 'package:sakeenah/core/services/quran_15_lines_service.dart';
import 'package:sakeenah/core/services/storage_service.dart';
import 'package:sakeenah/core/services/update_service.dart';
import 'package:sakeenah/core/utils/tajweed_parser.dart';
import 'package:sakeenah/data/locations_data.dart';
import 'package:sakeenah/data/quran_data.dart';
import 'package:sakeenah/models/app_update_info.dart';
import 'package:sakeenah/models/khatmah_plan.dart';
import 'package:sakeenah/models/location_model.dart';
import 'package:sakeenah/screens/home_screen.dart';
import 'package:sakeenah/screens/khatmah/khatmah_screen.dart';
import 'package:sakeenah/screens/masbaha/masbaha_screen.dart';
import 'package:sakeenah/screens/prayers/prayers_screen.dart';
import 'package:sakeenah/screens/prayers/widgets/country_city_picker_dialog.dart';
import 'package:sakeenah/screens/quran/quran_index_screen.dart';
import 'package:sakeenah/screens/settings/audio_downloads_screen.dart';
import 'package:sakeenah/screens/settings/settings_screen.dart';
import 'package:sakeenah/screens/widgets/mini_audio_bar.dart';
import 'package:sakeenah/screens/widgets/update_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Quran data, Basmalah, Hizb, Sajdah, Search & Tajweed', () {
    test('Page 2 renders Basmalah before Al-Baqarah and builtInSurah[2] avoids duplicate', () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      await Quran15LinesService.instance.init();

      final p2 = Quran15LinesService.instance.parsePage(2);
      expect(p2[7].type, MushafLineType.surahHeader);
      expect(p2[8].type, MushafLineType.basmalah);
      expect(QuranData.builtInSurahs[2]!.first.text.contains('بِسْمِ'), isFalse);
    });

    test('All 60 Hizbs and 15 Sajdah references map accurately', () async {
      await Quran15LinesService.instance.init();

      expect(Quran15LinesService.hizbStartPages.length, 60);
      expect(Quran15LinesService.getHizbStartPage(1), 1);
      expect(Quran15LinesService.getHizbStartPage(2), 11);
      expect(Quran15LinesService.getHizbStartPage(60), 591);
      expect(Quran15LinesService.getHizbForPage(11), 2);
      expect(Quran15LinesService.getHizbForPage(591), 60);

      expect(Quran15LinesService.sajdahReferences.length, 15);
      expect(Quran15LinesService.isSajdahAyah(7, 206), isTrue);
      expect(Quran15LinesService.isSajdahAyah(96, 19), isTrue);
      expect(Quran15LinesService.isSajdahAyah(1, 1), isFalse);
      expect(Quran15LinesService.getSajdahsOnPage(176).isNotEmpty, isTrue);
    });

    test('Orthographic Uthmani search matches key Arabic queries offline', () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      await Quran15LinesService.instance.init();

      final svc = Quran15LinesService.instance;
      for (final q in const [
        'الكتاب',
        'الصلاة',
        'الزكاة',
        'السماوات',
        'القرآن',
        'إبراهيم',
        'الملائكة',
        'شيئا',
        'يس',
      ]) {
        expect(svc.searchAyahs(q, limit: 10), isNotEmpty, reason: 'Query "$q" should match');
      }
    });

    test('TajweedParser handles Uthmani tanween, bare-Noon ikhfa, Meem shafawi, and Qalqalah kubra', () {
      // Uthmani sequential tanween \u06ED does NOT trigger false Iqlab
      expect(TajweedParser.classifyWord('هُدًۭى'), isNot(TajweedRule.iqlab));
      // Explicit Iqlab with small high meem \u06E2 still triggers Iqlab
      expect(TajweedParser.classifyWord('مِنۢ', nextWord: 'بَعْدِ'), TajweedRule.iqlab);
      // Bare-Noon Ikhfa inside a word
      expect(TajweedParser.classifyWord('يُنفِقُونَ'), TajweedRule.ghunnah);
      // Meem Sakinah Shafawi Ikhfa/Idgham across words
      expect(TajweedParser.classifyWord('هُم', nextWord: 'بِمُؤْمِنِينَ'), TajweedRule.ghunnah);
      // Qalqalah Kubra at ayah end
      expect(TajweedParser.classifyWord('أَحَدٌ', isAyahEnd: true), TajweedRule.qalqalah);
      expect(TajweedParser.classifyWord('أَحَدٌ', isAyahEnd: false), TajweedRule.none);
    });

    test('Persists non-Muyassar Tafsir editions independently', () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.getInstance();
      await storage.savePersistedTafseerBatch(
        {1: 'تفسير تجريبي للجلالين'},
        edition: 'ar.jalalayn',
      );
      expect(storage.loadPersistedTafseerMap(edition: 'ar.jalalayn')[1], 'تفسير تجريبي للجلالين');
      expect(storage.loadPersistedTafseerMap(edition: 'ar.muyassar')[1], isNull);
    });
  });

  group('Prayer times, Khatmah completion, Storage backup & Updates', () {
    test('Handles high-latitude June dates with finite times and Hanafi Asr shift', () {
      const svalbard = LocationModel(
        country: 'النرويج',
        city: 'Svalbard',
        latitude: 78.22,
        longitude: 15.65,
        utcOffset: 2.0,
        methodId: 3,
        methodName: 'MWL',
      );
      final summerDate = DateTime(2026, 6, 21, 12, 0);
      final shafii = PrayerTimesService.getTodayPrayerTimes(
        location: svalbard,
        date: summerDate,
        hanafiAsr: false,
      );
      final hanafi = PrayerTimesService.getTodayPrayerTimes(
        location: svalbard,
        date: summerDate,
        hanafiAsr: true,
      );
      expect(shafii.length, 6);
      for (final p in shafii) {
        expect(p.time.millisecondsSinceEpoch.isFinite, isTrue);
      }
      final asrS = shafii.firstWhere((p) => p.nameEnglish == 'Asr').time;
      final asrH = hanafi.firstWhere((p) => p.nameEnglish == 'Asr').time;
      expect(asrH.isAfter(asrS), isTrue);
    });

    test('Applies Hijri offset days accurately', () {
      final d = DateTime(2026, 12, 2);
      final h0 = PrayerTimesService.getApproximateHijriDate(d, offsetDays: 0);
      final h1 = PrayerTimesService.getApproximateHijriDate(d, offsetDays: 1);
      expect(h0, isNot(equals(h1)));
    });

    test('KhatmahPlan page 604 completion transitions cleanly to 100%', () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.getInstance();
      final plan = KhatmahPlan(
        isActive: true,
        title: 'ختمة ٣٠ يوماً',
        startDate: DateTime(2026, 12, 1),
        targetDays: 30,
        startPage: 1,
        currentPage: 603,
      );
      await storage.saveKhatmahPlan(plan);
      await storage.advanceKhatmahIfAhead(604);

      final updated = storage.getKhatmahPlan()!;
      expect(updated.isCompleted, isTrue);
      expect(updated.progressRatio, 1.0);
      expect(updated.remainingPages, 0);
      expect(updated.dailyPagesRequired(), 0);
    });

    test('StorageService backup v2 round-trip preserves settings & clears missing plan', () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.getInstance();
      await storage.setUseHanafiAsr(true);
      await storage.setHijriOffsetDays(2);
      await storage.setQiyamReminderEnabled(true);
      await storage.setFastingReminderEnabled(true);
      await storage.saveCustomLocation(LocationsData.allLocations.last);

      final rawJson = storage.exportBackupJson();
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
      expect(decoded['backupVersion'], 2);

      // Clear local state completely and re-import
      await storage.setUseHanafiAsr(false);
      await storage.setHijriOffsetDays(0);
      await storage.setQiyamReminderEnabled(false);
      await storage.setFastingReminderEnabled(false);
      await storage.saveCustomLocation(null);

      final ok = await storage.importBackupJson(rawJson);
      expect(ok, isTrue);
      expect(storage.useHanafiAsr, isTrue);
      expect(storage.hijriOffsetDays, 2);
      expect(storage.qiyamReminderEnabled, isTrue);
      expect(storage.fastingReminderEnabled, isTrue);
      expect(storage.getCustomLocation()?.city, LocationsData.allLocations.last.city);
      expect(storage.getKhatmahPlan(), isNull);
    });

    test('UpdateService parses SHA-256 digest and compares prereleases cleanly', () async {
      expect(UpdateService.isNewerVersion('3.1.0', localVersion: '3.1.0-beta.1'), isTrue);
      expect(UpdateService.isNewerVersion('3.1.0-beta.1', localVersion: '3.1.0'), isFalse);

      final tmp = File('${Directory.systemTemp.path}/sakeenah_sha_test.bin');
      await tmp.writeAsBytes(utf8.encode('sakeenah-release-test'));
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete();
      });
      final expectedHex = sha256.convert(utf8.encode('sakeenah-release-test')).toString();
      expect(
        await UpdateService.verifyDownloadedFileSha256(tmp.path, 'sha256:$expectedHex'),
        isTrue,
      );
      expect(
        await UpdateService.verifyDownloadedFileSha256(tmp.path, '0' * 64),
        isFalse,
      );
    });
  });

  group('360px Mobile Responsive & Lifecycle Regression Suite', () {
    Future<void> pump360(WidgetTester tester, Widget widget, {Size size = const Size(360, 760)}) async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({'auto_check_updates': false, 'prayer_location_confirmed_v1': true});
      await Quran15LinesService.instance.init();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: widget,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('HomeScreen fits 360px cleanly without overflows', (tester) async {
      await pump360(tester, const HomeScreen());
      final radioFinder = find.textContaining('الإذاعة المصرية');
      final verticalScrollable = find.byWidgetPredicate(
        (w) =>
            w is Scrollable &&
            (w.axisDirection == AxisDirection.down ||
                w.axisDirection == AxisDirection.up),
      );
      await tester.scrollUntilVisible(
        radioFinder,
        300,
        scrollable: verticalScrollable.first,
      );
      await tester.pumpAndSettle();
      expect(radioFinder, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('QuranIndexScreen renders 5 tabs including 15 Sajdahs cleanly at 360px', (tester) async {
      await pump360(tester, const QuranIndexScreen());
      final sajdahTab = find.text('السجدات (١٥)');
      expect(sajdahTab, findsOneWidget);
      await tester.ensureVisible(sajdahTab);
      await tester.tap(sajdahTab);
      await tester.pumpAndSettle();
      expect(find.textContaining(QuranData.allSurahs[6].name), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('PrayersScreen renders Fiqh chips, Hijri offset, and dropdown cleanly at 360px', (tester) async {
      await pump360(tester, const PrayersScreen());
      final asrFinder = find.text('مذهب حساب وقت العصر:');
      final verticalScrollable = find.byWidgetPredicate(
        (w) =>
            w is Scrollable &&
            (w.axisDirection == AxisDirection.down ||
                w.axisDirection == AxisDirection.up),
      );
      await tester.scrollUntilVisible(
        asrFinder,
        300,
        scrollable: verticalScrollable.first,
      );
      await tester.pumpAndSettle();
      expect(asrFinder, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('CountryCityPickerDialog survives 360x640 with soft keyboard inset', (tester) async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              viewInsets: EdgeInsets.only(bottom: 240),
            ),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: CountryCityPickerDialog(
                currentLocation: LocationsData.allLocations.first,
                onLocationSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('تحديد المحافظة والمدينة'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('KhatmahScreen completed plan renders cleanly at 360px', (tester) async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.getInstance();
      await storage.saveKhatmahPlan(
        KhatmahPlan(
          isActive: true,
          isCompleted: true,
          title: 'ختمة ٣٠ يوماً',
          startDate: DateTime(2026, 12, 1),
          targetDays: 30,
          startPage: 1,
          currentPage: 604,
        ),
      );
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
            child: KhatmahScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('مكتملة ١٠٠%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MasbahaScreen fits 360x640 cleanly without chip or vertical overflow', (tester) async {
      await pump360(tester, const MasbahaScreen(), size: const Size(360, 640));
      expect(find.text('٣٣ مرة'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('SettingsScreen & AudioDownloadsScreen fit 360px without overflow', (tester) async {
      await pump360(tester, const SettingsScreen());
      final hanafiLabel = find.text('المذهب الحنفي لوقت العصر');
      await tester.scrollUntilVisible(
        hanafiLabel,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(hanafiLabel, findsOneWidget);
      expect(tester.takeException(), isNull);

      await pump360(tester, const AudioDownloadsScreen());
      expect(find.text('التلاوات المحفوظة على جهازك'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MiniAudioBar updates reactively on reciterNotifier and fits 360px', (tester) async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      await Quran15LinesService.instance.init();
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        QuranAudioService().currentAyahPlaying.value = null;
        QuranAudioService().reciterNotifier.value = QuranAudioService.defaultReciterId;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      QuranAudioService().currentAyahPlaying.value = 1;
      await tester.pumpWidget(
        const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: Center(child: MiniAudioBar())),
          ),
        ),
      );
      await tester.pump();
      expect(find.textContaining('محمود علي البنا'), findsOneWidget);

      QuranAudioService().reciterNotifier.value = 'ar.alafasy';
      await tester.pump();
      expect(find.textContaining('مشاري بن راشد العفاسي'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('UpdateDialog fits compact 360x640 screens without vertical overflow', (tester) async {
      final info = AppUpdateInfo(
        version: '3.1.0',
        tagName: 'v3.1.0',
        releaseName: 'سَكِينة 3.1.0',
        changelog: List.filled(10, '- تحسين شامل وسجدات التلاوة والمواقيت').join('\n'),
        htmlUrl: 'https://github.com/AshrafCode519/sakeenah/releases/tag/v3.1.0',
        assets: const [],
      );
      await pump360(
        tester,
        UpdateDialog(updateInfo: info),
        size: const Size(360, 640),
      );
      expect(find.text('يتوفر تحديث جديد لتطبيق سَكِينة'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
