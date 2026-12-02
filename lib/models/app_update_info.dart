class UpdateAsset {
  final String name;
  final String downloadUrl;
  final int sizeBytes;

  const UpdateAsset({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
  });

  factory UpdateAsset.fromJson(Map<String, dynamic> json) {
    return UpdateAsset(
      name: json['name'] as String? ?? '',
      downloadUrl: json['browser_download_url'] as String? ?? '',
      sizeBytes: (json['size'] as num?)?.toInt() ?? 0,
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
