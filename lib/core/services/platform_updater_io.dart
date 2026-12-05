import 'dart:async';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../../models/app_update_info.dart';

class PlatformUpdater {
  static const MethodChannel _androidChannel =
      MethodChannel('com.sakeenah.sakeenah/updater');
  static const MethodChannel _windowsWindowChannel =
      MethodChannel('com.sakeenah.sakeenah/window');
  static const MethodChannel _windowsNotifyChannel =
      MethodChannel('com.sakeenah.sakeenah/notifications');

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

  /// Desktop downloads the installer to Downloads; Android downloads the APK
  /// into the app's cache and hands it to the system installer.
  static bool get supportsDirectDownload =>
      Platform.isLinux ||
      Platform.isWindows ||
      Platform.isMacOS ||
      Platform.isAndroid;

  static bool get supportsSilentInstall =>
      Platform.isWindows && _isInstalledViaSetup();

  static bool _isInstalledViaSetup() {
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      return File('$exeDir${Platform.pathSeparator}unins000.exe').existsSync();
    } catch (_) {
      return false;
    }
  }

  /// Selects the most appropriate release asset for the current OS & install flavor.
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
      // If running as portable ZIP (no Inno Setup uninstaller alongside exe), prefer ZIP first.
      if (!_isInstalledViaSetup() &&
          Platform.resolvedExecutable.toLowerCase().endsWith('sakeenah.exe')) {
        return findBySuffix(['windows-x64.zip', '-windows.zip', '.zip', '.exe', '.msix']);
      }
      return findBySuffix(['.exe', '.msix', 'windows-x64.zip', '-windows.zip', '.zip']);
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

  static bool _isAllowedHttpUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return false;
    final scheme = uri.scheme.toLowerCase();
    return (scheme == 'https' || scheme == 'http') && uri.host.isNotEmpty;
  }

  static Future<bool> openUrl(String url) async {
    if (!_isAllowedHttpUrl(url)) return false;
    final sanitizedUrl = Uri.parse(url.trim()).toString();
    try {
      if (Platform.isAndroid) {
        final ok =
            await _androidChannel.invokeMethod<bool>('openUrl', {'url': sanitizedUrl});
        return ok ?? false;
      }
      if (Platform.isLinux) {
        await Process.start('xdg-open', [sanitizedUrl],
            mode: ProcessStartMode.detached);
        return true;
      }
      if (Platform.isWindows) {
        try {
          final ok = await _windowsWindowChannel
              .invokeMethod<bool>('openExternal', {'target': sanitizedUrl});
          if (ok == true) return true;
        } on MissingPluginException {
          // Fallback to explorer (avoids cmd.exe shell parsing).
        }
        await Process.start('explorer.exe', [sanitizedUrl],
            mode: ProcessStartMode.detached);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', [sanitizedUrl],
            mode: ProcessStartMode.detached);
        return true;
      }
    } catch (e) {
      debugPrint('Failed to open URL ($url): $e');
    }
    return false;
  }

  static Future<Directory> _resolveDownloadDirectory() async {
    if (Platform.isAndroid) {
      // cache/updates: shared with the installer through the FileProvider;
      // MainActivity only installs APKs from this folder.
      final dirs =
          await _androidChannel.invokeMapMethod<String, String>('getStoragePaths');
      final cache = dirs?['cacheDir'];
      if (cache == null || cache.isEmpty) {
        throw StateError('No cache directory');
      }
      final updates = Directory('$cache${Platform.pathSeparator}updates');
      if (await updates.exists()) {
        // Keep only the APK being downloaded now.
        await for (final old in updates.list()) {
          try {
            await old.delete(recursive: true);
          } catch (_) {}
        }
      } else {
        await updates.create(recursive: true);
      }
      return updates;
    }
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
    if (!_isAllowedHttpUrl(asset.downloadUrl)) return null;
    final client = http.Client();
    IOSink? sink;
    File? partFile;

    try {
      final dir = await _resolveDownloadDirectory();
      final safeName = asset.name.replaceAll(RegExp(r'[\\/:*?"<>|&^%;()]'), '_');
      final finalPath = '${dir.path}${Platform.pathSeparator}$safeName';
      partFile = File('$finalPath.part');

      final request = http.Request('GET', Uri.parse(asset.downloadUrl));
      request.headers['User-Agent'] = 'Sakeenah-App';
      final response =
          await client.send(request).timeout(const Duration(seconds: 30));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }

      final totalBytes = response.contentLength ?? asset.sizeBytes;
      int received = 0;
      final fileSink = partFile.openWrite();
      sink = fileSink;

      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 30))) {
        if (isCancelled != null && isCancelled()) {
          await fileSink.close();
          sink = null;
          if (await partFile.exists()) {
            await partFile.delete();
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

      // A connection dropped mid-way can end the stream without an error.
      final expected = response.contentLength ?? 0;
      if (received == 0 || (expected > 0 && received < expected)) {
        if (await partFile.exists()) await partFile.delete();
        return null;
      }

      final targetFile = File(finalPath);
      if (await targetFile.exists()) await targetFile.delete();
      await partFile.rename(finalPath);
      return finalPath;
    } catch (e) {
      debugPrint('Update download error: $e');
      try {
        await sink?.close();
        if (partFile != null && await partFile.exists()) {
          await partFile.delete();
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

  static Future<bool> verifyFileSha256(
    String filePath,
    String expectedSha256,
  ) async {
    final normalizedExpected = expectedSha256
        .trim()
        .toLowerCase()
        .replaceFirst('sha256:', '');
    if (normalizedExpected.isEmpty) return true;
    final actual = await computeFileSha256(filePath);
    if (actual == null) return false;
    return actual.trim().toLowerCase() == normalizedExpected;
  }

  static Future<bool> installSilentlyAndExit(String filePath) async {
    if (!Platform.isWindows) return false;
    try {
      await Process.start(
        filePath,
        const ['/VERYSILENT', '/SUPPRESSMSGBOXES', '/RESTARTAPPLICATIONS'],
        mode: ProcessStartMode.detached,
      );
      try {
        await _windowsNotifyChannel.invokeMethod<bool>('exitApp');
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 500));
      exit(0);
    } catch (e) {
      debugPrint('Silent installer launch error: $e');
      return false;
    }
  }

  /// Android: hands a downloaded APK to the system installer. Returns
  /// "started", "permission_required" (the "install unknown apps" page was
  /// opened) or "failed".
  static Future<String> installAndroidPackage(String filePath) async {
    if (!Platform.isAndroid) return 'failed';
    try {
      final status = await _androidChannel
          .invokeMethod<String>('installApk', {'path': filePath});
      return status ?? 'failed';
    } catch (e) {
      debugPrint('APK install error: $e');
      return 'failed';
    }
  }

  static Future<bool> openDownloadedFile(String filePath) async {
    try {
      final absPath = File(filePath).absolute.path;
      if (!await File(absPath).exists()) return false;
      if (Platform.isAndroid) {
        return await installAndroidPackage(absPath) == 'started';
      }
      if (Platform.isLinux) {
        await Process.start('xdg-open', [absPath],
            mode: ProcessStartMode.detached);
        return true;
      }
      if (Platform.isWindows) {
        try {
          final ok = await _windowsWindowChannel
              .invokeMethod<bool>('openExternal', {'target': absPath});
          if (ok == true) return true;
        } on MissingPluginException {}
        await Process.start('explorer.exe', [absPath],
            mode: ProcessStartMode.detached);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', [absPath], mode: ProcessStartMode.detached);
        return true;
      }
    } catch (e) {
      debugPrint('Failed to open file ($filePath): $e');
    }
    return false;
  }

  static Future<bool> openContainingFolder(String filePath) async {
    try {
      final file = File(filePath).absolute;
      final parent = file.parent.path;
      if (Platform.isLinux) {
        await Process.start('xdg-open', [parent],
            mode: ProcessStartMode.detached);
        return true;
      }
      if (Platform.isWindows) {
        await Process.start(
          'explorer.exe',
          ['/select,', file.path],
          mode: ProcessStartMode.detached,
        );
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', ['-R', file.path],
            mode: ProcessStartMode.detached);
        return true;
      }
    } catch (e) {
      debugPrint('Failed to open folder for ($filePath): $e');
    }
    return false;
  }
}
