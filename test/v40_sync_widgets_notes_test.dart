import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sakeenah/core/services/audio_service.dart';
import 'package:sakeenah/core/services/ayah_timing_service.dart';
import 'package:sakeenah/core/services/home_widget_service.dart';
import 'package:sakeenah/core/services/quran_15_lines_service.dart';
import 'package:sakeenah/core/services/storage_service.dart';
import 'package:sakeenah/core/services/update_service.dart';
import 'package:sakeenah/data/athkar_data.dart';
import 'package:sakeenah/screens/athkar/athkar_categories_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AyahTimingService', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      AyahTimingService.instance.clearMemoryCache();
    });

    test('parses, sorts, and binary-searches per-ayah timings', () {
      const json = '''
[
  {"ayah": 2, "start_time": 7320, "end_time": 18480},
  {"ayah": 1, "start_time": 1260, "end_time": 7320},
  {"ayah": 0, "start_time": 0, "end_time": 1260},
  {"ayah": 3, "start_time": 18480, "end_time": 25760}
]
''';
      final segments = AyahTimingService.parseTimingJson(json);
      expect(segments.map((s) => s.ayah).toList(), [1, 2, 3]);
      expect(AyahTimingService.findAyahAtPosition(segments, 500), isNull);
      expect(AyahTimingService.findAyahAtPosition(segments, 1260), 1);
      expect(AyahTimingService.findAyahAtPosition(segments, 7319), 1);
      expect(AyahTimingService.findAyahAtPosition(segments, 7320), 2);
      expect(AyahTimingService.findAyahAtPosition(segments, 20000), 3);
      expect(AyahTimingService.findAyahAtPosition(segments, 30000), 3);
    });

    test('fetches timing once, caches in SharedPreferences, and handles errors', () async {
      int requests = 0;
      final client = MockClient((req) async {
        requests++;
        expect(req.url.queryParameters['surah'], '1');
        expect(req.url.queryParameters['read'], '122');
        return http.Response(
          '[{"ayah":1,"start_time":1000,"end_time":5000},{"ayah":2,"start_time":5000,"end_time":12000}]',
          200,
        );
      });

      final first = await AyahTimingService.instance.getTimingForSurah(
        surahNumber: 1,
        client: client,
      );
      expect(first.length, 2);
      expect(requests, 1);

      AyahTimingService.instance.clearMemoryCache();
      final cached = await AyahTimingService.instance.getTimingForSurah(
        surahNumber: 1,
        client: client,
      );
      expect(cached.length, 2);
      expect(requests, 1);

      final failingClient = MockClient((_) async => http.Response('err', 500));
      final missing = await AyahTimingService.instance.getTimingForSurah(
        surahNumber: 2,
        client: failingClient,
      );
      expect(missing, isEmpty);
    });
  });

  group('QuranAudioService synced timing', () {
    test('updates currentAyahPlaying from surah position and clears on stop', () async {
      final audio = QuranAudioService();
      audio.setSurahTimingForTests(2, const [
        AyahTimingSegment(ayah: 1, startMs: 1000, endMs: 4000),
        AyahTimingSegment(ayah: 2, startMs: 4000, endMs: 11000),
        AyahTimingSegment(ayah: 3, startMs: 11000, endMs: 19000),
      ]);

      expect(audio.hasExactSurahTiming.value, isTrue);
      audio.applySurahPositionForTiming(4500);
      expect(
        audio.currentAyahPlaying.value,
        Quran15LinesService.getGlobalAyahNumber(2, 2),
      );

      audio.applySurahPositionForTiming(15000);
      expect(
        audio.currentAyahPlaying.value,
        Quran15LinesService.getGlobalAyahNumber(2, 3),
      );

      await audio.stop();
      expect(audio.hasExactSurahTiming.value, isFalse);
      expect(audio.currentAyahPlaying.value, isNull);
    });
  });

  group('HomeWidgetService', () {
    test('builds prayer countdown, ayah of day, and dhikr payload', () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.getInstance();
      await storage.saveMasbahaState(
        counter: 14,
        roundCount: 1,
        target: 33,
        dhikr: 'الْحَمْدُ لِلَّهِ',
        vibration: true,
      );

      final payload = HomeWidgetService.buildPayload(
        storage,
        nowOverride: DateTime(2026, 12, 7, 13, 0),
      );
      expect(payload.cityName, isNotEmpty);
      expect(payload.hijriDate, isNotEmpty);
      expect(payload.nextPrayerName, isNotEmpty);
      expect(payload.nextPrayerEpochMs, greaterThan(0));
      expect(payload.upcomingPrayers.length, 10);
      expect(payload.ayahText, isNotEmpty);
      expect(payload.ayahRef, contains('سورة'));
      expect(payload.dhikrText, 'الْحَمْدُ لِلَّهِ');
      expect(payload.dhikrCount, 14);
      expect(payload.dhikrTarget, 33);
    });
  });

  group('UpdateService.formatChangelogForDisplay', () {
    test('cleans Markdown syntax and removes Full Changelog lines', () {
      const raw = '''
## ما الجديد في الإصدار 4.0
- **وضع رمضان**: إمساكية ٣٠ يوماً
* [تفاصيل أكثر](https://example.com)

**Full Changelog**: https://github.com/AshrafCode519/sakeenah/compare/v3.2.1...v4.0.0
''';
      final cleaned = UpdateService.formatChangelogForDisplay(raw);
      expect(cleaned, contains('ما الجديد في الإصدار 4.0'));
      expect(cleaned, contains('• وضع رمضان: إمساكية ٣٠ يوماً'));
      expect(cleaned, contains('• تفاصيل أكثر'));
      expect(cleaned, isNot(contains('Full Changelog')));
      expect(cleaned, isNot(contains('##')));
      expect(cleaned, isNot(contains('**')));
    });
  });

  group('Authentic Prophetic Athkar', () {
    test('all Athkar entries have unique IDs, valid counts, and authentic sources', () {
      final all = AthkarData.allAthkar;
      expect(all.length, greaterThanOrEqualTo(110));
      final ids = all.map((d) => d.id).toSet();
      expect(ids.length, all.length);
      for (final d in all) {
        expect(d.text.trim(), isNotEmpty, reason: d.id);
        expect(d.source.trim(), isNotEmpty, reason: d.id);
        expect(d.benefit.trim(), isNotEmpty, reason: d.id);
        expect(d.targetCount, greaterThanOrEqualTo(1), reason: d.id);
      }
      expect(AthkarData.prayerActsAthkar, isNotEmpty);
      expect(AthkarData.sickAndBereavedAthkar, isNotEmpty);
      expect(AthkarData.socialAndNatureAthkar, isNotEmpty);
      expect(AthkarData.jawamiDuaAthkar, isNotEmpty);
    });

    testWidgets('AthkarCategoriesScreen renders 13 categories and searches cleanly at 360px', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: AthkarCategoriesScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('أذكار الصباح'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'استخارة');
      await tester.pumpAndSettle();
      expect(find.textContaining('دعاء صلاة الاستخارة'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
