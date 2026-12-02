import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class StorageService {
  static StorageService? _instance;
  static SharedPreferences? _prefs;

  StorageService._();

  static Future<StorageService> getInstance() async {
    _instance ??= StorageService._();
    _prefs ??= await SharedPreferences.getInstance();
    return _instance!;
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
  }

  Future<void> setEveningWirdDone(bool value) async {
    await _prefs?.setBool('wird_evening_${_todayKey()}', value);
  }

  Future<void> markQuranPageRead(int pageNumber) async {
    final key = 'wird_quran_pages_${_todayKey()}';
    final pages = (_prefs?.getStringList(key) ?? <String>[]).toSet();
    final pageStr = pageNumber.toString();
    if (!pages.contains(pageStr)) {
      pages.add(pageStr);
      await _prefs?.setStringList(key, pages.toList());
    }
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

  // --- Audio Reciter ---
  String get selectedReciter => _prefs?.getString('selected_reciter') ?? 'ar.alafasy';

  Future<void> setSelectedReciter(String reciter) async {
    await _prefs?.setString('selected_reciter', reciter);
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

  String _todayKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month}-${now.day}';
  }
}
