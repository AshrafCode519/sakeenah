import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/khatmah_plan.dart';
import '../../models/location_model.dart';
import '../../models/quran_bookmark.dart';
import '../utils/time_zone_rules.dart';
import 'adhan_sounds.dart';
import 'audio_service.dart';

class StorageService {
  static StorageService? _instance;
  static SharedPreferences? _prefs;
  Future<void> _writeQueue = Future<void>.value();

  StorageService._();

  static Future<StorageService> getInstance() async {
    _instance ??= StorageService._();
    _prefs ??= await SharedPreferences.getInstance();
    return _instance!;
  }

  /// Clears cached singleton state between isolated unit tests.
  static void resetForTests() {
    _instance = null;
    _prefs = null;
  }

  Future<T> _enqueueWrite<T>(Future<T> Function() action) {
    final prev = _writeQueue;
    final next = prev.catchError((_) {}).then((_) => action());
    _writeQueue = next.then((_) {}, onError: (_) {});
    return next;
  }

  // --- Khatmah & Reading Bookmark ---
  int get bookmarkSurah => _prefs?.getInt('bookmark_surah') ?? 1;
  int get bookmarkAyah => _prefs?.getInt('bookmark_ayah') ?? 1;
  int get bookmarkPage => _prefs?.getInt('bookmark_page') ?? 1;

  Future<void> saveBookmark({required int surah, required int ayah, int page = 1}) async {
    await _prefs?.setInt('bookmark_surah', surah);
    await _prefs?.setInt('bookmark_ayah', ayah);
    await _prefs?.setInt('bookmark_page', page);
  }

  /// The mushaf page the reader last showed, saved automatically. Null until
  /// the reader has been opened once.
  int? get lastReadPage {
    final page = _prefs?.getInt('last_read_page_v1');
    if (page == null || page < 1 || page > 604) return null;
    return page;
  }

  Future<void> setLastReadPage(int page) async {
    if (page < 1 || page > 604) return;
    if (_prefs?.getInt('last_read_page_v1') == page) return;
    await _prefs?.setInt('last_read_page_v1', page);
  }

  /// Starts a new khatmah from Al-Fatihah: the bookmark and the "continue
  /// reading" page go back to page 1, and a khatmah plan, if there is one,
  /// restarts today with the same target length.
  Future<void> restartKhatmahFromBeginning({DateTime? now}) async {
    await saveBookmark(surah: 1, ayah: 1, page: 1);
    await setLastReadPage(1);
    final plan = getKhatmahPlan();
    if (plan != null) {
      await saveKhatmahPlan(plan.copyWith(
        isActive: true,
        isCompleted: false,
        startDate: now ?? DateTime.now(),
        startPage: 1,
        currentPage: 1,
      ));
    }
  }

  /// Multiplier for the Quran text in the card (ayah-by-ayah) view.
  static const double minQuranTextScale = 0.85;
  static const double maxQuranTextScale = 1.6;
  double get quranTextScale =>
      (_prefs?.getDouble('quran_text_scale_v1') ?? 1.0)
          .clamp(minQuranTextScale, maxQuranTextScale);
  Future<void> setQuranTextScale(double value) async {
    await _prefs?.setDouble(
      'quran_text_scale_v1',
      value.clamp(minQuranTextScale, maxQuranTextScale),
    );
  }

  // --- Tasbih / Masbaha ---
  int get totalTasbihCount => _prefs?.getInt('total_tasbih_count') ?? 0;
  int get dailyTasbihCount => _prefs?.getInt('daily_tasbih_${_todayKey()}') ?? 0;
  int get masbahaCurrentCounter => _prefs?.getInt('masbaha_counter') ?? 0;
  int get masbahaRoundCount => _prefs?.getInt('masbaha_rounds_${_todayKey()}') ?? 0;
  int get masbahaTarget => _prefs?.getInt('masbaha_target') ?? 33;
  String? get masbahaDhikr => _prefs?.getString('masbaha_dhikr');
  bool get masbahaVibration => _prefs?.getBool('masbaha_vibration') ?? true;

  Future<void> incrementTasbih() {
    return _enqueueWrite(() async {
      final total = totalTasbihCount + 1;
      final daily = dailyTasbihCount + 1;
      await _prefs?.setInt('total_tasbih_count', total);
      await _prefs?.setInt('daily_tasbih_${_todayKey()}', daily);
      await _syncTodayHistory();
    });
  }

  /// Takes back one mistaken tap (never below zero).
  Future<void> decrementTasbih() {
    return _enqueueWrite(() async {
      final total = totalTasbihCount;
      final daily = dailyTasbihCount;
      if (total > 0) await _prefs?.setInt('total_tasbih_count', total - 1);
      if (daily > 0) {
        await _prefs?.setInt('daily_tasbih_${_todayKey()}', daily - 1);
      }
      await _syncTodayHistory();
    });
  }

  Future<void> saveMasbahaState({
    required int counter,
    required int roundCount,
    required int target,
    required String dhikr,
    required bool vibration,
  }) async {
    await _prefs?.setInt('masbaha_counter', counter);
    await _prefs?.setInt('masbaha_rounds_${_todayKey()}', roundCount);
    await _prefs?.setInt('masbaha_target', target);
    await _prefs?.setString('masbaha_dhikr', dhikr);
    await _prefs?.setBool('masbaha_vibration', vibration);
  }

  Future<void> resetDailyTasbih() async {
    await _prefs?.setInt('daily_tasbih_${_todayKey()}', 0);
    await _prefs?.setInt('masbaha_rounds_${_todayKey()}', 0);
    await _syncTodayHistory();
  }

  // --- Daily Wird Rings Tracker ---
  bool get morningWirdDone => _prefs?.getBool('wird_morning_${_todayKey()}') ?? false;
  bool get eveningWirdDone => _prefs?.getBool('wird_evening_${_todayKey()}') ?? false;
  int get dailyQuranPages {
    final uniquePages = _prefs?.getStringList('wird_quran_pages_${_todayKey()}');
    if (uniquePages != null) return uniquePages.length;
    return _prefs?.getInt('wird_quran_${_todayKey()}') ?? 0;
  }

  Future<void> setMorningWirdDone(bool value) async {
    await _prefs?.setBool('wird_morning_${_todayKey()}', value);
    await _syncTodayHistory();
  }

  Future<void> setEveningWirdDone(bool value) async {
    await _prefs?.setBool('wird_evening_${_todayKey()}', value);
    await _syncTodayHistory();
  }

  /// Records [pageNumber] in today's reading ring. This does not move the
  /// Khatmah plan; see [creditKhatmahPageRead].
  Future<void> markQuranPageRead(int pageNumber) {
    return _enqueueWrite(() async {
      final key = 'wird_quran_pages_${_todayKey()}';
      final pages = (_prefs?.getStringList(key) ?? <String>[]).toSet();
      final pageStr = pageNumber.toString();
      if (!pages.contains(pageStr)) {
        pages.add(pageStr);
        await _prefs?.setStringList(key, pages.toList());
        await _syncTodayHistory();
      }
    });
  }

  Future<void> addDailyQuranPage() {
    return _enqueueWrite(() async {
      final current = _prefs?.getInt('wird_quran_${_todayKey()}') ?? 0;
      await _prefs?.setInt('wird_quran_${_todayKey()}', current + 1);
      await _syncTodayHistory();
    });
  }

  // --- Daily Athkar Progress ---
  Map<String, int> getAthkarProgress(String categoryKey) {
    final raw = _prefs?.getString('athkar_progress_${categoryKey}_${_todayKey()}');
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, (v as num).toInt()));
    } catch (_) {
      return {};
    }
  }

  Future<void> saveAthkarProgress(String categoryKey, Map<String, int> counts) async {
    await _prefs?.setString(
      'athkar_progress_${categoryKey}_${_todayKey()}',
      jsonEncode(counts),
    );
  }

  // --- Audio Reciter & Mushaf Study Modes ---
  String get selectedReciter =>
      _prefs?.getString('selected_reciter') ?? 'banna.egypt_radio';

  Future<void> setSelectedReciter(String reciter) async {
    await _prefs?.setString('selected_reciter', reciter);
  }

  bool get tajweedColorsEnabled =>
      _prefs?.getBool('tajweed_colors_enabled') ?? false;

  Future<void> setTajweedColorsEnabled(bool enabled) async {
    await _prefs?.setBool('tajweed_colors_enabled', enabled);
  }

  bool get hifzFirstWordHint =>
      _prefs?.getBool('hifz_first_word_hint') ?? true;

  Future<void> setHifzFirstWordHint(bool enabled) async {
    await _prefs?.setBool('hifz_first_word_hint', enabled);
  }

  bool get syncMushafPageWithSurahAudio =>
      _prefs?.getBool('sync_mushaf_page_surah_audio') ?? true;

  Future<void> setSyncMushafPageWithSurahAudio(bool enabled) async {
    await _prefs?.setBool('sync_mushaf_page_surah_audio', enabled);
  }

  // --- Floating Athkar & System Notifications Settings ---
  bool get floatingAthkarEnabled => _prefs?.getBool('floating_athkar_enabled') ?? true;
  int get floatingIntervalMinutes => _prefs?.getInt('floating_interval_minutes') ?? 15;
  bool get systemNotificationsEnabled =>
      _prefs?.getBool('system_notifications_enabled') ?? true;
  bool get prayerNotificationsEnabled =>
      _prefs?.getBool('prayer_notifications_enabled') ?? true;
  int get lastSystemDhikrNotificationMs =>
      _prefs?.getInt('last_system_dhikr_ms') ?? 0;
  int get systemDhikrIndex => _prefs?.getInt('system_dhikr_index') ?? 0;

  /// Periodic dhikr as system notifications. Separate from the in-app banner
  /// ([floatingAthkarEnabled]) and off until the user turns it on.
  bool get athkarNotificationsEnabled =>
      _prefs?.getBool('athkar_notifications_enabled') ?? false;

  static const List<int> athkarNotificationIntervals = [30, 60, 120, 180, 240];

  int get athkarNotificationIntervalMinutes {
    final v = _prefs?.getInt('athkar_notification_interval_minutes') ?? 60;
    return athkarNotificationIntervals.contains(v) ? v : 60;
  }

  Future<void> setAthkarNotificationsEnabled(bool value) async {
    await _prefs?.setBool('athkar_notifications_enabled', value);
  }

  Future<void> setAthkarNotificationIntervalMinutes(int minutes) async {
    await _prefs?.setInt('athkar_notification_interval_minutes', minutes);
  }

  Future<void> setFloatingAthkarEnabled(bool value) async {
    await _prefs?.setBool('floating_athkar_enabled', value);
  }

  Future<void> setFloatingInterval(int minutes) async {
    await _prefs?.setInt('floating_interval_minutes', minutes);
  }

  Future<void> setSystemNotificationsEnabled(bool value) async {
    await _prefs?.setBool('system_notifications_enabled', value);
  }

  Future<void> setPrayerNotificationsEnabled(bool value) async {
    await _prefs?.setBool('prayer_notifications_enabled', value);
  }

  Future<void> setLastSystemDhikrNotificationMs(int timestampMs) async {
    await _prefs?.setInt('last_system_dhikr_ms', timestampMs);
  }

  Future<void> setSystemDhikrIndex(int index) async {
    await _prefs?.setInt('system_dhikr_index', index);
  }

  bool wasPrayerNotifiedToday(String dateKey, String prayerEnglish) {
    final list = _prefs?.getStringList('notified_prayers_$dateKey');
    return list?.contains(prayerEnglish) ?? false;
  }

  Future<void> markPrayerNotifiedToday(String dateKey, String prayerEnglish) async {
    final key = 'notified_prayers_$dateKey';
    final set = (_prefs?.getStringList(key) ?? <String>[]).toSet();
    if (set.add(prayerEnglish)) {
      await _prefs?.setStringList(key, set.toList());
    }
  }

  // --- Country, Governorate & City for Prayer Times ---
  String get selectedCountry => _prefs?.getString('prayer_country') ?? 'مصر';
  String get selectedCity => _prefs?.getString('prayer_city') ?? 'القاهرة';
  String? get selectedGovernorate => _prefs?.getString('prayer_governorate');

  Future<void> setPrayerLocation(String country, String city, [String? governorate]) async {
    await _prefs?.setString('prayer_country', country);
    await _prefs?.setString('prayer_city', city);
    if (governorate != null) {
      await _prefs?.setString('prayer_governorate', governorate);
    } else {
      await _prefs?.remove('prayer_governorate');
    }
    await setPrayerLocationConfirmed(true);
  }

  /// Whether the user has chosen (or explicitly kept) a prayer location.
  /// Installs from before this flag existed count as confirmed if they ever
  /// picked a city or detected a location.
  bool get prayerLocationConfirmed =>
      _prefs?.getBool('prayer_location_confirmed_v1') ??
      ((_prefs?.containsKey('prayer_country') ?? false) ||
          (_prefs?.containsKey('custom_prayer_location_v1') ?? false));

  Future<void> setPrayerLocationConfirmed(bool value) async {
    await _prefs?.setBool('prayer_location_confirmed_v1', value);
  }

  // --- One-time permission prompts (Android) ---
  bool get notificationPermissionPrompted =>
      _prefs?.getBool('notification_permission_prompted_v1') ?? false;
  Future<void> setNotificationPermissionPrompted(bool value) async {
    await _prefs?.setBool('notification_permission_prompted_v1', value);
  }

  bool get exactAlarmPrompted =>
      _prefs?.getBool('exact_alarm_prompted_v1') ?? false;
  Future<void> setExactAlarmPrompted(bool value) async {
    await _prefs?.setBool('exact_alarm_prompted_v1', value);
  }

  // --- Cached Prayer Times ---
  String? getCachedPrayerTimesJson(String cacheKey) =>
      _prefs?.getString('prayer_cache_$cacheKey');

  Future<void> saveCachedPrayerTimesJson(String cacheKey, String jsonStr) async {
    await _prefs?.setString('prayer_cache_$cacheKey', jsonStr);
  }

  // --- App Updates ---
  bool get autoCheckUpdates => _prefs?.getBool('auto_check_updates') ?? true;
  int get lastUpdateCheckMs => _prefs?.getInt('last_update_check_ms') ?? 0;
  String? get skippedUpdateVersion => _prefs?.getString('skipped_update_version');
  String? get cachedLatestReleaseJson => _prefs?.getString('cached_latest_release_json');

  Future<void> setAutoCheckUpdates(bool value) async {
    await _prefs?.setBool('auto_check_updates', value);
  }

  Future<void> setLastUpdateCheckMs(int timestampMs) async {
    await _prefs?.setInt('last_update_check_ms', timestampMs);
  }

  Future<void> setSkippedUpdateVersion(String? version) async {
    if (version == null || version.isEmpty) {
      await _prefs?.remove('skipped_update_version');
    } else {
      await _prefs?.setString('skipped_update_version', version);
    }
  }

  /// The update version whose home-screen banner was closed. The banner
  /// stays hidden for that version and comes back for a newer one.
  String? get dismissedUpdateBannerVersion =>
      _prefs?.getString('dismissed_update_banner_version');

  Future<void> setDismissedUpdateBannerVersion(String version) async {
    await _prefs?.setString('dismissed_update_banner_version', version);
  }

  Future<void> saveCachedLatestReleaseJson(String jsonStr) async {
    await _prefs?.setString('cached_latest_release_json', jsonStr);
  }

  // --- Theme Mode ---
  bool get isDarkMode => _prefs?.getBool('is_dark_mode') ?? false;
  Future<void> setDarkMode(bool isDark) async {
    await _prefs?.setBool('is_dark_mode', isDark);
  }

  // --- Multi-Bookmarks & Personal Ayah Notes ---
  List<QuranBookmark> getBookmarks() {
    final raw = _prefs?.getString('quran_bookmarks_v1');
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(QuranBookmark.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveBookmarks(List<QuranBookmark> bookmarks) async {
    await _prefs?.setString(
      'quran_bookmarks_v1',
      jsonEncode(bookmarks.map((b) => b.toJson()).toList()),
    );
  }

  Future<void> addOrUpdateBookmark(QuranBookmark bookmark) async {
    final list = getBookmarks();
    final idx = list.indexWhere(
      (b) =>
          b.id == bookmark.id ||
          (b.surahNumber == bookmark.surahNumber &&
              b.ayahNumber == bookmark.ayahNumber),
    );
    if (idx != -1) {
      list[idx] = bookmark;
    } else {
      list.insert(0, bookmark);
    }
    await saveBookmarks(list);
  }

  Future<void> removeBookmark(String id) async {
    final list = getBookmarks()..removeWhere((b) => b.id == id);
    await saveBookmarks(list);
  }

  Map<int, String> getAllAyahNotes() {
    final raw = _prefs?.getString('ayah_notes_v1');
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final res = <int, String>{};
      decoded.forEach((k, v) {
        final id = int.tryParse(k);
        if (id != null && v is String && v.trim().isNotEmpty) {
          res[id] = v;
        }
      });
      return res;
    } catch (_) {
      return {};
    }
  }

  String? getAyahNote(int globalAyahNumber) => getAllAyahNotes()[globalAyahNumber];

  Future<void> saveAyahNote(int globalAyahNumber, String note) async {
    final notes = getAllAyahNotes();
    final trimmed = note.trim();
    if (trimmed.isEmpty) {
      notes.remove(globalAyahNumber);
    } else {
      notes[globalAyahNumber] = trimmed;
    }
    final serialized = <String, String>{};
    notes.forEach((k, v) => serialized[k.toString()] = v);
    await _prefs?.setString('ayah_notes_v1', jsonEncode(serialized));
  }

  // --- Persisted Offline Tafseer Cache ---
  String _tafseerStorageKey(String edition) {
    if (edition == 'ar.muyassar' || edition.trim().isEmpty) {
      return 'persisted_tafseer_cache_v1';
    }
    final safe = edition.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return 'persisted_tafseer_edition_$safe';
  }

  Map<int, String> loadPersistedTafseerMap({String edition = 'ar.muyassar'}) {
    final raw = _prefs?.getString(_tafseerStorageKey(edition));
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final map = <int, String>{};
      decoded.forEach((k, v) {
        final keyInt = int.tryParse(k);
        if (keyInt != null && v is String && v.isNotEmpty) {
          map[keyInt] = v;
        }
      });
      return map;
    } catch (_) {
      return {};
    }
  }

  Future<void> savePersistedTafseerBatch(
    Map<int, String> entries, {
    String edition = 'ar.muyassar',
  }) {
    if (entries.isEmpty) return Future<void>.value();
    return _enqueueWrite(() async {
      final current = loadPersistedTafseerMap(edition: edition);
      current.addAll(entries);
      final serialized = <String, String>{};
      current.forEach((k, v) => serialized[k.toString()] = v);
      await _prefs?.setString(
        _tafseerStorageKey(edition),
        jsonEncode(serialized),
      );
    });
  }

  // --- Khatmah Planner & Habit Streaks ---
  KhatmahPlan? getKhatmahPlan() {
    final raw = _prefs?.getString('khatmah_plan_v1');
    if (raw == null || raw.isEmpty) return null;
    try {
      return KhatmahPlan.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveKhatmahPlan(KhatmahPlan plan) async {
    await _prefs?.setString('khatmah_plan_v1', jsonEncode(plan.toJson()));
  }

  Future<void> clearKhatmahPlan() async {
    await _prefs?.remove('khatmah_plan_v1');
  }

  /// Credits [pageNumber] to the active Khatmah plan only when it is the page
  /// the plan is waiting for, so reading in order advances the plan while
  /// browsing, searching or jumping elsewhere in the mushaf does not.
  /// Returns true when the plan moved forward.
  Future<bool> creditKhatmahPageRead(int pageNumber) {
    return _enqueueWrite(() async {
      final plan = getKhatmahPlan();
      if (plan == null || !plan.isActive || plan.isCompleted) return false;
      if (pageNumber != plan.currentPage) return false;
      if (pageNumber >= KhatmahPlan.totalMushafPages) {
        await saveKhatmahPlan(plan.copyWith(isCompleted: true));
      } else {
        await saveKhatmahPlan(plan.copyWith(currentPage: pageNumber + 1));
      }
      return true;
    });
  }

  /// Lets the user correct where they are in the Khatmah plan.
  Future<void> setKhatmahCurrentPage(int pageNumber) {
    return _enqueueWrite(() async {
      final plan = getKhatmahPlan();
      if (plan == null) return;
      final page =
          pageNumber.clamp(plan.startPage, KhatmahPlan.totalMushafPages);
      await saveKhatmahPlan(
        plan.copyWith(currentPage: page, isCompleted: false),
      );
    });
  }

  Future<void> advanceKhatmahIfAhead(int pageNumber) async {
    final plan = getKhatmahPlan();
    if (plan == null || !plan.isActive) return;
    final clamped = pageNumber.clamp(1, KhatmahPlan.totalMushafPages);
    final reachedEnd = clamped >= KhatmahPlan.totalMushafPages && !plan.isCompleted;
    if (clamped > plan.currentPage && clamped >= plan.startPage) {
      await saveKhatmahPlan(plan.copyWith(
        currentPage: clamped,
        isCompleted: clamped >= KhatmahPlan.totalMushafPages,
      ));
    } else if (reachedEnd) {
      await saveKhatmahPlan(plan.copyWith(isCompleted: true));
    }
  }

  Map<String, DailyWirdHistoryEntry> getHistoryMap() {
    final raw = _prefs?.getString('history_days_v1');
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final map = <String, DailyWirdHistoryEntry>{};
      decoded.forEach((k, v) {
        if (v is Map<String, dynamic>) {
          map[k] = DailyWirdHistoryEntry.fromJson(k, v);
        }
      });
      return map;
    } catch (_) {
      return {};
    }
  }

  Future<void> saveHistoryMap(Map<String, DailyWirdHistoryEntry> entries) async {
    final serialized = <String, dynamic>{};
    entries.forEach((k, v) => serialized[k] = v.toJson());
    await _prefs?.setString('history_days_v1', jsonEncode(serialized));
  }

  Future<void> _syncTodayHistory() async {
    final map = getHistoryMap();
    final key = _isoTodayKey();
    map[key] = DailyWirdHistoryEntry(
      dateKey: key,
      quranPages: dailyQuranPages,
      tasbihCount: dailyTasbihCount,
      morningDone: morningWirdDone,
      eveningDone: eveningWirdDone,
    );
    await saveHistoryMap(map);
  }

  int getCurrentStreakDays({DateTime? now}) {
    final map = getHistoryMap();
    final ref = now ?? DateTime.now();
    var cursor = DateTime.utc(ref.year, ref.month, ref.day);
    int streak = 0;

    // Allow streak to continue if user hasn't finished today yet but yesterday was active.
    final todayIso = _formatIsoDate(cursor);
    if (!(map[todayIso]?.hasAnyActivity ?? false)) {
      cursor = cursor.subtract(const Duration(days: 1));
    }

    while (true) {
      final iso = _formatIsoDate(cursor);
      final entry = map[iso];
      if (entry != null && entry.hasAnyActivity) {
        streak++;
        cursor = cursor.subtract(const Duration(days: 1));
      } else {
        break;
      }
    }
    return streak;
  }

  int getLongestStreakDays() {
    final map = getHistoryMap();
    if (map.isEmpty) return 0;
    final activeDates = map.values
        .where((e) => e.hasAnyActivity)
        .map((e) => DateTime.tryParse(e.dateKey))
        .whereType<DateTime>()
        .map((d) => DateTime.utc(d.year, d.month, d.day))
        .toSet()
        .toList()
      ..sort();
    if (activeDates.isEmpty) return 0;

    int best = 1;
    int run = 1;
    for (int i = 1; i < activeDates.length; i++) {
      if (activeDates[i].difference(activeDates[i - 1]).inDays == 1) {
        run++;
        if (run > best) best = run;
      } else {
        run = 1;
      }
    }
    return best;
  }

  // --- Desktop, Audio, Prayer Method & Custom Location Settings ---

  /// Before 4.0 the only choice was the short chime (true) or the device's
  /// notification sound (false). It now only sets the default sound of users
  /// who never chose one (see [adhanSoundId]).
  bool get athanSoundEnabled => _prefs?.getBool('athan_sound_enabled') ?? true;
  Future<void> setAthanSoundEnabled(bool value) async {
    await _prefs?.setBool('athan_sound_enabled', value);
  }

  // --- Adhan sounds and per-prayer alerts ---

  /// The five prayers with an alert, by their English names.
  static const List<String> alertPrayers = [
    'Fajr',
    'Dhuhr',
    'Asr',
    'Maghrib',
    'Isha',
  ];

  String _soundIdOr(String key, String fallback) {
    final v = _prefs?.getString(key);
    return v != null && AdhanSounds.isKnownId(v) ? v : fallback;
  }

  /// The sound of the Dhuhr, Asr, Maghrib and Isha alerts. Users who had
  /// turned the chime off before 4.0 keep the device sound.
  String get adhanSoundId => _soundIdOr(
        'adhan_sound_id',
        athanSoundEnabled ? AdhanSounds.defaultRegularId : AdhanSounds.deviceId,
      );
  Future<void> setAdhanSoundId(String id) async {
    if (!AdhanSounds.isKnownId(id)) return;
    await _prefs?.setString('adhan_sound_id', id);
  }

  /// The sound of the Fajr alert.
  String get fajrAdhanSoundId => _soundIdOr(
        'fajr_adhan_sound_id',
        athanSoundEnabled ? AdhanSounds.defaultFajrId : AdhanSounds.deviceId,
      );
  Future<void> setFajrAdhanSoundId(String id) async {
    if (!AdhanSounds.isKnownId(id)) return;
    await _prefs?.setString('fajr_adhan_sound_id', id);
  }

  /// The user's own adhan file (copied into the app's storage), if any.
  String? get adhanCustomFilePath {
    final v = _prefs?.getString('adhan_custom_file_path');
    return v == null || v.isEmpty ? null : v;
  }

  /// The picked file's original name, to show in the settings.
  String? get adhanCustomFileName => _prefs?.getString('adhan_custom_file_name');

  Future<void> setAdhanCustomFile({String? path, String? name}) async {
    if (path == null || path.isEmpty) {
      await _prefs?.remove('adhan_custom_file_path');
      await _prefs?.remove('adhan_custom_file_name');
      return;
    }
    await _prefs?.setString('adhan_custom_file_path', path);
    await _prefs?.setString('adhan_custom_file_name', name ?? '');
  }

  /// How [prayer]'s alert behaves (adhan by default).
  PrayerAlertMode prayerAlertMode(String prayer) =>
      PrayerAlertMode.parse(_prefs?.getString('prayer_alert_mode_$prayer'));
  Future<void> setPrayerAlertMode(String prayer, PrayerAlertMode mode) async {
    if (!alertPrayers.contains(prayer)) return;
    await _prefs?.setString('prayer_alert_mode_$prayer', mode.name);
  }

  /// What [prayer]'s alert does with the current settings; null when it is
  /// off.
  PrayerAlertSpec? prayerAlertSpec(String prayer) {
    final fajr = prayer == 'Fajr';
    return AdhanSounds.resolve(
      mode: prayerAlertMode(prayer),
      soundId: fajr ? fajrAdhanSoundId : adhanSoundId,
      fajr: fajr,
      customFile: adhanCustomFilePath,
    );
  }

  static const List<int> prePrayerReminderOptions = [0, 5, 10, 15, 20, 30];

  /// Minutes before each adhan for a reminder; 0 is off (the default).
  int get prePrayerReminderMinutes {
    final v = _prefs?.getInt('pre_prayer_reminder_minutes') ?? 0;
    return prePrayerReminderOptions.contains(v) ? v : 0;
  }

  Future<void> setPrePrayerReminderMinutes(int minutes) async {
    if (!prePrayerReminderOptions.contains(minutes)) return;
    await _prefs?.setInt('pre_prayer_reminder_minutes', minutes);
  }

  bool get minimizeToTrayOnClose =>
      _prefs?.getBool('minimize_to_tray_on_close') ?? true;
  Future<void> setMinimizeToTrayOnClose(bool value) async {
    await _prefs?.setBool('minimize_to_tray_on_close', value);
  }

  bool get doublePageDesktopMushaf =>
      _prefs?.getBool('double_page_desktop_mushaf') ?? true;
  Future<void> setDoublePageDesktopMushaf(bool value) async {
    await _prefs?.setBool('double_page_desktop_mushaf', value);
  }

  /// Null or <= 0 means automatic method for the chosen location.
  int get prayerCalculationMethodOverride =>
      _prefs?.getInt('prayer_method_override') ?? 0;
  Future<void> setPrayerCalculationMethodOverride(int methodId) async {
    await _prefs?.setInt('prayer_method_override', methodId);
  }

  bool get useHanafiAsr => _prefs?.getBool('use_hanafi_asr') ?? false;
  Future<void> setUseHanafiAsr(bool value) async {
    await _prefs?.setBool('use_hanafi_asr', value);
  }

  int get hijriOffsetDays =>
      (_prefs?.getInt('hijri_offset_days') ?? 0).clamp(-2, 2);
  Future<void> setHijriOffsetDays(int days) async {
    await _prefs?.setInt('hijri_offset_days', days.clamp(-2, 2));
  }

  bool get qiyamReminderEnabled =>
      _prefs?.getBool('qiyam_reminder_enabled') ?? false;
  Future<void> setQiyamReminderEnabled(bool value) async {
    await _prefs?.setBool('qiyam_reminder_enabled', value);
  }

  bool get fastingReminderEnabled =>
      _prefs?.getBool('fasting_reminder_enabled') ?? false;
  Future<void> setFastingReminderEnabled(bool value) async {
    await _prefs?.setBool('fasting_reminder_enabled', value);
  }

  // --- Ramadan mode ---

  /// Shows the Ramadan card, the imsakiya entry and the iftar wording of the
  /// Maghrib alert from mid-Sha'ban to Eid. On by default.
  bool get ramadanModeEnabled =>
      _prefs?.getBool('ramadan_mode_enabled') ?? true;
  Future<void> setRamadanModeEnabled(bool value) async {
    await _prefs?.setBool('ramadan_mode_enabled', value);
  }

  /// A reminder before Fajr on Ramadan days. Off by default.
  bool get ramadanSuhoorReminderEnabled =>
      _prefs?.getBool('ramadan_suhoor_reminder_enabled') ?? false;
  Future<void> setRamadanSuhoorReminderEnabled(bool value) async {
    await _prefs?.setBool('ramadan_suhoor_reminder_enabled', value);
  }

  static const List<int> suhoorReminderMinuteOptions = [30, 45, 60, 90];

  /// Minutes before Fajr for the suhoor reminder.
  int get ramadanSuhoorReminderMinutes {
    final v = _prefs?.getInt('ramadan_suhoor_reminder_minutes') ?? 45;
    return suhoorReminderMinuteOptions.contains(v) ? v : 45;
  }

  Future<void> setRamadanSuhoorReminderMinutes(int minutes) async {
    if (!suhoorReminderMinuteOptions.contains(minutes)) return;
    await _prefs?.setInt('ramadan_suhoor_reminder_minutes', minutes);
  }

  static const String ramadanFastedKind = 'fasted';
  static const String ramadanTaraweehKind = 'taraweeh';

  /// `{hijriYear: {kind: [day, ...]}}`; kinds are [ramadanFastedKind] and
  /// [ramadanTaraweehKind].
  Map<String, Map<String, List<int>>> _ramadanTracker() {
    final raw = _prefs?.getString('ramadan_tracker_v1');
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return {};
      final out = <String, Map<String, List<int>>>{};
      decoded.forEach((year, kinds) {
        if (kinds is! Map<String, dynamic>) return;
        final perKind = <String, List<int>>{};
        kinds.forEach((kind, days) {
          if (days is! List) return;
          perKind[kind] = days
              .whereType<num>()
              .map((d) => d.toInt())
              .where((d) => d >= 1 && d <= 30)
              .toSet()
              .toList()
            ..sort();
        });
        out[year] = perKind;
      });
      return out;
    } catch (_) {
      return {};
    }
  }

  /// Ramadan days of [hijriYear] marked as [kind].
  Set<int> ramadanMarkedDays(int hijriYear, String kind) =>
      (_ramadanTracker()['$hijriYear']?[kind] ?? const <int>[]).toSet();

  Future<void> setRamadanDayMarked(
    int hijriYear,
    String kind,
    int day, {
    required bool marked,
  }) async {
    if (day < 1 || day > 30) return;
    final tracker = _ramadanTracker();
    final perKind = tracker.putIfAbsent('$hijriYear', () => {});
    final days = (perKind[kind] ?? const <int>[]).toSet();
    marked ? days.add(day) : days.remove(day);
    perKind[kind] = days.toList()..sort();
    await _prefs?.setString('ramadan_tracker_v1', jsonEncode(tracker));
  }

  List<int> getScheduledAlarmIds() {
    final raw = _prefs?.getStringList('scheduled_alarm_ids_v1');
    if (raw == null) return const [];
    return raw.map((s) => int.tryParse(s)).whereType<int>().toList();
  }

  Future<void> saveScheduledAlarmIds(List<int> ids) async {
    await _prefs?.setStringList(
      'scheduled_alarm_ids_v1',
      ids.map((id) => id.toString()).toList(),
    );
  }

  /// Removes expired per-day keys (prayer caches, notified flags, daily counters)
  /// older than [keepDays] while preserving `history_days_v1`.
  Future<void> pruneStaleDailyKeys({int keepDays = 14}) async {
    final prefs = _prefs;
    if (prefs == null) return;
    final now = DateTime.now();
    final cutoff = DateTime.utc(now.year, now.month, now.day)
        .subtract(Duration(days: keepDays));
    final dateTailRe = RegExp(r'(\d{4})-(\d{1,2})-(\d{1,2})$');

    for (final key in prefs.getKeys().toList()) {
      final isPrunable = key.startsWith('prayer_cache_') ||
          key.startsWith('notified_prayers_') ||
          key.startsWith('daily_tasbih_') ||
          key.startsWith('masbaha_rounds_') ||
          key.startsWith('wird_morning_') ||
          key.startsWith('wird_evening_') ||
          key.startsWith('wird_quran_') ||
          key.startsWith('athkar_progress_');
      if (!isPrunable) continue;

      final match = dateTailRe.firstMatch(key);
      if (match == null) continue;
      final y = int.tryParse(match.group(1)!);
      final m = int.tryParse(match.group(2)!);
      final d = int.tryParse(match.group(3)!);
      if (y == null || m == null || d == null) continue;
      final keyDate = DateTime.utc(y, m, d);
      if (keyDate.isBefore(cutoff)) {
        await prefs.remove(key);
      }
    }
  }

  /// Reads a saved location. Saves from before v3.2 may hold a summer-time
  /// offset; those are converted to the base offset the DST rules expect.
  static LocationModel _locationFromJson(Map<String, dynamic> m) {
    final tzRaw = m['timeZoneId'];
    final loc = LocationModel(
      country: m['country'] as String? ?? 'مخصص',
      city: m['city'] as String? ?? 'موقعك الحالي',
      governorate: m['governorate'] as String?,
      latitude: (m['latitude'] as num).toDouble(),
      longitude: (m['longitude'] as num).toDouble(),
      utcOffset: (m['utcOffset'] as num).toDouble(),
      methodName: m['methodName'] as String? ?? 'الحساب الفلكي المخصص',
      methodId: (m['methodId'] as num?)?.toInt() ?? 5,
      fajrAngle: (m['fajrAngle'] as num?)?.toDouble() ?? 18.0,
      ishaAngle: (m['ishaAngle'] as num?)?.toDouble() ?? 17.5,
      ishaInterval90: m['ishaInterval90'] as bool? ?? false,
      timeZoneId: tzRaw is String && tzRaw.isNotEmpty ? tzRaw : null,
    );
    if (m['offsetIsStandard'] == true) return loc;
    return loc.copyWith(utcOffset: TimeZoneRules.legacyBaseOffset(loc));
  }

  LocationModel? getCustomLocation() {
    final raw = _prefs?.getString('custom_prayer_location_v1');
    if (raw == null || raw.isEmpty) return null;
    try {
      return _locationFromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCustomLocation(LocationModel? loc) async {
    if (loc == null) {
      await _prefs?.remove('custom_prayer_location_v1');
      return;
    }
    await _prefs?.setString(
      'custom_prayer_location_v1',
      jsonEncode(loc.toJson()),
    );
    await setPrayerLocationConfirmed(true);
  }

  // --- Full JSON Backup & Restore ---
  String exportBackupJson() {
    final customLoc = getCustomLocation();
    final payload = {
      'app': 'sakeenah',
      'backupVersion': 2,
      'exportedAt': DateTime.now().toIso8601String(),
      'bookmark': {
        'surah': bookmarkSurah,
        'ayah': bookmarkAyah,
        'page': bookmarkPage,
      },
      'lastReadPage': lastReadPage,
      'bookmarks': getBookmarks().map((b) => b.toJson()).toList(),
      'ayahNotes': getAllAyahNotes().map((k, v) => MapEntry(k.toString(), v)),
      'khatmahPlan': getKhatmahPlan()?.toJson(),
      'history': getHistoryMap().map((k, v) => MapEntry(k, v.toJson())),
      'totalTasbihCount': totalTasbihCount,
      'ramadanTracker': _ramadanTracker(),
      'customLocation': customLoc?.toJson(),
      'settings': {
        'isDarkMode': isDarkMode,
        'selectedReciter': selectedReciter,
        'floatingAthkarEnabled': floatingAthkarEnabled,
        'floatingIntervalMinutes': floatingIntervalMinutes,
        'athkarNotificationsEnabled': athkarNotificationsEnabled,
        'athkarNotificationIntervalMinutes': athkarNotificationIntervalMinutes,
        'systemNotificationsEnabled': systemNotificationsEnabled,
        'prayerNotificationsEnabled': prayerNotificationsEnabled,
        'athanSoundEnabled': athanSoundEnabled,
        'adhanSoundId': adhanSoundId,
        'fajrAdhanSoundId': fajrAdhanSoundId,
        'prayerAlertModes': {
          for (final p in alertPrayers) p: prayerAlertMode(p).name,
        },
        'prePrayerReminderMinutes': prePrayerReminderMinutes,
        'minimizeToTrayOnClose': minimizeToTrayOnClose,
        'doublePageDesktopMushaf': doublePageDesktopMushaf,
        'tajweedColorsEnabled': tajweedColorsEnabled,
        'hifzFirstWordHint': hifzFirstWordHint,
        'syncMushafPageWithSurahAudio': syncMushafPageWithSurahAudio,
        'prayerCalculationMethodOverride': prayerCalculationMethodOverride,
        'useHanafiAsr': useHanafiAsr,
        'hijriOffsetDays': hijriOffsetDays,
        'qiyamReminderEnabled': qiyamReminderEnabled,
        'fastingReminderEnabled': fastingReminderEnabled,
        'ramadanModeEnabled': ramadanModeEnabled,
        'ramadanSuhoorReminderEnabled': ramadanSuhoorReminderEnabled,
        'ramadanSuhoorReminderMinutes': ramadanSuhoorReminderMinutes,
        'selectedCountry': selectedCountry,
        'selectedCity': selectedCity,
        'selectedGovernorate': selectedGovernorate,
      },
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<bool> importBackupJson(String rawJson) async {
    try {
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
      if (decoded['app'] != 'sakeenah') return false;

      final bm = decoded['bookmark'] as Map<String, dynamic>?;
      if (bm != null) {
        await saveBookmark(
          surah: ((bm['surah'] as num?)?.toInt() ?? 1).clamp(1, 114),
          ayah: ((bm['ayah'] as num?)?.toInt() ?? 1).clamp(1, 286),
          page: ((bm['page'] as num?)?.toInt() ?? 1).clamp(1, 604),
        );
      }

      final lastRead = decoded['lastReadPage'];
      if (lastRead is num) {
        await setLastReadPage(lastRead.toInt().clamp(1, 604));
      }

      final bms = decoded['bookmarks'] as List<dynamic>?;
      if (bms != null) {
        await saveBookmarks(
          bms
              .whereType<Map<String, dynamic>>()
              .map(QuranBookmark.fromJson)
              .toList(),
        );
      }

      final notes = decoded['ayahNotes'] as Map<String, dynamic>?;
      if (notes != null) {
        final serialized = <String, String>{};
        notes.forEach((k, v) {
          if (v is String && v.trim().isNotEmpty) {
            serialized[k] = v;
          }
        });
        await _prefs?.setString('ayah_notes_v1', jsonEncode(serialized));
      }

      if (decoded.containsKey('khatmahPlan')) {
        final plan = decoded['khatmahPlan'] as Map<String, dynamic>?;
        if (plan != null) {
          await saveKhatmahPlan(KhatmahPlan.fromJson(plan));
        } else {
          await clearKhatmahPlan();
        }
      }

      final history = decoded['history'] as Map<String, dynamic>?;
      if (history != null) {
        final parsed = <String, DailyWirdHistoryEntry>{};
        history.forEach((k, v) {
          if (v is Map<String, dynamic>) {
            parsed[k] = DailyWirdHistoryEntry.fromJson(k, v);
          }
        });
        await saveHistoryMap(parsed);
        final todayEntry = parsed[_isoTodayKey()];
        if (todayEntry != null) {
          await _prefs?.setInt(
            'daily_tasbih_${_todayKey()}',
            todayEntry.tasbihCount.clamp(0, 1000000),
          );
          await _prefs?.setBool(
            'wird_morning_${_todayKey()}',
            todayEntry.morningDone,
          );
          await _prefs?.setBool(
            'wird_evening_${_todayKey()}',
            todayEntry.eveningDone,
          );
          await _prefs?.setInt(
            'wird_quran_${_todayKey()}',
            todayEntry.quranPages.clamp(0, 604),
          );
          await _prefs?.remove('wird_quran_pages_${_todayKey()}');
        }
      }

      final totalTasbih = (decoded['totalTasbihCount'] as num?)?.toInt();
      if (totalTasbih != null && totalTasbih >= 0) {
        await _prefs?.setInt('total_tasbih_count', totalTasbih);
      }

      final ramadan = decoded['ramadanTracker'];
      if (ramadan is Map<String, dynamic>) {
        await _prefs?.setString('ramadan_tracker_v1', jsonEncode(ramadan));
        // Read back through the parser so bad entries are dropped.
        final cleaned = _ramadanTracker();
        await _prefs?.setString('ramadan_tracker_v1', jsonEncode(cleaned));
      }

      if (decoded.containsKey('customLocation')) {
        final cl = decoded['customLocation'] as Map<String, dynamic>?;
        if (cl != null &&
            cl['latitude'] is num &&
            cl['longitude'] is num &&
            cl['utcOffset'] is num) {
          await saveCustomLocation(_locationFromJson(cl));
        } else {
          await saveCustomLocation(null);
        }
      }

      final settings = decoded['settings'] as Map<String, dynamic>?;
      if (settings != null) {
        if (settings['isDarkMode'] is bool) {
          await setDarkMode(settings['isDarkMode'] as bool);
        }
        if (settings['selectedReciter'] is String) {
          final rawReciter = settings['selectedReciter'] as String;
          final validReciter =
              QuranAudioService.availableReciters.containsKey(rawReciter)
                  ? rawReciter
                  : QuranAudioService.defaultReciterId;
          await QuranAudioService().setReciter(validReciter);
        }
        if (settings['floatingAthkarEnabled'] is bool) {
          await setFloatingAthkarEnabled(
            settings['floatingAthkarEnabled'] as bool,
          );
        }
        if (settings['floatingIntervalMinutes'] is num) {
          await setFloatingInterval(
            (settings['floatingIntervalMinutes'] as num).toInt().clamp(5, 60),
          );
        }
        if (settings['athkarNotificationsEnabled'] is bool) {
          await setAthkarNotificationsEnabled(
            settings['athkarNotificationsEnabled'] as bool,
          );
        }
        if (settings['athkarNotificationIntervalMinutes'] is num) {
          final v =
              (settings['athkarNotificationIntervalMinutes'] as num).toInt();
          if (athkarNotificationIntervals.contains(v)) {
            await setAthkarNotificationIntervalMinutes(v);
          }
        }
        if (settings['systemNotificationsEnabled'] is bool) {
          await setSystemNotificationsEnabled(
            settings['systemNotificationsEnabled'] as bool,
          );
        }
        if (settings['prayerNotificationsEnabled'] is bool) {
          await setPrayerNotificationsEnabled(
            settings['prayerNotificationsEnabled'] as bool,
          );
        }
        if (settings['athanSoundEnabled'] is bool) {
          await setAthanSoundEnabled(settings['athanSoundEnabled'] as bool);
        }
        // The user's own file stays on the device it was picked on; a backup
        // that chose it falls back to the default recording elsewhere.
        if (settings['adhanSoundId'] is String) {
          await setAdhanSoundId(settings['adhanSoundId'] as String);
        }
        if (settings['fajrAdhanSoundId'] is String) {
          await setFajrAdhanSoundId(settings['fajrAdhanSoundId'] as String);
        }
        final modes = settings['prayerAlertModes'];
        if (modes is Map<String, dynamic>) {
          for (final p in alertPrayers) {
            final m = modes[p];
            if (m is String && PrayerAlertMode.values.any((v) => v.name == m)) {
              await setPrayerAlertMode(p, PrayerAlertMode.parse(m));
            }
          }
        }
        if (settings['prePrayerReminderMinutes'] is num) {
          await setPrePrayerReminderMinutes(
            (settings['prePrayerReminderMinutes'] as num).toInt(),
          );
        }
        if (settings['minimizeToTrayOnClose'] is bool) {
          await setMinimizeToTrayOnClose(
            settings['minimizeToTrayOnClose'] as bool,
          );
        }
        if (settings['doublePageDesktopMushaf'] is bool) {
          await setDoublePageDesktopMushaf(
            settings['doublePageDesktopMushaf'] as bool,
          );
        }
        if (settings['tajweedColorsEnabled'] is bool) {
          await setTajweedColorsEnabled(
            settings['tajweedColorsEnabled'] as bool,
          );
        }
        if (settings['hifzFirstWordHint'] is bool) {
          await setHifzFirstWordHint(
            settings['hifzFirstWordHint'] as bool,
          );
        }
        if (settings['syncMushafPageWithSurahAudio'] is bool) {
          await setSyncMushafPageWithSurahAudio(
            settings['syncMushafPageWithSurahAudio'] as bool,
          );
        }
        if (settings['prayerCalculationMethodOverride'] is num) {
          await setPrayerCalculationMethodOverride(
            (settings['prayerCalculationMethodOverride'] as num).toInt(),
          );
        }
        if (settings['useHanafiAsr'] is bool) {
          await setUseHanafiAsr(settings['useHanafiAsr'] as bool);
        }
        if (settings['hijriOffsetDays'] is num) {
          await setHijriOffsetDays(
            (settings['hijriOffsetDays'] as num).toInt(),
          );
        }
        if (settings['qiyamReminderEnabled'] is bool) {
          await setQiyamReminderEnabled(
            settings['qiyamReminderEnabled'] as bool,
          );
        }
        if (settings['fastingReminderEnabled'] is bool) {
          await setFastingReminderEnabled(
            settings['fastingReminderEnabled'] as bool,
          );
        }
        if (settings['ramadanModeEnabled'] is bool) {
          await setRamadanModeEnabled(settings['ramadanModeEnabled'] as bool);
        }
        if (settings['ramadanSuhoorReminderEnabled'] is bool) {
          await setRamadanSuhoorReminderEnabled(
            settings['ramadanSuhoorReminderEnabled'] as bool,
          );
        }
        if (settings['ramadanSuhoorReminderMinutes'] is num) {
          await setRamadanSuhoorReminderMinutes(
            (settings['ramadanSuhoorReminderMinutes'] as num).toInt(),
          );
        }
        final country = settings['selectedCountry'] as String?;
        final city = settings['selectedCity'] as String?;
        final gov = settings['selectedGovernorate'] as String?;
        if (country != null && city != null) {
          await setPrayerLocation(country, city, gov);
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  String _formatIsoDate(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  String _isoTodayKey() => _formatIsoDate(DateTime.now());

  String _todayKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month}-${now.day}';
  }
}
