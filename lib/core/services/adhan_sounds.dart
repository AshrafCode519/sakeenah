import 'notification_models.dart';

/// How one prayer's alert behaves.
enum PrayerAlertMode {
  /// The chosen adhan or sound.
  adhan,

  /// A notification that vibrates without sound (Android).
  vibrate,

  /// A notification without sound or vibration.
  silent,

  /// No alert for this prayer.
  off;

  static PrayerAlertMode parse(String? value) => PrayerAlertMode.values
      .firstWhere((m) => m.name == value, orElse: () => PrayerAlertMode.adhan);

  String get labelArabic => switch (this) {
        PrayerAlertMode.adhan => 'أذان',
        PrayerAlertMode.vibrate => 'اهتزاز',
        PrayerAlertMode.silent => 'صامت',
        PrayerAlertMode.off => 'إيقاف',
      };
}

/// Who made a bundled recording and under which licence it is shared.
class AdhanCredit {
  final String work;
  final String author;
  final String sourceUrl;
  final String licence;
  final String licenceUrl;

  const AdhanCredit({
    required this.work,
    required this.author,
    required this.sourceUrl,
    required this.licence,
    required this.licenceUrl,
  });
}

/// A sound the prayer alert can play.
class AdhanSound {
  final String id;
  final String nameArabic;
  final String detailArabic;

  /// The full recording (a Flutter asset key), or null for the short chime
  /// and the device's own sound.
  final String? asset;

  /// At most 30 seconds of it, for iOS notifications (iOS plays the default
  /// sound instead of anything longer).
  final String? iosClipAsset;

  /// A Fajr adhan (with «الصلاة خير من النوم»), offered for Fajr only.
  final bool fajr;
  final AdhanCredit? credit;

  const AdhanSound({
    required this.id,
    required this.nameArabic,
    required this.detailArabic,
    this.asset,
    this.iosClipAsset,
    this.fajr = false,
    this.credit,
  });
}

/// What a scheduled prayer alert does, as handed to the OS.
class PrayerAlertSpec {
  /// One of the `ScheduledAlarm.alert*` values.
  final String alert;

  /// The full adhan to play (Flutter asset key).
  final String? soundAsset;

  /// The user's own sound file, instead of [soundAsset].
  final String? soundFile;

  /// The sound of the iOS notification (Flutter asset key, at most 30 s).
  final String? iosSoundAsset;

  const PrayerAlertSpec({
    required this.alert,
    this.soundAsset,
    this.soundFile,
    this.iosSoundAsset,
  });

  bool get playsAdhan => alert == ScheduledAlarm.alertAdhan;
}

/// The sounds offered for prayer alerts: field recordings of the adhan
/// under open licences, the short chime of earlier versions, the device's
/// notification sound, and (where files can be picked) the user's own file.
class AdhanSounds {
  AdhanSounds._();

  static const String chimeId = 'chime';
  static const String deviceId = 'device';
  static const String customId = 'custom';
  static const String defaultRegularId = 'lebanon';
  static const String defaultFajrId = 'mardin_fajr';
  static const String chimeAsset = 'assets/audio/prayer_chime.wav';

  static const List<AdhanSound> recordings = [
    AdhanSound(
      id: 'lebanon',
      nameArabic: 'أذان من مسجد في بيروت',
      detailArabic: 'مخيم صبرا، لبنان • ٢:٢٤ دقيقة • تسجيل ميداني تُسمع فيه أصوات الحي',
      asset: 'assets/audio/adhan/lebanon.mp3',
      iosClipAsset: 'assets/audio/adhan/lebanon_ios.caf',
      credit: AdhanCredit(
        work: 'Mosque Call for Prayer',
        author: 'The_Sound_Side',
        sourceUrl: 'https://freesound.org/s/262229/',
        licence: 'CC BY 4.0',
        licenceUrl: 'https://creativecommons.org/licenses/by/4.0/',
      ),
    ),
    AdhanSound(
      id: 'hamtramck',
      nameArabic: 'أذان الظهر في هامترامك',
      detailArabic: 'ميشيغان، الولايات المتحدة • ٢:٢١ دقيقة • تسجيل ميداني من مكبّر المسجد',
      asset: 'assets/audio/adhan/hamtramck.mp3',
      iosClipAsset: 'assets/audio/adhan/hamtramck_ios.caf',
      credit: AdhanCredit(
        work: 'Islamic Call to Prayer (Dhuhr Adhan, Hamtramck, MI)',
        author: 'RJStefanski',
        sourceUrl: 'https://freesound.org/s/255231/',
        licence: 'CC BY 3.0',
        licenceUrl: 'https://creativecommons.org/licenses/by/3.0/',
      ),
    ),
    AdhanSound(
      id: 'mardin_fajr',
      nameArabic: 'أذان الفجر في ماردين',
      detailArabic: 'تركيا • ٥:٥١ دقيقة • بالطريقة التركية الهادئة، فيه «الصلاة خير من النوم»',
      asset: 'assets/audio/adhan/mardin_fajr.mp3',
      iosClipAsset: 'assets/audio/adhan/mardin_fajr_ios.caf',
      fajr: true,
      credit: AdhanCredit(
        work: 'mardin_ezan_emrahddd',
        author: 'emrahddd',
        sourceUrl: 'https://freesound.org/s/168652/',
        licence: 'CC0 1.0',
        licenceUrl: 'https://creativecommons.org/publicdomain/zero/1.0/',
      ),
    ),
  ];

  static const AdhanSound chime = AdhanSound(
    id: chimeId,
    nameArabic: 'نغمة تنبيه قصيرة',
    detailArabic: 'النغمة الهادئة المدمجة في الإصدارات السابقة',
  );

  static const AdhanSound device = AdhanSound(
    id: deviceId,
    nameArabic: 'نغمة إشعارات الجهاز',
    detailArabic: 'صوت الإشعارات الذي اخترته في إعدادات جهازك',
  );

  static AdhanSound? recordingById(String id) {
    for (final r in recordings) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// Whether [id] names a sound this version knows.
  static bool isKnownId(String id) =>
      id == chimeId || id == deviceId || id == customId || recordingById(id) != null;

  /// The recordings offered for Fajr ([fajr] true: every recording, the
  /// Fajr ones first) or for the other prayers (no Fajr adhan).
  static List<AdhanSound> recordingsFor({required bool fajr}) => fajr
      ? [...recordings.where((r) => r.fajr), ...recordings.where((r) => !r.fajr)]
      : recordings.where((r) => !r.fajr).toList();

  /// What a prayer alert does for [mode] and the chosen sound. Null means no
  /// alert. A custom sound without a file (e.g. restored from another
  /// device) falls back to the default recording.
  static PrayerAlertSpec? resolve({
    required PrayerAlertMode mode,
    required String soundId,
    required bool fajr,
    String? customFile,
  }) {
    switch (mode) {
      case PrayerAlertMode.off:
        return null;
      case PrayerAlertMode.vibrate:
        return const PrayerAlertSpec(alert: ScheduledAlarm.alertVibrate);
      case PrayerAlertMode.silent:
        return const PrayerAlertSpec(alert: ScheduledAlarm.alertSilent);
      case PrayerAlertMode.adhan:
        break;
    }
    if (soundId == deviceId) {
      return const PrayerAlertSpec(alert: ScheduledAlarm.alertDefault);
    }
    if (soundId == chimeId) {
      return const PrayerAlertSpec(
        alert: ScheduledAlarm.alertChime,
        iosSoundAsset: chimeAsset,
      );
    }
    if (soundId == customId && customFile != null && customFile.isNotEmpty) {
      return PrayerAlertSpec(
        alert: ScheduledAlarm.alertAdhan,
        soundFile: customFile,
        iosSoundAsset: chimeAsset,
      );
    }
    final rec = recordingById(soundId) ??
        recordingById(fajr ? defaultFajrId : defaultRegularId)!;
    return PrayerAlertSpec(
      alert: ScheduledAlarm.alertAdhan,
      soundAsset: rec.asset,
      iosSoundAsset: rec.iosClipAsset,
    );
  }
}
