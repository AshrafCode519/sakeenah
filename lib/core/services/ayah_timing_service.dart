import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Timing window in milliseconds for one ayah within a whole-surah recording.
class AyahTimingSegment {
  final int ayah;
  final int startMs;
  final int endMs;

  const AyahTimingSegment({
    required this.ayah,
    required this.startMs,
    required this.endMs,
  });
}

/// Fetches, caches, and queries per-ayah timing data from mp3quran.net so
/// whole-surah recitations (such as Sheikh Mahmoud Ali Al-Banna's Egyptian
/// Radio Mujawwad) highlight each ayah and turn Mushaf pages at exact times.
class AyahTimingService {
  AyahTimingService._();
  static final AyahTimingService instance = AyahTimingService._();

  /// mp3quran.net `ayat_timing` read ID for Mahmoud Ali Al-Banna (Al-Mujawwad).
  static const int bannaMujawwadReadId = 122;

  static const String _prefsPrefix = 'ayah_timing_v1_';
  final Map<String, List<AyahTimingSegment>> _memoryCache = {};

  @visibleForTesting
  void clearMemoryCache() => _memoryCache.clear();

  /// Parses the JSON array returned by `mp3quran.net/api/v3/ayat_timing`.
  static List<AyahTimingSegment> parseTimingJson(String jsonBody) {
    try {
      final decoded = jsonDecode(jsonBody);
      if (decoded is! List) return const [];
      final segments = <AyahTimingSegment>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final ayah = _asInt(item['ayah']);
        final startMs = _asInt(item['start_time']);
        final endMs = _asInt(item['end_time']);
        if (ayah == null || ayah < 1 || startMs == null || endMs == null) {
          continue;
        }
        if (endMs <= startMs) continue;
        segments.add(
          AyahTimingSegment(ayah: ayah, startMs: startMs, endMs: endMs),
        );
      }
      segments.sort((a, b) => a.startMs.compareTo(b.startMs));
      return segments;
    } catch (_) {
      return const [];
    }
  }

  static int? _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.round();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }

  /// Binary-searches [segments] (sorted by [AyahTimingSegment.startMs]) for
  /// the ayah being recited at [positionMs]. Returns `null` if [segments] is
  /// empty or [positionMs] precedes the first ayah.
  static int? findAyahAtPosition(
    List<AyahTimingSegment> segments,
    int positionMs,
  ) {
    if (segments.isEmpty || positionMs < 0) return null;
    if (positionMs < segments.first.startMs) return null;

    int lo = 0;
    int hi = segments.length - 1;
    int best = 0;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (segments[mid].startMs <= positionMs) {
        best = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return segments[best].ayah;
  }

  /// Returns cached or freshly fetched timing segments for [surahNumber] and
  /// [readId], or an empty list if offline or unavailable.
  Future<List<AyahTimingSegment>> getTimingForSurah({
    required int surahNumber,
    int readId = bannaMujawwadReadId,
    http.Client? client,
  }) async {
    final surah = surahNumber.clamp(1, 114);
    final cacheKey = '${readId}_$surah';
    final mem = _memoryCache[cacheKey];
    if (mem != null) return mem;

    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString('$_prefsPrefix$cacheKey');
      if (stored != null && stored.isNotEmpty) {
        final parsed = parseTimingJson(stored);
        if (parsed.isNotEmpty) {
          _memoryCache[cacheKey] = parsed;
          return parsed;
        }
      }

      final uri = Uri.parse(
        'https://www.mp3quran.net/api/v3/ayat_timing?surah=$surah&read=$readId',
      );
      final ownClient = client == null;
      final httpClient = client ?? http.Client();
      try {
        final res = await httpClient
            .get(uri)
            .timeout(const Duration(seconds: 10));
        if (res.statusCode == 200 && res.body.isNotEmpty) {
          final parsed = parseTimingJson(res.body);
          if (parsed.isNotEmpty) {
            _memoryCache[cacheKey] = parsed;
            await prefs.setString('$_prefsPrefix$cacheKey', res.body);
            return parsed;
          }
        }
      } finally {
        if (ownClient) httpClient.close();
      }
    } catch (_) {}

    return const [];
  }
}
