import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../../models/app_update_info.dart';

class PlatformUpdater {
  static const MethodChannel _androidChannel = MethodChannel('com.sakeenah.sakeenah/updater');

  static String get platformKey {
    if (Platform.isLinux) return 'linux';
    if (Platform.isWindows) return 'windows';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    return 'unknown';
  }

  static String get platformDisplayName {
    if (Platform.isLinux) return 'Linux';
    if (Platform.isWindows) return 'Windows';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    return 'Desktop';
  }

  static bool get supportsDirectDownload =>
      Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  static bool get supportsSilentInstall => Platform.isWindows;

  /// Selects the most appropriate release asset for the current OS.
  static UpdateAsset? pickBestAsset(List<UpdateAsset> assets) {
    if (assets.isEmpty) return null;

    UpdateAsset? findBySuffix(List<String> suffixes) {
      for (final suffix in suffixes) {
        for (final asset in assets) {
          if (asset.name.toLowerCase().endsWith(suffix) &&
              asset.downloadUrl.isNotEmpty) {
            return asset;
          }
        }
      }
      return null;
    }

    if (Platform.isLinux) {
      final isDebianBased = _isDebianOrUbuntu();
      return isDebianBased
          ? findBySuffix(['.deb', '.appimage', '.tar.gz'])
          : findBySuffix(['.tar.gz', '.appimage', '.deb']);
    }
    if (Platform.isWindows) {
      return findBySuffix(['.exe', '.msix', '-windows.zip', 'windows-x64.zip', '.zip']);
    }
    if (Platform.isMacOS) {
      return findBySuffix(['.dmg', 'macos.zip', '.pkg']);
    }
    if (Platform.isAndroid) {
      return findBySuffix(['.apk']);
    }
    return null;
  }

  static bool _isDebianOrUbuntu() {
    try {
      final osRelease = File('/etc/os-release');
      if (!osRelease.existsSync()) return false;
      final content = osRelease.readAsStringSync().toLowerCase();
      return content.contains('ubuntu') ||
          content.contains('debian') ||
          content.contains('mint') ||
          content.contains('pop');
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openUrl(String url) async {
    try {
      if (Platform.isAndroid) {
        final ok = await _androidChannel.invokeMethod<bool>('openUrl', {'url': url});
        return ok ?? false;
      }
      if (Platform.isLinux) {
        await Process.start('xdg-open', [url], mode: ProcessStartMode.detached);
        return true;
      }
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', url], mode: ProcessStartMode.detached);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', [url], mode: ProcessStartMode.detached);
        return true;
      }
    } catch (e) {
      debugPrint('Failed to open URL ($url): $e');
    }
    return false;
  }

  static Future<Directory> _resolveDownloadDirectory() async {
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home != null && home.isNotEmpty) {
      final downloads = Directory('$home${Platform.pathSeparator}Downloads');
      if (await downloads.exists()) {
        return downloads;
      }
    }
    return Directory.systemTemp;
  }

  static Future<String?> downloadAsset({
    required UpdateAsset asset,
    required void Function(int receivedBytes, int totalBytes) onProgress,
    bool Function()? isCancelled,
  }) async {
    final client = http.Client();
    IOSink? sink;
    File? targetFile;

    try {
      final dir = await _resolveDownloadDirectory();
      final safeName = asset.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      targetFile = File('${dir.path}${Platform.pathSeparator}$safeName');

      final request = http.Request('GET', Uri.parse(asset.downloadUrl));
      request.headers['User-Agent'] = 'Sakeenah-App';
      final response = await client.send(request).timeout(const Duration(seconds: 30));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }

      final totalBytes = response.contentLength ?? asset.sizeBytes;
      int received = 0;
      final fileSink = targetFile.openWrite();
      sink = fileSink;

      await for (final chunk in response.stream) {
        if (isCancelled != null && isCancelled()) {
          await fileSink.close();
          sink = null;
          if (await targetFile.exists()) {
            await targetFile.delete();
          }
          return null;
        }
        fileSink.add(chunk);
        received += chunk.length;
        onProgress(received, totalBytes);
      }

      await fileSink.flush();
      await fileSink.close();
      sink = null;
      return targetFile.path;
    } catch (e) {
      debugPrint('Update download error: $e');
      try {
        await sink?.close();
        if (targetFile != null && await targetFile.exists()) {
          await targetFile.delete();
        }
      } catch (_) {}
      return null;
    } finally {
      client.close();
    }
  }

  static Future<String?> computeFileSha256(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return null;
      final digest = await sha256.bind(file.openRead()).first;
      return digest.toString();
    } catch (e) {
      debugPrint('Failed to compute SHA-256: $e');
      return null;
    }
  }

  static Future<bool> installSilentlyAndExit(String filePath) async {
    if (!Platform.isWindows) return false;
    try {
      await Process.start(
        filePath,
        const ['/VERYSILENT', '/SUPPRESSMSGBOXES', '/RESTARTAPPLICATIONS'],
        mode: ProcessStartMode.detached,
      );
      await Future<void>.delayed(const Duration(milliseconds: 350));
      exit(0);
    } catch (e) {
      debugPrint('Silent installer launch error: $e');
      return false;
    }
  }

  static Future<bool> openDownloadedFile(String filePath) async {
    try {
      if (Platform.isLinux) {
        await Process.start('xdg-open', [filePath], mode: ProcessStartMode.detached);
        return true;
      }
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', filePath], mode: ProcessStartMode.detached);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', [filePath], mode: ProcessStartMode.detached);
        return true;
      }
    } catch (e) {
      debugPrint('Failed to open file ($filePath): $e');
    }
    return false;
  }

  static Future<bool> openContainingFolder(String filePath) async {
    try {
      final parent = File(filePath).parent.path;
      if (Platform.isLinux) {
        await Process.start('xdg-open', [parent], mode: ProcessStartMode.detached);
        return true;
      }
      if (Platform.isWindows) {
        await Process.start('explorer.exe', ['/select,$filePath'], mode: ProcessStartMode.detached);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', ['-R', filePath], mode: ProcessStartMode.detached);
        return true;
      }
    } catch (e) {
      debugPrint('Failed to open folder for ($filePath): $e');
    }
    return false;
  }
}
