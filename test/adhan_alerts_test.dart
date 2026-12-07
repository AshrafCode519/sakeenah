import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sakeenah/core/services/adhan_sounds.dart';
import 'package:sakeenah/core/services/notification_models.dart';
import 'package:sakeenah/core/services/prayer_times_service.dart';
import 'package:sakeenah/core/services/storage_service.dart';
import 'package:sakeenah/core/services/system_notification_service.dart';
import 'package:sakeenah/data/locations_data.dart';
import 'package:sakeenah/models/location_model.dart';
import 'package:sakeenah/screens/settings/adhan_settings_screen.dart';

PrayerTimeItem _p(String en, DateTime t) =>
    PrayerTimeItem(nameArabic: en, nameEnglish: en, time: t);

/// Fajr 04:00, Sunrise 05:30, Dhuhr 12:00, Asr 15:30, Maghrib 18:30, Isha 20:00.
List<PrayerTimeItem> _day(DateTime d) => [
      _p('Fajr', DateTime(d.year, d.month, d.day, 4)),
      _p('Sunrise', DateTime(d.year, d.month, d.day, 5, 30)),
      _p('Dhuhr', DateTime(d.year, d.month, d.day, 12)),
      _p('Asr', DateTime(d.year, d.month, d.day, 15, 30)),
      _p('Maghrib', DateTime(d.year, d.month, d.day, 18, 30)),
      _p('Isha', DateTime(d.year, d.month, d.day, 20)),
    ];

Future<StorageService> _storage([Map<String, Object> values = const {}]) async {
  StorageService.resetForTests();
  SharedPreferences.setMockInitialValues(values);
  return StorageService.getInstance();
}

/// Seconds of audio in an IMA4 CAF file (the iOS notification clips).
double _cafSeconds(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  expect(String.fromCharCodes(bytes.sublist(0, 4)), 'caff');
  double? sampleRate;
  int? bytesPerPacket;
  int? framesPerPacket;
  int? audioBytes;
  var offset = 8;
  while (offset + 12 <= bytes.length) {
    final type = String.fromCharCodes(bytes.sublist(offset, offset + 4));
    final size = data.getInt64(offset + 4);
    final body = offset + 12;
    if (type == 'desc') {
      sampleRate = data.getFloat64(body);
      expect(String.fromCharCodes(bytes.sublist(body + 8, body + 12)), 'ima4');
      bytesPerPacket = data.getUint32(body + 16);
      framesPerPacket = data.getUint32(body + 20);
    } else if (type == 'data') {
      // A data chunk of unknown size (-1) runs to the end of the file.
      final end = size < 0 ? bytes.length : body + size;
      audioBytes = end - body - 4; // after the 4-byte edit count
    }
    if (size < 0) break;
    offset = body + size;
  }
  return audioBytes! / bytesPerPacket! * framesPerPacket! / sampleRate!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Sound choices', () {
    test('each mode and sound gives the right alert', () {
      PrayerAlertSpec? r(PrayerAlertMode m, String id, {bool fajr = false, String? file}) =>
          AdhanSounds.resolve(mode: m, soundId: id, fajr: fajr, customFile: file);

      expect(r(PrayerAlertMode.off, 'lebanon'), isNull);
      expect(r(PrayerAlertMode.vibrate, 'lebanon')!.alert, ScheduledAlarm.alertVibrate);
      expect(r(PrayerAlertMode.silent, 'lebanon')!.alert, ScheduledAlarm.alertSilent);

      final lebanon = r(PrayerAlertMode.adhan, 'lebanon')!;
      expect(lebanon.alert, ScheduledAlarm.alertAdhan);
      expect(lebanon.soundAsset, 'assets/audio/adhan/lebanon.mp3');
      expect(lebanon.iosSoundAsset, 'assets/audio/adhan/lebanon_ios.caf');

      expect(r(PrayerAlertMode.adhan, AdhanSounds.deviceId)!.alert, ScheduledAlarm.alertDefault);
      final chime = r(PrayerAlertMode.adhan, AdhanSounds.chimeId)!;
      expect(chime.alert, ScheduledAlarm.alertChime);
      expect(chime.iosSoundAsset, AdhanSounds.chimeAsset);

      final own = r(PrayerAlertMode.adhan, AdhanSounds.customId, file: '/x/custom_1.mp3')!;
      expect(own.soundFile, '/x/custom_1.mp3');
      expect(own.soundAsset, isNull);
      // Chosen on another device (restored backup): the default recording.
      expect(
        r(PrayerAlertMode.adhan, AdhanSounds.customId, fajr: true)!.soundAsset,
        'assets/audio/adhan/mardin_fajr.mp3',
      );
      expect(r(PrayerAlertMode.adhan, 'gone')!.soundAsset, lebanon.soundAsset);
    });

    test('the Fajr adhan is offered for Fajr only', () {
      expect(AdhanSounds.recordingsFor(fajr: false).any((s) => s.fajr), isFalse);
      expect(AdhanSounds.recordingsFor(fajr: true).first.id, AdhanSounds.defaultFajrId);
      expect(AdhanSounds.recordingsFor(fajr: true).length, AdhanSounds.recordings.length);
    });

    test('every recording is bundled with a credit, and its iOS clip is under 30 s',
        () async {
      final credits = File('assets/audio/adhan/CREDITS.txt').readAsStringSync();
      for (final s in AdhanSounds.recordings) {
        final full = await rootBundle.load(s.asset!);
        expect(full.lengthInBytes, greaterThan(500 * 1024), reason: s.id);
        final clip = await rootBundle.load(s.iosClipAsset!);
        final seconds = _cafSeconds(clip.buffer.asUint8List());
        expect(seconds, inInclusiveRange(15, 29.9), reason: s.id);
        expect(s.credit, isNotNull);
        expect(credits, contains(s.credit!.sourceUrl));
        expect(credits, contains(s.credit!.licence));
      }
      final chime = await rootBundle.load(AdhanSounds.chimeAsset);
      expect(chime.lengthInBytes, greaterThan(1000));
    });
  });

  group('Settings', () {
    test('defaults: the full adhan for every prayer, no reminder before it', () async {
      final s = await _storage();
      expect(s.adhanSoundId, AdhanSounds.defaultRegularId);
      expect(s.fajrAdhanSoundId, AdhanSounds.defaultFajrId);
      for (final p in StorageService.alertPrayers) {
        expect(s.prayerAlertMode(p), PrayerAlertMode.adhan);
      }
      expect(s.prePrayerReminderMinutes, 0);
      expect(s.prayerAlertSpec('Fajr')!.soundAsset, 'assets/audio/adhan/mardin_fajr.mp3');
      expect(s.prayerAlertSpec('Asr')!.soundAsset, 'assets/audio/adhan/lebanon.mp3');
    });

    test('who had turned the old chime off keeps the device sound', () async {
      final s = await _storage({'athan_sound_enabled': false});
      expect(s.adhanSoundId, AdhanSounds.deviceId);
      expect(s.fajrAdhanSoundId, AdhanSounds.deviceId);
      expect(s.prayerAlertSpec('Isha')!.alert, ScheduledAlarm.alertDefault);
    });

    test('unknown values fall back to the defaults', () async {
      final s = await _storage({
        'adhan_sound_id': 'nope',
        'prayer_alert_mode_Asr': 'loud',
        'pre_prayer_reminder_minutes': 7,
      });
      expect(s.adhanSoundId, AdhanSounds.defaultRegularId);
      expect(s.prayerAlertMode('Asr'), PrayerAlertMode.adhan);
      expect(s.prePrayerReminderMinutes, 0);
      await s.setPrePrayerReminderMinutes(7);
      expect(s.prePrayerReminderMinutes, 0);
    });

    test('the choices travel in the backup, the own file does not', () async {
      final s = await _storage();
      await s.setAdhanSoundId('hamtramck');
      await s.setFajrAdhanSoundId(AdhanSounds.customId);
      await s.setAdhanCustomFile(path: '/data/adhan/custom_1.mp3', name: 'my.mp3');
      await s.setPrayerAlertMode('Dhuhr', PrayerAlertMode.vibrate);
      await s.setPrayerAlertMode('Isha', PrayerAlertMode.off);
      await s.setPrePrayerReminderMinutes(15);
      final backup = s.exportBackupJson();

      final fresh = await _storage();
      expect(await fresh.importBackupJson(backup), isTrue);
      expect(fresh.adhanSoundId, 'hamtramck');
      expect(fresh.fajrAdhanSoundId, AdhanSounds.customId);
      expect(fresh.adhanCustomFilePath, isNull);
      // So Fajr plays the default Fajr adhan on this device.
      expect(fresh.prayerAlertSpec('Fajr')!.soundAsset, 'assets/audio/adhan/mardin_fajr.mp3');
      expect(fresh.prayerAlertMode('Dhuhr'), PrayerAlertMode.vibrate);
      expect(fresh.prayerAlertMode('Isha'), PrayerAlertMode.off);
      expect(fresh.prayerAlertSpec('Isha'), isNull);
      expect(fresh.prePrayerReminderMinutes, 15);
    });
  });

  group('Alarm plan', () {
    final cairo = LocationsData.getLocation('مصر', 'القاهرة', 'محافظة القاهرة');

    List<DayPrayerTimes> days(LocationModel loc, DateTime first, int n) =>
        List.generate(n, (i) {
          final date = DateTime(first.year, first.month, first.day + i);
          return DayPrayerTimes(
            cityDate: date,
            items: PrayerTimesService.getTodayPrayerTimes(location: loc, date: date),
            fromApi: false,
          );
        });

    test('each prayer carries its alert; an alert that is off is not scheduled', () {
      final plan = days(cairo, DateTime(2026, 12, 5), 30);
      final alarms = SystemNotificationService.planAlarms(
        loc: cairo,
        days: plan,
        now: PrayerTimesService.toDeviceLocalTime(cairo, DateTime(2026, 12, 5)),
        includePrayers: true,
        includeQiyam: true,
        includeFasting: true,
        alertFor: (p) => switch (p) {
          'Asr' => null,
          'Fajr' => AdhanSounds.resolve(
              mode: PrayerAlertMode.adhan, soundId: 'mardin_fajr', fajr: true),
          'Isha' => const PrayerAlertSpec(alert: ScheduledAlarm.alertVibrate),
          _ => AdhanSounds.resolve(
              mode: PrayerAlertMode.adhan, soundId: 'lebanon', fajr: false),
        },
      );
      final prayers = alarms.where((a) => a.kind == ScheduledAlarm.kindPrayer).toList();
      expect(prayers.length, 30 * 4);
      expect(prayers.where((a) => a.notifyId == 403), isEmpty); // Asr
      final fajr = prayers.firstWhere((a) => a.notifyId == 400);
      expect(fajr.alert, ScheduledAlarm.alertAdhan);
      expect(fajr.soundAsset, 'assets/audio/adhan/mardin_fajr.mp3');
      expect(fajr.toMap()['iosSoundAsset'], 'assets/audio/adhan/mardin_fajr_ios.caf');
      final isha = prayers.firstWhere((a) => a.notifyId == 405);
      expect(isha.toMap()['alert'], ScheduledAlarm.alertVibrate);
      expect(isha.toMap().containsKey('soundAsset'), isFalse);
      // Other reminders carry no alert of their own.
      expect(
        alarms.where((a) => a.kind != ScheduledAlarm.kindPrayer).every((a) => a.alert == null),
        isTrue,
      );
    });

    test('the reminder before the adhan comes that many minutes earlier', () {
      final plan = days(cairo, DateTime(2026, 12, 5), 30);
      final alarms = SystemNotificationService.planAlarms(
        loc: cairo,
        days: plan,
        now: PrayerTimesService.toDeviceLocalTime(cairo, DateTime(2026, 12, 5)),
        includePrayers: true,
        includeQiyam: true,
        includeFasting: true,
        isRamadanDay: (_) => true,
        suhoorReminderMinutes: 45,
        alertFor: (p) => p == 'Maghrib'
            ? null
            : AdhanSounds.resolve(
                mode: PrayerAlertMode.adhan, soundId: 'lebanon', fajr: p == 'Fajr'),
        prePrayerMinutes: 10,
      );
      final pre = alarms.where((a) => a.kind == ScheduledAlarm.kindPrePrayer).toList();
      expect(pre.length, 30 * 4); // not for Maghrib, whose alert is off
      for (final r in pre) {
        final prayer = alarms.firstWhere((a) =>
            a.kind == ScheduledAlarm.kindPrayer &&
            a.notifyId == r.notifyId - 20 &&
            a.triggerAt.difference(r.triggerAt) == const Duration(minutes: 10));
        expect(prayer, isNotNull);
      }
      expect(pre.first.title, 'أذان الفَجْر بعد ١٠ دقائق');
      expect(alarms.map((a) => a.id).toSet().length, alarms.length);
      expect(alarms.every((a) => a.id >= 2000 && a.id < 2999), isTrue);
    });

    test('Android and iOS limits keep the earliest alerts and ask to open the app', () {
      final plan = days(cairo, DateTime(2026, 12, 5), 30);
      final alarms = SystemNotificationService.planAlarms(
        loc: cairo,
        days: plan,
        now: PrayerTimesService.toDeviceLocalTime(cairo, DateTime(2026, 12, 5)),
        includePrayers: true,
        includeQiyam: true,
        includeFasting: true,
        isRamadanDay: (_) => true,
        suhoorReminderMinutes: 45,
        alertFor: (p) => AdhanSounds.resolve(
            mode: PrayerAlertMode.adhan, soundId: 'lebanon', fajr: p == 'Fajr'),
        prePrayerMinutes: 5,
      );
      expect(alarms.length, greaterThan(300));
      final capped = capPendingAlarms(alarms, 63);
      expect(capped.length, 63);
      expect(capped.where((a) => a.kind == ScheduledAlarm.kindRefresh), hasLength(1));
    });

    test('Arabic minute counts agree with the number', () {
      expect(SystemNotificationService.minutesLabel(5), '٥ دقائق');
      expect(SystemNotificationService.minutesLabel(10), '١٠ دقائق');
      expect(SystemNotificationService.minutesLabel(15), '١٥ دقيقة');
      expect(SystemNotificationService.minutesLabel(30), '٣٠ دقيقة');
      expect(SystemNotificationService.prePrayerTitle('العصر', 20), 'أذان العصر بعد ٢٠ دقيقة');
    });
  });

  group('Alerts shown by the app (desktop)', () {
    test('an alert that is off sends nothing; the reminder comes before', () async {
      final s = await _storage({'floating_athkar_enabled': false});
      await s.setPrayerAlertMode('Asr', PrayerAlertMode.off);
      await s.setPrePrayerReminderMinutes(10);
      final sent = <String>[];
      Future<bool> capture(String title, String body, int id) async {
        sent.add('$id $title');
        return true;
      }

      final day = DateTime(2026, 12, 5);
      for (final t in [
        DateTime(2026, 12, 5, 11, 50, 30), // 10 min before Dhuhr
        DateTime(2026, 12, 5, 12, 0, 30), // Dhuhr
        DateTime(2026, 12, 5, 15, 20, 30), // before Asr: off
        DateTime(2026, 12, 5, 15, 30, 30), // Asr: off
      ]) {
        await SystemNotificationService.instance.checkAndDispatchDueNotifications(
          nowOverride: t,
          dispatcher: capture,
          prayersOverride: _day(day),
        );
      }
      expect(sent, [
        '322 أذان Dhuhr بعد ١٠ دقائق',
        '302 حان الآن موعد أذان Dhuhr',
      ]);
    });
  });

  group('Adhan settings screen', () {
    testWidgets('fits a 360 px phone and saves each choice', (tester) async {
      await _storage();
      tester.view.physicalSize = const Size(360, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MaterialApp(home: AdhanSettingsScreen()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('أذان من مسجد في بيروت'), findsWidgets);
      expect(find.text('أذان الفجر في ماردين'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('adhan_sound_regular_hamtramck')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('alert_mode_Isha_off')));
      await tester.tap(find.byKey(const ValueKey('alert_mode_Isha_off')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('pre_prayer_15')));
      await tester.tap(find.byKey(const ValueKey('pre_prayer_15')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final s = await StorageService.getInstance();
      expect(s.adhanSoundId, 'hamtramck');
      expect(s.prayerAlertMode('Isha'), PrayerAlertMode.off);
      expect(s.prePrayerReminderMinutes, 15);
    });
  });
}
