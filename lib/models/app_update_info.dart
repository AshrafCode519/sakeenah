class UpdateAsset {
  final String name;
  final String downloadUrl;
  final int sizeBytes;
  final String? sha256Digest;

  const UpdateAsset({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
    this.sha256Digest,
  });

  factory UpdateAsset.fromJson(Map<String, dynamic> json) {
    final rawDigest = (json['digest'] as String? ?? '').trim().toLowerCase();
    String? sha256;
    if (rawDigest.startsWith('sha256:') && rawDigest.length > 7) {
      sha256 = rawDigest.substring(7).trim();
    } else if (RegExp(r'^[0-9a-f]{64}$').hasMatch(rawDigest)) {
      sha256 = rawDigest;
    }
    return UpdateAsset(
      name: json['name'] as String? ?? '',
      downloadUrl: json['browser_download_url'] as String? ?? '',
      sizeBytes: (json['size'] as num?)?.toInt() ?? 0,
      sha256Digest: sha256,
    );
  }

  String get formattedSize {
    if (sizeBytes <= 0) return '';
    final mb = sizeBytes / (1024 * 1024);
    if (mb >= 1) {
      return '${mb.toStringAsFixed(1)} MB';
    }
    final kb = sizeBytes / 1024;
    return '${kb.toStringAsFixed(0)} KB';
  }
}

class AppUpdateInfo {
  final String version;
  final String tagName;
  final String releaseName;
  final String changelog;
  final String htmlUrl;
  final DateTime? publishedAt;
  final List<UpdateAsset> assets;

  const AppUpdateInfo({
    required this.version,
    required this.tagName,
    required this.releaseName,
    required this.changelog,
    required this.htmlUrl,
    this.publishedAt,
    this.assets = const [],
  });
}

enum UpdateCheckStatus {
  upToDate,
  updateAvailable,
  error,
}

class UpdateCheckResult {
  final UpdateCheckStatus status;
  final AppUpdateInfo? updateInfo;
  final String? errorMessage;

  const UpdateCheckResult({
    required this.status,
    this.updateInfo,
    this.errorMessage,
  });

  bool get hasUpdate => status == UpdateCheckStatus.updateAvailable && updateInfo != null;
}
