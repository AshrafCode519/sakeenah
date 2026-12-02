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
}
