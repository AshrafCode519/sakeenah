import '../../models/app_update_info.dart';

class PlatformUpdater {
  static String get platformKey => 'web';
  static String get platformDisplayName => 'Web';
  static bool get supportsDirectDownload => false;

  static UpdateAsset? pickBestAsset(List<UpdateAsset> assets) => null;

  static Future<bool> openUrl(String url) async => false;

  static Future<String?> downloadAsset({
    required UpdateAsset asset,
    required void Function(int receivedBytes, int totalBytes) onProgress,
    bool Function()? isCancelled,
  }) async {
    return null;
  }

  static Future<bool> openDownloadedFile(String filePath) async => false;

  static Future<bool> openContainingFolder(String filePath) async => false;
}
