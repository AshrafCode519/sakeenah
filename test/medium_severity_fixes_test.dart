import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sakeenah/core/services/audio_download_manager.dart';
import 'package:sakeenah/core/services/audio_service.dart';
import 'package:sakeenah/core/services/backup_file_service.dart';
import 'package:sakeenah/core/services/device_location_service.dart';
import 'package:sakeenah/core/services/prayer_times_service.dart';
import 'package:sakeenah/core/services/quran_15_lines_service.dart';
import 'package:sakeenah/core/services/storage_service.dart';
import 'package:sakeenah/core/services/system_notification_service.dart';
import 'package:sakeenah/core/utils/time_zone_rules.dart';
import 'package:sakeenah/screens/prayers/widgets/country_city_picker_dialog.dart';

PrayerTimeItem _p(String en, DateTime t) =>
    PrayerTimeItem(nameArabic: en, nameEnglish: en, time: t);

/// One day of times: Fajr 04:00, Sunrise 05:30, Dhuhr 12:00, Asr 15:30,
/// Maghrib 18:30, Isha 20:00.
List<PrayerTimeItem> _day(DateTime d) => [
      _p('Fajr', DateTime(d.year, d.month, d.day, 4)),
      _p('Sunrise', DateTime(d.year, d.month, d.day, 5, 30)),
      _p('Dhuhr', DateTime(d.year, d.month, d.day, 12)),
      _p('Asr', DateTime(d.year, d.month, d.day, 15, 30)),
      _p('Maghrib', DateTime(d.year, d.month, d.day, 18, 30)),
      _p('Isha', DateTime(d.year, d.month, d.day, 20)),
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('#10 Qiyam uses the night that began at the previous Maghrib', () {
    final today = DateTime(2026, 12, 5);

    test('before Fajr the night started yesterday evening', () {
      final yesterday = _day(today.subtract(const Duration(days: 1)));
      final thirds = PrayerTimesService.currentNightThirds(
        cityNow: DateTime(2026, 12, 5, 2, 30),
        today: _day(today),
        yesterday: yesterday,
      )!;
      // 18:30 → 04:00 is 9h30; the last third starts 6h20 after Maghrib.
      expect(thirds.nightStart, DateTime(2026, 12, 4, 18, 30));
      expect(thirds.lastThirdStart, DateTime(2026, 12, 5, 0, 50));
      expect(thirds.nightDuration, const Duration(hours: 9, minutes: 30));
    });

    test('after Fajr it is the coming night', () {
      final thirds = PrayerTimesService.currentNightThirds(
        cityNow: DateTime(2026, 12, 5, 21),
        today: _day(today),
      )!;
      expect(thirds.nightStart, DateTime(2026, 12, 5, 18, 30));
      expect(thirds.lastThirdStart, DateTime(2026, 12, 6, 0, 50));
    });

    test('the reminder fires after midnight, once per night', () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({
        'qiyam_reminder_enabled': true,
        'floating_athkar_enabled': false,
        'prayer_notifications_enabled': false,
      });
      final sent = <String>[];
      Future<bool> capture(String title, String body, int id) async {
        sent.add(title);
        return true;
      }

      final service = SystemNotificationService.instance;
      // 00:51 — a minute into the last third of the night of 4 → 5 Dec.
      await service.checkAndDispatchDueNotifications(
        nowOverride: DateTime(2026, 12, 5, 0, 51),
        dispatcher: capture,
        prayersOverride: _day(today),
      );
      await service.checkAndDispatchDueNotifications(
        nowOverride: DateTime(2026, 12, 5, 0, 52),
        dispatcher: capture,
        prayersOverride: _day(today),
      );
      expect(sent.where((t) => t.contains('قيام الليل')), hasLength(1));

      final storage = await StorageService.getInstance();
      // Remembered under the date of the Maghrib that started the night.
      expect(storage.wasPrayerNotifiedToday('2026-12-04', 'Qiyam'), isTrue);
    });
  });

  group('#16 Continue reading returns to the last page', () {
    test('last read page is stored and survives a backup round trip', () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.getInstance();
      expect(storage.lastReadPage, isNull);
      await storage.setLastReadPage(377);
      expect(storage.lastReadPage, 377);

      final backup = storage.exportBackupJson();
      expect(jsonDecode(backup)['lastReadPage'], 377);

      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({});
      final fresh = await StorageService.getInstance();
      expect(await fresh.importBackupJson(backup), isTrue);
      expect(fresh.lastReadPage, 377);
    });

    test('out-of-range pages are ignored', () async {
      StorageService.resetForTests();
      SharedPreferences.setMockInitialValues({'last_read_page_v1': 900});
      final storage = await StorageService.getInstance();
      expect(storage.lastReadPage, isNull);
    });
  });

  group('#21 Background downloads', () {
    final manager = AudioDownloadManager.instance;

    setUp(() {
      manager.resetForTests();
      manager.retryDelay = Duration.zero;
      manager.cachedAyahs = (_) async => <int>{};
    });
    tearDown(manager.resetForTests);

    Future<AudioDownloadResult> nextResult() {
      final done = Completer<AudioDownloadResult>();
      void listener() {
        final r = manager.lastResult.value;
        if (r != null && !done.isCompleted) done.complete(r);
      }

      manager.lastResult.addListener(listener);
      return done.future.whenComplete(
        () => manager.lastResult.removeListener(listener),
      );
    }

    test('retries flaky files, runs several at once and reports failures', () async {
      final base = Quran15LinesService.getGlobalAyahNumber(112, 1);
      final attempts = <int, int>{};
      int inFlight = 0;
      int maxInFlight = 0;
      manager.ayahDownloader = (reciter, g, url) async {
        inFlight++;
        maxInFlight = inFlight > maxInFlight ? inFlight : maxInFlight;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        inFlight--;
        final n = attempts[g] = (attempts[g] ?? 0) + 1;
        if (g == base) return n >= 2; // fails once, then works
        if (g == base + 3) return false; // never works
        return true;
      };

      final result = nextResult();
      manager.enqueueSurahAyahs(
        label: 'سورة الإخلاص',
        reciter: 'ar.alafasy',
        surahNumbers: [112],
      );
      final r = await result;

      expect(r.succeeded, 3);
      expect(r.failed, 1);
      expect(r.cancelled, isFalse);
      expect(attempts[base], 2);
      expect(attempts[base + 3], AudioDownloadManager.maxAttempts);
      expect(maxInFlight, greaterThan(1));
      expect(manager.isBusy, isFalse);
    });

    test('skips files already downloaded and keeps running without a screen', () async {
      final base = Quran15LinesService.getGlobalAyahNumber(1, 1);
      manager.cachedAyahs = (_) async => {base, base + 1, base + 2};
      final requested = <int>[];
      manager.ayahDownloader = (reciter, g, url) async {
        requested.add(g);
        return true;
      };
      final result = nextResult();
      manager.enqueueSurahAyahs(
        label: 'الفاتحة',
        reciter: 'ar.alafasy',
        surahNumbers: [1],
      );
      final r = await result;
      expect(requested.toSet(), {base + 3, base + 4, base + 5, base + 6});
      expect(r.succeeded, 4);
      expect(r.failed, 0);
    });

    test('a mujawwad surah is retried and reports byte progress', () async {
      int calls = 0;
      final seen = <int>[];
      void onProgress() {
        final p = manager.current.value;
        if (p != null) seen.add(p.done);
      }

      manager.current.addListener(onProgress);
      addTearDown(() => manager.current.removeListener(onProgress));
      manager.mujawwadDownloader = (surah, {onProgress, isCancelled}) async {
        calls++;
        onProgress?.call(500, 1000);
        onProgress?.call(1000, 1000);
        return calls >= 2;
      };
      final result = nextResult();
      manager.enqueueMujawwad(label: 'المجوّد', surahNumber: 36);
      final r = await result;
      expect(calls, 2);
      expect(r.succeeded, 1);
      expect(r.failed, 0);
      expect(seen, containsAll([500, 1000]));
    });

    test('the same job is not queued twice', () async {
      int calls = 0;
      manager.ayahDownloader = (reciter, g, url) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 2));
        return true;
      };
      final result = nextResult();
      manager.enqueueSurahAyahs(label: 'a', reciter: 'r', surahNumbers: [114]);
      // A second tap right away, before the first job reported progress.
      manager.enqueueSurahAyahs(label: 'b', reciter: 'r', surahNumbers: [114]);
      expect(manager.queue.value, isEmpty);
      expect(manager.isScheduled(manager.runningJob!.id), isTrue);
      await result;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(calls, 6); // An-Nas has 6 ayahs, downloaded once.
      expect(manager.isBusy, isFalse);
    });
  });

  group('#20 Backups are real files', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('sakeenah_backup_test');
      BackupFileService.debugDirectoryOverride = dir;
    });
    tearDown(() async {
      BackupFileService.debugDirectoryOverride = null;
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('saves a .json file, lists it, and reads it back', () async {
      const json = '{"app":"sakeenah","version":1}';
      final saved = await BackupFileService.saveBackup(
        json,
        now: DateTime(2026, 12, 5, 9, 7),
      );
      expect(saved.status, BackupSaveStatus.saved);
      expect(saved.isLocalPath, isTrue);
      expect(saved.location, endsWith('sakeenah_backup_20261205_0907.json'));

      final found = await BackupFileService.listBackups();
      expect(found.map((e) => e.name), ['sakeenah_backup_20261205_0907.json']);
      expect(await BackupFileService.readBackupFile(found.first.path), json);
    });

    test('a BOM added by a text editor is removed', () async {
      final f = File('${dir.path}${Platform.pathSeparator}sakeenah_backup_x.json');
      await f.writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode('{"a":1}')]);
      expect(await BackupFileService.readBackupFile(f.path), '{"a":1}');
    });
  });

  group('#12 Locations beyond the city list', () {
    test('coordinates typed with Arabic digits or copied from a map', () {
      expect(parseCoordinateInput('٣٠٫٠٤٤٤'), closeTo(30.0444, 1e-9));
      expect(parseCoordinateInput('-33.87°'), closeTo(-33.87, 1e-9));
      expect(parseCoordinateInput('−73,9'), closeTo(-73.9, 1e-9));
      expect(parseCoordinateInput('abc'), isNull);
      final pair = parseCoordinatePair('52.5200, 13.4050')!;
      expect(pair.lat, closeTo(52.52, 1e-9));
      expect(pair.lon, closeTo(13.405, 1e-9));
      expect(parseCoordinatePair('52.52'), isNull);
    });

    test('every DST choice maps to a zone with that schedule', () {
      for (final entry in TimeZoneRules.representativeZone.entries) {
        expect(
          TimeZoneRules.scheduleForTimeZoneId(entry.value),
          entry.key,
          reason: entry.value,
        );
      }
      expect(TimeZoneRules.representativeZone.keys.toSet(),
          DstSchedule.values.toSet());
    });

    test('a GPS fix uses the device zone and stores the base offset', () {
      final loc = DeviceLocationService.locationFromFix({
        'latitude': 52.52,
        'longitude': 13.405,
        'city': 'برلين',
        'country': 'ألمانيا',
        'countryCode': 'de',
        'timeZoneId': 'Europe/Berlin',
        'utcOffsetMinutes': 120, // summer time
      }, now: DateTime.utc(2026, 7, 1, 12))!;
      expect(loc.city, 'برلين');
      expect(loc.timeZoneId, 'Europe/Berlin');
      expect(loc.utcOffset, 1);
      expect(TimeZoneRules.offsetAtUtc(loc, DateTime.utc(2026, 7, 1, 12)), 2);
      expect(TimeZoneRules.offsetAtUtc(loc, DateTime.utc(2026, 1, 1, 12)), 1);
    });

    test('a GPS fix in Egypt picks the Egyptian method', () {
      final loc = DeviceLocationService.locationFromFix({
        'latitude': 31.04,
        'longitude': 31.38,
        'city': 'المنصورة',
        'country': 'مصر',
        'countryCode': 'EG',
        'timeZoneId': 'Africa/Cairo',
        'utcOffsetMinutes': 120,
      }, now: DateTime.utc(2026, 12, 5))!;
      expect(loc.methodId, 5);
      expect(loc.fajrAngle, 19.5);
    });

    test('invalid fixes are rejected', () {
      expect(DeviceLocationService.locationFromFix({'latitude': 95.0, 'longitude': 10.0}),
          isNull);
      expect(DeviceLocationService.locationFromFix({'latitude': 10.0}), isNull);
    });

    testWidgets('manual entry builds a custom location', (tester) async {
      LocationModelHolder.value = null;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  LocationModelHolder.value = await showDialog(
                    context: context,
                    builder: (_) => const ManualLocationDialog(),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'برلين');
      await tester.enterText(find.byType(TextFormField).at(1), 'Germany');
      // Pasting "lat, lon" into the latitude box fills both.
      await tester.enterText(
          find.byKey(const ValueKey('manual_latitude')), '52.52, 13.405');
      await tester.pump();
      await tester.tap(find.text('حفظ الموقع'));
      await tester.pumpAndSettle();

      final loc = LocationModelHolder.value;
      expect(loc, isNotNull);
      expect(loc!.city, 'برلين');
      expect(loc.latitude, closeTo(52.52, 1e-9));
      expect(loc.longitude, closeTo(13.405, 1e-9));
    });

    testWidgets('manual entry rejects impossible coordinates', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: ManualLocationDialog()),
      ));
      await tester.enterText(
          find.byKey(const ValueKey('manual_latitude')), '123');
      await tester.enterText(
          find.byKey(const ValueKey('manual_longitude')), '13');
      await tester.tap(find.text('حفظ الموقع'));
      await tester.pump();
      expect(find.textContaining('يجب أن يكون بين'), findsOneWidget);
    });
  });

  group('#14 Lock-screen controls', () {
    test('describes ayah and radio playback for the media session', () {
      final audio = QuranAudioService();
      addTearDown(() {
        audio.currentAyahPlaying.value = null;
        audio.activeStreamTitle.value = null;
        audio.isPaused.value = false;
      });
      expect(audio.describeMediaSession(), isNull);

      audio.currentAyahPlaying.value =
          Quran15LinesService.getGlobalAyahNumber(36, 1);
      final ayah = audio.describeMediaSession()!;
      expect(ayah.title, contains('الآية 1'));
      expect(ayah.canSkip, isTrue);
      expect(ayah.isPlaying, isTrue);

      audio.isPaused.value = true;
      expect(audio.describeMediaSession()!.isPlaying, isFalse);

      audio.currentAyahPlaying.value = null;
      audio.isPaused.value = false;
      audio.activeStreamTitle.value = 'إذاعة القرآن الكريم';
      final radio = audio.describeMediaSession()!;
      expect(radio.title, 'إذاعة القرآن الكريم');
      expect(radio.canSkip, isFalse);
    });
  });
}

/// Holds what the manual-location dialog returned in the widget test.
class LocationModelHolder {
  static dynamic value;
}
