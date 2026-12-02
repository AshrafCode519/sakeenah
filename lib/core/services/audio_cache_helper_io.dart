import 'dart:io';
import 'package:http/http.dart' as http;

class AudioCacheHelper {
  static Future<Directory> _rootCacheDir() async {
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    final basePath = (home != null && home.isNotEmpty)
        ? '$home${Platform.pathSeparator}.sakeenah_cache${Platform.pathSeparator}audio'
        : '${Directory.systemTemp.path}${Platform.pathSeparator}sakeenah_audio';
    final dir = Directory(basePath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static Future<Directory> _cacheDir(String reciter) async {
    final safeReciter = reciter.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final root = await _rootCacheDir();
    final dir = Directory('${root.path}${Platform.pathSeparator}$safeReciter');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static Future<String?> getCachedAyahFilePath(
    String reciter,
    int globalAyahNumber,
  ) async {
    try {
      final dir = await _cacheDir(reciter);
      final file =
          File('${dir.path}${Platform.pathSeparator}$globalAyahNumber.mp3');
      if (await file.exists() && await file.length() > 512) {
        return file.path;
      }
    } catch (_) {}
    return null;
  }

  static Future<bool> downloadAyahToCache(
    String reciter,
    int globalAyahNumber,
    String url,
  ) async {
    try {
      final existing = await getCachedAyahFilePath(reciter, globalAyahNumber);
      if (existing != null) return true;
      final dir = await _cacheDir(reciter);
      final file =
          File('${dir.path}${Platform.pathSeparator}$globalAyahNumber.mp3');
      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 20));
      if (response.statusCode == 200 && response.bodyBytes.length > 512) {
        await file.writeAsBytes(response.bodyBytes, flush: true);
        return true;
      }
    } catch (_) {}
    return false;
  }

  static Future<int> getCachedSurahCount(
    String reciter,
    List<int> globalAyahNumbers,
  ) async {
    int count = 0;
    for (final num in globalAyahNumbers) {
      if (await getCachedAyahFilePath(reciter, num) != null) {
        count++;
      }
    }
    return count;
  }

  static Future<String?> getCachedSurahFilePath(
    String reciter,
    int surahNumber,
  ) async {
    try {
      final dir = await _cacheDir(reciter);
      final file =
          File('${dir.path}${Platform.pathSeparator}surah_$surahNumber.mp3');
      if (await file.exists() && await file.length() > 4096) {
        return file.path;
      }
    } catch (_) {}
    return null;
  }

  static Future<bool> downloadSurahFileToCache(
    String reciter,
    int surahNumber,
    String url,
  ) async {
    try {
      final existing = await getCachedSurahFilePath(reciter, surahNumber);
      if (existing != null) return true;
      final dir = await _cacheDir(reciter);
      final file =
          File('${dir.path}${Platform.pathSeparator}surah_$surahNumber.mp3');
      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(minutes: 4));
      if (response.statusCode == 200 && response.bodyBytes.length > 4096) {
        await file.writeAsBytes(response.bodyBytes, flush: true);
        return true;
      }
    } catch (_) {}
    return false;
  }

  static Future<({int filesCount, int totalBytes})> getCacheStats([
    String? reciter,
  ]) async {
    try {
      final dir = reciter != null
          ? await _cacheDir(reciter)
          : await _rootCacheDir();
      if (!await dir.exists()) return (filesCount: 0, totalBytes: 0);
      int count = 0;
      int bytes = 0;
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is File && entity.path.endsWith('.mp3')) {
          count++;
          bytes += await entity.length();
        }
      }
      return (filesCount: count, totalBytes: bytes);
    } catch (_) {
      return (filesCount: 0, totalBytes: 0);
    }
  }

  static Future<void> clearCache([String? reciter]) async {
    try {
      final dir = reciter != null
          ? await _cacheDir(reciter)
          : await _rootCacheDir();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }
}
