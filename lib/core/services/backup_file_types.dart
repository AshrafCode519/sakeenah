enum BackupSaveStatus { saved, cancelled, failed }

class BackupSaveResult {
  final BackupSaveStatus status;

  /// Where the file went: a full path on desktop, the file name the user
  /// chose on Android.
  final String? location;

  /// Whether [location] is a local path whose folder can be opened.
  final bool isLocalPath;

  const BackupSaveResult(this.status, {this.location, this.isLocalPath = false});
}

class BackupFileEntry {
  final String path;
  final String name;
  final DateTime modified;
  final int sizeBytes;

  const BackupFileEntry({
    required this.path,
    required this.name,
    required this.modified,
    required this.sizeBytes,
  });
}

/// Thrown when a backup file the user picked could not be read.
class BackupReadException implements Exception {
  final String message;
  const BackupReadException(this.message);

  @override
  String toString() => 'BackupReadException: $message';
}

String backupFileNameFor(DateTime now) {
  String two(int v) => v.toString().padLeft(2, '0');
  return 'sakeenah_backup_${now.year}${two(now.month)}${two(now.day)}_'
      '${two(now.hour)}${two(now.minute)}.json';
}

bool looksLikeBackupFileName(String name) {
  final lower = name.toLowerCase();
  return lower.startsWith('sakeenah_backup') && lower.endsWith('.json');
}
