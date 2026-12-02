import 'dart:io';
import 'package:http/http.dart' as http;

class AudioCacheHelper {
  static Future<Directory> _cacheDir(String reciter) async {
    final safeReciter = reciter.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    final basePath = (home != null && home.isNotEmpty)
        ? '$home${Platform.pathSeparator}.sakeenah_cache${Platform.pathSeparator}audio${Platform.pathSeparator}$safeReciter'
        : '${Directory.systemTemp.path}${Platform.pathSeparator}sakeenah_audio${Platform.pathSeparator}$safeReciter';
    final dir = Directory(basePath);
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
      final file = File('${dir.path}${Platform.pathSeparator}$globalAyahNumber.mp3');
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
      final file = File('${dir.path}${Platform.pathSeparator}$globalAyahNumber.mp3');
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
}
