import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../models/app_update_info.dart';
import 'platform_updater.dart';
import 'storage_service.dart';

class UpdateService {
  static const String currentVersion = '4.0.0';
  static const int currentBuildNumber = 11;
  static const String githubOwner = 'AshrafCode519';
  static const String githubRepo = 'sakeenah';
  static const Duration autoCheckInterval = Duration(hours: 12);

  static String get releasesPageUrl =>
      'https://github.com/$githubOwner/$githubRepo/releases';

  static String get latestReleaseApiUrl =>
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';

  static String get releasesListApiUrl =>
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases?per_page=5';

  static String get platformName =>
      kIsWeb ? 'Web' : PlatformUpdater.platformDisplayName;

  static bool get supportsDirectDownload =>
      !kIsWeb && PlatformUpdater.supportsDirectDownload;

  static bool get supportsSilentInstall =>
      !kIsWeb && PlatformUpdater.supportsSilentInstall;

  /// Normalizes a version tag like "v1.2.3+4" or "1.2.3-beta" into "1.2.3".
  static String normalizeVersion(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1);
    }
    final plusIdx = v.indexOf('+');
    if (plusIdx != -1) v = v.substring(0, plusIdx);
    final dashIdx = v.indexOf('-');
    if (dashIdx != -1) v = v.substring(0, dashIdx);
    return v.trim();
  }

  static String? _prereleaseTag(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) v = v.substring(1);
    final plusIdx = v.indexOf('+');
    if (plusIdx != -1) v = v.substring(0, plusIdx);
    final dashIdx = v.indexOf('-');
    if (dashIdx == -1) return null;
    final tag = v.substring(dashIdx + 1).trim().toLowerCase();
    return tag.isEmpty ? null : tag;
  }

  /// Compares two semantic version strings numerically, treating prereleases as lower than final.
  /// Returns > 0 if [a] > [b], < 0 if [a] < [b], 0 if equal.
  static int compareVersions(String a, String b) {
    final partsA = normalizeVersion(a)
        .split('.')
        .map((p) => int.tryParse(p) ?? 0)
        .toList();
    final partsB = normalizeVersion(b)
        .split('.')
        .map((p) => int.tryParse(p) ?? 0)
        .toList();

    final maxLen = partsA.length > partsB.length ? partsA.length : partsB.length;
    for (int i = 0; i < maxLen; i++) {
      final numA = i < partsA.length ? partsA[i] : 0;
      final numB = i < partsB.length ? partsB[i] : 0;
      if (numA != numB) return numA.compareTo(numB);
    }
    final preA = _prereleaseTag(a);
    final preB = _prereleaseTag(b);
    if (preA == null && preB != null) return 1;
    if (preA != null && preB == null) return -1;
    if (preA != null && preB != null) return preA.compareTo(preB);
    return 0;
  }

  static bool isNewerVersion(
    String remoteVersion, {
    String localVersion = currentVersion,
  }) {
    if (_prereleaseTag(remoteVersion) != null &&
        _prereleaseTag(localVersion) == null &&
        normalizeVersion(remoteVersion) == normalizeVersion(localVersion)) {
      return false;
    }
    return compareVersions(remoteVersion, localVersion) > 0;
  }

  /// Parses a GitHub Release JSON object into [AppUpdateInfo].
  static AppUpdateInfo? parseReleaseJson(
    Map<String, dynamic> json, {
    bool ignorePrerelease = true,
  }) {
    if (json['draft'] == true) return null;
    if (ignorePrerelease && json['prerelease'] == true) return null;
    final tagName = (json['tag_name'] as String? ?? '').trim();
    if (tagName.isEmpty) return null;

    final rawAssets = (json['assets'] as List<dynamic>?) ?? const [];
    final assets = rawAssets
        .whereType<Map<String, dynamic>>()
        .map(UpdateAsset.fromJson)
        .where((a) => a.name.isNotEmpty && a.downloadUrl.isNotEmpty)
        .toList();

    final publishedRaw = json['published_at'] as String?;
    return AppUpdateInfo(
      version: normalizeVersion(tagName),
      tagName: tagName,
      releaseName: (json['name'] as String? ?? '').trim().isNotEmpty
          ? (json['name'] as String).trim()
          : tagName,
      changelog: (json['body'] as String? ?? '').trim(),
      htmlUrl: (json['html_url'] as String? ?? '').trim().isNotEmpty
          ? (json['html_url'] as String).trim()
          : releasesPageUrl,
      publishedAt: publishedRaw != null ? DateTime.tryParse(publishedRaw) : null,
      assets: assets,
    );
  }

  /// Cleans Markdown syntax and strips English "Full Changelog" lines so the
  /// in-app update dialog reads naturally in Arabic.
  static String formatChangelogForDisplay(String raw) {
    if (raw.trim().isEmpty) return '';
    final lines = <String>[];
    for (final rawLine in raw.split('\n')) {
      var line = rawLine.trim();
      if (line.isEmpty) {
        if (lines.isNotEmpty && lines.last.isNotEmpty) lines.add('');
        continue;
      }
      if (RegExp(r'^\*{0,2}Full Changelog\*{0,2}\s*:', caseSensitive: false)
          .hasMatch(line)) {
        continue;
      }
      line = line.replaceFirst(RegExp(r'^#{1,6}\s*'), '');
      line = line.replaceAllMapped(
        RegExp(r'\[([^\]]+)\]\([^\)]+\)'),
        (m) => m.group(1) ?? '',
      );
      line = line.replaceAll('**', '').replaceAll('__', '');
      if (line.startsWith('- ') || line.startsWith('* ')) {
        line = '• ${line.substring(2).trim()}';
      }
      lines.add(line);
    }
    while (lines.isNotEmpty && lines.last.isEmpty) {
      lines.removeLast();
    }
    return lines.join('\n').trim();
  }

  static UpdateAsset? pickBestAssetForPlatform(AppUpdateInfo info) {
    if (kIsWeb) return null;
    return PlatformUpdater.pickBestAsset(info.assets);
  }

  static Future<bool> shouldAutoPrompt(AppUpdateInfo info) async {
    if (!isNewerVersion(info.version)) return false;
    final storage = await StorageService.getInstance();
    return storage.skippedUpdateVersion != info.version;
  }

  /// Checks GitHub Releases for a newer version.
  /// When [force] is false, respects [autoCheckUpdates] and [autoCheckInterval].
  static Future<UpdateCheckResult> checkForUpdates({
    bool force = false,
    http.Client? client,
  }) async {
    final storage = await StorageService.getInstance();
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    if (!force) {
      if (!storage.autoCheckUpdates) {
        return const UpdateCheckResult(status: UpdateCheckStatus.upToDate);
      }
      final lastMs = storage.lastUpdateCheckMs;
      if (lastMs > 0 &&
          (nowMs - lastMs) < autoCheckInterval.inMilliseconds) {
        final cachedRaw = storage.cachedLatestReleaseJson;
        if (cachedRaw != null) {
          try {
            final info = parseReleaseJson(
              jsonDecode(cachedRaw) as Map<String, dynamic>,
            );
            if (info != null && isNewerVersion(info.version)) {
              return UpdateCheckResult(
                status: UpdateCheckStatus.updateAvailable,
                updateInfo: info,
              );
            }
          } catch (_) {}
        }
        return const UpdateCheckResult(status: UpdateCheckStatus.upToDate);
      }
    }

    final httpClient = client ?? http.Client();
    final shouldCloseClient = client == null;
    try {
      const headers = {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'Sakeenah-App',
      };

      http.Response response = await httpClient
          .get(Uri.parse(latestReleaseApiUrl), headers: headers)
          .timeout(const Duration(seconds: 8));
      int reportedStatusCode = response.statusCode;

      Map<String, dynamic>? releaseJson;
      if (response.statusCode == 200) {
        releaseJson = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      } else if (response.statusCode == 404) {
        // Fallback when no stable release is flagged as latest yet
        final listResp = await httpClient
            .get(Uri.parse(releasesListApiUrl), headers: headers)
            .timeout(const Duration(seconds: 8));
        reportedStatusCode = listResp.statusCode;
        if (listResp.statusCode == 200) {
          final list = jsonDecode(utf8.decode(listResp.bodyBytes)) as List<dynamic>;
          final stable = list
              .whereType<Map<String, dynamic>>()
              .where((r) => r['draft'] != true && r['prerelease'] != true)
              .toList();
          if (stable.isNotEmpty) {
            releaseJson = stable.first;
          } else {
            await storage.setLastUpdateCheckMs(nowMs);
            return const UpdateCheckResult(status: UpdateCheckStatus.upToDate);
          }
        }
      }

      if (releaseJson == null) {
        if (reportedStatusCode == 403 || reportedStatusCode == 429) {
          // Back off for 30 minutes when rate-limited on GitHub API.
          final backoffStamp = nowMs -
              autoCheckInterval.inMilliseconds +
              const Duration(minutes: 30).inMilliseconds;
          await storage.setLastUpdateCheckMs(backoffStamp);
        }
        return UpdateCheckResult(
          status: UpdateCheckStatus.error,
          errorMessage: 'HTTP $reportedStatusCode',
        );
      }

      await storage.setLastUpdateCheckMs(nowMs);
      await storage.saveCachedLatestReleaseJson(jsonEncode(releaseJson));

      final info = parseReleaseJson(releaseJson);
      if (info != null && isNewerVersion(info.version)) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.updateAvailable,
          updateInfo: info,
        );
      }
      return UpdateCheckResult(
        status: UpdateCheckStatus.upToDate,
        updateInfo: info,
      );
    } catch (e) {
      debugPrint('Update check error: $e');
      if (!force) {
        // Short 10-min cooldown on offline/network errors so desktop navigation doesn't spam requests.
        final retryCooldown = nowMs -
            autoCheckInterval.inMilliseconds +
            const Duration(minutes: 10).inMilliseconds;
        await storage.setLastUpdateCheckMs(retryCooldown);
      }
      return UpdateCheckResult(
        status: UpdateCheckStatus.error,
        errorMessage: e.toString(),
      );
    } finally {
      if (shouldCloseClient) {
        httpClient.close();
      }
    }
  }

  static Future<bool> openReleasePage(AppUpdateInfo info) {
    return PlatformUpdater.openUrl(info.htmlUrl);
  }

  static Future<bool> openUrl(String url) {
    return PlatformUpdater.openUrl(url);
  }

  static Future<String?> downloadUpdateAsset({
    required UpdateAsset asset,
    required void Function(int receivedBytes, int totalBytes) onProgress,
    bool Function()? isCancelled,
  }) {
    return PlatformUpdater.downloadAsset(
      asset: asset,
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
  }

  static Future<String?> computeDownloadedFileSha256(String filePath) {
    return PlatformUpdater.computeFileSha256(filePath);
  }

  static Future<bool> verifyDownloadedFileSha256(
    String filePath,
    String expectedSha256,
  ) {
    return PlatformUpdater.verifyFileSha256(filePath, expectedSha256);
  }

  static Future<bool> installSilentlyAndExit(String filePath) {
    return PlatformUpdater.installSilentlyAndExit(filePath);
  }

  static Future<bool> openDownloadedFile(String filePath) {
    return PlatformUpdater.openDownloadedFile(filePath);
  }

  /// Android: "started", "permission_required" or "failed".
  static Future<String> installAndroidUpdate(String filePath) {
    if (kIsWeb) return Future.value('failed');
    return PlatformUpdater.installAndroidPackage(filePath);
  }

  static Future<bool> openContainingFolder(String filePath) {
    return PlatformUpdater.openContainingFolder(filePath);
  }
}
