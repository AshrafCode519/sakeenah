import 'dart:io';
import 'package:flutter/services.dart';

class CardExporter {
  static const MethodChannel _platformChannel =
      MethodChannel('com.sakeenah.sakeenah/updater');

  static Future<String?> savePngCard(Uint8List bytes, String fileName) async {
    final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

    if (Platform.isAndroid) {
      // Android 10+: the gallery (Pictures/Sakeenah). Older versions: the
      // system "save as" dialog. There is no fallback into the app's private
      // folder, where the user could never find the card: null means it was
      // not saved (or the dialog was cancelled).
      try {
        final saved = await _platformChannel.invokeMethod<String>(
          'saveImageToGallery',
          {'bytes': bytes, 'fileName': safeName},
        );
        if (saved != null && saved.isNotEmpty) return saved;
      } catch (_) {}
      return null;
    }

    try {
      final home =
          Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
      Directory? targetDir;
      if (home != null && home.isNotEmpty) {
        final picCandidates = [
          Directory('$home${Platform.pathSeparator}Pictures'),
          if (Platform.isWindows)
            Directory('$home${Platform.pathSeparator}OneDrive${Platform.pathSeparator}Pictures'),
        ];
        for (final root in picCandidates) {
          if (await root.exists()) {
            final sub = Directory('${root.path}${Platform.pathSeparator}Sakeenah');
            if (!await sub.exists()) await sub.create(recursive: true);
            targetDir = sub;
            break;
          }
        }
        if (targetDir == null) {
          final downloads = Directory('$home${Platform.pathSeparator}Downloads');
          if (await downloads.exists()) {
            targetDir = downloads;
          }
        }
      }
      targetDir ??= Directory.systemTemp;
      final file = File('${targetDir.path}${Platform.pathSeparator}$safeName');
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> shareText(String title, String text) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _platformChannel.invokeMethod<bool>(
        'shareText',
        {'title': title, 'text': text},
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> sharePngCard(
    Uint8List bytes,
    String fileName, {
    String? caption,
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final ok = await _platformChannel.invokeMethod<bool>(
        'shareImage',
        {'bytes': bytes, 'fileName': safeName, 'caption': caption ?? ''},
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}
