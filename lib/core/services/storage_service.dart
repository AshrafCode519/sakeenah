import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/khatmah_plan.dart';
import '../../models/location_model.dart';
import '../../models/quran_bookmark.dart';

class StorageService {
  static StorageService? _instance;
  static SharedPreferences? _prefs;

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

  // --- Khatmah & Reading Bookmark ---
  int get bookmarkSurah => _prefs?.getInt('bookmark_surah') ?? 1;
  int get bookmarkAyah => _prefs?.getInt('bookmark_ayah') ?? 1;
  int get bookmarkPage => _prefs?.getInt('bookmark_page') ?? 1;

  Future<void> saveBookmark({required int surah, required int ayah, int page = 1}) async {
    await _prefs?.setInt('bookmark_surah', surah);
    await _prefs?.setInt('bookmark_ayah', ayah);
    await _prefs?.setInt('bookmark_page', page);
  }

  // --- Tasbih / Masbaha ---
  int get totalTasbihCount => _prefs?.getInt('total_tasbih_count') ?? 0;
  int get dailyTasbihCount => _prefs?.getInt('daily_tasbih_${_todayKey()}') ?? 0;
  int get masbahaCurrentCounter => _prefs?.getInt('masbaha_counter') ?? 0;
  int get masbahaRoundCount => _prefs?.getInt('masbaha_rounds_${_todayKey()}') ?? 0;
  int get masbahaTarget => _prefs?.getInt('masbaha_target') ?? 33;
  String? get masbahaDhikr => _prefs?.getString('masbaha_dhikr');
  bool get masbahaVibration => _prefs?.getBool('masbaha_vibration') ?? true;

  Future<void> incrementTasbih() async {
    final total = totalTasbihCount + 1;
    final daily = dailyTasbihCount + 1;
    await _prefs?.setInt('total_tasbih_count', total);
    await _prefs?.setInt('daily_tasbih_${_todayKey()}', daily);
    await _syncTodayHistory();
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

  Future<void> markQuranPageRead(int pageNumber) async {
    final key = 'wird_quran_pages_${_todayKey()}';
    final pages = (_prefs?.getStringList(key) ?? <String>[]).toSet();
    final pageStr = pageNumber.toString();
    if (!pages.contains(pageStr)) {
      pages.add(pageStr);
      await _prefs?.setStringList(key, pages.toList());
      await _syncTodayHistory();
    }
    await advanceKhatmahIfAhead(pageNumber);
  }

  Future<void> addDailyQuranPage() async {
    final current = _prefs?.getInt('wird_quran_${_todayKey()}') ?? 0;
    await _prefs?.setInt('wird_quran_${_todayKey()}', current + 1);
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
  Map<int, String> loadPersistedTafseerMap() {
    final raw = _prefs?.getString('persisted_tafseer_cache_v1');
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

  Future<void> savePersistedTafseerBatch(Map<int, String> entries) async {
    if (entries.isEmpty) return;
    final current = loadPersistedTafseerMap();
    current.addAll(entries);
    // Keep cache bounded (~6236 max is fine, guard against corrupt huge bloat)
    final serialized = <String, String>{};
    current.forEach((k, v) => serialized[k.toString()] = v);
    await _prefs?.setString('persisted_tafseer_cache_v1', jsonEncode(serialized));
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

  Future<void> advanceKhatmahIfAhead(int pageNumber) async {
    final plan = getKhatmahPlan();
    if (plan == null || !plan.isActive) return;
    final clamped = pageNumber.clamp(1, KhatmahPlan.totalMushafPages);
    if (clamped > plan.currentPage && clamped >= plan.startPage) {
      await saveKhatmahPlan(plan.copyWith(currentPage: clamped));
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
    var cursor = DateTime(ref.year, ref.month, ref.day);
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
        .map((d) => DateTime(d.year, d.month, d.day))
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
  bool get athanSoundEnabled => _prefs?.getBool('athan_sound_enabled') ?? true;
  Future<void> setAthanSoundEnabled(bool value) async {
    await _prefs?.setBool('athan_sound_enabled', value);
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

  LocationModel? getCustomLocation() {
    final raw = _prefs?.getString('custom_prayer_location_v1');
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return LocationModel(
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
      );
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
      jsonEncode({
        'country': loc.country,
        'city': loc.city,
        'governorate': loc.governorate,
        'latitude': loc.latitude,
        'longitude': loc.longitude,
        'utcOffset': loc.utcOffset,
        'methodName': loc.methodName,
        'methodId': loc.methodId,
        'fajrAngle': loc.fajrAngle,
        'ishaAngle': loc.ishaAngle,
        'ishaInterval90': loc.ishaInterval90,
      }),
    );
  }

  // --- Full JSON Backup & Restore ---
  String exportBackupJson() {
    final payload = {
      'app': 'sakeenah',
      'backupVersion': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'bookmark': {
        'surah': bookmarkSurah,
        'ayah': bookmarkAyah,
        'page': bookmarkPage,
      },
      'bookmarks': getBookmarks().map((b) => b.toJson()).toList(),
      'ayahNotes': getAllAyahNotes().map((k, v) => MapEntry(k.toString(), v)),
      'khatmahPlan': getKhatmahPlan()?.toJson(),
      'history': getHistoryMap().map((k, v) => MapEntry(k, v.toJson())),
      'totalTasbihCount': totalTasbihCount,
      'settings': {
        'isDarkMode': isDarkMode,
        'selectedReciter': selectedReciter,
        'floatingAthkarEnabled': floatingAthkarEnabled,
        'floatingIntervalMinutes': floatingIntervalMinutes,
        'systemNotificationsEnabled': systemNotificationsEnabled,
        'prayerNotificationsEnabled': prayerNotificationsEnabled,
        'athanSoundEnabled': athanSoundEnabled,
        'minimizeToTrayOnClose': minimizeToTrayOnClose,
        'doublePageDesktopMushaf': doublePageDesktopMushaf,
        'tajweedColorsEnabled': tajweedColorsEnabled,
        'hifzFirstWordHint': hifzFirstWordHint,
        'syncMushafPageWithSurahAudio': syncMushafPageWithSurahAudio,
        'prayerCalculationMethodOverride': prayerCalculationMethodOverride,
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
          surah: (bm['surah'] as num?)?.toInt() ?? 1,
          ayah: (bm['ayah'] as num?)?.toInt() ?? 1,
          page: (bm['page'] as num?)?.toInt() ?? 1,
        );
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

      final plan = decoded['khatmahPlan'] as Map<String, dynamic>?;
      if (plan != null) {
        await saveKhatmahPlan(KhatmahPlan.fromJson(plan));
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
      }

      final totalTasbih = (decoded['totalTasbihCount'] as num?)?.toInt();
      if (totalTasbih != null && totalTasbih >= 0) {
        await _prefs?.setInt('total_tasbih_count', totalTasbih);
      }

      final settings = decoded['settings'] as Map<String, dynamic>?;
      if (settings != null) {
        if (settings['isDarkMode'] is bool) {
          await setDarkMode(settings['isDarkMode'] as bool);
        }
        if (settings['selectedReciter'] is String) {
          await setSelectedReciter(settings['selectedReciter'] as String);
        }
        if (settings['floatingAthkarEnabled'] is bool) {
          await setFloatingAthkarEnabled(
            settings['floatingAthkarEnabled'] as bool,
          );
        }
        if (settings['floatingIntervalMinutes'] is num) {
          await setFloatingInterval(
            (settings['floatingIntervalMinutes'] as num).toInt(),
          );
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
