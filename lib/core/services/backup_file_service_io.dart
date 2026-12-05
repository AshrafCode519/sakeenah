import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'backup_file_types.dart';

export 'backup_file_types.dart';

/// Saves backups as real `.json` files and finds them again.
///
/// Android uses the system file dialogs (Storage Access Framework), so the
/// user chooses a folder they can reach later (Downloads, Drive, …) and can
/// pick the file back when restoring. Desktop writes to Documents/Sakeenah
/// and lists the backups it finds in the usual folders.
class BackupFileService {
  static const MethodChannel _channel =
      MethodChannel('com.sakeenah.sakeenah/updater');

  /// Largest file accepted for restore; real backups are a few KB.
  static const int maxBackupBytes = 5 * 1024 * 1024;

  /// Tests point the desktop folder somewhere disposable.
  @visibleForTesting
  static Directory? debugDirectoryOverride;

  static bool get usesSystemPicker => Platform.isAndroid;

  static Future<BackupSaveResult> saveBackup(String json, {DateTime? now}) async {
    final fileName = backupFileNameFor(now ?? DateTime.now());
    final bytes = Uint8List.fromList(utf8.encode(json));

    if (Platform.isAndroid && debugDirectoryOverride == null) {
      try {
        final name = await _channel.invokeMethod<String>(
          'saveTextFile',
          {
            'bytes': bytes,
            'fileName': fileName,
            'mimeType': 'application/json',
          },
        );
        if (name == null) return const BackupSaveResult(BackupSaveStatus.cancelled);
        return BackupSaveResult(BackupSaveStatus.saved, location: name);
      } catch (_) {
        return const BackupSaveResult(BackupSaveStatus.failed);
      }
    }

    try {
      final dir = await _desktopSaveDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}$fileName');
      await file.writeAsBytes(bytes, flush: true);
      return BackupSaveResult(
        BackupSaveStatus.saved,
        location: file.path,
        isLocalPath: true,
      );
    } catch (_) {
      return const BackupSaveResult(BackupSaveStatus.failed);
    }
  }

  /// Android: lets the user pick a backup file and returns its text, or null
  /// if they backed out. Throws [BackupReadException] if it can't be read.
  static Future<String?> pickBackupText() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('openTextFile');
    } on PlatformException catch (e) {
      throw BackupReadException(e.message ?? e.code);
    } on MissingPluginException {
      throw const BackupReadException('no picker');
    }
  }

  /// Desktop: backups found in the folders the app saves to (newest first),
  /// including the Pictures/Sakeenah folder older versions used.
  static Future<List<BackupFileEntry>> listBackups() async {
    if (Platform.isAndroid) return const [];
    final found = <String, BackupFileEntry>{};
    for (final dir in _desktopSearchDirectories()) {
      try {
        if (!await dir.exists()) continue;
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is! File) continue;
          final name = entity.uri.pathSegments.isNotEmpty
              ? entity.uri.pathSegments.last
              : entity.path;
          if (!looksLikeBackupFileName(name)) continue;
          final stat = await entity.stat();
          found[entity.absolute.path] = BackupFileEntry(
            path: entity.absolute.path,
            name: name,
            modified: stat.modified,
            sizeBytes: stat.size,
          );
        }
      } catch (_) {}
    }
    final list = found.values.toList()
      ..sort((a, b) => b.modified.compareTo(a.modified));
    return list;
  }

  /// Reads a backup file from a local path (a listed backup, or a path the
  /// user pasted). Returns null if it is missing, too large or unreadable.
  static Future<String?> readBackupFile(String path) async {
    try {
      final file = File(path.trim().replaceAll('"', ''));
      if (!await file.exists()) return null;
      if (await file.length() > maxBackupBytes) return null;
      final text = utf8.decode(await file.readAsBytes());
      // Editors on Windows may add a BOM, which jsonDecode rejects.
      return text.startsWith('﻿') ? text.substring(1) : text;
    } catch (_) {
      return null;
    }
  }

  static String? get _home =>
      Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];

  static Directory _join(String root, List<String> parts) =>
      Directory([root, ...parts].join(Platform.pathSeparator));

  static List<Directory> _documentRoots() {
    final home = _home;
    if (home == null || home.isEmpty) return const [];
    return [
      _join(home, ['Documents']),
      if (Platform.isWindows) _join(home, ['OneDrive', 'Documents']),
    ];
  }

  static Future<Directory> _desktopSaveDirectory() async {
    final override = debugDirectoryOverride;
    if (override != null) {
      if (!await override.exists()) await override.create(recursive: true);
      return override;
    }
    for (final root in _documentRoots()) {
      if (await root.exists()) {
        final sub = _join(root.path, ['Sakeenah']);
        if (!await sub.exists()) await sub.create(recursive: true);
        return sub;
      }
    }
    final home = _home;
    if (home != null && home.isNotEmpty) {
      final downloads = _join(home, ['Downloads']);
      if (await downloads.exists()) return downloads;
      return Directory(home);
    }
    return Directory.systemTemp;
  }

  static List<Directory> _desktopSearchDirectories() {
    final override = debugDirectoryOverride;
    if (override != null) return [override];
    final home = _home;
    if (home == null || home.isEmpty) return const [];
    return [
      for (final root in _documentRoots()) _join(root.path, ['Sakeenah']),
      _join(home, ['Downloads']),
      _join(home, ['Desktop']),
      // Older versions saved backups next to the Ayah cards.
      _join(home, ['Pictures', 'Sakeenah']),
      if (Platform.isWindows) _join(home, ['OneDrive', 'Pictures', 'Sakeenah']),
    ];
  }
}
