class PlatformUpdater {
  static String get platformKey => 'web';
  static String get platformDisplayName => 'Web';
  static bool get supportsDirectDownload => false;
  static bool get supportsSilentInstall => false;

  static dynamic pickBestAsset(List<dynamic> assets) => null;

  static Future<bool> openUrl(String url) async => false;

  static Future<String?> downloadAsset({
    required dynamic asset,
    required void Function(int receivedBytes, int totalBytes) onProgress,
    bool Function()? isCancelled,
  }) async =>
      null;

  static Future<String?> computeFileSha256(String filePath) async => null;

  static Future<bool> verifyFileSha256(
    String filePath,
    String expectedSha256,
  ) async =>
      false;

  static Future<bool> installSilentlyAndExit(String filePath) async => false;

  static Future<String> installAndroidPackage(String filePath) async => 'failed';

  static Future<bool> openDownloadedFile(String filePath) async => false;

  static Future<bool> openContainingFolder(String filePath) async => false;
}
