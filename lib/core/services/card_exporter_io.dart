import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';

class CardExporter {
  static const MethodChannel _platformChannel =
      MethodChannel('com.sakeenah.sakeenah/updater');

  static Future<String?> savePngCard(Uint8List bytes, String fileName) async {
    final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

    if (Platform.isAndroid) {
      try {
        final savedUri = await _platformChannel.invokeMethod<String>(
          'saveImageToGallery',
          {'bytes': bytes, 'fileName': safeName},
        );
        if (savedUri != null && savedUri.isNotEmpty) {
          return savedUri;
        }
      } on MissingPluginException {
        // Test fallback below.
      } catch (_) {}

      try {
        final dirs = await _platformChannel
            .invokeMapMethod<String, String>('getStoragePaths');
        final filesDir = dirs?['filesDir'];
        if (filesDir != null && filesDir.isNotEmpty) {
          final picDir = Directory('$filesDir${Platform.pathSeparator}Pictures');
          if (!await picDir.exists()) await picDir.create(recursive: true);
          final file = File('${picDir.path}${Platform.pathSeparator}$safeName');
          await file.writeAsBytes(bytes, flush: true);
          return file.path;
        }
      } catch (_) {}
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
