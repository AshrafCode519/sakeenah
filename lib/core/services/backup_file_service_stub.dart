import 'package:flutter/foundation.dart';
import 'backup_file_types.dart';

export 'backup_file_types.dart';

class BackupFileService {
  /// Mirrors the io version's test hook (a `Directory` there).
  @visibleForTesting
  static Object? debugDirectoryOverride;

  static bool get usesSystemPicker => false;

  static Future<BackupSaveResult> saveBackup(String json, {DateTime? now}) async =>
      const BackupSaveResult(BackupSaveStatus.failed);

  static Future<String?> pickBackupText() async => null;

  static Future<List<BackupFileEntry>> listBackups() async => const [];

  static Future<String?> readBackupFile(String path) async => null;
}
