class AudioCacheHelper {
  static Future<String?> getCachedAyahFilePath(
    String reciter,
    int globalAyahNumber,
  ) async =>
      null;

  static Future<bool> downloadAyahToCache(
    String reciter,
    int globalAyahNumber,
    String url,
  ) async =>
      false;

  static Future<int> getCachedSurahCount(
    String reciter,
    List<int> globalAyahNumbers,
  ) async =>
      0;

  static Future<String?> getCachedSurahFilePath(
    String reciter,
    int surahNumber,
  ) async =>
      null;

  static Future<bool> downloadSurahFileToCache(
    String reciter,
    int surahNumber,
    String url,
  ) async =>
      false;

  static Future<({int filesCount, int totalBytes})> getCacheStats([
    String? reciter,
  ]) async =>
      (filesCount: 0, totalBytes: 0);

  static Future<void> clearCache([String? reciter]) async {}
}
