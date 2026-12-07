import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';

/// The user's own adhan file, copied into the app's storage.
class CustomAdhanFile {
  final String path;
  final String name;

  const CustomAdhanFile(this.path, this.name);
}

/// Why a picked file could not be used, worded for the user.
class AdhanFileException implements Exception {
  final String message;

  const AdhanFileException(this.message);

  @override
  String toString() => message;
}

/// Lets the user pick their own adhan recording. The file is copied into the
/// app's own folder (not the recitation cache, which can be cleared), so it
/// still plays if the original is moved or deleted.
class AdhanFileService {
  static const MethodChannel _channel =
      MethodChannel('com.sakeenah.sakeenah/notifications');

  /// Larger files are refused; a long adhan in MP3 is a few megabytes.
  static const int maxBytes = 25 * 1024 * 1024;

  static const List<String> _extensions = [
    'mp3', 'm4a', 'aac', 'wav', 'ogg', 'oga', 'opus', 'flac', 'wma',
  ];

  static const String tooLargeMessage =
      'الملف أكبر من ٢٥ ميغابايت. اختر تسجيلاً أقصر أو بصيغة MP3.';
  static const String unreadableMessage = 'تعذّرت قراءة الملف المختار.';
  static const String notAudioMessage =
      'اختر ملفاً صوتياً (MP3 أو M4A أو WAV أو OGG).';

  /// Android, Windows and Linux. iOS plays at most 30 seconds of a
  /// notification sound, and the sandboxed macOS app cannot read a file
  /// picked by another program.
  static bool get supportsCustomSound =>
      Platform.isAndroid || Platform.isWindows || Platform.isLinux;

  /// Asks for a file and copies it in. Null when the user cancels; throws
  /// [AdhanFileException] when the file cannot be used.
  static Future<CustomAdhanFile?> pick() async {
    if (Platform.isAndroid) {
      try {
        final map =
            await _channel.invokeMapMethod<String, dynamic>('pickAdhanFile');
        if (map == null) return null;
        return CustomAdhanFile(
          map['path'] as String,
          map['name'] as String? ?? '',
        );
      } on PlatformException catch (e) {
        throw AdhanFileException(
          e.code == 'TOO_LARGE' ? tooLargeMessage : unreadableMessage,
        );
      }
    }
    final picked = Platform.isWindows ? await _pickWindows() : await _pickLinux();
    if (picked == null || picked.isEmpty) return null;
    return _copyIn(File(picked));
  }

  /// Removes a copied file (when the user picks another or removes it).
  static Future<void> delete(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  static Future<CustomAdhanFile> _copyIn(File source) async {
    final name = source.uri.pathSegments.isEmpty
        ? source.path
        : source.uri.pathSegments.last;
    final dot = name.lastIndexOf('.');
    final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
    if (!_extensions.contains(ext)) {
      throw const AdhanFileException(notAudioMessage);
    }
    try {
      if (await source.length() > maxBytes) {
        throw const AdhanFileException(tooLargeMessage);
      }
      final dir = _adhanDirectory();
      if (!await dir.exists()) await dir.create(recursive: true);
      await for (final old in dir.list(followLinks: false)) {
        if (old is File && old.uri.pathSegments.last.startsWith('custom_')) {
          await old.delete();
        }
      }
      final target = File(
        '${dir.path}${Platform.pathSeparator}custom_${DateTime.now().millisecondsSinceEpoch}.$ext',
      );
      await source.copy(target.path);
      return CustomAdhanFile(target.path, name);
    } on AdhanFileException {
      rethrow;
    } catch (_) {
      throw const AdhanFileException(unreadableMessage);
    }
  }

  static Directory _adhanDirectory() {
    final sep = Platform.pathSeparator;
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '';
    if (Platform.isWindows) {
      final local = Platform.environment['LOCALAPPDATA'];
      if (local != null && local.isNotEmpty) {
        return Directory('$local${sep}Sakeenah${sep}adhan');
      }
      return Directory('$home$sep.sakeenah${sep}adhan');
    }
    final xdg = Platform.environment['XDG_DATA_HOME'];
    if (xdg != null && xdg.isNotEmpty) return Directory('$xdg/sakeenah/adhan');
    return Directory('$home/.local/share/sakeenah/adhan');
  }

  static Future<String?> _pickWindows() async {
    // Windows' own media stack plays these; it has no Ogg or FLAC support.
    const script = r'''
Add-Type -AssemblyName System.Windows.Forms
$owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true; ShowInTaskbar = $false }
$d = New-Object System.Windows.Forms.OpenFileDialog
$d.Title = 'اختر ملف الأذان'
$d.Filter = 'ملفات صوتية|*.mp3;*.m4a;*.aac;*.wav;*.wma'
if ($d.ShowDialog($owner) -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
  [Console]::Out.Write($d.FileName)
}
''';
    try {
      final r = await Process.run(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-STA', '-WindowStyle', 'Hidden', '-Command', script],
        stdoutEncoding: utf8,
      );
      final out = (r.stdout as String).trim();
      return r.exitCode == 0 && out.isNotEmpty ? out : null;
    } catch (_) {
      throw const AdhanFileException(unreadableMessage);
    }
  }

  static Future<String?> _pickLinux() async {
    try {
      final r = await Process.run(
        'zenity',
        [
          '--file-selection',
          '--title=اختر ملف الأذان',
          '--file-filter=ملفات صوتية | *.mp3 *.m4a *.aac *.wav *.ogg *.oga *.opus *.flac',
          '--file-filter=كل الملفات | *',
        ],
        stdoutEncoding: utf8,
      );
      final out = (r.stdout as String).trim();
      // 1: cancelled.
      return r.exitCode == 0 && out.isNotEmpty ? out : null;
    } on ProcessException {
      // No zenity: try KDE's dialog.
    }
    try {
      final home = Platform.environment['HOME'] ?? '/';
      final r = await Process.run(
        'kdialog',
        ['--getopenfilename', home, 'audio/*'],
        stdoutEncoding: utf8,
      );
      final out = (r.stdout as String).trim();
      return r.exitCode == 0 && out.isNotEmpty ? out : null;
    } on ProcessException {
      throw const AdhanFileException(
        'لا يوجد مربع اختيار ملفات على هذا النظام. ثبّت zenity أو kdialog ثم حاول مرة أخرى.',
      );
    }
  }
}
