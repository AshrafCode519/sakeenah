class AudioCacheHelper {
  /// Same rule as the io version.
  static bool isCompleteDownload({
    required int received,
    required int expected,
    int minimumBytes = 4097,
  }) {
    if (received < minimumBytes) return false;
    if (expected > 0 && received < expected) return false;
    return true;
  }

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

  static Future<Set<int>> getCachedAyahSet(String reciter) async => const {};

  static Future<Set<int>> getCachedMujawwadSurahSet(String reciter) async =>
      const {};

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
    String url, {
    void Function(int receivedBytes, int totalBytes)? onProgress,
    bool Function()? isCancelled,
  }) async =>
      false;

  static Future<({int filesCount, int totalBytes})> getCacheStats([
    String? reciter,
  ]) async =>
      (filesCount: 0, totalBytes: 0);

  static Future<void> clearCache([String? reciter]) async {}
}
