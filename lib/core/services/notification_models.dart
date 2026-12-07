/// One OS-scheduled reminder (prayer, Qiyam, fasting, or "open the app").
class ScheduledAlarm {
  static const String kindPrayer = 'prayer';
  static const String kindQiyam = 'qiyam';
  static const String kindFasting = 'fasting';
  static const String kindRefresh = 'refresh';

  /// The suhoor reminder before Fajr on Ramadan days.
  static const String kindSuhoor = 'suhoor';

  /// A reminder some minutes before a prayer's adhan.
  static const String kindPrePrayer = 'pre_prayer';

  // How a prayer alert sounds ([alert]). Without one (other reminders, and
  // plans made by older versions) the platform's usual sound is used.

  /// The full adhan from [soundAsset] or [soundFile] (on iOS the clip in
  /// [iosSoundAsset]).
  static const String alertAdhan = 'adhan';

  /// The short bundled chime.
  static const String alertChime = 'chime';

  /// The device's notification sound.
  static const String alertDefault = 'default';
  static const String alertVibrate = 'vibrate';
  static const String alertSilent = 'silent';

  /// Unique alarm id (also the PendingIntent request code on Android).
  final int id;

  /// Id of the notification that is shown when the alarm fires. Reusing the same
  /// id per prayer makes today's Fajr replace yesterday's in the shade.
  final int notifyId;
  final String title;
  final String body;
  final DateTime triggerAt;
  final String kind;

  /// One of the `alert*` values, for prayer alerts.
  final String? alert;

  /// The adhan to play: a Flutter asset key ...
  final String? soundAsset;

  /// ... or the user's own sound file.
  final String? soundFile;

  /// The notification sound on iOS (a Flutter asset key, at most 30 s).
  final String? iosSoundAsset;

  const ScheduledAlarm({
    required this.id,
    required this.notifyId,
    required this.title,
    required this.body,
    required this.triggerAt,
    required this.kind,
    this.alert,
    this.soundAsset,
    this.soundFile,
    this.iosSoundAsset,
  });

  Map<String, Object> toMap() => {
        'id': id,
        'notifyId': notifyId,
        'title': title,
        'body': body,
        'triggerAtMs': triggerAt.millisecondsSinceEpoch,
        'kind': kind,
        'alert': ?alert,
        'soundAsset': ?soundAsset,
        'soundFile': ?soundFile,
        'iosSoundAsset': ?iosSoundAsset,
      };
}

/// Fits a reminder plan into an OS limit on pending notifications (iOS keeps
/// 64 per app). The earliest reminders are kept; when some had to be left
/// out, the last slot becomes an "open the app" reminder about a day before
/// the kept ones run out, since opening the app schedules the next days.
List<ScheduledAlarm> capPendingAlarms(List<ScheduledAlarm> alarms, int cap) {
  if (alarms.length <= cap) return alarms;
  if (cap <= 1) return const [];
  final sorted = [...alarms]..sort((a, b) => a.triggerAt.compareTo(b.triggerAt));
  final kept = sorted
      .where((a) => a.kind != ScheduledAlarm.kindRefresh)
      .take(cap - 1)
      .toList();
  if (kept.isEmpty) return kept;
  final anchorIndex = kept.length > 7 ? kept.length - 7 : 0;
  kept.add(ScheduledAlarm(
    // Plan ids are 2000 + (day + 1) * 20 + slot (at most ~2635).
    id: 2999,
    notifyId: 409,
    title: 'سَكِينة • جدِّد تنبيهات الأذان',
    body: 'افتح التطبيق ليستمر جدول تنبيهات الأذان للأيام القادمة.',
    triggerAt: kept[anchorIndex].triggerAt.add(const Duration(minutes: 30)),
    kind: ScheduledAlarm.kindRefresh,
  ));
  kept.sort((a, b) => a.triggerAt.compareTo(b.triggerAt));
  return kept;
}

/// What the OS currently allows for adhan alerts.
class AlertHealth {
  /// Notification permission granted and notifications not blocked for the app.
  final bool notificationsGranted;

  /// Alarms can fire at the exact minute (Android 12+ "Alarms & reminders").
  final bool exactAlarmsAllowed;

  /// The app is exempt from battery optimisation.
  final bool batteryUnrestricted;

  const AlertHealth({
    required this.notificationsGranted,
    required this.exactAlarmsAllowed,
    required this.batteryUnrestricted,
  });

  static const AlertHealth allGood = AlertHealth(
    notificationsGranted: true,
    exactAlarmsAllowed: true,
    batteryUnrestricted: true,
  );

  bool get canAlertOnTime => notificationsGranted && exactAlarmsAllowed;
}
